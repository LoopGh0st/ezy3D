import Foundation
import simd

// MARK: - Assemblo Sub-Modes & Connector Types

public enum AssembloSubMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case smartMate
    case connector

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .smartMate: return "Snap Mate"
        case .connector: return "Add Pin / Magnet"
        }
    }

    public var iconName: String {
        switch self {
        case .smartMate: return "magnet"
        case .connector: return "circle.grid.2x1.fill"
        }
    }
}

public enum AssembloAnchorKind: String, Codable, Equatable, Sendable {
    case face
    case hole
    case gearPitch
    case gearBore
    case rackStrip
    case shaftAxis

    public var label: String {
        switch self {
        case .face: return "Face"
        case .hole: return "Hole"
        case .gearPitch: return "Gear Teeth"
        case .gearBore: return "Gear Bore"
        case .rackStrip: return "Gear Rack"
        case .shaftAxis: return "Shaft Axis"
        }
    }
}

public enum AssembloMateKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case faceToFace
    case coaxialInsert
    case gearMesh
    case rackPinion
    case coaxialStack
    case alignFlush

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .faceToFace: return "Face Snap"
        case .coaxialInsert: return "Pin in Hole"
        case .gearMesh: return "Gear Mesh"
        case .rackPinion: return "Rack & Pinion"
        case .coaxialStack: return "Stack Center"
        case .alignFlush: return "Flush Align"
        }
    }
}

public struct AssembloAnchor: Identifiable, Equatable, Sendable {
    public var id: String
    public var partID: UUID
    public var partName: String
    public var kind: AssembloAnchorKind
    public var worldPoint: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
    public var extraAxis: SIMD3<Double>
    public var radiusMM: Double
    public var depthMM: Double
    public var lengthMM: Double
    public var moduleMM: Double
    public var teethCount: Int
    public var isThrough: Bool
    public var isHex: Bool
    public var isThreaded: Bool
    public var threadPitchMM: Double
    public var holeID: UUID?
    public var label: String

    public init(
        id: String,
        partID: UUID,
        partName: String,
        kind: AssembloAnchorKind,
        worldPoint: SIMD3<Double>,
        worldNormal: SIMD3<Double>,
        extraAxis: SIMD3<Double> = SIMD3<Double>(1, 0, 0),
        radiusMM: Double = 0,
        depthMM: Double = 0,
        lengthMM: Double = 0,
        moduleMM: Double = 0,
        teethCount: Int = 0,
        isThrough: Bool = false,
        isHex: Bool = false,
        isThreaded: Bool = false,
        threadPitchMM: Double = 0,
        holeID: UUID? = nil,
        label: String = ""
    ) {
        self.id = id
        self.partID = partID
        self.partName = partName
        self.kind = kind
        self.worldPoint = worldPoint
        self.worldNormal = worldNormal
        self.extraAxis = extraAxis
        self.radiusMM = radiusMM
        self.depthMM = depthMM
        self.lengthMM = lengthMM
        self.moduleMM = moduleMM
        self.teethCount = teethCount
        self.isThrough = isThrough
        self.isHex = isHex
        self.isThreaded = isThreaded
        self.threadPitchMM = threadPitchMM
        self.holeID = holeID
        self.label = label.isEmpty ? kind.label : label
    }
}

public struct AssembloSnapPreview: Equatable, Sendable {
    public var movingPartID: UUID
    public var movingPartName: String
    public var targetPartID: UUID
    public var targetPartName: String
    public var mateKind: AssembloMateKind
    public var anchorA: AssembloAnchor
    public var anchorB: AssembloAnchor
    public var proposedTransform: Transform3D
    /// Rigid-body world delta matrix that transforms `movingPart`'s current world vertices into the snapped preview pose!
    public var deltaMatrix: simd_double4x4
    /// World axis along which clearance / Auto-Clear backs out.
    public var clearanceAxis: SIMD3<Double>
    public var clearanceMM: Double
    public var isFlipped: Bool
    public var spinAngleDeg: Double
    public var summary: String
    public var detail: String
}

public enum AssembloConnectorKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case alignmentPins
    case singlePeg
    case hexKey
    case magnetPockets

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .alignmentPins: return "Twin Pins"
        case .singlePeg: return "Center Peg"
        case .hexKey: return "Hex Key"
        case .magnetPockets: return "Magnets"
        }
    }

    public var shortDescription: String {
        switch self {
        case .alignmentPins: return "2 chamfered dowel pins + clearance sockets (no twist!)"
        case .singlePeg: return "1 centered chamfered alignment pin + socket"
        case .hexKey: return "Anti-rotation hex peg + matching hex pocket"
        case .magnetPockets: return "Twin 6×2 mm neodymium magnet pockets in both parts"
        }
    }

    public var defaultDiameterMM: Double {
        switch self {
        case .alignmentPins: return 4.0
        case .singlePeg: return 5.0
        case .hexKey: return 6.0
        case .magnetPockets: return 6.0
        }
    }

    public var defaultLengthMM: Double {
        switch self {
        case .alignmentPins: return 5.0
        case .singlePeg: return 6.0
        case .hexKey: return 5.5
        case .magnetPockets: return 2.3
        }
    }
}

public struct AssembloConnectorSpec: Codable, Equatable, Sendable {
    public var kind: AssembloConnectorKind
    public var diameterMM: Double
    public var lengthMM: Double
    public var clearanceMM: Double

    public init(
        kind: AssembloConnectorKind = .alignmentPins,
        diameterMM: Double = 4.0,
        lengthMM: Double = 5.0,
        clearanceMM: Double = 0.25
    ) {
        self.kind = kind
        self.diameterMM = diameterMM
        self.lengthMM = lengthMM
        self.clearanceMM = clearanceMM
    }
}

public struct AssembloConnectorPreview: Equatable, Sendable {
    public var partAID: UUID
    public var partAName: String
    public var partBID: UUID
    public var partBName: String
    public var seamCenter: SIMD3<Double>
    /// Unit normal pointing from Part A toward Part B.
    public var seamNormal: SIMD3<Double>
    /// Unit tangent along the seam used to space twin pins / magnet pockets.
    public var spanAxis: SIMD3<Double>
    public var points: [SIMD3<Double>]
    public var spec: AssembloConnectorSpec
    public var detail: String
}

public struct AssembloMagicSuggestion: Identifiable, Equatable, Sendable {
    public var id: String
    public var movingPartID: UUID
    public var movingPartName: String
    public var targetPartID: UUID
    public var targetPartName: String
    public var mateKind: AssembloMateKind
    public var proposedTransform: Transform3D
    public var title: String
    public var detail: String
}

// MARK: - Assemblo Smart Magnetic Assembly Engine

public enum AssembloEngine {

    /// Builds a clean world-space rigid delta matrix that transforms `part`'s current world geometry
    /// from `oldTransform` to `newTransform` without needing matrix inversion (scale-safe!).
    public static func rigidDeltaMatrix(from oldTransform: Transform3D, to newTransform: Transform3D) -> simd_double4x4 {
        let rDelta = newTransform.rotationMatrix * oldTransform.rotationMatrix.transpose
        return simd_double4x4.translation(newTransform.position)
            * rDelta
            * simd_double4x4.translation(-oldTransform.position)
    }

    // MARK: 1. Smart Anchor Extraction

    /// Extracts all magnetic assembly anchor points on `part`:
    /// holes, gear pitch circles & bores, Sweet Teeth gear racks, shaft/cylinder/hex axes, and 6 cardinal face centers.
    public static func extractAnchors(for part: EvaluatedPart) -> [AssembloAnchor] {
        var anchors: [AssembloAnchor] = []
        let bbox = part.boundingBox
        guard !bbox.isEmpty else { return anchors }

        // A. Gear pitch & bore anchors
        if case .gear(let spec) = part.node.content {
            let rawAxis = part.node.transform.matrix.transformDirection(SIMD3<Double>(0, 0, 1))
            let axis = simd_length(rawAxis) > 1e-6 ? simd_normalize(rawAxis) : SIMD3<Double>(0, 0, 1)
            let scaleXY = max(0.05, abs(part.node.transform.scale.x))
            let rp = 0.5 * spec.moduleMM * Double(spec.teeth) * scaleXY
            let center = part.node.transform.position

            anchors.append(AssembloAnchor(
                id: "gearPitch_\(part.partID.uuidString)",
                partID: part.partID,
                partName: part.node.name,
                kind: .gearPitch,
                worldPoint: center,
                worldNormal: axis,
                radiusMM: rp,
                lengthMM: spec.thicknessMM,
                moduleMM: spec.moduleMM,
                teethCount: spec.teeth,
                label: "\(spec.teeth)T Gear (M\(String(format: "%.1f", spec.moduleMM)))"
            ))

            if spec.boreStyle != .none && spec.boreDiameterMM > 0.5 {
                let halfT = spec.thicknessMM * 0.5
                anchors.append(AssembloAnchor(
                    id: "gearBoreTop_\(part.partID.uuidString)",
                    partID: part.partID,
                    partName: part.node.name,
                    kind: .gearBore,
                    worldPoint: center + axis * halfT,
                    worldNormal: axis,
                    radiusMM: spec.boreDiameterMM * 0.5,
                    depthMM: spec.thicknessMM,
                    lengthMM: spec.thicknessMM,
                    moduleMM: spec.moduleMM,
                    teethCount: spec.teeth,
                    isThrough: true,
                    isHex: spec.boreStyle == .hex,
                    label: "\(spec.boreStyle.displayName) Bore Ø\(String(format: "%.1f", spec.boreDiameterMM)) mm"
                ))
                anchors.append(AssembloAnchor(
                    id: "gearBoreBot_\(part.partID.uuidString)",
                    partID: part.partID,
                    partName: part.node.name,
                    kind: .gearBore,
                    worldPoint: center - axis * halfT,
                    worldNormal: -axis,
                    radiusMM: spec.boreDiameterMM * 0.5,
                    depthMM: spec.thicknessMM,
                    lengthMM: spec.thicknessMM,
                    moduleMM: spec.moduleMM,
                    teethCount: spec.teeth,
                    isThrough: true,
                    isHex: spec.boreStyle == .hex,
                    label: "\(spec.boreStyle.displayName) Bore Ø\(String(format: "%.1f", spec.boreDiameterMM)) mm"
                ))
            }
        }

        // B. Hole anchors (round, hex, threaded, blind, through)
        for hp in part.holePreviews {
            let n = simd_length(hp.worldNormal) > 1e-6 ? simd_normalize(hp.worldNormal) : SIMD3<Double>(0, 0, 1)
            let holeDepth = hp.spec.isThrough ? max(2.0, abs(simd_dot(bbox.size, SIMD3<Double>(abs(n.x), abs(n.y), abs(n.z))))) : hp.spec.depth
            anchors.append(AssembloAnchor(
                id: "hole_\(hp.holeID.uuidString)",
                partID: part.partID,
                partName: part.node.name,
                kind: .hole,
                worldPoint: hp.worldEntryPoint,
                worldNormal: n,
                radiusMM: hp.spec.diameter * 0.5,
                depthMM: holeDepth,
                isThrough: hp.spec.isThrough,
                isHex: hp.spec.shape == .hex,
                isThreaded: hp.spec.isThreaded,
                threadPitchMM: hp.spec.threadPitch,
                holeID: hp.holeID,
                label: "\(hp.spec.name) Ø\(String(format: "%.1f", hp.spec.diameter)) mm"
            ))
        }

        // C. Sweet Teeth Gear Rack anchors (recursive through booleans)
        func scanRacks(_ node: PartNode, parentMat: simd_double4x4) {
            let mat = parentMat * node.transform.matrix
            for st in node.sweetTeeth where st.profile == .gearRack && st.mode == .raised {
                let frame = SweetTeethBuilder.surfaceFrame(normal: st.surfaceNormal, rotationDeg: st.rotationDeg)
                let wOrigin = mat.transformPoint(st.surfacePoint)
                let wU = simd_normalize(mat.transformDirection(frame.u))
                let wN = simd_normalize(mat.transformDirection(frame.n))
                anchors.append(AssembloAnchor(
                    id: "rack_\(st.id.uuidString)",
                    partID: part.partID,
                    partName: part.node.name,
                    kind: .rackStrip,
                    worldPoint: wOrigin,
                    worldNormal: wN,
                    extraAxis: wU,
                    radiusMM: st.toothHeightMM,
                    lengthMM: st.lengthMM,
                    moduleMM: st.rackModuleMM,
                    label: "Gear Rack M\(String(format: "%.1f", st.rackModuleMM))"
                ))
            }
            switch node.content {
            case .boolean(_, let children):
                for c in children { scanRacks(c, parentMat: mat) }
            case .slice(let base, _, _):
                scanRacks(base, parentMat: mat)
            case .mirror(let base, _):
                scanRacks(base, parentMat: mat)
            default:
                break
            }
        }
        scanRacks(part.node, parentMat: .identity)

        // D. Shaft / Cylinder / Hex Prism / Headed Bolt axis anchors
        let boltThread = BoltBuilder.inspectBoltThread(part.node)
        let headedBolt = BoltBuilder.inspectHeadedBolt(part.node)
        var shaftDia: Double? = nil
        var shaftHeight: Double = bbox.size.z
        var shaftIsHex = false

        if case .primitive(let spec) = part.node.content {
            switch spec.kind {
            case .cylinder, .tube, .cone:
                shaftDia = spec.diameter * max(0.05, abs(part.node.transform.scale.x))
                shaftHeight = spec.height * max(0.05, abs(part.node.transform.scale.z))
            case .hexPrism:
                shaftDia = spec.diameter * max(0.05, abs(part.node.transform.scale.x))
                shaftHeight = spec.height * max(0.05, abs(part.node.transform.scale.z))
                shaftIsHex = true
            default:
                break
            }
        } else if let bt = boltThread {
            shaftDia = bt.shaftDiameterMM
            shaftHeight = headedBolt?.shaftLength ?? bbox.size.z
        }

        if let dia = shaftDia, dia > 0.8 {
            let rawAxis = part.node.transform.matrix.transformDirection(SIMD3<Double>(0, 0, 1))
            let axis = simd_length(rawAxis) > 1e-6 ? simd_normalize(rawAxis) : SIMD3<Double>(0, 0, 1)
            let center = bbox.center
            let halfL = shaftHeight * 0.5
            let kindLabel = shaftIsHex ? "Hex Shaft" : (boltThread != nil ? "Bolt Shaft" : "Shaft")

            anchors.append(AssembloAnchor(
                id: "shaftBot_\(part.partID.uuidString)",
                partID: part.partID,
                partName: part.node.name,
                kind: .shaftAxis,
                worldPoint: center - axis * halfL,
                worldNormal: -axis,
                radiusMM: dia * 0.5,
                lengthMM: shaftHeight,
                isHex: shaftIsHex,
                isThreaded: boltThread != nil,
                threadPitchMM: boltThread?.pitchMM ?? 0,
                label: "\(kindLabel) Ø\(String(format: "%.1f", dia)) mm"
            ))
            anchors.append(AssembloAnchor(
                id: "shaftTop_\(part.partID.uuidString)",
                partID: part.partID,
                partName: part.node.name,
                kind: .shaftAxis,
                worldPoint: center + axis * halfL,
                worldNormal: axis,
                radiusMM: dia * 0.5,
                lengthMM: shaftHeight,
                isHex: shaftIsHex,
                isThreaded: boltThread != nil,
                threadPitchMM: boltThread?.pitchMM ?? 0,
                label: "\(kindLabel) Ø\(String(format: "%.1f", dia)) mm"
            ))
        }

        // E. 6 Cardinal Face Centers
        let c = bbox.center
        let faceDefs: [(String, SIMD3<Double>, SIMD3<Double>)] = [
            ("Top",    SIMD3<Double>(c.x, c.y, bbox.max.z), SIMD3<Double>(0, 0, 1)),
            ("Bottom", SIMD3<Double>(c.x, c.y, bbox.min.z), SIMD3<Double>(0, 0, -1)),
            ("Right",  SIMD3<Double>(bbox.max.x, c.y, c.z), SIMD3<Double>(1, 0, 0)),
            ("Left",   SIMD3<Double>(bbox.min.x, c.y, c.z), SIMD3<Double>(-1, 0, 0)),
            ("Back",   SIMD3<Double>(c.x, bbox.max.y, c.z), SIMD3<Double>(0, 1, 0)),
            ("Front",  SIMD3<Double>(c.x, bbox.min.y, c.z), SIMD3<Double>(0, -1, 0))
        ]
        for (name, pt, n) in faceDefs {
            anchors.append(AssembloAnchor(
                id: "face_\(name)_\(part.partID.uuidString)",
                partID: part.partID,
                partName: part.node.name,
                kind: .face,
                worldPoint: pt,
                worldNormal: n,
                radiusMM: min(bbox.size.x, min(bbox.size.y, bbox.size.z)) * 0.25,
                label: "\(name) Face"
            ))
        }

        return anchors
    }

    /// Picks the best magnetic snap anchor on `part` for a cursor 3D `hit`.
    /// Prioritizes holes, gear bores, gear racks, gear teeth, and shaft axes near the cursor,
    /// falling back smoothly to the clicked face center + face normal.
    public static func pickAnchor(
        for hit: FacePick,
        in part: EvaluatedPart,
        snapRadiusMM: Double = 7.5
    ) -> AssembloAnchor {
        let all = extractAnchors(for: part)
        let nHit = simd_length(hit.worldNormal) > 1e-6 ? simd_normalize(hit.worldNormal) : SIMD3<Double>(0, 0, 1)

        // 1. Check high-priority feature anchors (hole, gearBore, rackStrip) within magnetic capture radius
        var bestFeature: (anchor: AssembloAnchor, score: Double)? = nil
        for a in all where a.kind == .hole || a.kind == .gearBore || a.kind == .rackStrip {
            let d = simd_length(a.worldPoint - hit.worldPoint)
            let capture = max(snapRadiusMM, a.radiusMM + 3.5)
            if a.kind == .rackStrip {
                // Distance to rack line segment
                let rel = hit.worldPoint - a.worldPoint
                let along = max(-a.lengthMM * 0.5, min(a.lengthMM * 0.5, simd_dot(rel, a.extraAxis)))
                let closest = a.worldPoint + a.extraAxis * along
                let dLine = simd_length(hit.worldPoint - closest)
                if dLine <= max(snapRadiusMM, a.radiusMM + 4.0) {
                    if bestFeature == nil || dLine < bestFeature!.score {
                        bestFeature = (a, dLine)
                    }
                }
            } else if d <= capture {
                let normalBonus = simd_dot(a.worldNormal, nHit) > 0.5 ? 0.0 : 2.5
                let score = d + normalBonus
                if bestFeature == nil || score < bestFeature!.score {
                    bestFeature = (a, score)
                }
            }
        }
        if let feat = bestFeature {
            return feat.anchor
        }

        // 2. If the part is a gear and user clicked the outer tooth rim (not the center bore), pick `.gearPitch`!
        if let pitchAnchor = all.first(where: { $0.kind == .gearPitch }) {
            let rel = hit.worldPoint - pitchAnchor.worldPoint
            let radial = simd_length(rel - pitchAnchor.worldNormal * simd_dot(rel, pitchAnchor.worldNormal))
            if radial >= pitchAnchor.radiusMM * 0.45 {
                return pitchAnchor
            }
        }

        // 3. If the part is a shaft / cylinder / hex prism / bolt, snap to the nearest shaft axis end!
        let shaftAnchors = all.filter { $0.kind == .shaftAxis }
        if !shaftAnchors.isEmpty {
            if let closest = shaftAnchors.min(by: {
                simd_length($0.worldPoint - hit.worldPoint) < simd_length($1.worldPoint - hit.worldPoint)
            }) {
                // If user clicked the curved sidewall or near the shaft end, pick the shaft axis!
                let radialDist = simd_length(hit.worldPoint - closest.worldPoint)
                if radialDist <= max(snapRadiusMM * 1.4, closest.radiusMM + 6.0) || abs(simd_dot(nHit, closest.worldNormal)) < 0.4 {
                    return closest
                }
            }
        }

        // 4. Snap to the closest matching cardinal face center when hitting a clean axis-aligned face!
        let faceAnchors = all.filter { $0.kind == .face }
        if let bestFace = faceAnchors.max(by: { simd_dot($0.worldNormal, nHit) < simd_dot($1.worldNormal, nHit) }),
           simd_dot(bestFace.worldNormal, nHit) > 0.92 {
            return bestFace
        }

        // 5. Fallback: exact angled face hit point & normal
        return AssembloAnchor(
            id: "hitFace_\(part.partID.uuidString)",
            partID: part.partID,
            partName: part.node.name,
            kind: .face,
            worldPoint: hit.worldPoint,
            worldNormal: nHit,
            label: "Surface"
        )
    }

    // MARK: 2. Smart Magnetic Mate Computation (6 Automatic Mate Modes!)

    /// Computes the exact 3D snapped transform & live GPU ghost `deltaMatrix` to assemble
    /// `movingPart` (via `anchorA`) onto `targetPart` (via `anchorB`).
    public static func computeSmartMate(
        movingPart: EvaluatedPart,
        anchorA: AssembloAnchor,
        targetPart: EvaluatedPart,
        anchorB: AssembloAnchor,
        clearanceMM: Double = 0.20,
        flipped: Bool = false,
        spinDeg: Double = 0.0,
        forcedKind: AssembloMateKind? = nil
    ) -> AssembloSnapPreview {
        let mateKind = forcedKind ?? inferBestMateKind(
            movingPart: movingPart,
            anchorA: anchorA,
            targetPart: targetPart,
            anchorB: anchorB
        )

        switch mateKind {
        case .gearMesh:
            if let preview = computeGearMeshMate(
                movingPart: movingPart,
                anchorA: anchorA,
                targetPart: targetPart,
                anchorB: anchorB,
                clearanceMM: clearanceMM,
                spinDeg: spinDeg
            ) {
                return preview
            }
            return computeFaceMate(
                movingPart: movingPart,
                anchorA: anchorA,
                targetPart: targetPart,
                anchorB: anchorB,
                clearanceMM: clearanceMM,
                flipped: flipped,
                spinDeg: spinDeg,
                kind: .faceToFace
            )

        case .rackPinion:
            if let preview = computeRackPinionMate(
                movingPart: movingPart,
                anchorA: anchorA,
                targetPart: targetPart,
                anchorB: anchorB,
                clearanceMM: clearanceMM,
                flipped: flipped
            ) {
                return preview
            }
            return computeFaceMate(
                movingPart: movingPart,
                anchorA: anchorA,
                targetPart: targetPart,
                anchorB: anchorB,
                clearanceMM: clearanceMM,
                flipped: flipped,
                spinDeg: spinDeg,
                kind: .faceToFace
            )

        case .coaxialInsert:
            return computeCoaxialInsertMate(
                movingPart: movingPart,
                anchorA: anchorA,
                targetPart: targetPart,
                anchorB: anchorB,
                clearanceMM: clearanceMM,
                flipped: flipped,
                spinDeg: spinDeg
            )

        case .coaxialStack:
            return computeCoaxialStackMate(
                movingPart: movingPart,
                anchorA: anchorA,
                targetPart: targetPart,
                anchorB: anchorB,
                clearanceMM: clearanceMM,
                flipped: flipped,
                spinDeg: spinDeg
            )

        case .alignFlush:
            return computeFaceMate(
                movingPart: movingPart,
                anchorA: anchorA,
                targetPart: targetPart,
                anchorB: anchorB,
                clearanceMM: clearanceMM,
                flipped: !flipped,
                spinDeg: spinDeg,
                kind: .alignFlush
            )

        case .faceToFace:
            return computeFaceMate(
                movingPart: movingPart,
                anchorA: anchorA,
                targetPart: targetPart,
                anchorB: anchorB,
                clearanceMM: clearanceMM,
                flipped: flipped,
                spinDeg: spinDeg,
                kind: .faceToFace
            )
        }
    }

    public static func inferBestMateKind(
        movingPart: EvaluatedPart,
        anchorA: AssembloAnchor,
        targetPart: EvaluatedPart,
        anchorB: AssembloAnchor
    ) -> AssembloMateKind {
        // 1. Gear ↔ Gear
        if case .gear(let specA) = movingPart.node.content,
           case .gear(let specB) = targetPart.node.content {
            if anchorA.kind == .gearBore && anchorB.kind == .gearBore {
                return .coaxialStack
            }
            if abs(specA.moduleMM - specB.moduleMM) < 0.25 {
                return .gearMesh
            }
            return .coaxialStack
        }

        // 2. Rack ↔ Gear (either direction!)
        if (anchorA.kind == .rackStrip && (anchorB.kind == .gearPitch || anchorB.kind == .gearBore)) ||
           (anchorB.kind == .rackStrip && (anchorA.kind == .gearPitch || anchorA.kind == .gearBore)) {
            return .rackPinion
        }
        if case .gear = targetPart.node.content, anchorA.kind == .rackStrip {
            return .rackPinion
        }
        if case .gear = movingPart.node.content, anchorB.kind == .rackStrip {
            return .rackPinion
        }

        // 3. Shaft / Hex / Bolt ↔ Hole / Gear Bore (or Hole ↔ Hole!)
        let isAInsertable = (anchorA.kind == .shaftAxis || anchorA.kind == .hole || anchorA.kind == .gearBore)
        let isBReceptacle = (anchorB.kind == .hole || anchorB.kind == .gearBore || anchorB.kind == .shaftAxis)
        if isAInsertable && isBReceptacle {
            return .coaxialInsert
        }

        // 4. Default: clean Face-to-Face Flush Snap!
        return .faceToFace
    }

    // MARK: Specific Mate Solvers

    private static func computeFaceMate(
        movingPart: EvaluatedPart,
        anchorA: AssembloAnchor,
        targetPart: EvaluatedPart,
        anchorB: AssembloAnchor,
        clearanceMM: Double,
        flipped: Bool,
        spinDeg: Double,
        kind: AssembloMateKind
    ) -> AssembloSnapPreview {
        let nA = simd_length(anchorA.worldNormal) > 1e-6 ? simd_normalize(anchorA.worldNormal) : SIMD3<Double>(0, 0, -1)
        let nB = simd_length(anchorB.worldNormal) > 1e-6 ? simd_normalize(anchorB.worldNormal) : SIMD3<Double>(0, 0, 1)

        // Face-to-face aligns nA → -nB (opposing faces meet flush!). Flipping aligns nA → +nB (flush coplanar!).
        let desiredNA = flipped ? nB : -nB
        let alignRot = simd_double4x4.rotationAligning(from: nA, to: desiredNA)
        let spinRot = abs(spinDeg) > 1e-6 ? simd_double4x4.rotation(axis: nB, angleRad: spinDeg * .pi / 180.0) : .identity
        let totalRot = spinRot * alignRot

        var proposed = movingPart.node.transform.applyingWorldRotation(totalRot, around: anchorA.worldPoint)
        let targetPt = anchorB.worldPoint + nB * clearanceMM
        let shift = targetPt - anchorA.worldPoint
        proposed.position += shift

        let delta = rigidDeltaMatrix(from: movingPart.node.transform, to: proposed)
        let modeText = flipped ? "Flush Coplanar" : "Face-to-Face"
        let clearText = clearanceMM > 0.005 ? String(format: " · %.2f mm clearance", clearanceMM) : " · flush"
        return AssembloSnapPreview(
            movingPartID: movingPart.partID,
            movingPartName: movingPart.node.name,
            targetPartID: targetPart.partID,
            targetPartName: targetPart.node.name,
            mateKind: kind,
            anchorA: anchorA,
            anchorB: anchorB,
            proposedTransform: proposed,
            deltaMatrix: delta,
            clearanceAxis: nB,
            clearanceMM: clearanceMM,
            isFlipped: flipped,
            spinAngleDeg: spinDeg,
            summary: "\(modeText): \(movingPart.node.name) → \(targetPart.node.name)",
            detail: "\(anchorA.label) onto \(anchorB.label)\(clearText)"
        )
    }

    private static func computeCoaxialInsertMate(
        movingPart: EvaluatedPart,
        anchorA: AssembloAnchor,
        targetPart: EvaluatedPart,
        anchorB: AssembloAnchor,
        clearanceMM: Double,
        flipped: Bool,
        spinDeg: Double
    ) -> AssembloSnapPreview {
        let nA = simd_length(anchorA.worldNormal) > 1e-6 ? simd_normalize(anchorA.worldNormal) : SIMD3<Double>(0, 0, -1)
        let nB = simd_length(anchorB.worldNormal) > 1e-6 ? simd_normalize(anchorB.worldNormal) : SIMD3<Double>(0, 0, 1)

        // Shaft entering a hole: shaft's tip outward normal `nA` points INTO the hole (`-nB`) unless flipped!
        // Hole-to-Hole stacking: entry face normals oppose (`nA → -nB`).
        let desiredNA = flipped ? nB : -nB
        let alignRot = simd_double4x4.rotationAligning(from: nA, to: desiredNA)

        // If mating hex shaft into hex gear bore, auto-match target's Z rotation angle so hex flats align cleanly!
        var extraSpin = spinDeg
        if anchorA.isHex && anchorB.isHex && abs(nB.z) > 0.9 {
            let afterAlign = movingPart.node.transform.applyingWorldRotation(alignRot, around: anchorA.worldPoint)
            let diffZ = targetPart.node.transform.rotationDeg.z - afterAlign.rotationDeg.z
            extraSpin += diffZ
        }

        let spinRot = abs(extraSpin) > 1e-6 ? simd_double4x4.rotation(axis: nB, angleRad: extraSpin * .pi / 180.0) : .identity
        let totalRot = spinRot * alignRot

        var proposed = movingPart.node.transform.applyingWorldRotation(totalRot, around: anchorA.worldPoint)

        // Compute clean insertion depth along -nB (into the hole!)
        let axialShiftAlongTargetNormal: Double
        let detailSuffix: String
        if anchorA.kind == .shaftAxis && (anchorB.kind == .hole || anchorB.kind == .gearBore) {
            if anchorB.isThrough {
                // Seat shaft cleanly centered through the through-bore!
                let insertDepth = min(anchorA.lengthMM, anchorB.depthMM)
                axialShiftAlongTargetNormal = -insertDepth
                detailSuffix = String(format: "centered through bore (%.1f mm)", insertDepth)
            } else {
                // Blind pocket: insert up to pocket depth minus safety bottom clearance
                let safeDepth = max(0.5, min(anchorA.lengthMM * 0.9, anchorB.depthMM - max(0.25, clearanceMM)))
                axialShiftAlongTargetNormal = -safeDepth
                detailSuffix = String(format: "inserted %.1f mm into pocket", safeDepth)
            }
        } else if (anchorA.kind == .hole || anchorA.kind == .gearBore) && anchorB.kind == .shaftAxis {
            // Sliding a gear / collar ONTO a stationary shaft!
            let insertDepth = min(anchorA.depthMM, anchorB.lengthMM)
            axialShiftAlongTargetNormal = -insertDepth + clearanceMM
            detailSuffix = String(format: "seated onto shaft (%.1f mm)", insertDepth)
        } else {
            // Hole-to-hole / Bore-to-bore coaxial face alignment
            axialShiftAlongTargetNormal = clearanceMM
            detailSuffix = clearanceMM > 0.005 ? String(format: "coaxial · %.2f mm gap", clearanceMM) : "coaxial · flush"
        }

        let targetPt = anchorB.worldPoint + nB * axialShiftAlongTargetNormal
        proposed.position += (targetPt - anchorA.worldPoint)

        let delta = rigidDeltaMatrix(from: movingPart.node.transform, to: proposed)
        return AssembloSnapPreview(
            movingPartID: movingPart.partID,
            movingPartName: movingPart.node.name,
            targetPartID: targetPart.partID,
            targetPartName: targetPart.node.name,
            mateKind: .coaxialInsert,
            anchorA: anchorA,
            anchorB: anchorB,
            proposedTransform: proposed,
            deltaMatrix: delta,
            clearanceAxis: nB,
            clearanceMM: clearanceMM,
            isFlipped: flipped,
            spinAngleDeg: spinDeg,
            summary: "Pin in Hole: \(movingPart.node.name) → \(targetPart.node.name)",
            detail: "\(anchorA.label) ↔ \(anchorB.label) · \(detailSuffix)"
        )
    }

    private static func computeCoaxialStackMate(
        movingPart: EvaluatedPart,
        anchorA: AssembloAnchor,
        targetPart: EvaluatedPart,
        anchorB: AssembloAnchor,
        clearanceMM: Double,
        flipped: Bool,
        spinDeg: Double
    ) -> AssembloSnapPreview {
        let axisB = simd_length(anchorB.worldNormal) > 1e-6 ? simd_normalize(anchorB.worldNormal) : SIMD3<Double>(0, 0, 1)
        let axisA = simd_length(anchorA.worldNormal) > 1e-6 ? simd_normalize(anchorA.worldNormal) : SIMD3<Double>(0, 0, 1)
        let alignRot = simd_double4x4.rotationAligning(from: axisA, to: flipped ? -axisB : axisB)
        let spinRot = abs(spinDeg) > 1e-6 ? simd_double4x4.rotation(axis: axisB, angleRad: spinDeg * .pi / 180.0) : .identity
        let totalRot = spinRot * alignRot

        var proposed = movingPart.node.transform.applyingWorldRotation(totalRot, around: movingPart.boundingBox.center)

        // Stack cleanly above (+axisB) or below (-axisB when flipped)
        let dir = flipped ? -axisB : axisB
        let sizeA = abs(simd_dot(movingPart.boundingBox.size, SIMD3<Double>(abs(dir.x), abs(dir.y), abs(dir.z))))
        let sizeB = abs(simd_dot(targetPart.boundingBox.size, SIMD3<Double>(abs(dir.x), abs(dir.y), abs(dir.z))))
        let desiredCenter = targetPart.boundingBox.center + dir * ((sizeA + sizeB) * 0.5 + clearanceMM)
        proposed.position += (desiredCenter - movingPart.boundingBox.center)

        let delta = rigidDeltaMatrix(from: movingPart.node.transform, to: proposed)
        return AssembloSnapPreview(
            movingPartID: movingPart.partID,
            movingPartName: movingPart.node.name,
            targetPartID: targetPart.partID,
            targetPartName: targetPart.node.name,
            mateKind: .coaxialStack,
            anchorA: anchorA,
            anchorB: anchorB,
            proposedTransform: proposed,
            deltaMatrix: delta,
            clearanceAxis: dir,
            clearanceMM: clearanceMM,
            isFlipped: flipped,
            spinAngleDeg: spinDeg,
            summary: "Coaxial Stack: \(movingPart.node.name) on \(targetPart.node.name)",
            detail: String(format: "Aligned axes · %.2f mm axial gap", clearanceMM)
        )
    }

    private static func computeGearMeshMate(
        movingPart: EvaluatedPart,
        anchorA: AssembloAnchor,
        targetPart: EvaluatedPart,
        anchorB: AssembloAnchor,
        clearanceMM: Double,
        spinDeg: Double
    ) -> AssembloSnapPreview? {
        guard case .gear(let specA) = movingPart.node.content,
              case .gear(let specB) = targetPart.node.content else { return nil }

        let rawAxisA = movingPart.node.transform.matrix.transformDirection(SIMD3<Double>(0, 0, 1))
        let rawAxisB = targetPart.node.transform.matrix.transformDirection(SIMD3<Double>(0, 0, 1))
        let axisA = simd_length(rawAxisA) > 1e-6 ? simd_normalize(rawAxisA) : SIMD3<Double>(0, 0, 1)
        let axisB = simd_length(rawAxisB) > 1e-6 ? simd_normalize(rawAxisB) : SIMD3<Double>(0, 0, 1)

        // 1. Align spin axis of Gear A parallel to Gear B
        let alignRot = simd_double4x4.rotationAligning(from: axisA, to: axisB)
        var proposed = movingPart.node.transform.applyingWorldRotation(alignRot, around: movingPart.node.transform.position)

        // 2. Compute exact meshing center distance in Gear B's plane
        let scaleA = max(0.05, abs(movingPart.node.transform.scale.x))
        let scaleB = max(0.05, abs(targetPart.node.transform.scale.x))
        let rpA = 0.5 * specA.moduleMM * Double(specA.teeth) * scaleA
        let rpB = 0.5 * specB.moduleMM * Double(specB.teeth) * scaleB
        let extraClear = max(0.18, clearanceMM)
        let centerDist = rpA + rpB + extraClear

        let centerB = targetPart.node.transform.position
        let deltaVec = movingPart.node.transform.position - centerB
        var radial = deltaVec - axisB * simd_dot(deltaVec, axisB)
        if simd_length(radial) < 1e-3 {
            // Default to +X (or orthogonal to axisB) if gears started stacked on the same spot
            let ref = abs(axisB.z) > 0.9 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 0, 1)
            radial = simd_normalize(ref - axisB * simd_dot(ref, axisB))
        } else {
            radial = simd_normalize(radial)
        }
        // Apply user R spin angle around Gear B's axis to orbit Gear A around Gear B (in 30°/90° steps!)
        if abs(spinDeg) > 1e-4 {
            let orbitRot = simd_double4x4.rotation(axis: axisB, angleRad: spinDeg * .pi / 180.0)
            radial = simd_normalize(orbitRot.transformDirection(radial))
        }

        let newCenter = centerB + radial * centerDist
        proposed.position = newCenter

        // 3. Exact involute tooth-valley phase lock!
        // Tooth crests of `ezy_manifold_gear` sit at local angles `k * (360 / N)` starting at 0° (+X).
        // Compute bearing angle `phi` from B → A in B's local XY frame, and align A's tooth valley at `phi + 180°`!
        let localDirInB = targetPart.node.transform.rotationMatrix.transpose.transformDirection(radial)
        let phiDeg = atan2(localDirInB.y, localDirInB.x) * 180.0 / .pi
        let pitchDegB = 360.0 / Double(max(4, specB.teeth))
        let pitchDegA = 360.0 / Double(max(4, specA.teeth))
        // Fractional tooth offset of B at bearing `phi`:
        let bToothPhase = (phiDeg / pitchDegB)
        // At contact point (`phi + 180°` on A), A must sit 0.5 tooth out of phase with B's tooth phase!
        let desiredLocalContactPhaseA = 0.5 - bToothPhase
        let worldBearingFromA = (phiDeg + 180.0) + targetPart.node.transform.rotationDeg.z
        let desiredRotZA = worldBearingFromA - desiredLocalContactPhaseA * pitchDegA
        let deltaRotZ = desiredRotZA - proposed.rotationDeg.z
        if abs(axisB.z) > 0.95 {
            let phaseRot = simd_double4x4.rotation(axis: axisB, angleRad: deltaRotZ * .pi / 180.0)
            proposed = proposed.applyingWorldRotation(phaseRot, around: newCenter)
        }

        let delta = rigidDeltaMatrix(from: movingPart.node.transform, to: proposed)
        let ratio = Double(specB.teeth) / Double(max(1, specA.teeth))
        return AssembloSnapPreview(
            movingPartID: movingPart.partID,
            movingPartName: movingPart.node.name,
            targetPartID: targetPart.partID,
            targetPartName: targetPart.node.name,
            mateKind: .gearMesh,
            anchorA: anchorA,
            anchorB: anchorB,
            proposedTransform: proposed,
            deltaMatrix: delta,
            clearanceAxis: radial,
            clearanceMM: extraClear,
            isFlipped: false,
            spinAngleDeg: spinDeg,
            summary: "Gear Mesh: \(specA.teeth)T ↔ \(specB.teeth)T",
            detail: String(format: "Center %.2f mm · %.2f:1 ratio · phase-locked", centerDist, ratio)
        )
    }

    private static func computeRackPinionMate(
        movingPart: EvaluatedPart,
        anchorA: AssembloAnchor,
        targetPart: EvaluatedPart,
        anchorB: AssembloAnchor,
        clearanceMM: Double,
        flipped: Bool
    ) -> AssembloSnapPreview? {
        let movingIsRack = (anchorA.kind == .rackStrip)
        let rackAnchor = movingIsRack ? anchorA : anchorB
        let gearPart = movingIsRack ? targetPart : movingPart
        guard case .gear(let gSpec) = gearPart.node.content else { return nil }

        let gAxisRaw = gearPart.node.transform.matrix.transformDirection(SIMD3<Double>(0, 0, 1))
        let gAxis = simd_length(gAxisRaw) > 1e-6 ? simd_normalize(gAxisRaw) : SIMD3<Double>(0, 0, 1)
        let gCenter = gearPart.node.transform.position
        let rp = 0.5 * gSpec.moduleMM * Double(gSpec.teeth) * max(0.05, abs(gearPart.node.transform.scale.x))
        let clear = max(0.22, clearanceMM)
        let pitchMM = Double.pi * gSpec.moduleMM

        if movingIsRack {
            // Move the Rack so its tooth normal points right into the Gear, aligned in the Gear's midplane!
            let rackN = simd_length(rackAnchor.worldNormal) > 1e-6 ? simd_normalize(rackAnchor.worldNormal) : SIMD3<Double>(0, 1, 0)
            let rackU = simd_length(rackAnchor.extraAxis) > 1e-6 ? simd_normalize(rackAnchor.extraAxis) : SIMD3<Double>(1, 0, 0)
            let rackWidthDir = simd_normalize(simd_cross(rackU, rackN))

            // Align rack width direction to gear axis!
            let alignPlane = simd_double4x4.rotationAligning(from: rackWidthDir, to: flipped ? -gAxis : gAxis)
            var proposed = movingPart.node.transform.applyingWorldRotation(alignPlane, around: rackAnchor.worldPoint)

            let newN = simd_normalize(alignPlane.transformDirection(rackN))
            let newU = simd_normalize(alignPlane.transformDirection(rackU))

            // Position pitch line (`worldOrigin + 0.55 * toothH * newN`) at distance `rp + clear` from gear center!
            let pitchOffset = rackAnchor.radiusMM * 0.55
            let desiredRackOriginOnNormal = gCenter - newN * (rp + pitchOffset + clear)

            // Phase-lock tooth crest into gear valley along `newU`!
            let contactDir = -newN
            let localContactInGear = gearPart.node.transform.rotationMatrix.transpose.transformDirection(contactDir)
            let phiDeg = atan2(localContactInGear.y, localContactInGear.x) * 180.0 / .pi
            let pitchDeg = 360.0 / Double(max(4, gSpec.teeth))
            // Fractional tooth phase of gear at contact direction (0.5 = valley!)
            let gearPhase = (phiDeg / pitchDeg)
            let frac = (0.5 - gearPhase) - floor(0.5 - gearPhase)
            let phaseShiftAlongU = (frac > 0.5 ? frac - 1.0 : frac) * pitchMM

            // Keep rack mostly centered with ~60% stroke ready ahead
            let count = max(1, Int(floor(rackAnchor.lengthMM / max(1.0, pitchMM))))
            let centerShift = (count % 2 == 0) ? (pitchMM * 0.5) : 0.0
            let finalOrigin = desiredRackOriginOnNormal + newU * (phaseShiftAlongU + centerShift)
            proposed.position += (finalOrigin - rackAnchor.worldPoint)

            let delta = rigidDeltaMatrix(from: movingPart.node.transform, to: proposed)
            return AssembloSnapPreview(
                movingPartID: movingPart.partID,
                movingPartName: movingPart.node.name,
                targetPartID: targetPart.partID,
                targetPartName: targetPart.node.name,
                mateKind: .rackPinion,
                anchorA: anchorA,
                anchorB: anchorB,
                proposedTransform: proposed,
                deltaMatrix: delta,
                clearanceAxis: -newN,
                clearanceMM: clear,
                isFlipped: flipped,
                spinAngleDeg: 0,
                summary: "Rack ↔ Pinion: \(movingPart.node.name) → \(gearPart.node.name)",
                detail: String(format: "M%.1f pitch tangent · %.2f mm clearance · phase-locked", gSpec.moduleMM, clear)
            )
        } else {
            // Moving the Gear onto the stationary Rack!
            let rackN = simd_length(rackAnchor.worldNormal) > 1e-6 ? simd_normalize(rackAnchor.worldNormal) : SIMD3<Double>(0, 1, 0)
            let rackU = simd_length(rackAnchor.extraAxis) > 1e-6 ? simd_normalize(rackAnchor.extraAxis) : SIMD3<Double>(1, 0, 0)
            let desiredGearAxis = simd_normalize(simd_cross(rackU, rackN))

            let alignRot = simd_double4x4.rotationAligning(from: gAxis, to: flipped ? -desiredGearAxis : desiredGearAxis)
            var proposed = movingPart.node.transform.applyingWorldRotation(alignRot, around: gCenter)

            let pitchPoint = rackAnchor.worldPoint + rackN * (rackAnchor.radiusMM * 0.55)
            let newGearCenter = pitchPoint + rackN * (rp + clear)
            proposed.position = newGearCenter

            let delta = rigidDeltaMatrix(from: movingPart.node.transform, to: proposed)
            return AssembloSnapPreview(
                movingPartID: movingPart.partID,
                movingPartName: movingPart.node.name,
                targetPartID: targetPart.partID,
                targetPartName: targetPart.node.name,
                mateKind: .rackPinion,
                anchorA: anchorA,
                anchorB: anchorB,
                proposedTransform: proposed,
                deltaMatrix: delta,
                clearanceAxis: rackN,
                clearanceMM: clear,
                isFlipped: flipped,
                spinAngleDeg: 0,
                summary: "Pinion → Rack: \(movingPart.node.name) on \(targetPart.node.name)",
                detail: String(format: "M%.1f mesh · %.2f mm clearance", gSpec.moduleMM, clear)
            )
        }
    }

    // MARK: 3. Exact 3D Collision Auto-Clear Solver

    /// Checks exact 3D Manifold intersection between `movingPart` at `proposedTransform` and `targetPart`,
    /// and if colliding, binary-searches along `alongAxis` to find the minimum back-off achieving `0.00 mm³`!
    public static func autoClearCollision(
        movingPart: EvaluatedPart,
        proposedTransform: Transform3D,
        against targetPart: EvaluatedPart,
        alongAxis: SIMD3<Double>,
        safetyMarginMM: Double = 0.15
    ) -> (transform: Transform3D, backedOutMM: Double, finalVolumeMM3: Double) {
        let axis = simd_length(alongAxis) > 1e-6 ? simd_normalize(alongAxis) : SIMD3<Double>(0, 0, 1)

        func overlapAt(offsetMM: Double) -> Double {
            var t = proposedTransform
            t.position += axis * offsetMM
            let delta = rigidDeltaMatrix(from: movingPart.node.transform, to: t)
            let movedSolid = movingPart.solid.transformed(by: delta)
            let b1 = movedSolid.boundingBox
            let b2 = targetPart.solid.boundingBox
            let overlaps = b1.min.x <= b2.max.x && b1.max.x >= b2.min.x &&
                           b1.min.y <= b2.max.y && b1.max.y >= b2.min.y &&
                           b1.min.z <= b2.max.z && b1.max.z >= b2.min.z
            guard overlaps else { return 0.0 }
            let inter = movedSolid.intersecting(targetPart.solid)
            return inter.isEmpty ? 0.0 : inter.volume
        }

        let initialVol = overlapAt(offsetMM: 0.0)
        if initialVol <= 0.02 {
            return (proposedTransform, 0.0, 0.0)
        }

        // Bracket clear offset along +axis (or -axis if that clears faster)
        let probes: [Double] = [0.2, 0.5, 1.0, 2.0, 4.0, 8.0, 14.0, 24.0]
        var clearHi: Double? = nil
        var clearSign: Double = 1.0

        for d in probes {
            if overlapAt(offsetMM: d) <= 0.02 {
                clearHi = d
                clearSign = 1.0
                break
            }
        }
        if clearHi == nil {
            for d in probes {
                if overlapAt(offsetMM: -d) <= 0.02 {
                    clearHi = d
                    clearSign = -1.0
                    break
                }
            }
        }

        guard var hi = clearHi else {
            return (proposedTransform, 0.0, initialVol)
        }

        var lo = 0.0
        for _ in 0..<8 {
            let mid = (lo + hi) * 0.5
            if overlapAt(offsetMM: clearSign * mid) <= 0.02 {
                hi = mid
            } else {
                lo = mid
            }
        }

        let finalOffset = clearSign * (hi + safetyMarginMM)
        var cleared = proposedTransform
        cleared.position += axis * finalOffset
        let finalVol = overlapAt(offsetMM: finalOffset)
        return (cleared, abs(finalOffset), finalVol)
    }

    // MARK: 4. Magic Auto-Assemble ("1-Click Snap All Compatible Parts!")

    /// Scans the scene for un-mated compatible part pairs (gears of same module, gear racks + pinions,
    /// shafts/pegs matching open holes or gear bores) and computes ready-to-apply snap transforms!
    public static func discoverMagicAssemblies(
        in evaluatedParts: [EvaluatedPart],
        clearanceMM: Double = 0.22
    ) -> [AssembloMagicSuggestion] {
        guard evaluatedParts.count >= 2 else { return [] }
        var suggestions: [AssembloMagicSuggestion] = []
        var alreadyMoved: Set<UUID> = []

        let anchorMap: [UUID: [AssembloAnchor]] = Dictionary(
            uniqueKeysWithValues: evaluatedParts.map { ($0.partID, extractAnchors(for: $0)) }
        )

        // 1. Un-meshed Gears of the same module -> Mesh them tooth-for-tooth!
        let gearParts = evaluatedParts.filter {
            if case .gear = $0.node.content { return true }
            return false
        }
        if gearParts.count >= 2 {
            let anchorGear = gearParts[0]
            for idx in 1..<gearParts.count {
                let candidate = gearParts[idx]
                guard case .gear(let specA) = candidate.node.content,
                      case .gear(let specB) = anchorGear.node.content,
                      abs(specA.moduleMM - specB.moduleMM) < 0.2 else { continue }

                let dist = simd_length(candidate.node.transform.position - anchorGear.node.transform.position)
                let expected = 0.5 * specA.moduleMM * Double(specA.teeth + specB.teeth) + 0.2
                // Already meshed or coaxially stacked? Skip!
                if abs(dist - expected) <= 1.2 || dist < 1.5 { continue }

                if let aA = anchorMap[candidate.partID]?.first(where: { $0.kind == .gearPitch }),
                   let aB = anchorMap[anchorGear.partID]?.first(where: { $0.kind == .gearPitch }) {
                    let prev = computeSmartMate(
                        movingPart: candidate,
                        anchorA: aA,
                        targetPart: anchorGear,
                        anchorB: aB,
                        clearanceMM: clearanceMM,
                        forcedKind: .gearMesh
                    )
                    alreadyMoved.insert(candidate.partID)
                    suggestions.append(AssembloMagicSuggestion(
                        id: "magic_gear_\(candidate.partID.uuidString)",
                        movingPartID: candidate.partID,
                        movingPartName: candidate.node.name,
                        targetPartID: anchorGear.partID,
                        targetPartName: anchorGear.node.name,
                        mateKind: .gearMesh,
                        proposedTransform: prev.proposedTransform,
                        title: "Mesh \(candidate.node.name) ↔ \(anchorGear.node.name)",
                        detail: prev.detail
                    ))
                }
            }
        }

        // 2. Un-meshed Sweet Teeth Gear Racks ↔ matching-module Gears!
        for ev in evaluatedParts where !alreadyMoved.contains(ev.partID) {
            guard let rackAnchor = anchorMap[ev.partID]?.first(where: { $0.kind == .rackStrip }) else { continue }
            for gPart in gearParts where gPart.partID != ev.partID {
                guard case .gear(let gSpec) = gPart.node.content,
                      abs(gSpec.moduleMM - rackAnchor.moduleMM) < 0.25,
                      let gAnchor = anchorMap[gPart.partID]?.first(where: { $0.kind == .gearPitch }) else { continue }

                let pitchPt = rackAnchor.worldPoint + rackAnchor.worldNormal * (rackAnchor.radiusMM * 0.55)
                let dist = simd_length(gPart.node.transform.position - pitchPt)
                let rp = 0.5 * gSpec.moduleMM * Double(gSpec.teeth)
                if abs(dist - rp) <= 2.2 { break } // Already meshed!

                let prev = computeSmartMate(
                    movingPart: ev,
                    anchorA: rackAnchor,
                    targetPart: gPart,
                    anchorB: gAnchor,
                    clearanceMM: clearanceMM,
                    forcedKind: .rackPinion
                )
                alreadyMoved.insert(ev.partID)
                suggestions.append(AssembloMagicSuggestion(
                    id: "magic_rack_\(ev.partID.uuidString)",
                    movingPartID: ev.partID,
                    movingPartName: ev.node.name,
                    targetPartID: gPart.partID,
                    targetPartName: gPart.node.name,
                    mateKind: .rackPinion,
                    proposedTransform: prev.proposedTransform,
                    title: "Mesh \(ev.node.name) → \(gPart.node.name)",
                    detail: prev.detail
                ))
                break
            }
        }

        // 3. Un-inserted Shafts / Bolts / Hex Keys ↔ Matching Holes or Gear Bores!
        var usedHoles: Set<String> = []
        for ev in evaluatedParts where !alreadyMoved.contains(ev.partID) {
            guard let shaft = anchorMap[ev.partID]?.first(where: { $0.kind == .shaftAxis }) else { continue }
            let shaftD = shaft.radiusMM * 2.0

            var bestTarget: (part: EvaluatedPart, hole: AssembloAnchor, fitErr: Double)? = nil
            for host in evaluatedParts where host.partID != ev.partID {
                for h in (anchorMap[host.partID] ?? []) where (h.kind == .hole || h.kind == .gearBore) && !usedHoles.contains(h.id) {
                    if shaft.isHex != h.isHex && h.kind == .gearBore { continue }
                    let holeD = h.radiusMM * 2.0
                    let gapD = holeD - shaftD
                    // Clean physical fit window: shaft is 0.05..1.2 mm smaller than hole (or exact nominal threaded match)
                    guard gapD >= -0.05 && gapD <= 1.25 else { continue }
                    // Skip if already coaxially inserted!
                    let delta = shaft.worldPoint - h.worldPoint
                    let radErr = simd_length(delta - h.worldNormal * simd_dot(delta, h.worldNormal))
                    if radErr <= 1.2 && simd_length(delta) <= max(shaft.lengthMM, h.depthMM) + 2.0 { continue }

                    let err = abs(gapD - 0.35)
                    if bestTarget == nil || err < bestTarget!.fitErr {
                        bestTarget = (host, h, err)
                    }
                }
            }

            if let match = bestTarget {
                let prev = computeSmartMate(
                    movingPart: ev,
                    anchorA: shaft,
                    targetPart: match.part,
                    anchorB: match.hole,
                    clearanceMM: clearanceMM,
                    forcedKind: .coaxialInsert
                )
                alreadyMoved.insert(ev.partID)
                usedHoles.insert(match.hole.id)
                suggestions.append(AssembloMagicSuggestion(
                    id: "magic_insert_\(ev.partID.uuidString)",
                    movingPartID: ev.partID,
                    movingPartName: ev.node.name,
                    targetPartID: match.part.partID,
                    targetPartName: match.part.node.name,
                    mateKind: .coaxialInsert,
                    proposedTransform: prev.proposedTransform,
                    title: "Insert \(ev.node.name) into \(match.part.node.name)",
                    detail: prev.detail
                ))
            }
        }

        return suggestions
    }

    // MARK: 5. Physical 3D-Printable Seam Connectors (Alignment Pins, Hex Key, Magnet Pockets!)

    /// Detects an adjacent/touching partner part across the hovered face and computes live 3D positions
    /// for built-in alignment dowel pins + sockets, anti-rotation hex key, or twin neodymium magnet pockets!
    public static func detectSeamConnectorPreview(
        hit: FacePick,
        parts: [EvaluatedPart],
        spec: AssembloConnectorSpec
    ) -> AssembloConnectorPreview? {
        guard let partA = parts.first(where: { $0.partID == hit.partID }),
              !partA.boundingBox.isEmpty else { return nil }

        let nHit = simd_length(hit.worldNormal) > 1e-6 ? simd_normalize(hit.worldNormal) : SIMD3<Double>(0, 0, 1)

        // Find the closest partner part B near `hit.worldPoint` (either directly across the clicked face OR sharing an adjacent seam!)
        var bestPartner: (part: EvaluatedPart, seamCenter: SIMD3<Double>, seamNormal: SIMD3<Double>, spanAxis: SIMD3<Double>, spanLen: Double, score: Double)? = nil

        for partB in parts where partB.partID != partA.partID && !partB.boundingBox.isEmpty {
            let a = partA.boundingBox
            let b = partB.boundingBox

            // Test all 6 cardinal seam directions between A and B!
            let axisChecks: [(normal: SIMD3<Double>, gap: Double, overlapMin: SIMD2<Double>, overlapMax: SIMD2<Double>, uAxis: SIMD3<Double>, vAxis: SIMD3<Double>, seamCoord: Double)] = [
                (SIMD3(1, 0, 0),  b.min.x - a.max.x, SIMD2(max(a.min.y, b.min.y), max(a.min.z, b.min.z)), SIMD2(min(a.max.y, b.max.y), min(a.max.z, b.max.z)), SIMD3(0, 1, 0), SIMD3(0, 0, 1), (a.max.x + b.min.x) * 0.5),
                (SIMD3(-1, 0, 0), a.min.x - b.max.x, SIMD2(max(a.min.y, b.min.y), max(a.min.z, b.min.z)), SIMD2(min(a.max.y, b.max.y), min(a.max.z, b.max.z)), SIMD3(0, 1, 0), SIMD3(0, 0, 1), (a.min.x + b.max.x) * 0.5),
                (SIMD3(0, 1, 0),  b.min.y - a.max.y, SIMD2(max(a.min.x, b.min.x), max(a.min.z, b.min.z)), SIMD2(min(a.max.x, b.max.x), min(a.max.z, b.max.z)), SIMD3(1, 0, 0), SIMD3(0, 0, 1), (a.max.y + b.min.y) * 0.5),
                (SIMD3(0, -1, 0), a.min.y - b.max.y, SIMD2(max(a.min.x, b.min.x), max(a.min.z, b.min.z)), SIMD2(min(a.max.x, b.max.x), min(a.max.z, b.max.z)), SIMD3(1, 0, 0), SIMD3(0, 0, 1), (a.min.y + b.max.y) * 0.5),
                (SIMD3(0, 0, 1),  b.min.z - a.max.z, SIMD2(max(a.min.x, b.min.x), max(a.min.y, b.min.y)), SIMD2(min(a.max.x, b.max.x), min(a.max.y, b.max.y)), SIMD3(1, 0, 0), SIMD3(0, 1, 0), (a.max.z + b.min.z) * 0.5),
                (SIMD3(0, 0, -1), a.min.z - b.max.z, SIMD2(max(a.min.x, b.min.x), max(a.min.y, b.min.y)), SIMD2(min(a.max.x, b.max.x), min(a.max.y, b.max.y)), SIMD3(1, 0, 0), SIMD3(0, 1, 0), (a.min.z + b.max.z) * 0.5)
            ]

            for chk in axisChecks {
                // Parts must be touching or within 5 mm across the seam, with real overlapping cross-section!
                guard chk.gap >= -1.2 && chk.gap <= 5.0 else { continue }
                let spanU = chk.overlapMax.x - chk.overlapMin.x
                let spanV = chk.overlapMax.y - chk.overlapMin.y
                guard spanU >= max(4.0, spec.diameterMM + 1.5),
                      spanV >= max(4.0, spec.diameterMM + 1.5) else { continue }

                let midU = (chk.overlapMin.x + chk.overlapMax.x) * 0.5
                let midV = (chk.overlapMin.y + chk.overlapMax.y) * 0.5
                let seamCenter: SIMD3<Double>
                if abs(chk.normal.x) > 0.5 {
                    seamCenter = SIMD3<Double>(chk.seamCoord, midU, midV)
                } else if abs(chk.normal.y) > 0.5 {
                    seamCenter = SIMD3<Double>(midU, chk.seamCoord, midV)
                } else {
                    seamCenter = SIMD3<Double>(midU, midV, chk.seamCoord)
                }

                let dHit = simd_length(hit.worldPoint - seamCenter)
                let chooseU = spanU >= spanV
                let chosenSpanAxis = chooseU ? chk.uAxis : chk.vAxis
                let chosenSpanLen = chooseU ? spanU : spanV
                let score = dHit + abs(chk.gap) * 2.0
                if bestPartner == nil || score < bestPartner!.score {
                    bestPartner = (partB, seamCenter, chk.normal, chosenSpanAxis, chosenSpanLen, score)
                }
            }
        }

        guard let match = bestPartner else {
            // Also allow hovering a single standalone part face with Magnet Pockets or Single Peg?
            // Wait — if two parts are separated slightly, check closest part along nHit!
            let _ = nHit
            return nil
        }

        let points: [SIMD3<Double>]
        switch spec.kind {
        case .alignmentPins, .magnetPockets:
            let halfOffset = min(match.spanLen * 0.30, max(spec.diameterMM * 1.15, match.spanLen * 0.25))
            if match.spanLen >= spec.diameterMM * 3.0 {
                points = [
                    match.seamCenter - match.spanAxis * halfOffset,
                    match.seamCenter + match.spanAxis * halfOffset
                ]
            } else {
                points = [match.seamCenter]
            }
        case .singlePeg, .hexKey:
            points = [match.seamCenter]
        }

        let countText = points.count == 2 ? "2× " : ""
        let detail = "\(countText)\(spec.kind.displayName) (Ø\(String(format: "%.1f", spec.diameterMM)) × \(String(format: "%.1f", spec.lengthMM)) mm · +\(String(format: "%.2f", spec.clearanceMM)) mm fit) between \(partA.node.name) & \(match.part.node.name)"
        return AssembloConnectorPreview(
            partAID: partA.partID,
            partAName: partA.node.name,
            partBID: match.part.partID,
            partBName: match.part.node.name,
            seamCenter: match.seamCenter,
            seamNormal: match.seamNormal,
            spanAxis: match.spanAxis,
            points: points,
            spec: spec,
            detail: detail
        )
    }

    /// Applies a physical 3D-printable connector across `partA` and `partB` non-destructively:
    /// - `.alignmentPins` / `.singlePeg` / `.hexKey`: adds chamfered solid peg(s) protruding from Part A
    ///   (welded cleanly inside Part A by 1.5 mm) + matching blind clearance socket hole(s) in Part B!
    /// - `.magnetPockets`: punches matching blind cylindrical neodymium magnet pockets into BOTH Part A and Part B!
    @discardableResult
    public static func applyConnector(
        preview: AssembloConnectorPreview,
        parts: inout [PartNode],
        evaluatedParts: [EvaluatedPart]
    ) -> String {
        guard let idxA = parts.firstIndex(where: { $0.id == preview.partAID }),
              let idxB = parts.firstIndex(where: { $0.id == preview.partBID }),
              let evalA = evaluatedParts.first(where: { $0.partID == preview.partAID }),
              let evalB = evaluatedParts.first(where: { $0.partID == preview.partBID }) else {
            return "Could not find both connector parts."
        }

        let n = simd_normalize(preview.seamNormal) // points from A → B
        let spec = preview.spec
        let dia = max(2.0, spec.diameterMM)
        let len = max(1.5, spec.lengthMM)
        let clear = max(0.10, spec.clearanceMM)

        // Compute exact surface coordinates on Part A's seam face and Part B's seam face
        let facePlaneA = faceCoordinate(of: evalA.boundingBox, along: n)
        let facePlaneB = faceCoordinate(of: evalB.boundingBox, along: -n)
        let signedAxis: Double
        if abs(n.x) > 0.5 { signedAxis = n.x > 0 ? 1.0 : -1.0 }
        else if abs(n.y) > 0.5 { signedAxis = n.y > 0 ? 1.0 : -1.0 }
        else { signedAxis = n.z > 0 ? 1.0 : -1.0 }
        let seamGap = max(0.0, (facePlaneB - facePlaneA) * signedAxis)

        if spec.kind == .magnetPockets {
            // Punch matching blind cylindrical pockets on BOTH Part A (facing +n) and Part B (facing -n)!
            let pocketDia = dia + clear
            let pocketDepth = len + 0.15
            for (i, pt) in preview.points.enumerated() {
                let ptOnA = projectPoint(pt, ontoAxis: n, coord: facePlaneA)
                let ptOnB = projectPoint(pt, ontoAxis: n, coord: facePlaneB)
                let localA = evalA.node.transform.inverseMatrix.transformPoint(ptOnA)
                let localNormalA = simd_normalize(evalA.node.transform.rotationMatrix.transpose.transformDirection(n))
                let localB = evalB.node.transform.inverseMatrix.transformPoint(ptOnB)
                let localNormalB = simd_normalize(evalB.node.transform.rotationMatrix.transpose.transformDirection(-n))

                parts[idxA].holes.append(HoleSpec(
                    name: "Magnet Pocket \(i + 1)",
                    shape: .circle,
                    diameter: pocketDia,
                    isThrough: false,
                    depth: pocketDepth,
                    surfacePoint: localA,
                    surfaceNormal: localNormalA
                ))
                parts[idxB].holes.append(HoleSpec(
                    name: "Magnet Pocket \(i + 1)",
                    shape: .circle,
                    diameter: pocketDia,
                    isThrough: false,
                    depth: pocketDepth,
                    surfacePoint: localB,
                    surfaceNormal: localNormalB
                ))
            }
            return "Added \(preview.points.count)× Magnet Pockets (Ø\(String(format: "%.1f", pocketDia)) × \(String(format: "%.1f", pocketDepth)) mm) to \(preview.partAName) & \(preview.partBName)"
        }

        // Peg / Alignment Pins / Hex Key:
        // 1. Weld chamfered solid peg(s) onto Part A protruding `len` mm into Part B!
        let rootAnchorEmbed = 1.6
        let totalPegLen = rootAnchorEmbed + seamGap + len
        let alignPegRot = simd_double4x4.aligningPositiveZ(to: n)
        let pegEuler = Transform3D.eulerXYZDegrees(from: alignPegRot)
        let primKind: ShapeKind = (spec.kind == .hexKey) ? .hexPrism : .cylinder
        let holeShape: HoleShape = (spec.kind == .hexKey) ? .hex : .circle

        var pegNodes: [PartNode] = []
        for (i, pt) in preview.points.enumerated() {
            let ptOnA = projectPoint(pt, ontoAxis: n, coord: facePlaneA)
            let pegCenterWorld = ptOnA + n * ((seamGap + len - rootAnchorEmbed) * 0.5)
            let pSpec = PrimitiveSpec(kind: primKind, height: totalPegLen, diameter: dia)
            var peg = PartNode(
                name: "\(spec.kind.displayName) \(i + 1)",
                color: parts[idxA].color,
                transform: Transform3D(position: pegCenterWorld, rotationDeg: pegEuler),
                content: .primitive(pSpec)
            )
            // 45° lead-in chamfer on the protruding tip for effortless print snap-in!
            peg.bevel = EdgeBevelSpec(
                sizeMM: min(0.75, dia * 0.16),
                applyTop: true,
                applyBottom: false
            )
            pegNodes.append(peg)
        }

        // Merge peg(s) seamlessly into Part A (preserving Part A's ID, name, color & transform!)
        let originalA = parts[idxA]
        let invA = originalA.transform.inverseMatrix
        let rotInvA = originalA.transform.rotationMatrix.transpose
        var localPegChildren: [PartNode] = []
        for var p in pegNodes {
            let localPos = invA.transformPoint(p.transform.position)
            let localRot = rotInvA * p.transform.rotationMatrix
            p.transform = Transform3D(
                position: localPos,
                rotationDeg: Transform3D.eulerXYZDegrees(from: localRot),
                scale: SIMD3<Double>(
                    1.0 / max(0.05, originalA.transform.scale.x),
                    1.0 / max(0.05, originalA.transform.scale.y),
                    1.0 / max(0.05, originalA.transform.scale.z)
                )
            )
            localPegChildren.append(p)
        }

        // Wrap Part A's inner geometry + local pegs into a clean boolean union at Part A's existing transform
        var baseInnerA = originalA
        baseInnerA.id = UUID()
        baseInnerA.transform = .identity
        parts[idxA] = PartNode(
            id: originalA.id,
            name: originalA.name,
            color: originalA.color,
            transform: originalA.transform,
            content: .boolean(op: .union, children: [baseInnerA] + localPegChildren),
            isVisible: originalA.isVisible
        )

        // 2. Punch matching blind clearance socket hole(s) into Part B!
        let socketDia = dia + clear * 2.0
        let socketDepth = len + 0.65
        for (i, pt) in preview.points.enumerated() {
            let ptOnB = projectPoint(pt, ontoAxis: n, coord: facePlaneB)
            let localB = evalB.node.transform.inverseMatrix.transformPoint(ptOnB)
            let localNormalB = simd_normalize(evalB.node.transform.rotationMatrix.transpose.transformDirection(-n))
            // For hex socket, match peg's hex orientation!
            parts[idxB].holes.append(HoleSpec(
                name: "\(spec.kind.displayName) Socket \(i + 1)",
                shape: holeShape,
                diameter: socketDia,
                isThrough: false,
                depth: socketDepth,
                surfacePoint: localB,
                surfaceNormal: localNormalB
            ))
        }

        return "Added \(preview.points.count)× \(spec.kind.displayName) (Ø\(String(format: "%.1f", dia)) mm peg + Ø\(String(format: "%.1f", socketDia)) mm socket) connecting \(preview.partAName) ↔ \(preview.partBName)"
    }

    private static func faceCoordinate(of bbox: BoundingBox3D, along normal: SIMD3<Double>) -> Double {
        if abs(normal.x) > 0.5 { return normal.x > 0 ? bbox.max.x : bbox.min.x }
        if abs(normal.y) > 0.5 { return normal.y > 0 ? bbox.max.y : bbox.min.y }
        return normal.z > 0 ? bbox.max.z : bbox.min.z
    }

    private static func projectPoint(_ pt: SIMD3<Double>, ontoAxis normal: SIMD3<Double>, coord: Double) -> SIMD3<Double> {
        var out = pt
        if abs(normal.x) > 0.5 { out.x = coord }
        else if abs(normal.y) > 0.5 { out.y = coord }
        else { out.z = coord }
        return out
    }
}
