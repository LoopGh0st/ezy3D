import Foundation
import simd

public enum STLImportError: Error, LocalizedError {
    case invalidFile
    case emptyMesh

    public var errorDescription: String? {
        switch self {
        case .invalidFile:
            return "Could not read this STL file (expected Binary or ASCII STL)."
        case .emptyMesh:
            return "This STL file does not contain any valid 3D triangles."
        }
    }
}

public struct ImportedSTLResult: Sendable {
    public var part: PartNode
    public var triangleCount: Int
    public var boundingBoxSize: SIMD3<Double>
    public var isWatertight: Bool
}

public enum STLImporter {
    private struct QuantizedVertexKey: Hashable {
        let qx: Int64
        let qy: Int64
        let qz: Int64

        init(_ x: Float, _ y: Float, _ z: Float) {
            // Quantize to 0.0005 mm (half a micron) so shared triangle seams weld cleanly for Manifold!
            self.qx = Int64((Double(x) * 2000.0).rounded())
            self.qy = Int64((Double(y) * 2000.0).rounded())
            self.qz = Int64((Double(z) * 2000.0).rounded())
        }
    }

    /// Loads a Binary or ASCII `.stl` file from disk, centers it at local `(0,0,0)`, grounds it flat on `Z = 0`,
    /// welds duplicate vertices, and returns a ready-to-remix `PartNode`!
    public static func importFile(
        at url: URL,
        color: PartColor = .studioBlue,
        spawnXY: SIMD2<Double> = .zero
    ) throws -> ImportedSTLResult {
        let data = try Data(contentsOf: url)
        return try importData(
            data,
            fileName: url.lastPathComponent,
            color: color,
            spawnXY: spawnXY
        )
    }

    /// Parses Binary or ASCII `.stl` bytes into a grounded, vertex-welded, remixable `PartNode`.
    public static func importData(
        _ data: Data,
        fileName: String,
        color: PartColor = .studioBlue,
        spawnXY: SIMD2<Double> = .zero
    ) throws -> ImportedSTLResult {
        let rawTris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)]
        if let binTris = parseBinarySTL(data) {
            rawTris = binTris
        } else if let asciiTris = parseASCIISTL(data) {
            rawTris = asciiTris
        } else {
            throw STLImportError.invalidFile
        }
        guard !rawTris.isEmpty else { throw STLImportError.emptyMesh }

        // 1. Weld duplicate vertices & discard degenerate zero-area triangles
        var vertexMap: [QuantizedVertexKey: UInt32] = [:]
        vertexMap.reserveCapacity(rawTris.count)
        var rawPositions: [SIMD3<Float>] = []
        rawPositions.reserveCapacity(rawTris.count)
        var indices: [UInt32] = []
        indices.reserveCapacity(rawTris.count * 3)

        func indexFor(_ v: SIMD3<Float>) -> UInt32 {
            let key = QuantizedVertexKey(v.x, v.y, v.z)
            if let existing = vertexMap[key] {
                return existing
            }
            let idx = UInt32(rawPositions.count)
            vertexMap[key] = idx
            rawPositions.append(v)
            return idx
        }

        for (v0, v1, v2) in rawTris {
            let i0 = indexFor(v0)
            let i1 = indexFor(v1)
            let i2 = indexFor(v2)
            if i0 == i1 || i1 == i2 || i2 == i0 { continue }
            indices.append(i0)
            indices.append(i1)
            indices.append(i2)
        }
        guard !indices.isEmpty, !rawPositions.isEmpty else { throw STLImportError.emptyMesh }

        // 2. Compute bounding box & recenter vertices cleanly around local (0, 0, 0)
        var mn = SIMD3<Double>(.infinity, .infinity, .infinity)
        var mx = SIMD3<Double>(-.infinity, -.infinity, -.infinity)
        for p in rawPositions {
            mn = SIMD3<Double>(min(mn.x, Double(p.x)), min(mn.y, Double(p.y)), min(mn.z, Double(p.z)))
            mx = SIMD3<Double>(max(mx.x, Double(p.x)), max(mx.y, Double(p.y)), max(mx.z, Double(p.z)))
        }
        let center = (mn + mx) * 0.5
        let size = mx - mn

        var flatPositions: [Float] = []
        flatPositions.reserveCapacity(rawPositions.count * 3)
        for p in rawPositions {
            flatPositions.append(Float(Double(p.x) - center.x))
            flatPositions.append(Float(Double(p.y) - center.y))
            flatPositions.append(Float(Double(p.z) - center.z))
        }

        // 3. Validate manifold integrity immediately
        let solid = ManifoldSolid.fromMesh(positions: flatPositions, indices: indices)
        let isWatertight = solid.isValid && !solid.isEmpty
        let finalSize = solid.isEmpty ? size : solid.boundingBox.size
        let groundZ = solid.isEmpty ? size.z * 0.5 : -solid.boundingBox.min.z

        let baseName = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
        let displayName = baseName.isEmpty ? "Imported STL" : baseName

        let meshData = ImportedMeshData(
            sourceFileName: fileName,
            positions: flatPositions,
            indices: indices
        )
        let node = PartNode(
            name: displayName,
            color: color,
            transform: Transform3D(position: SIMD3<Double>(spawnXY.x, spawnXY.y, groundZ)),
            content: .importedMesh(meshData)
        )

        return ImportedSTLResult(
            part: node,
            triangleCount: indices.count / 3,
            boundingBoxSize: finalSize,
            isWatertight: isWatertight
        )
    }

    // MARK: - Binary & ASCII Parsers

    private static func parseBinarySTL(_ data: Data) -> [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)]? {
        guard data.count >= 84 else { return nil }
        let triCount: UInt32 = data.withUnsafeBytes { raw in
            raw.loadUnaligned(fromByteOffset: 80, as: UInt32.self).littleEndian
        }
        guard triCount > 0 else { return nil }
        let expectedSize = 84 + Int(triCount) * 50
        // Accept exact match (or slight trailing padding <= 4 bytes) — never misclassify ASCII STL!
        guard data.count >= expectedSize && data.count <= expectedSize + 4 else { return nil }

        var tris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
        tris.reserveCapacity(Int(triCount))

        data.withUnsafeBytes { raw in
            for t in 0..<Int(triCount) {
                let base = 84 + t * 50
                func readVec(_ offset: Int) -> SIMD3<Float> {
                    let x = Float(bitPattern: raw.loadUnaligned(fromByteOffset: offset + 0, as: UInt32.self).littleEndian)
                    let y = Float(bitPattern: raw.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self).littleEndian)
                    let z = Float(bitPattern: raw.loadUnaligned(fromByteOffset: offset + 8, as: UInt32.self).littleEndian)
                    return SIMD3<Float>(x, y, z)
                }
                let v0 = readVec(base + 12)
                let v1 = readVec(base + 24)
                let v2 = readVec(base + 36)
                guard v0.x.isFinite && v0.y.isFinite && v0.z.isFinite &&
                      v1.x.isFinite && v1.y.isFinite && v1.z.isFinite &&
                      v2.x.isFinite && v2.y.isFinite && v2.z.isFinite else { continue }
                tris.append((v0, v1, v2))
            }
        }
        return tris
    }

    private static func parseASCIISTL(_ data: Data) -> [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)]? {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else {
            return nil
        }
        guard text.lowercased().contains("vertex") else { return nil }

        var tris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
        var facetVerts: [SIMD3<Float>] = []
        facetVerts.reserveCapacity(3)

        text.enumerateLines { line, _ in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.lowercased().hasPrefix("vertex") else { return }
            let comps = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard comps.count >= 4,
                  let x = Float(comps[1]),
                  let y = Float(comps[2]),
                  let z = Float(comps[3]),
                  x.isFinite, y.isFinite, z.isFinite else { return }
            facetVerts.append(SIMD3<Float>(x, y, z))
            if facetVerts.count == 3 {
                tris.append((facetVerts[0], facetVerts[1], facetVerts[2]))
                facetVerts.removeAll(keepingCapacity: true)
            }
        }
        return tris.isEmpty ? nil : tris
    }
}
