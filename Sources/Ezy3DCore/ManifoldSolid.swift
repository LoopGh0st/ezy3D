import CManifold
import Foundation
import simd

public struct BoundingBox3D: Codable, Equatable, Sendable {
    public var min: SIMD3<Double>
    public var max: SIMD3<Double>

    public init(min: SIMD3<Double>, max: SIMD3<Double>) {
        self.min = min
        self.max = max
    }

    public static let zero = BoundingBox3D(min: .zero, max: .zero)

    public var size: SIMD3<Double> { max - min }
    public var center: SIMD3<Double> { (min + max) * 0.5 }
    public var isEmpty: Bool {
        size.x <= 1e-6 && size.y <= 1e-6 && size.z <= 1e-6
    }

    public func union(_ other: BoundingBox3D) -> BoundingBox3D {
        if isEmpty { return other }
        if other.isEmpty { return self }
        return BoundingBox3D(
            min: SIMD3<Double>(Swift.min(min.x, other.min.x), Swift.min(min.y, other.min.y), Swift.min(min.z, other.min.z)),
            max: SIMD3<Double>(Swift.max(max.x, other.max.x), Swift.max(max.y, other.max.y), Swift.max(max.z, other.max.z))
        )
    }
}

public struct SurfaceHit: Equatable, Sendable {
    public var distance: Double
    public var point: SIMD3<Double>
    public var normal: SIMD3<Double>

    public init(distance: Double, point: SIMD3<Double>, normal: SIMD3<Double>) {
        self.distance = distance
        self.point = point
        self.normal = normal
    }
}

public struct RenderVertex: Sendable {
    public var position: SIMD3<Float>
    public var normal: SIMD3<Float>

    public init(position: SIMD3<Float>, normal: SIMD3<Float>) {
        self.position = position
        self.normal = normal
    }
}

public struct RenderMesh: Sendable {
    public var vertices: [RenderVertex]
    public var indices: [UInt32]
    public var creaseEdgeVertices: [SIMD3<Float>]

    public static let empty = RenderMesh(vertices: [], indices: [], creaseEdgeVertices: [])

    public init(vertices: [RenderVertex], indices: [UInt32], creaseEdgeVertices: [SIMD3<Float>]) {
        self.vertices = vertices
        self.indices = indices
        self.creaseEdgeVertices = creaseEdgeVertices
    }

    public var isEmpty: Bool { indices.isEmpty }
}

public struct ExportMesh: Sendable {
    public var positions: [SIMD3<Float>]
    public var indices: [UInt32]

    public static let empty = ExportMesh(positions: [], indices: [])

    public init(positions: [SIMD3<Float>], indices: [UInt32]) {
        self.positions = positions
        self.indices = indices
    }

    public var triangleCount: Int { indices.count / 3 }
    public var isEmpty: Bool { indices.isEmpty }
}

public final class ManifoldSolid: @unchecked Sendable {
    internal let ptr: OpaquePointer

    internal init(takingOwnership ptr: OpaquePointer) {
        self.ptr = ptr
    }

    deinit {
        ezy_manifold_free(ptr)
    }

    public static func empty() -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_empty()!)
    }

    public static func box(width: Double, depth: Double, height: Double) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_box(width, depth, height)!)
    }

    public static func roundedBox(
        width: Double,
        depth: Double,
        height: Double,
        cornerRadius: Double,
        cornerSegments: Int = 8
    ) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_rounded_box(width, depth, height, cornerRadius, Int32(cornerSegments))!)
    }

    public static func cylinder(
        bottomDiameter: Double,
        topDiameter: Double,
        height: Double,
        segments: Int = 48
    ) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_cylinder(bottomDiameter, topDiameter, height, Int32(segments))!)
    }

    public static func sphere(diameter: Double, segments: Int = 36) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_sphere(diameter, Int32(segments))!)
    }

    public static func tube(
        outerDiameter: Double,
        innerDiameter: Double,
        height: Double,
        segments: Int = 48
    ) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_tube(outerDiameter, innerDiameter, height, Int32(segments))!)
    }

    public static func slotPrism(
        width: Double,
        length: Double,
        height: Double,
        segments: Int = 32
    ) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_slot_prism(width, length, height, Int32(segments))!)
    }

    public static func hexPrism(acrossFlats: Double, height: Double) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_hex_prism(acrossFlats, height)!)
    }

    public static func wedge(width: Double, depth: Double, height: Double) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_wedge(width, depth, height)!)
    }

    /// Extrudes a 2D CCW polygon in XY along Z (`[-height/2, +height/2]`), returning a guaranteed watertight solid.
    public static func extrudePolygon(points: [SIMD2<Double>], height: Double) -> ManifoldSolid {
        guard points.count >= 3 else { return .empty() }
        var flat: [Double] = []
        flat.reserveCapacity(points.count * 2)
        for p in points {
            flat.append(p.x)
            flat.append(p.y)
        }
        return flat.withUnsafeBufferPointer { buf in
            ManifoldSolid(takingOwnership: ezy_manifold_extrude_polygon(buf.baseAddress, UInt32(points.count), height)!)
        }
    }

    /// Extrudes multiple 2D contours (handling inner holes & overlapping font strokes cleanly via Manifold CrossSection)
    /// along Z (`[-height/2, +height/2]`), returning a guaranteed watertight solid.
    public static func extrudePolygons(
        contours: [[SIMD2<Double>]],
        height: Double,
        useNonZero: Bool = true
    ) -> ManifoldSolid {
        let valid = contours.filter { $0.count >= 3 }
        guard !valid.isEmpty else { return .empty() }
        var flat: [Double] = []
        var counts: [UInt32] = []
        counts.reserveCapacity(valid.count)
        for poly in valid {
            counts.append(UInt32(poly.count))
            for p in poly {
                flat.append(p.x)
                flat.append(p.y)
            }
        }
        return flat.withUnsafeBufferPointer { ptBuf in
            counts.withUnsafeBufferPointer { cntBuf in
                ManifoldSolid(takingOwnership: ezy_manifold_extrude_polygons(
                    ptBuf.baseAddress,
                    cntBuf.baseAddress,
                    UInt32(counts.count),
                    height,
                    useNonZero
                )!)
            }
        }
    }

    /// Builds a guaranteed-watertight hexagonal honeycomb cutter solid conforming to this solid's cross-section
    /// in the face-aligned frame (`+Z` = outward face normal), inset safely from outer edges & existing holes!
    public func honeycombCutter(
        sampleTopZ: Double,
        sampleBottomZ: Double,
        extrudeMinZ: Double,
        extrudeMaxZ: Double,
        cellSize: Double,
        wallThickness: Double,
        outerBorder: Double,
        rotationDeg: Double
    ) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_honeycomb_cutter(
            ptr,
            sampleTopZ,
            sampleBottomZ,
            extrudeMinZ,
            extrudeMaxZ,
            cellSize,
            wallThickness,
            outerBorder,
            rotationDeg
        )!)
    }

    /// Hollows this solid (oriented with its open face along `+Z`) leaving exact `wallThickness` and `floorThickness`.
    public func shelled(
        wallThickness: Double,
        floorThickness: Double,
        isClosed: Bool
    ) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_shell(ptr, wallThickness, floorThickness, isClosed)!)
    }

    /// Generates a watertight, support-free matching snap/drop-in lid from this hollowed solid's open `+Z` rim.
    public func matchingLid(
        wallThickness: Double,
        lidThickness: Double,
        lipDepth: Double,
        clearance: Double
    ) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_matching_lid(ptr, wallThickness, lidThickness, lipDepth, clearance)!)
    }

    /// Applies crisp 45° edge chamfers to the top and/or bottom perimeter edges along Z.
    public func beveledZ(
        chamferSize: Double,
        applyTop: Bool,
        applyBottom: Bool
    ) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_bevel_z(ptr, chamferSize, applyTop, applyBottom)!)
    }

    public static func threadedCylinder(
        majorDiameter: Double,
        pitch: Double,
        threadDepth: Double,
        height: Double,
        segmentsPerTurn: Int = 44,
        leftHanded: Bool = false,
        leadInChamfer: Bool = true
    ) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_threaded_cylinder(
            majorDiameter,
            pitch,
            threadDepth,
            height,
            Int32(segmentsPerTurn),
            leftHanded,
            leadInChamfer
        )!)
    }

    /// Generates a precision 3D-printable Involute Gear (Spur, Helical, or Herringbone) centered at `(0,0,0)`.
    public static func gear(
        teeth: Int,
        moduleMM: Double,
        thickness: Double,
        pressureAngleDeg: Double = 20.0,
        backlashMM: Double = 0.15,
        style: Int = 0,
        helixAngleDeg: Double = 22.0,
        boreStyle: Int = 1,
        boreDiameter: Double = 5.2,
        lightenHoles: Bool = false
    ) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_gear(
            Int32(teeth),
            moduleMM,
            thickness,
            pressureAngleDeg,
            backlashMM,
            Int32(style),
            helixAngleDeg,
            Int32(boreStyle),
            boreDiameter,
            lightenHoles
        )!)
    }

    /// Applies Morpho non-destructive organic deformations (Twist, Taper, Bulge, Bend, Waves, and 3D Clay Sculpt strokes).
    public func morphed(
        twistDeg: Double,
        taperRatio: Double,
        bulgeRatio: Double,
        bendDeg: Double,
        waveAmp: Double,
        waveFreq: Double,
        waveMode: Int,
        sculptFlatDoubles: [Double]
    ) -> ManifoldSolid {
        let count = UInt32(sculptFlatDoubles.count / 8)
        if count == 0 {
            return ManifoldSolid(takingOwnership: ezy_manifold_morpho(
                ptr, twistDeg, taperRatio, bulgeRatio, bendDeg, waveAmp, waveFreq, Int32(waveMode), nil, 0
            )!)
        }
        return sculptFlatDoubles.withUnsafeBufferPointer { buf in
            ManifoldSolid(takingOwnership: ezy_manifold_morpho(
                ptr, twistDeg, taperRatio, bulgeRatio, bendDeg, waveAmp, waveFreq, Int32(waveMode), buf.baseAddress, count
            )!)
        }
    }

    /// Generates an exact 2D bed-footprint Print Brim or Corner Mouse Ears sitting flat on Z = 0.
    public func printBrim(
        widthMM: Double = 8.0,
        heightMM: Double = 0.24,
        peelGapMM: Double = 0.0,
        mouseEarsOnly: Bool = false,
        earDiameterMM: Double = 16.0,
        includeInnerHoles: Bool = false
    ) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_brim(
            ptr,
            widthMM,
            heightMM,
            peelGapMM,
            mouseEarsOnly,
            earDiameterMM,
            includeInnerHoles
        )!)
    }

    public static func fromMesh(positions: [Float], indices: [UInt32]) -> ManifoldSolid {
        guard !positions.isEmpty, !indices.isEmpty else { return .empty() }
        let vertCount = UInt32(positions.count / 3)
        let triCount = UInt32(indices.count / 3)
        return positions.withUnsafeBufferPointer { posBuf in
            indices.withUnsafeBufferPointer { idxBuf in
                ManifoldSolid(takingOwnership: ezy_manifold_from_mesh(posBuf.baseAddress, vertCount, idxBuf.baseAddress, triCount)!)
            }
        }
    }

    public func transformed(by matrix: simd_double4x4) -> ManifoldSolid {
        let mat3x4: [Double] = [
            matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z,
            matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z,
            matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z,
            matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z
        ]
        return mat3x4.withUnsafeBufferPointer { buf in
            ManifoldSolid(takingOwnership: ezy_manifold_transform(ptr, buf.baseAddress)!)
        }
    }

    /// Mirrors this solid across the plane through the origin with unit `normal`, preserving watertight outward normals.
    public func mirrored(normal: SIMD3<Double>) -> ManifoldSolid {
        let len = simd_length(normal)
        guard len > 1e-9 else { return ManifoldSolid(takingOwnership: ezy_manifold_clone(ptr)!) }
        let u = normal / len
        let nArr: [Double] = [u.x, u.y, u.z]
        return nArr.withUnsafeBufferPointer { buf in
            ManifoldSolid(takingOwnership: ezy_manifold_mirror(ptr, buf.baseAddress)!)
        }
    }

    public func union(_ other: ManifoldSolid) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_union(ptr, other.ptr)!)
    }

    public static func unionBatch(_ solids: [ManifoldSolid]) -> ManifoldSolid {
        guard !solids.isEmpty else { return .empty() }
        if solids.count == 1 {
            return ManifoldSolid(takingOwnership: ezy_manifold_clone(solids[0].ptr)!)
        }
        var ptrs: [OpaquePointer?] = solids.map { $0.ptr }
        return ptrs.withUnsafeMutableBufferPointer { buf in
            ManifoldSolid(takingOwnership: ezy_manifold_union_batch(buf.baseAddress, UInt32(solids.count))!)
        }
    }

    public func subtracting(_ other: ManifoldSolid) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_difference(ptr, other.ptr)!)
    }

    public func intersecting(_ other: ManifoldSolid) -> ManifoldSolid {
        ManifoldSolid(takingOwnership: ezy_manifold_intersect(ptr, other.ptr)!)
    }

    /// Keeps the half-space where `dot(p - point, normalize(normal)) >= 0`, producing a guaranteed watertight solid.
    public func trimmedByPlane(point: SIMD3<Double>, normal: SIMD3<Double>) -> ManifoldSolid {
        let len = simd_length(normal)
        guard len > 1e-9 else { return ManifoldSolid(takingOwnership: ezy_manifold_clone(ptr)!) }
        let unit = normal / len
        let offset = simd_dot(point, unit)
        let nArr: [Double] = [unit.x, unit.y, unit.z]
        return nArr.withUnsafeBufferPointer { buf in
            ManifoldSolid(takingOwnership: ezy_manifold_trim_by_plane(ptr, buf.baseAddress, offset)!)
        }
    }

    public var isValid: Bool { ezy_manifold_is_valid(ptr) }
    public var isEmpty: Bool { ezy_manifold_is_empty(ptr) }
    public var volume: Double { ezy_manifold_volume(ptr) }
    public var surfaceArea: Double { ezy_manifold_surface_area(ptr) }
    public var triangleCount: Int { Int(ezy_manifold_num_tri(ptr)) }

    public var boundingBox: BoundingBox3D {
        var minArr: [Double] = [0, 0, 0]
        var maxArr: [Double] = [0, 0, 0]
        ezy_manifold_bbox(ptr, &minArr, &maxArr)
        return BoundingBox3D(
            min: SIMD3<Double>(minArr[0], minArr[1], minArr[2]),
            max: SIMD3<Double>(maxArr[0], maxArr[1], maxArr[2])
        )
    }

    public func raycast(origin: SIMD3<Double>, direction: SIMD3<Double>, maxDistance: Double = 10_000) -> SurfaceHit? {
        let o: [Double] = [origin.x, origin.y, origin.z]
        let d: [Double] = [direction.x, direction.y, direction.z]
        let hit = ezy_manifold_raycast(ptr, o, d, maxDistance)
        guard hit.hit else { return nil }
        return SurfaceHit(
            distance: hit.distance,
            point: SIMD3<Double>(hit.point.0, hit.point.1, hit.point.2),
            normal: SIMD3<Double>(hit.normal.0, hit.normal.1, hit.normal.2)
        )
    }

    public func extractRenderMesh(sharpAngleDeg: Double = 42.0, creaseAngleDeg: Double = 28.0) -> RenderMesh {
        var raw = ezy_manifold_extract_render_mesh(ptr, sharpAngleDeg, creaseAngleDeg)
        defer { ezy_render_mesh_free(&raw) }

        let vCount = Int(raw.vert_count)
        let tCount = Int(raw.tri_count)
        guard vCount > 0, tCount > 0, let posPtr = raw.positions, let normPtr = raw.normals, let idxPtr = raw.indices else {
            return .empty
        }

        var vertices: [RenderVertex] = []
        vertices.reserveCapacity(vCount)
        for i in 0..<vCount {
            let p = SIMD3<Float>(posPtr[i * 3], posPtr[i * 3 + 1], posPtr[i * 3 + 2])
            let n = SIMD3<Float>(normPtr[i * 3], normPtr[i * 3 + 1], normPtr[i * 3 + 2])
            vertices.append(RenderVertex(position: p, normal: n))
        }

        let indices = Array(UnsafeBufferPointer(start: idxPtr, count: tCount * 3))

        var creaseVerts: [SIMD3<Float>] = []
        let eCount = Int(raw.edge_vert_count)
        if eCount > 0, let edgePtr = raw.edge_positions {
            creaseVerts.reserveCapacity(eCount)
            for i in 0..<eCount {
                creaseVerts.append(SIMD3<Float>(edgePtr[i * 3], edgePtr[i * 3 + 1], edgePtr[i * 3 + 2]))
            }
        }

        return RenderMesh(vertices: vertices, indices: indices, creaseEdgeVertices: creaseVerts)
    }

    public func extractExportMesh() -> ExportMesh {
        var raw = ezy_manifold_extract_export_mesh(ptr)
        defer { ezy_export_mesh_free(&raw) }

        let vCount = Int(raw.vert_count)
        let tCount = Int(raw.tri_count)
        guard vCount > 0, tCount > 0, let posPtr = raw.positions, let idxPtr = raw.indices else {
            return .empty
        }

        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(vCount)
        for i in 0..<vCount {
            positions.append(SIMD3<Float>(posPtr[i * 3], posPtr[i * 3 + 1], posPtr[i * 3 + 2]))
        }
        let indices = Array(UnsafeBufferPointer(start: idxPtr, count: tCount * 3))
        return ExportMesh(positions: positions, indices: indices)
    }
}
