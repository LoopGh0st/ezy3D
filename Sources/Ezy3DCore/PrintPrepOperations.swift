import Foundation
import simd

// MARK: - Print Prep Models (Brim, Mouse Ears & Breakaway Supports for Direct Slicer Export)

public enum PrintBrimStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case outerBrim
    case mouseEars

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .outerBrim: return "Outer Brim"
        case .mouseEars: return "Mouse Ears"
        }
    }

    public var shortDescription: String {
        switch self {
        case .outerBrim: return "Continuous single-layer skirt around the entire Z = 0 footprint"
        case .mouseEars: return "Anti-warp corner discs only on sharp corners (zero edge cleanup!)"
        }
    }
}

public struct PrintBrimSpec: Codable, Equatable, Hashable, Sendable {
    public var isEnabled: Bool
    public var style: PrintBrimStyle
    /// Outer brim width in mm (typical 5..12 mm).
    public var widthMM: Double
    /// Brim layer thickness in mm (0.24 mm = 1 crisp first layer; 0.40 mm = 2 layers).
    public var thicknessMM: Double
    /// Optional tear-off air gap between model perimeter and brim (0.0 = attached, 0.12 = easy peel).
    public var peelGapMM: Double
    /// Diameter of anti-warp corner discs when `style == .mouseEars`.
    public var earDiameterMM: Double
    /// Whether outer brim also traces interior holes touching Z = 0 (default false so screw holes stay clear!).
    public var includeInnerHoles: Bool

    public init(
        isEnabled: Bool = false,
        style: PrintBrimStyle = .outerBrim,
        widthMM: Double = 8.0,
        thicknessMM: Double = 0.24,
        peelGapMM: Double = 0.0,
        earDiameterMM: Double = 16.0,
        includeInnerHoles: Bool = false
    ) {
        self.isEnabled = isEnabled
        self.style = style
        self.widthMM = widthMM
        self.thicknessMM = thicknessMM
        self.peelGapMM = peelGapMM
        self.earDiameterMM = earDiameterMM
        self.includeInnerHoles = includeInnerHoles
    }
}

public enum PrintSupportStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case pillars
    case tree

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pillars: return "Pillars"
        case .tree:    return "Tree"
        }
    }

    public var shortDescription: String {
        switch self {
        case .pillars: return "Flared-foot breakaway columns with tapered easy-snap tips"
        case .tree:    return "Shared bed trunks branching at 45°+ to save plastic & ease removal"
        }
    }
}

public enum PrintSupportPlacement: String, CaseIterable, Codable, Identifiable, Sendable {
    case bedOnly
    case everywhere

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bedOnly:    return "Bed Only"
        case .everywhere: return "Everywhere"
        }
    }
}

public enum PrintSupportDensity: String, CaseIterable, Codable, Identifiable, Sendable {
    case light
    case normal
    case dense

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .light:  return "Light"
        case .normal: return "Normal"
        case .dense:  return "Dense"
        }
    }

    public var spacingMM: Double {
        switch self {
        case .light:  return 16.0
        case .normal: return 11.0
        case .dense:  return 7.5
        }
    }
}

public struct ManualSupportPin: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var worldTopPoint: SIMD3<Double>
    public var baseZ: Double
    public var pillarDiameterMM: Double

    public init(
        id: UUID = UUID(),
        worldTopPoint: SIMD3<Double>,
        baseZ: Double = 0.0,
        pillarDiameterMM: Double = 3.8
    ) {
        self.id = id
        self.worldTopPoint = worldTopPoint
        self.baseZ = baseZ
        self.pillarDiameterMM = pillarDiameterMM
    }
}

public struct PrintSupportSpec: Codable, Equatable, Hashable, Sendable {
    public var isEnabled: Bool
    public var style: PrintSupportStyle
    public var placement: PrintSupportPlacement
    /// Overhang threshold from vertical (45° = conservative, 50° = Creality PLA standard, 55° = aggressive).
    public var overhangAngleDeg: Double
    public var density: PrintSupportDensity
    /// Breakaway vertical Z air-gap right under overhang face (0.20 mm = 1-layer clean snap-off!).
    public var zGapMM: Double
    /// Pillar / branch shaft diameter in mm.
    public var pillarDiameterMM: Double
    /// Tapered breakaway contact tip diameter in mm.
    public var tipDiameterMM: Double
    /// User-clicked custom manual support pins.
    public var manualPins: [ManualSupportPin]
    /// Auto-detected overhang grid cell keys individually removed by clicking in 3D.
    public var excludedAutoCells: [String]

    public init(
        isEnabled: Bool = false,
        style: PrintSupportStyle = .pillars,
        placement: PrintSupportPlacement = .everywhere,
        overhangAngleDeg: Double = 50.0,
        density: PrintSupportDensity = .normal,
        zGapMM: Double = 0.20,
        pillarDiameterMM: Double = 3.6,
        tipDiameterMM: Double = 1.25,
        manualPins: [ManualSupportPin] = [],
        excludedAutoCells: [String] = []
    ) {
        self.isEnabled = isEnabled
        self.style = style
        self.placement = placement
        self.overhangAngleDeg = overhangAngleDeg
        self.density = density
        self.zGapMM = zGapMM
        self.pillarDiameterMM = pillarDiameterMM
        self.tipDiameterMM = tipDiameterMM
        self.manualPins = manualPins
        self.excludedAutoCells = excludedAutoCells
    }
}

public struct PrintPrepSpec: Codable, Equatable, Hashable, Sendable {
    public var brim: PrintBrimSpec
    public var supports: PrintSupportSpec
    /// Specific part IDs that receive Brim / Mouse Ears (empty + `brimApplyToAll == true` applies to all parts).
    public var brimPartIDs: [UUID]
    public var brimApplyToAll: Bool
    /// Specific part IDs that receive Auto Supports (empty + `supportApplyToAll == true` applies to all parts).
    public var supportPartIDs: [UUID]
    public var supportApplyToAll: Bool

    public init(
        brim: PrintBrimSpec = PrintBrimSpec(),
        supports: PrintSupportSpec = PrintSupportSpec(),
        brimPartIDs: [UUID] = [],
        brimApplyToAll: Bool = true,
        supportPartIDs: [UUID] = [],
        supportApplyToAll: Bool = true
    ) {
        self.brim = brim
        self.supports = supports
        self.brimPartIDs = brimPartIDs
        self.brimApplyToAll = brimApplyToAll
        self.supportPartIDs = supportPartIDs
        self.supportApplyToAll = supportApplyToAll
    }

    private enum CodingKeys: String, CodingKey {
        case brim, supports, brimPartIDs, brimApplyToAll, supportPartIDs, supportApplyToAll
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        brim = try c.decodeIfPresent(PrintBrimSpec.self, forKey: .brim) ?? PrintBrimSpec()
        supports = try c.decodeIfPresent(PrintSupportSpec.self, forKey: .supports) ?? PrintSupportSpec()
        brimPartIDs = try c.decodeIfPresent([UUID].self, forKey: .brimPartIDs) ?? []
        brimApplyToAll = try c.decodeIfPresent(Bool.self, forKey: .brimApplyToAll) ?? true
        supportPartIDs = try c.decodeIfPresent([UUID].self, forKey: .supportPartIDs) ?? []
        supportApplyToAll = try c.decodeIfPresent(Bool.self, forKey: .supportApplyToAll) ?? true
    }

    public func brimApplies(to partID: UUID) -> Bool {
        guard brim.isEnabled else { return false }
        return brimApplyToAll || brimPartIDs.contains(partID)
    }

    public func supportsApply(to partID: UUID) -> Bool {
        guard supports.isEnabled else { return false }
        return supportApplyToAll || supportPartIDs.contains(partID)
    }

    public mutating func setBrim(enabled: Bool, for targetIDs: [UUID], allPartIDs: [UUID]) {
        if targetIDs.isEmpty {
            brim.isEnabled = enabled
            brimApplyToAll = enabled
            brimPartIDs = enabled ? allPartIDs : []
            return
        }
        var activeSet: Set<UUID> = brim.isEnabled
            ? (brimApplyToAll ? Set(allPartIDs) : Set(brimPartIDs))
            : []
        if enabled {
            activeSet.formUnion(targetIDs)
        } else {
            activeSet.subtract(targetIDs)
        }
        brimApplyToAll = false
        brimPartIDs = allPartIDs.filter { activeSet.contains($0) }
        brim.isEnabled = !brimPartIDs.isEmpty
    }

    public mutating func setSupports(enabled: Bool, for targetIDs: [UUID], allPartIDs: [UUID]) {
        if targetIDs.isEmpty {
            supports.isEnabled = enabled
            supportApplyToAll = enabled
            supportPartIDs = enabled ? allPartIDs : []
            return
        }
        var activeSet: Set<UUID> = supports.isEnabled
            ? (supportApplyToAll ? Set(allPartIDs) : Set(supportPartIDs))
            : []
        if enabled {
            activeSet.formUnion(targetIDs)
        } else {
            activeSet.subtract(targetIDs)
        }
        supportApplyToAll = false
        supportPartIDs = allPartIDs.filter { activeSet.contains($0) }
        supports.isEnabled = !supportPartIDs.isEmpty
    }

    public var isAnyEnabled: Bool {
        let hasBrimTarget = brim.isEnabled && (brimApplyToAll || !brimPartIDs.isEmpty)
        let hasSupTarget = supports.isEnabled && (supportApplyToAll || !supportPartIDs.isEmpty)
        return hasBrimTarget || hasSupTarget || !supports.manualPins.isEmpty
    }
}

public struct SupportAnchorInfo: Identifiable, Equatable, Sendable {
    public var id: String
    public var isManual: Bool
    public var manualPinID: UUID?
    public var cellKey: String?
    public var topPoint: SIMD3<Double>
    public var basePoint: SIMD3<Double>
    public var shaftRadiusMM: Double
}

public struct EvaluatedPrintPrep: Sendable {
    public var brimSolid: ManifoldSolid
    public var brimRenderMesh: RenderMesh
    public var supportSolid: ManifoldSolid
    public var supportRenderMesh: RenderMesh
    public var supportAnchors: [SupportAnchorInfo]
    public var brimPartCount: Int
    public var supportContactCount: Int
    public var brimGramsPLA: Double
    public var supportGramsPLA: Double

    public var totalPrepGramsPLA: Double { brimGramsPLA + supportGramsPLA }
    public var hasBrim: Bool { !brimSolid.isEmpty }
    public var hasSupports: Bool { !supportSolid.isEmpty }
    public var hasAnyGeometry: Bool { hasBrim || hasSupports }

    public static let empty = EvaluatedPrintPrep(
        brimSolid: .empty(),
        brimRenderMesh: .empty,
        supportSolid: .empty(),
        supportRenderMesh: .empty,
        supportAnchors: [],
        brimPartCount: 0,
        supportContactCount: 0,
        brimGramsPLA: 0,
        supportGramsPLA: 0
    )
}

// MARK: - Print Prep Geometry Engine (Exact Footprint Brims + Breakaway Pillar/Tree Supports)

public enum PrintPrepEngine {

    /// Evaluates watertight 3D-printable Brim / Mouse Ears and Auto/Manual Breakaway Supports
    /// for all visible `evaluatedParts` so the user sees them live in 3D and exports them straight to Creality Slicer!
    public static func evaluate(
        spec: PrintPrepSpec,
        parts: [EvaluatedPart]
    ) -> EvaluatedPrintPrep {
        guard !parts.isEmpty, spec.isAnyEnabled else { return .empty }

        // 1. Build Exact 2D Footprint Brim / Mouse Ears on Z = 0 (ONLY for targeted parts!)
        var brimPieces: [ManifoldSolid] = []
        var brimPartCount = 0
        if spec.brim.isEnabled {
            for part in parts where !part.solid.isEmpty && spec.brimApplies(to: part.partID) {
                let brim = part.solid.printBrim(
                    widthMM: spec.brim.widthMM,
                    heightMM: spec.brim.thicknessMM,
                    peelGapMM: spec.brim.peelGapMM,
                    mouseEarsOnly: spec.brim.style == .mouseEars,
                    earDiameterMM: spec.brim.earDiameterMM,
                    includeInnerHoles: spec.brim.includeInnerHoles
                )
                if !brim.isEmpty {
                    brimPieces.append(brim)
                    brimPartCount += 1
                }
            }
        }
        let brimSolid: ManifoldSolid = brimPieces.isEmpty ? .empty() : ManifoldSolid.unionBatch(brimPieces)
        let brimMesh: RenderMesh = brimSolid.isEmpty ? .empty : brimSolid.extractRenderMesh(sharpAngleDeg: 40, creaseAngleDeg: 45)
        // Brims are 100% solid first layers (~1.24 g/cm³ PLA)
        let brimGrams = brimSolid.isEmpty ? 0.0 : (brimSolid.volume / 1000.0) * 1.24

        // 2. Build Breakaway Supports (Auto-Detected Overhangs ONLY on targeted parts + User Manual Pins)
        var supportPieces: [ManifoldSolid] = []
        var anchors: [SupportAnchorInfo] = []

        let supportTargetParts = parts.filter { spec.supportsApply(to: $0.partID) }
        let activeSupports = !supportTargetParts.isEmpty || !spec.supports.manualPins.isEmpty
        if activeSupports {
            let excludedSet = Set(spec.supports.excludedAutoCells)
            var candidates: [SupportAnchorInfo] = []

            if !supportTargetParts.isEmpty {
                candidates.append(contentsOf: detectOverhangAnchors(
                    targetParts: supportTargetParts,
                    allObstacleParts: parts,
                    spec: spec.supports,
                    excludedCells: excludedSet
                ))
            }

            // Include all user-clicked manual pins
            for pin in spec.supports.manualPins {
                let basePt = SIMD3<Double>(pin.worldTopPoint.x, pin.worldTopPoint.y, max(0.0, pin.baseZ))
                candidates.append(SupportAnchorInfo(
                    id: "manual_\(pin.id.uuidString)",
                    isManual: true,
                    manualPinID: pin.id,
                    cellKey: nil,
                    topPoint: pin.worldTopPoint,
                    basePoint: basePt,
                    shaftRadiusMM: max(1.0, pin.pillarDiameterMM * 0.5)
                ))
            }

            anchors = candidates

            if !candidates.isEmpty {
                switch spec.supports.style {
                case .pillars:
                    for anc in candidates {
                        let solid = buildTaperedPillar(
                            basePoint: anc.basePoint,
                            topPoint: anc.topPoint,
                            shaftDia: anc.shaftRadiusMM * 2.0,
                            tipDia: spec.supports.tipDiameterMM,
                            zGapMM: spec.supports.zGapMM
                        )
                        if !solid.isEmpty {
                            supportPieces.append(solid)
                        }
                    }

                case .tree:
                    supportPieces.append(contentsOf: buildTreeSupports(
                        anchors: candidates,
                        spec: spec.supports
                    ))
                }

                // Auto-brace nearby tall surface-mounted supports into a rock-solid 1-piece peel-off truss!
                supportPieces.append(contentsOf: buildSurfaceBraceStruts(
                    anchors: candidates,
                    allObstacleParts: parts,
                    spec: spec.supports
                ))
            }
        }

        let supportSolid: ManifoldSolid = supportPieces.isEmpty ? .empty() : ManifoldSolid.unionBatch(supportPieces)
        let supportMesh: RenderMesh = supportSolid.isEmpty ? .empty : supportSolid.extractRenderMesh(sharpAngleDeg: 38, creaseAngleDeg: 50)
        // Hollow/lightweight FDM pillars (~0.45 g/cm³ effective PLA)
        let supportGrams = supportSolid.isEmpty ? 0.0 : (supportSolid.volume / 1000.0) * 0.45

        return EvaluatedPrintPrep(
            brimSolid: brimSolid,
            brimRenderMesh: brimMesh,
            supportSolid: supportSolid,
            supportRenderMesh: supportMesh,
            supportAnchors: anchors,
            brimPartCount: brimPartCount,
            supportContactCount: anchors.count,
            brimGramsPLA: brimGrams,
            supportGramsPLA: supportGrams
        )
    }

    // MARK: - Overhang Detection & Floor Raycasting

    private static func detectOverhangAnchors(
        targetParts: [EvaluatedPart],
        allObstacleParts: [EvaluatedPart],
        spec: PrintSupportSpec,
        excludedCells: Set<String>
    ) -> [SupportAnchorInfo] {
        let clampedDeg = max(25.0, min(75.0, spec.overhangAngleDeg))
        let critSin = Float(sin(clampedDeg * .pi / 180.0))
        let spacing = max(5.0, spec.density.spacingMM)
        let stratumMM = 8.0

        struct BucketAccum {
            var sumX: Double = 0
            var sumY: Double = 0
            var minZ: Double = .greatestFiniteMagnitude
            var totalArea: Double = 0
            var weightSum: Double = 0
        }

        var buckets: [String: BucketAccum] = [:]

        for part in targetParts {
            let verts = part.renderMesh.vertices
            let idxs = part.renderMesh.indices
            let triCount = idxs.count / 3
            guard triCount > 0 else { continue }

            for t in 0..<triCount {
                let i0 = Int(idxs[t * 3])
                let i1 = Int(idxs[t * 3 + 1])
                let i2 = Int(idxs[t * 3 + 2])
                guard i0 < verts.count, i1 < verts.count, i2 < verts.count else { continue }
                let p0 = verts[i0].position
                let p1 = verts[i1].position
                let p2 = verts[i2].position

                let cross = simd_cross(p1 - p0, p2 - p0)
                let len = simd_length(cross)
                guard len > 1e-6 else { continue }
                let area = Double(len) * 0.5
                guard area >= 0.18 else { continue }

                let normal = cross / len
                let cx = Double(p0.x + p1.x + p2.x) / 3.0
                let cy = Double(p0.y + p1.y + p2.y) / 3.0
                let cz = Double(p0.z + p1.z + p2.z) / 3.0

                // Must be floating above Z = 1.6 mm and steeper than overhang limit
                guard cz > 1.6, (-normal.z) >= critSin else { continue }

                let gx = Int(floor(cx / spacing))
                let gy = Int(floor(cy / spacing))
                let gz = Int(floor(cz / stratumMM))
                let key = "\(gx)_\(gy)_\(gz)"

                var acc = buckets[key] ?? BucketAccum()
                acc.sumX += cx * area
                acc.sumY += cy * area
                acc.weightSum += area
                acc.totalArea += area
                if cz < acc.minZ { acc.minZ = cz }
                buckets[key] = acc
            }
        }

        let sortedKeys = buckets.keys.sorted()
        var out: [SupportAnchorInfo] = []
        let minPillarSpan = max(1.8, spec.zGapMM * 2.0 + 1.2)
        let shaftR = max(1.1, spec.pillarDiameterMM * 0.5)

        for key in sortedKeys {
            guard !excludedCells.contains(key),
                  let acc = buckets[key],
                  acc.totalArea >= 2.2, // skip microscopic thread ridges or chamfer slivers!
                  acc.weightSum > 1e-6 else { continue }

            let x = acc.sumX / acc.weightSum
            let y = acc.sumY / acc.weightSum
            let topZ = acc.minZ

            // Raycast straight down against ALL scene obstacles to find exact model floor or print bed (Z = 0)
            let downHit = raycastDown(origin: SIMD3<Double>(x, y, topZ - 0.30), in: allObstacleParts)

            if let hitZ = downHit, hitZ > 0.25 {
                if spec.placement == .bedOnly {
                    if spec.style == .tree {
                        // Tree support reaches cleanly out to the Z = 0 bed around the lower obstacle!
                        if let clearBase = findClearBedRoot(near: SIMD3<Double>(x, y, topZ), parts: allObstacleParts) {
                            out.append(SupportAnchorInfo(
                                id: "auto_\(key)",
                                isManual: false,
                                manualPinID: nil,
                                cellKey: key,
                                topPoint: SIMD3<Double>(x, y, topZ),
                                basePoint: clearBase,
                                shaftRadiusMM: shaftR
                            ))
                        }
                    }
                    continue
                } else {
                    // Everywhere mode: stand cleanly on the lower model surface (with bottom breakaway tip!)
                    guard (topZ - hitZ) >= minPillarSpan else { continue }
                    out.append(SupportAnchorInfo(
                        id: "auto_\(key)",
                        isManual: false,
                        manualPinID: nil,
                        cellKey: key,
                        topPoint: SIMD3<Double>(x, y, topZ),
                        basePoint: SIMD3<Double>(x, y, hitZ),
                        shaftRadiusMM: shaftR
                    ))
                }
            } else {
                guard topZ >= minPillarSpan else { continue }
                out.append(SupportAnchorInfo(
                    id: "auto_\(key)",
                    isManual: false,
                    manualPinID: nil,
                    cellKey: key,
                    topPoint: SIMD3<Double>(x, y, topZ),
                    basePoint: SIMD3<Double>(x, y, 0.0),
                    shaftRadiusMM: shaftR
                ))
            }
        }

        // Cap extreme outlier density on giant imported meshes so UI stays instantaneously responsive
        if out.count > 120 {
            let strideStep = max(1, out.count / 120)
            out = stride(from: 0, to: out.count, by: strideStep).map { out[$0] }
        }
        return out
    }

    /// Computes a manual support pin straight down from a user-clicked 3D overhang point.
    public static func makeManualPin(
        at worldPoint: SIMD3<Double>,
        parts: [EvaluatedPart],
        spec: PrintSupportSpec
    ) -> ManualSupportPin? {
        guard worldPoint.z > 1.2 else { return nil }
        let hitZ = raycastDown(origin: SIMD3<Double>(worldPoint.x, worldPoint.y, worldPoint.z - 0.30), in: parts)
        let baseZ: Double
        if let hz = hitZ, hz > 0.25 {
            if spec.placement == .bedOnly {
                baseZ = 0.0
            } else {
                baseZ = hz
            }
        } else {
            baseZ = 0.0
        }
        guard (worldPoint.z - baseZ) >= 1.5 else { return nil }
        return ManualSupportPin(
            worldTopPoint: worldPoint,
            baseZ: baseZ,
            pillarDiameterMM: spec.pillarDiameterMM
        )
    }

    /// Raycasts against existing support anchors so the user can click any pillar in 3D to delete it!
    public static func hitTestSupportAnchor(
        rayOrigin: SIMD3<Double>,
        rayDirection: SIMD3<Double>,
        anchors: [SupportAnchorInfo]
    ) -> SupportAnchorInfo? {
        let dir = simd_normalize(rayDirection)
        var best: (anchor: SupportAnchorInfo, dist: Double)? = nil

        for anc in anchors {
            let p0 = anc.basePoint
            let p1 = anc.topPoint
            let seg = p1 - p0
            let segLenSq = simd_dot(seg, seg)
            guard segLenSq > 1e-4 else { continue }

            // Closest distance between ray (rayOrigin + t*dir) and support segment (p0 + s*seg)
            let w0 = rayOrigin - p0
            let a = simd_dot(dir, dir)
            let b = simd_dot(dir, seg)
            let c = segLenSq
            let d = simd_dot(dir, w0)
            let e = simd_dot(seg, w0)
            let denom = a * c - b * b
            let tRay: Double
            let sSeg: Double
            if abs(denom) > 1e-8 {
                tRay = max(0.0, (b * e - c * d) / denom)
                sSeg = max(0.0, min(1.0, (a * e - b * d) / denom))
            } else {
                sSeg = 0.5
                tRay = max(0.0, -d / max(1e-8, a))
            }
            let closestRay = rayOrigin + dir * tRay
            let closestSeg = p0 + seg * sSeg
            let distToAxis = simd_length(closestRay - closestSeg)
            let hitR = max(2.8, anc.shaftRadiusMM + 1.4)
            if distToAxis <= hitR {
                if best == nil || tRay < best!.dist {
                    best = (anc, tRay)
                }
            }
        }
        return best?.anchor
    }

    private static func raycastDown(origin: SIMD3<Double>, in parts: [EvaluatedPart]) -> Double? {
        guard origin.z > 0.2 else { return nil }
        let down = SIMD3<Double>(0, 0, -1)
        var highestHitZ: Double? = nil
        for part in parts where !part.solid.isEmpty {
            let bb = part.boundingBox
            guard origin.x >= bb.min.x - 0.1 && origin.x <= bb.max.x + 0.1 &&
                  origin.y >= bb.min.y - 0.1 && origin.y <= bb.max.y + 0.1 &&
                  bb.min.z < origin.z else { continue }
            if let hit = part.solid.raycast(origin: origin, direction: down, maxDistance: origin.z + 1.0) {
                let hz = hit.point.z
                if hz >= 0.0 && hz < origin.z - 0.15 {
                    if highestHitZ == nil || hz > highestHitZ! {
                        highestHitZ = hz
                    }
                }
            }
        }
        return highestHitZ
    }

    private static func findClearBedRoot(near topPt: SIMD3<Double>, parts: [EvaluatedPart]) -> SIMD3<Double>? {
        // Max horizontal reach at printable 45° branch angle
        let maxReach = max(6.0, min(28.0, (topPt.z - 4.0) * 0.85))
        let radii: [Double] = [7.0, 13.0, 20.0, 26.0].filter { $0 <= maxReach }
        for r in radii {
            for k in 0..<8 {
                let ang = Double(k) * (.pi / 4.0)
                let rx = topPt.x + cos(ang) * r
                let ry = topPt.y + sin(ang) * r
                if raycastDown(origin: SIMD3<Double>(rx, ry, topPt.z - 1.5), in: parts) == nil {
                    return SIMD3<Double>(rx, ry, 0.0)
                }
            }
        }
        return nil
    }

    // MARK: - Watertight Support Solid Builders

    /// Builds a single 3D-printable breakaway support pillar:
    /// - Wide flared adhesion foot on Z = 0, OR wide flat breakaway foot pad (`~6 mm+`) on upper model surfaces
    ///   at a tight peel gap (`~0.15 mm`) so fast CoreXY printers never knock tall surface pillars over!
    /// - Height-scaled sturdy shaft for tall spans (`> 14 mm`)
    /// - Crisp conical easy-snap top tip stopping `zGapMM` below `topPoint.z`!
    public static func buildTaperedPillar(
        basePoint: SIMD3<Double>,
        topPoint: SIMD3<Double>,
        shaftDia: Double,
        tipDia: Double,
        zGapMM: Double
    ) -> ManifoldSolid {
        let onBed = basePoint.z <= 0.15
        let bottomGap = onBed ? 0.0 : max(0.12, min(0.16, zGapMM * 0.8))
        let startZ = onBed ? 0.0 : (basePoint.z + bottomGap)
        let endZ = topPoint.z - max(0.05, zGapMM)
        let totalH = endZ - startZ
        guard totalH >= 0.8 else { return .empty() }

        // Automatically stouten tall shafts (> 14 mm) so tall towers stay stiff on high-speed CoreXY printers!
        let heightBoost = max(0.0, totalH - 14.0) * 0.055
        let dShaft = max(2.2, min(6.2, max(shaftDia, shaftDia + heightBoost)))
        let dTip = max(0.8, min(dShaft * 0.75, tipDia))
        let tipH = min(2.4, totalH * 0.32)
        let botH = onBed ? min(1.3, totalH * 0.22) : min(1.8, totalH * 0.22)
        let midH = max(0.2, totalH - tipH - botH)

        var segs: [ManifoldSolid] = []
        let cx = topPoint.x
        let cy = topPoint.y

        // Bottom segment: wide flared foot on Z = 0, OR wide flat breakaway pad on upper model plastic (~30× more lateral grip!)
        let botBotD = onBed ? (dShaft * 1.75) : max(dShaft * 1.40, 6.2)
        let botHActual = botH + 0.06
        let botCyl = ManifoldSolid.cylinder(
            bottomDiameter: botBotD,
            topDiameter: dShaft,
            height: botHActual,
            segments: 20
        ).transformed(by: .translation(SIMD3(cx, cy, startZ + botHActual * 0.5)))
        segs.append(botCyl)

        // Vertical trunk
        if midH > 0.15 {
            let midCyl = ManifoldSolid.cylinder(
                bottomDiameter: dShaft,
                topDiameter: dShaft,
                height: midH + 0.12,
                segments: 18
            ).transformed(by: .translation(SIMD3(cx, cy, startZ + botH + midH * 0.5)))
            segs.append(midCyl)
        }

        // Top breakaway tapered contact tip (keeps effortless 1-finger snap-off!)
        let topCyl = ManifoldSolid.cylinder(
            bottomDiameter: dShaft,
            topDiameter: dTip,
            height: tipH + 0.04,
            segments: 18
        ).transformed(by: .translation(SIMD3(cx, cy, endZ - tipH * 0.5)))
        segs.append(topCyl)

        return ManifoldSolid.unionBatch(segs)
    }

    /// Connects nearby tall surface-mounted support pillars (`basePoint.z > 0.15`) standing on the same model ledge
    /// with flat breakaway base tie-strips + self-supporting 49° triangulated cross-braces so they never snap mid-print
    /// and peel off together in ONE clean piece! Skips any span whose midpoint passes over an open hole or wall.
    private static func buildSurfaceBraceStruts(
        anchors: [SupportAnchorInfo],
        allObstacleParts: [EvaluatedPart],
        spec: PrintSupportSpec
    ) -> [ManifoldSolid] {
        let surf = anchors.filter { $0.basePoint.z > 0.15 && ($0.topPoint.z - $0.basePoint.z) >= 8.0 }
        guard surf.count >= 2 else { return [] }

        let bottomGap = max(0.12, min(0.16, spec.zGapMM * 0.8))

        // For each surface pillar, find its closest up to 2 neighbors on the same flat shelf (keeps clean perimeters!)
        var neighborSets: [Int: Set<Int>] = [:]
        for i in 0..<surf.count {
            let a = surf[i]
            var cands: [(idx: Int, dist: Double)] = []
            for j in 0..<surf.count where j != i {
                let b = surf[j]
                guard abs(a.basePoint.z - b.basePoint.z) <= 1.2 else { continue }
                let dXY = hypot(b.basePoint.x - a.basePoint.x, b.basePoint.y - a.basePoint.y)
                if dXY >= 5.5 && dXY <= 32.0 {
                    cands.append((j, dXY))
                }
            }
            cands.sort { $0.dist < $1.dist }
            neighborSets[i] = Set(cands.prefix(2).map(\.idx))
        }

        var struts: [ManifoldSolid] = []
        var visitedPairs: Set<String> = []

        for i in 0..<surf.count {
            for j in (i + 1)..<surf.count {
                let isNear = (neighborSets[i]?.contains(j) ?? false) || (neighborSets[j]?.contains(i) ?? false)
                guard isNear else { continue }
                let key = "\(i)_\(j)"
                guard !visitedPairs.contains(key) else { continue }
                visitedPairs.insert(key)

                let a = surf[i]
                let b = surf[j]
                let avgBaseZ = (a.basePoint.z + b.basePoint.z) * 0.5
                let minTopZ = min(a.topPoint.z, b.topPoint.z)
                let startZ = avgBaseZ + bottomGap
                let endZ = minTopZ - max(0.05, spec.zGapMM)
                let usableH = endZ - startZ
                guard usableH >= 6.0 else { continue }

                let dx = b.basePoint.x - a.basePoint.x
                let dy = b.basePoint.y - a.basePoint.y
                let distXY = hypot(dx, dy)
                guard distXY >= 5.5 else { continue }

                // Verify solid shelf plastic exists directly beneath the midpoint (never bridge across an open screw hole!)
                let midX = (a.basePoint.x + b.basePoint.x) * 0.5
                let midY = (a.basePoint.y + b.basePoint.y) * 0.5
                if !allObstacleParts.isEmpty {
                    guard let floorMid = raycastDown(origin: SIMD3<Double>(midX, midY, avgBaseZ + 2.0), in: allObstacleParts),
                          abs(floorMid - avgBaseZ) <= 0.85 else {
                        continue
                    }
                    // Also confirm no intermediate obstacle wall blocks the air span between the two pillars!
                    if let clearCheck = raycastDown(origin: SIMD3<Double>(midX, midY, endZ - 1.5), in: allObstacleParts),
                       clearCheck > avgBaseZ + 1.5 {
                        continue
                    }
                }

                // 1. Flat breakaway base tie-bar uniting both wide foot pads into a rigid raft on startZ!
                let yaw = atan2(dy, dx)
                let tieH = 1.1
                let tieW = 2.8
                let tieBar = ManifoldSolid.box(width: distXY, depth: tieW, height: tieH)
                    .transformed(by: .translation(SIMD3(midX, midY, startZ + tieH * 0.5)) * .rotationZ(yaw))
                struts.append(tieBar)

                // 2. Self-supporting >= 48° triangulated cross-braces for tall spans (>= 14 mm)!
                if usableH >= 14.0 {
                    let zLow = startZ + 1.6
                    let braceDia = 2.5
                    let maxTopZ = endZ - 3.2
                    let fullXTopZ = zLow + distXY * 1.15

                    if fullXTopZ <= maxTopZ {
                        // Full 49° X-brace truss between Pillar A and Pillar B!
                        let pALow = SIMD3<Double>(a.basePoint.x, a.basePoint.y, zLow)
                        let pBLow = SIMD3<Double>(b.basePoint.x, b.basePoint.y, zLow)
                        let pAHigh = SIMD3<Double>(a.basePoint.x, a.basePoint.y, fullXTopZ)
                        let pBHigh = SIMD3<Double>(b.basePoint.x, b.basePoint.y, fullXTopZ)
                        struts.append(buildCylinderStrut(from: pALow, to: pBHigh, diameter: braceDia))
                        struts.append(buildCylinderStrut(from: pBLow, to: pAHigh, diameter: braceDia))
                    } else {
                        // Compact 49° V-arch meeting at a center apex node!
                        let apexZ = min(maxTopZ, zLow + (distXY * 0.5) * 1.15)
                        if apexZ - zLow >= 4.0 {
                            let pALow = SIMD3<Double>(a.basePoint.x, a.basePoint.y, zLow)
                            let pBLow = SIMD3<Double>(b.basePoint.x, b.basePoint.y, zLow)
                            let apex = SIMD3<Double>(midX, midY, apexZ)
                            struts.append(buildCylinderStrut(from: pALow, to: apex, diameter: braceDia))
                            struts.append(buildCylinderStrut(from: pBLow, to: apex, diameter: braceDia))
                            struts.append(
                                ManifoldSolid.sphere(diameter: braceDia * 1.05, segments: 12)
                                    .transformed(by: .translation(apex))
                            )
                        }
                    }
                }
            }
        }

        return struts
    }

    private static func buildCylinderStrut(
        from a: SIMD3<Double>,
        to b: SIMD3<Double>,
        diameter: Double
    ) -> ManifoldSolid {
        let delta = b - a
        let len = simd_length(delta)
        guard len > 0.3 else { return .empty() }
        let dir = delta / len
        let rot = simd_double4x4.aligningPositiveZ(to: dir)
        let mid = (a + b) * 0.5
        return ManifoldSolid.cylinder(
            bottomDiameter: diameter,
            topDiameter: diameter,
            height: len + 0.20,
            segments: 14
        ).transformed(by: .translation(mid) * rot)
    }

    /// Clusters nearby overhangs into organic self-supporting Tree Trunks with angled branches (≥ 45°)
    /// and clean vertical breakaway tips!
    private static func buildTreeSupports(
        anchors: [SupportAnchorInfo],
        spec: PrintSupportSpec
    ) -> [ManifoldSolid] {
        // Group anchors whose base sits on Z = 0 within 24 mm XY into shared tree trunks;
        // surface-mounted anchors (`basePoint.z > 0.15`) get sleek individual breakaway pillars.
        var out: [ManifoldSolid] = []
        var bedAnchors: [SupportAnchorInfo] = []

        for anc in anchors {
            if anc.basePoint.z > 0.15 {
                let p = buildTaperedPillar(
                    basePoint: anc.basePoint,
                    topPoint: anc.topPoint,
                    shaftDia: anc.shaftRadiusMM * 2.0,
                    tipDia: spec.tipDiameterMM,
                    zGapMM: spec.zGapMM
                )
                if !p.isEmpty { out.append(p) }
            } else {
                bedAnchors.append(anc)
            }
        }

        // Greedy spatial clustering for shared tree trunks (radius <= 24 mm, max 6 branches per trunk)
        var used = Array(repeating: false, count: bedAnchors.count)
        for i in 0..<bedAnchors.count where !used[i] {
            used[i] = true
            var cluster: [SupportAnchorInfo] = [bedAnchors[i]]
            let seedBase = bedAnchors[i].basePoint
            for j in (i + 1)..<bedAnchors.count where !used[j] && cluster.count < 6 {
                let dXY = hypot(bedAnchors[j].basePoint.x - seedBase.x, bedAnchors[j].basePoint.y - seedBase.y)
                if dXY <= 24.0 {
                    used[j] = true
                    cluster.append(bedAnchors[j])
                }
            }

            if cluster.count == 1 && hypot(cluster[0].topPoint.x - cluster[0].basePoint.x, cluster[0].topPoint.y - cluster[0].basePoint.y) < 1.0 {
                // Single straight-down point -> clean tapered pillar!
                let p = buildTaperedPillar(
                    basePoint: cluster[0].basePoint,
                    topPoint: cluster[0].topPoint,
                    shaftDia: spec.pillarDiameterMM,
                    tipDia: spec.tipDiameterMM,
                    zGapMM: spec.zGapMM
                )
                if !p.isEmpty { out.append(p) }
                continue
            }

            // Compute shared trunk root on Z = 0
            let avgBaseX = cluster.map { $0.basePoint.x }.reduce(0, +) / Double(cluster.count)
            let avgBaseY = cluster.map { $0.basePoint.y }.reduce(0, +) / Double(cluster.count)
            let minTopZ = cluster.map { $0.topPoint.z }.min() ?? 10.0
            let maxHoriz = cluster.map { hypot($0.topPoint.x - avgBaseX, $0.topPoint.y - avgBaseY) }.max() ?? 0.0

            // Fork height guarantees every branch climbs at >= 45° from horizontal!
            let tipLen = 2.0
            let maxForkZ = minTopZ - spec.zGapMM - tipLen - max(2.0, maxHoriz * 1.05)
            let forkZ = max(1.8, maxForkZ)
            let forkPt = SIMD3<Double>(avgBaseX, avgBaseY, forkZ)
            let trunkDia = min(7.6, spec.pillarDiameterMM + Double(cluster.count - 1) * 0.55)
            let branchDia = max(2.4, spec.pillarDiameterMM * 0.82)

            var treePieces: [ManifoldSolid] = []

            // Flared trunk bed foot (dead flush on Z = 0.0!)
            let footH = min(1.5, forkZ * 0.65)
            let footActual = footH + 0.08
            treePieces.append(
                ManifoldSolid.cylinder(
                    bottomDiameter: trunkDia * 1.8,
                    topDiameter: trunkDia,
                    height: footActual,
                    segments: 20
                ).transformed(by: .translation(SIMD3(avgBaseX, avgBaseY, footActual * 0.5)))
            )

            // Main vertical trunk
            if forkZ > footH {
                let trunkH = forkZ - footH
                treePieces.append(
                    ManifoldSolid.cylinder(
                        bottomDiameter: trunkDia,
                        topDiameter: trunkDia * 0.92,
                        height: trunkH + 0.16,
                        segments: 20
                    ).transformed(by: .translation(SIMD3(avgBaseX, avgBaseY, footH + trunkH * 0.5)))
                )
            }

            // Smooth spherical fork junction
            treePieces.append(
                ManifoldSolid.sphere(diameter: trunkDia * 0.96, segments: 14)
                    .transformed(by: .translation(forkPt))
            )

            // Individual angled branches + vertical breakaway tips
            for anc in cluster {
                let tipEndZ = anc.topPoint.z - max(0.05, spec.zGapMM)
                let kneeZ = max(forkZ + 0.6, tipEndZ - tipLen)
                let kneePt = SIMD3<Double>(anc.topPoint.x, anc.topPoint.y, kneeZ)
                let delta = kneePt - forkPt
                let len = simd_length(delta)
                if len > 0.3 {
                    let dir = delta / len
                    let rot = simd_double4x4.aligningPositiveZ(to: dir)
                    let mid = (forkPt + kneePt) * 0.5
                    let limb = ManifoldSolid.cylinder(
                        bottomDiameter: branchDia * 1.05,
                        topDiameter: branchDia,
                        height: len + 0.16,
                        segments: 14
                    ).transformed(by: .translation(mid) * rot)
                    treePieces.append(limb)
                }

                // Knee sphere + vertical tapered breakaway tip
                treePieces.append(
                    ManifoldSolid.sphere(diameter: branchDia, segments: 12)
                        .transformed(by: .translation(kneePt))
                )
                let actualTipH = max(0.5, tipEndZ - kneeZ)
                treePieces.append(
                    ManifoldSolid.cylinder(
                        bottomDiameter: branchDia,
                        topDiameter: max(0.8, spec.tipDiameterMM),
                        height: actualTipH + 0.06,
                        segments: 14
                    ).transformed(by: .translation(SIMD3(anc.topPoint.x, anc.topPoint.y, kneeZ + actualTipH * 0.5)))
                )
            }

            let merged = ManifoldSolid.unionBatch(treePieces)
            if !merged.isEmpty {
                out.append(merged)
            }
        }

        return out
    }

    // MARK: - Slicer-Ready Export Assembly (Bakes Brim & Breakaway Supports into STL / 3MF!)

    /// Returns export-ready `EvaluatedPart`s with enabled Print Brim / Mouse Ears and Breakaway Supports
    /// baked cleanly at exact world coordinates so Creality Slicer / Cura / Bambu Studio prints them with zero extra settings!
    public static func exportParts(
        from targets: [EvaluatedPart],
        spec: PrintPrepSpec
    ) -> [EvaluatedPart] {
        guard !targets.isEmpty, spec.isAnyEnabled else { return targets }
        let prep = evaluate(spec: spec, parts: targets)
        guard prep.hasAnyGeometry else { return targets }

        var out = targets

        // 1. Add Print Brim / Mouse Ears (always sits flat on Z = 0.0!)
        if prep.hasBrim {
            let brimNode = PartNode(
                name: spec.brim.style == .mouseEars ? "Print Mouse Ears" : "Print Brim",
                color: .sageGreen,
                content: .primitive(PrimitiveSpec(kind: .box, width: 1, depth: 1, height: 1))
            )
            let bBox = prep.brimSolid.boundingBox
            out.append(EvaluatedPart(
                partID: brimNode.id,
                node: brimNode,
                solid: prep.brimSolid,
                renderMesh: prep.brimRenderMesh,
                boundingBox: bBox,
                hostLocalBoundingBox: bBox,
                volumeMM3: prep.brimSolid.volume,
                isWatertight: prep.brimSolid.isValid,
                holePreviews: [],
                cutterPreviews: [],
                hingeAxes: [],
                slideAxes: []
            ))
        }

        // 2. Add Breakaway Supports — if all supports rest on upper model faces (min.z > 0.15),
        //    bundle cleanly inside the primary bed-grounded part mesh (preserving exact 0.20 mm air gaps!)
        //    so slicers like Creality Print never auto-drop internal supports to Z = 0!
        if prep.hasSupports {
            if prep.supportSolid.boundingBox.min.z > 0.15,
               let groundedIdx = out.firstIndex(where: { $0.boundingBox.min.z <= 0.20 }) {
                let host = out[groundedIdx]
                let combined = host.solid.union(prep.supportSolid)
                let cBox = combined.boundingBox
                out[groundedIdx] = EvaluatedPart(
                    partID: host.partID,
                    node: host.node,
                    solid: combined,
                    renderMesh: host.renderMesh,
                    boundingBox: cBox,
                    hostLocalBoundingBox: host.hostLocalBoundingBox,
                    volumeMM3: combined.volume,
                    isWatertight: combined.isValid,
                    holePreviews: host.holePreviews,
                    cutterPreviews: host.cutterPreviews,
                    hingeAxes: host.hingeAxes,
                    slideAxes: host.slideAxes
                )
            } else {
                let supNode = PartNode(
                    name: spec.supports.style == .tree ? "Tree Supports" : "Breakaway Supports",
                    color: .amber,
                    content: .primitive(PrimitiveSpec(kind: .box, width: 1, depth: 1, height: 1))
                )
                let sBox = prep.supportSolid.boundingBox
                out.append(EvaluatedPart(
                    partID: supNode.id,
                    node: supNode,
                    solid: prep.supportSolid,
                    renderMesh: prep.supportRenderMesh,
                    boundingBox: sBox,
                    hostLocalBoundingBox: sBox,
                    volumeMM3: prep.supportSolid.volume,
                    isWatertight: prep.supportSolid.isValid,
                    holePreviews: [],
                    cutterPreviews: [],
                    hingeAxes: [],
                    slideAxes: []
                ))
            }
        }

        return out
    }
}
