import Foundation
import simd
import zlib

public enum ExportError: Error, LocalizedError {
    case emptyScene
    case compressionFailed

    public var errorDescription: String? {
        switch self {
        case .emptyScene:
            return "There is no solid geometry to export."
        case .compressionFailed:
            return "Failed to compress the 3MF archive."
        }
    }
}

public enum STLExporter {
    /// Generates a Binary STL file (millimeters, Z-up) from one or more evaluated parts.
    public static func encodeBinary(parts: [EvaluatedPart]) throws -> Data {
        var meshes: [ExportMesh] = []
        var totalTriangles: Int = 0
        for part in parts {
            let mesh = part.solid.extractExportMesh()
            if !mesh.isEmpty {
                meshes.append(mesh)
                totalTriangles += mesh.triangleCount
            }
        }
        guard totalTriangles > 0 else { throw ExportError.emptyScene }

        var data = Data()
        data.reserveCapacity(84 + totalTriangles * 50)

        // 80-byte ASCII header
        var header = Array("Exported by ezy3D (units: mm, Z-up)".utf8)
        if header.count < 80 {
            header.append(contentsOf: repeatElement(UInt8(0), count: 80 - header.count))
        }
        data.append(contentsOf: header.prefix(80))

        // 4-byte little-endian triangle count
        var triCountLE = UInt32(totalTriangles).littleEndian
        withUnsafeBytes(of: &triCountLE) { data.append(contentsOf: $0) }

        var attrZero: UInt16 = 0

        for mesh in meshes {
            let pos = mesh.positions
            let idx = mesh.indices
            let triCount = mesh.triangleCount
            for t in 0..<triCount {
                let p0 = pos[Int(idx[t * 3 + 0])]
                let p1 = pos[Int(idx[t * 3 + 1])]
                let p2 = pos[Int(idx[t * 3 + 2])]
                let cross = simd_cross(p1 - p0, p2 - p0)
                let len = simd_length(cross)
                let normal = len > 1e-8 ? cross / len : SIMD3<Float>(0, 0, 1)

                appendFloat3(normal, to: &data)
                appendFloat3(p0, to: &data)
                appendFloat3(p1, to: &data)
                appendFloat3(p2, to: &data)
                withUnsafeBytes(of: &attrZero) { data.append(contentsOf: $0) }
            }
        }
        return data
    }

    public static func writeBinary(parts: [EvaluatedPart], to url: URL) throws {
        let data = try encodeBinary(parts: parts)
        try data.write(to: url, options: .atomic)
    }

    /// Parses a Binary STL buffer into triangle count and bounding box (for verification & future STL import).
    public static func inspectBinarySTL(_ data: Data) -> (triangleCount: Int, boundingBox: BoundingBox3D)? {
        guard data.count >= 84 else { return nil }
        let triCount: UInt32 = data.withUnsafeBytes { raw in
            raw.loadUnaligned(fromByteOffset: 80, as: UInt32.self).littleEndian
        }
        let expectedSize = 84 + Int(triCount) * 50
        guard data.count == expectedSize, triCount > 0 else { return nil }

        var mn = SIMD3<Double>(.infinity, .infinity, .infinity)
        var mx = SIMD3<Double>(-.infinity, -.infinity, -.infinity)

        data.withUnsafeBytes { raw in
            for t in 0..<Int(triCount) {
                let base = 84 + t * 50
                for v in 0..<3 {
                    let vOff = base + 12 + v * 12
                    let x = Double(Float(bitPattern: raw.loadUnaligned(fromByteOffset: vOff + 0, as: UInt32.self).littleEndian))
                    let y = Double(Float(bitPattern: raw.loadUnaligned(fromByteOffset: vOff + 4, as: UInt32.self).littleEndian))
                    let z = Double(Float(bitPattern: raw.loadUnaligned(fromByteOffset: vOff + 8, as: UInt32.self).littleEndian))
                    mn = SIMD3<Double>(min(mn.x, x), min(mn.y, y), min(mn.z, z))
                    mx = SIMD3<Double>(max(mx.x, x), max(mx.y, y), max(mx.z, z))
                }
            }
        }
        return (Int(triCount), BoundingBox3D(min: mn, max: mx))
    }

    private static func appendFloat3(_ v: SIMD3<Float>, to data: inout Data) {
        var x = v.x.bitPattern.littleEndian
        var y = v.y.bitPattern.littleEndian
        var z = v.z.bitPattern.littleEndian
        withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &y) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &z) { data.append(contentsOf: $0) }
    }
}

public enum ThreeMFExporter {
    /// Generates a valid .3MF archive (Core Spec 1.2.3, units = millimeter) ready for Bambu Studio / PrusaSlicer / OrcaSlicer / Cura.
    public static func encode(parts: [EvaluatedPart]) throws -> Data {
        var meshItems: [(id: Int, name: String, mesh: ExportMesh)] = []
        var nextID = 1
        for part in parts {
            let mesh = part.solid.extractExportMesh()
            if !mesh.isEmpty {
                meshItems.append((id: nextID, name: part.node.name, mesh: mesh))
                nextID += 1
            }
        }
        guard !meshItems.isEmpty else { throw ExportError.emptyScene }

        let contentTypesXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/>
        </Types>
        """

        let relsXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Target="/3D/3dmodel.model" Id="rel0" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/>
        </Relationships>
        """

        var modelXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <model unit="millimeter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02">
          <metadata name="Application">ezy3D</metadata>
          <resources>

        """

        for item in meshItems {
            let safeName = xmlEscape(item.name)
            modelXML += "    <object id=\"\(item.id)\" name=\"\(safeName)\" type=\"model\">\n"
            modelXML += "      <mesh>\n"
            modelXML += "        <vertices>\n"
            for p in item.mesh.positions {
                modelXML += String(format: "          <vertex x=\"%.5f\" y=\"%.5f\" z=\"%.5f\"/>\n", p.x, p.y, p.z)
            }
            modelXML += "        </vertices>\n"
            modelXML += "        <triangles>\n"
            let triCount = item.mesh.triangleCount
            for t in 0..<triCount {
                let v1 = item.mesh.indices[t * 3 + 0]
                let v2 = item.mesh.indices[t * 3 + 1]
                let v3 = item.mesh.indices[t * 3 + 2]
                modelXML += "          <triangle v1=\"\(v1)\" v2=\"\(v2)\" v3=\"\(v3)\"/>\n"
            }
            modelXML += "        </triangles>\n"
            modelXML += "      </mesh>\n"
            modelXML += "    </object>\n"
        }

        modelXML += "  </resources>\n"
        modelXML += "  <build>\n"
        for item in meshItems {
            modelXML += "    <item objectid=\"\(item.id)\"/>\n"
        }
        modelXML += "  </build>\n"
        modelXML += "</model>\n"

        return try MiniZipWriter.archive(entries: [
            ("[Content_Types].xml", Data(contentTypesXML.utf8)),
            ("_rels/.rels", Data(relsXML.utf8)),
            ("3D/3dmodel.model", Data(modelXML.utf8))
        ])
    }

    public static func write(parts: [EvaluatedPart], to url: URL) throws {
        let data = try encode(parts: parts)
        try data.write(to: url, options: .atomic)
    }

    private static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// Minimal, standard-compliant ZIP writer using system zlib (Deflate method 8) for .3MF packages.
internal enum MiniZipWriter {
    struct CentralRecord {
        let nameData: Data
        let crc32: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let compressionMethod: UInt16
        let localHeaderOffset: UInt32
    }

    static func archive(entries: [(name: String, data: Data)]) throws -> Data {
        var out = Data()
        var records: [CentralRecord] = []

        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let raw = entry.data
            let crc = computeCRC32(raw)
            let deflated = try rawDeflate(raw)
            let useDeflate = deflated.count < raw.count
            let payload = useDeflate ? deflated : raw
            let method: UInt16 = useDeflate ? 8 : 0

            let offset = UInt32(out.count)
            // Local file header
            appendUInt32(0x04034b50, to: &out)
            appendUInt16(20, to: &out)                 // version needed: 2.0
            appendUInt16(0, to: &out)                  // flags
            appendUInt16(method, to: &out)             // compression method
            appendUInt16(0, to: &out)                  // mod time
            appendUInt16(0, to: &out)                  // mod date
            appendUInt32(crc, to: &out)
            appendUInt32(UInt32(payload.count), to: &out)
            appendUInt32(UInt32(raw.count), to: &out)
            appendUInt16(UInt16(nameData.count), to: &out)
            appendUInt16(0, to: &out)                  // extra field length
            out.append(nameData)
            out.append(payload)

            records.append(CentralRecord(
                nameData: nameData,
                crc32: crc,
                compressedSize: UInt32(payload.count),
                uncompressedSize: UInt32(raw.count),
                compressionMethod: method,
                localHeaderOffset: offset
            ))
        }

        let centralDirOffset = UInt32(out.count)
        for rec in records {
            appendUInt32(0x02014b50, to: &out)
            appendUInt16(20, to: &out)                 // version made by
            appendUInt16(20, to: &out)                 // version needed
            appendUInt16(0, to: &out)                  // flags
            appendUInt16(rec.compressionMethod, to: &out)
            appendUInt16(0, to: &out)                  // mod time
            appendUInt16(0, to: &out)                  // mod date
            appendUInt32(rec.crc32, to: &out)
            appendUInt32(rec.compressedSize, to: &out)
            appendUInt32(rec.uncompressedSize, to: &out)
            appendUInt16(UInt16(rec.nameData.count), to: &out)
            appendUInt16(0, to: &out)                  // extra len
            appendUInt16(0, to: &out)                  // comment len
            appendUInt16(0, to: &out)                  // disk number
            appendUInt16(0, to: &out)                  // internal attrs
            appendUInt32(0, to: &out)                  // external attrs
            appendUInt32(rec.localHeaderOffset, to: &out)
            out.append(rec.nameData)
        }

        let centralDirSize = UInt32(out.count) - centralDirOffset
        // End of central directory record
        appendUInt32(0x06054b50, to: &out)
        appendUInt16(0, to: &out)
        appendUInt16(0, to: &out)
        appendUInt16(UInt16(records.count), to: &out)
        appendUInt16(UInt16(records.count), to: &out)
        appendUInt32(centralDirSize, to: &out)
        appendUInt32(centralDirOffset, to: &out)
        appendUInt16(0, to: &out)

        return out
    }

    private static func computeCRC32(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: Bytef.self) else { return 0 }
            return UInt32(zlib.crc32(0, ptr, uInt(data.count)))
        }
    }

    private static func rawDeflate(_ data: Data) throws -> Data {
        guard !data.isEmpty else { return Data() }
        var stream = z_stream()
        let initStatus = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            -MAX_WBITS, // raw deflate stream (no zlib wrapper) for ZIP
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else { throw ExportError.compressionFailed }
        defer { deflateEnd(&stream) }

        let bound = Int(deflateBound(&stream, uLong(data.count))) + 64
        var output = Data(count: bound)
        let status: Int32 = data.withUnsafeBytes { inBuf in
            output.withUnsafeMutableBytes { outBuf in
                stream.next_in = UnsafeMutablePointer<Bytef>(mutating: inBuf.baseAddress!.assumingMemoryBound(to: Bytef.self))
                stream.avail_in = uInt(data.count)
                stream.next_out = outBuf.baseAddress!.assumingMemoryBound(to: Bytef.self)
                stream.avail_out = uInt(bound)
                return deflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END else { throw ExportError.compressionFailed }
        output.count = Int(stream.total_out)
        return output
    }

    private static func appendUInt16(_ v: UInt16, to data: inout Data) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32(_ v: UInt32, to data: inout Data) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
}
