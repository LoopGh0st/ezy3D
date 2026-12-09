import Foundation
import simd

public enum BoltHeadStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case hex
    case round
    case square

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none:   return "No Head"
        case .hex:    return "Hex"
        case .round:  return "Round"
        case .square: return "Square"
        }
    }

    public var symbolName: String {
        switch self {
        case .none:   return "minus.circle"
        case .hex:    return "hexagon.fill"
        case .round:  return "circle.fill"
        case .square: return "square.fill"
        }
    }
}

public enum NutStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case hex
    case flange
    case wing
    case round

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .hex:    return "Hex"
        case .flange: return "Flange"
        case .wing:   return "Wing"
        case .round:  return "Round"
        }
    }

    public var symbolName: String {
        switch self {
        case .hex:    return "hexagon.fill"
        case .flange: return "circle.circle.fill"
        case .wing:   return "capsule.fill"
        case .round:  return "circle.fill"
        }
    }
}

public struct BoltBuildOptions: Equatable, Sendable {
    public var headStyle: BoltHeadStyle
    public var headDiameterMM: Double
    public var headHeightMM: Double
    public var shaftLengthMM: Double
    public var clearanceMM: Double
    public var includeNut: Bool
    public var nutStyle: NutStyle
    public var nutDiameterMM: Double
    public var nutHeightMM: Double
    public var customThreadPitchMM: Double

    public init(
        headStyle: BoltHeadStyle = .hex,
        headDiameterMM: Double = 24.0,
        headHeightMM: Double = 7.0,
        shaftLengthMM: Double = 20.0,
        clearanceMM: Double = 0.2,
        includeNut: Bool = false,
        nutStyle: NutStyle = .hex,
        nutDiameterMM: Double = 24.0,
        nutHeightMM: Double = 7.0,
        customThreadPitchMM: Double = 2.0
    ) {
        self.headStyle = headStyle
        self.headDiameterMM = headDiameterMM
        self.headHeightMM = headHeightMM
        self.shaftLengthMM = shaftLengthMM
        self.clearanceMM = clearanceMM
        self.includeNut = includeNut
        self.nutStyle = nutStyle
        self.nutDiameterMM = nutDiameterMM
        self.nutHeightMM = nutHeightMM
        self.customThreadPitchMM = customThreadPitchMM
    }

    /// Print-friendly default thread pitch scaled sensibly to the bolt's nominal diameter.
    public static func recommendedThreadPitch(forDiameter diameterMM: Double) -> Double {
        if diameterMM <= 6.5 { return 1.25 }
        if diameterMM <= 10.5 { return 1.5 }
        if diameterMM <= 16.5 { return 2.0 }
        return 2.5
    }

    /// Recommended extra bolt length beyond the host part(s) so the locking nut threads fully on + 2 mm tip.
    public var recommendedNutExtensionMM: Double {
        ((max(3.5, nutHeightMM) + 2.0) * 10.0).rounded() / 10.0
    }

    public static func defaults(
        for holePreview: EvaluatedHolePreview,
        hostEvaluatedPart: EvaluatedPart,
        allEvaluatedParts: [EvaluatedPart] = [],
        clearanceMM: Double = 0.2
    ) -> BoltBuildOptions {
        let hole = holePreview.spec
        let spanInfo = MultiObjectHoleOperations.combinedSpanForLinkedHole(
            holePreview: holePreview,
            hostEvaluatedPart: hostEvaluatedPart,
            allEvaluatedParts: allEvaluatedParts.isEmpty ? [hostEvaluatedPart] : allEvaluatedParts
        )
        let baseLen = hole.isThrough ? max(4.0, spanInfo.totalThicknessMM) : max(3.0, hole.depth)
        let majorRef = max(hole.diameter, hole.shape == .slot ? hole.secondarySize : hole.diameter)
        let headDia = ((majorRef * 1.55) * 2.0).rounded() / 2.0
        let headH = max(4.0, ((majorRef * 0.42) * 2.0).rounded() / 2.0)
        let nutDia = max(majorRef + 4.5, ((majorRef * 1.60) * 2.0).rounded() / 2.0)
        let nutH = max(5.0, ((majorRef * 0.65) * 2.0).rounded() / 2.0)
        let defaultPitch = hole.isThreaded ? hole.threadPitch : recommendedThreadPitch(forDiameter: hole.diameter)
        return BoltBuildOptions(
            headStyle: (hole.shape == .circle && hole.isThreaded) ? .hex : .none,
            headDiameterMM: max(majorRef + 3.0, headDia),
            headHeightMM: headH,
            shaftLengthMM: (baseLen * 10.0).rounded() / 10.0,
            clearanceMM: clearanceMM,
            includeNut: false,
            nutStyle: .hex,
            nutDiameterMM: nutDia,
            nutHeightMM: nutH,
            customThreadPitchMM: defaultPitch
        )
    }
}

public enum BoltBuilder {
    public static let headNodeTag = "Bolt Head"
    public static let shaftNodeTag = "Bolt Shaft"

    /// Creates a ready-to-print matching Bolt or Peg (optionally with a Hex, Round, or Square head
    /// resting head-down on Z = 0 for support-free 3D printing, and custom shaft length).
    /// When `options.includeNut == true` on a round hole, automatically threads the bolt shaft so the
    /// locking nut screws securely onto the protruding back end!
    public static func createMatchingPart(
        for holePreview: EvaluatedHolePreview,
        hostEvaluatedPart: EvaluatedPart,
        options: BoltBuildOptions,
        color: PartColor,
        spawnXY: SIMD2<Double>
    ) -> PartNode {
        let hole = holePreview.spec
        let clear = max(0.0, options.clearanceMM)
        let minDim = 0.6
        let hDia = max(minDim, hole.diameter - clear)
        let hSec = max(minDim, hole.secondarySize - clear)
        let slotLong = max(hDia, max(hole.diameter, hole.secondarySize) - clear)
        let shaftLen = max(1.0, options.shaftLengthMM)
        let isThreadedBolt = (hole.shape == .circle && (hole.isThreaded || options.includeNut))
        let effectivePitch = hole.isThreaded ? hole.threadPitch : max(0.5, options.customThreadPitchMM)
        let effectiveLeftHanded = hole.isThreaded ? hole.threadLeftHanded : false

        // 1. Build the matching shaft primitive (centered at its own local origin)
        var shaftSpec: PrimitiveSpec
        switch hole.shape {
        case .circle:
            shaftSpec = PrimitiveSpec(
                kind: .cylinder,
                width: hDia,
                depth: hDia,
                height: shaftLen,
                diameter: hDia
            )
        case .square:
            shaftSpec = PrimitiveSpec(
                kind: .box,
                width: hDia,
                depth: hSec,
                height: shaftLen
            )
        case .slot:
            shaftSpec = PrimitiveSpec(
                kind: .roundedBox,
                width: slotLong,
                depth: hDia,
                height: shaftLen,
                cornerRadius: hDia * 0.49
            )
        case .hex:
            shaftSpec = PrimitiveSpec(
                kind: .hexPrism,
                width: hDia,
                depth: hDia,
                height: shaftLen,
                diameter: hDia
            )
        }

        let shaftThread: ThreadSpec? = isThreadedBolt
            ? ThreadSpec.standard(pitch: effectivePitch, leftHanded: effectiveLeftHanded)
            : nil

        let baseLabel = isThreadedBolt
            ? "Bolt (\(hole.measurementLabel))"
            : "Peg (\(hole.measurementLabel))"

        // Headless stud / dowel -> single editable primitive resting on Z = 0
        if options.headStyle == .none {
            return PartNode(
                name: baseLabel,
                color: color,
                transform: Transform3D(position: SIMD3<Double>(spawnXY.x, spawnXY.y, shaftLen * 0.5)),
                content: .primitive(shaftSpec),
                thread: shaftThread
            )
        }

        // Headed Bolt / Peg -> oriented head-down on Z = 0 so it prints cleanly with ZERO supports!
        let headH = max(1.5, options.headHeightMM)
        let headDia = max(hDia + 2.0, options.headDiameterMM)
        let weldOverlap = 0.25 // microscopic overlap so Manifold fuses head & shaft into 1 unbroken solid
        let totalH = headH + shaftLen

        let headSpec: PrimitiveSpec
        switch options.headStyle {
        case .hex:
            headSpec = PrimitiveSpec(kind: .hexPrism, width: headDia, depth: headDia, height: headH, diameter: headDia)
        case .round:
            headSpec = PrimitiveSpec(kind: .cylinder, width: headDia, depth: headDia, height: headH, diameter: headDia)
        case .square:
            headSpec = PrimitiveSpec(kind: .roundedBox, width: headDia, depth: headDia, height: headH, cornerRadius: min(2.0, headDia * 0.12))
        case .none:
            headSpec = PrimitiveSpec(kind: .cylinder, width: headDia, depth: headDia, height: headH, diameter: headDia)
        }

        // Local coordinates inside the union parent (parent origin is at center of total height):
        // Head spans [-totalH/2, -totalH/2 + headH]
        // Shaft spans [-totalH/2 + headH - weldOverlap, +totalH/2]
        let headLocalZ = -totalH * 0.5 + headH * 0.5
        let effectiveShaftH = shaftLen + weldOverlap
        shaftSpec.height = effectiveShaftH
        let shaftLocalZ = totalH * 0.5 - effectiveShaftH * 0.5

        let headNode = PartNode(
            name: headNodeTag,
            color: color,
            transform: Transform3D(position: SIMD3<Double>(0, 0, headLocalZ)),
            content: .primitive(headSpec)
        )
        let shaftNode = PartNode(
            name: shaftNodeTag,
            color: color,
            transform: Transform3D(position: SIMD3<Double>(0, 0, shaftLocalZ)),
            content: .primitive(shaftSpec),
            thread: shaftThread
        )

        return PartNode(
            name: "\(options.headStyle.displayName) \(baseLabel)",
            color: color,
            transform: Transform3D(position: SIMD3<Double>(spawnXY.x, spawnXY.y, totalH * 0.5)),
            content: .boolean(op: .union, children: [headNode, shaftNode])
        )
    }

    /// Creates a print-ready, internally threaded matching Locking Nut (Hex, Flange, Wing, or Round)
    /// resting flat on `Z = 0` (zero supports!) that threads cleanly onto the bolt built with `options`.
    public static func createMatchingNut(
        for holePreview: EvaluatedHolePreview,
        options: BoltBuildOptions,
        color: PartColor,
        spawnXY: SIMD2<Double>
    ) -> PartNode {
        let hole = holePreview.spec
        let clear = max(0.0, options.clearanceMM)
        let boltMajorDia = max(0.6, hole.diameter - clear)
        let pitch = hole.isThreaded ? hole.threadPitch : max(0.5, options.customThreadPitchMM)
        let leftHanded = hole.isThreaded ? hole.threadLeftHanded : false
        return createMatchingNut(
            boltMajorDiameterMM: boltMajorDia,
            pitchMM: pitch,
            leftHanded: leftHanded,
            clearanceMM: clear,
            style: options.nutStyle,
            outerDiameterMM: options.nutDiameterMM,
            heightMM: options.nutHeightMM,
            color: color,
            spawnXY: spawnXY
        )
    }

    /// Creates a print-ready, internally threaded matching Locking Nut for any external bolt diameter & pitch.
    public static func createMatchingNut(
        boltMajorDiameterMM: Double,
        pitchMM: Double,
        leftHanded: Bool = false,
        clearanceMM: Double = 0.2,
        style: NutStyle = .hex,
        outerDiameterMM: Double? = nil,
        heightMM: Double? = nil,
        color: PartColor,
        spawnXY: SIMD2<Double>
    ) -> PartNode {
        let clear = max(0.0, clearanceMM)
        let pitch = max(0.5, pitchMM)
        // Internal threaded hole adds +0.3 mm FDM print clearance on top of `diameter` in GeometryEvaluator,
        // so `boltMajorDiameterMM + clear` matches the exact silky-smooth clearance of a threaded hole!
        let boreNominalDia = max(1.0, boltMajorDiameterMM + clear)
        let defaultH = max(5.0, ((boreNominalDia * 0.65) * 2.0).rounded() / 2.0)
        let nutH = max(3.5, heightMM ?? defaultH)
        let minOuter = boreNominalDia + 4.0
        let defaultOuter = max(minOuter, ((boreNominalDia * 1.60) * 2.0).rounded() / 2.0)
        let outerDia = max(minOuter, outerDiameterMM ?? defaultOuter)

        let threadedBore = HoleSpec(
            name: "Nut Thread",
            shape: .circle,
            diameter: boreNominalDia,
            isThrough: true,
            surfacePoint: SIMD3<Double>(0, 0, nutH * 0.5),
            surfaceNormal: SIMD3<Double>(0, 0, 1),
            isThreaded: true,
            threadPitch: pitch,
            threadLeftHanded: leftHanded
        )

        let pitchTag = String(format: "Ø%.1f P%.1f", boreNominalDia, pitch)
        let nutName = "\(style.displayName) Nut (\(pitchTag))"
        let nutTransform = Transform3D(position: SIMD3<Double>(spawnXY.x, spawnXY.y, nutH * 0.5))

        switch style {
        case .hex:
            let spec = PrimitiveSpec(
                kind: .hexPrism,
                width: outerDia,
                depth: outerDia,
                height: nutH,
                diameter: outerDia
            )
            return PartNode(
                name: nutName,
                color: color,
                transform: nutTransform,
                content: .primitive(spec),
                holes: [threadedBore]
            )

        case .round:
            let spec = PrimitiveSpec(
                kind: .cylinder,
                width: outerDia,
                depth: outerDia,
                height: nutH,
                diameter: outerDia
            )
            return PartNode(
                name: nutName,
                color: color,
                transform: nutTransform,
                content: .primitive(spec),
                holes: [threadedBore]
            )

        case .flange:
            // Integrated wide washer base on Z = 0 + hex wrench body on top (zero supports!)
            let flangeH = max(1.8, min(3.2, ((nutH * 0.30) * 2.0).rounded() / 2.0))
            let flangeDia = max(outerDia + 3.5, ((outerDia * 1.32) * 2.0).rounded() / 2.0)
            let weldOverlap = 0.25
            let hexH = max(2.0, nutH - flangeH + weldOverlap)

            let flangeSpec = PrimitiveSpec(
                kind: .cylinder,
                width: flangeDia,
                depth: flangeDia,
                height: flangeH,
                diameter: flangeDia
            )
            let hexSpec = PrimitiveSpec(
                kind: .hexPrism,
                width: outerDia,
                depth: outerDia,
                height: hexH,
                diameter: outerDia
            )
            let flangeNode = PartNode(
                name: "Nut Flange",
                color: color,
                transform: Transform3D(position: SIMD3<Double>(0, 0, -nutH * 0.5 + flangeH * 0.5)),
                content: .primitive(flangeSpec)
            )
            let hexNode = PartNode(
                name: "Nut Hex",
                color: color,
                transform: Transform3D(position: SIMD3<Double>(0, 0, nutH * 0.5 - hexH * 0.5)),
                content: .primitive(hexSpec)
            )
            return PartNode(
                name: nutName,
                color: color,
                transform: nutTransform,
                content: .boolean(op: .union, children: [flangeNode, hexNode]),
                holes: [threadedBore]
            )

        case .wing:
            // Ergonomic finger-tightenable butterfly wings resting 100% flat on Z = 0 (zero supports!)
            let wingSpan = max(outerDia * 2.05, outerDia + 14.0)
            let wingThick = max(4.2, min(outerDia * 0.44, 9.5))
            let hubSpec = PrimitiveSpec(
                kind: .cylinder,
                width: outerDia,
                depth: outerDia,
                height: nutH,
                diameter: outerDia
            )
            let wingsSpec = PrimitiveSpec(
                kind: .roundedBox,
                width: wingSpan,
                depth: wingThick,
                height: nutH,
                cornerRadius: wingThick * 0.46
            )
            let hubNode = PartNode(
                name: "Nut Hub",
                color: color,
                transform: .identity,
                content: .primitive(hubSpec)
            )
            let wingsNode = PartNode(
                name: "Nut Wings",
                color: color,
                transform: .identity,
                content: .primitive(wingsSpec)
            )
            return PartNode(
                name: nutName,
                color: color,
                transform: nutTransform,
                content: .boolean(op: .union, children: [hubNode, wingsNode]),
                holes: [threadedBore]
            )
        }
    }

    /// Inspects either a headed Bolt created by `BoltBuilder` OR any standalone Screwified cylinder/rod
    /// and returns its external thread diameter, pitch, and handedness so a matching Nut can be spawned in 1 click!
    public static func inspectBoltThread(_ node: PartNode) -> (shaftDiameterMM: Double, pitchMM: Double, leftHanded: Bool)? {
        if case .boolean(.union, let children) = node.content,
           children.count == 2,
           children[0].name == headNodeTag,
           children[1].name == shaftNodeTag,
           case .primitive(let shaftSpec) = children[1].content,
           let thread = children[1].thread {
            let dia = max(shaftSpec.nominalSize.x, shaftSpec.nominalSize.y)
            return (shaftDiameterMM: dia, pitchMM: thread.pitch, leftHanded: thread.leftHanded)
        }
        if let thread = node.thread,
           case .primitive(let spec) = node.content {
            let dia = max(spec.nominalSize.x, spec.nominalSize.y)
            return (shaftDiameterMM: dia, pitchMM: thread.pitch, leftHanded: thread.leftHanded)
        }
        return nil
    }

    /// Detects a headed bolt/peg assembly created by `BoltBuilder` and returns its (head, shaft) heights.
    public static func inspectHeadedBolt(_ node: PartNode) -> (headHeight: Double, shaftLength: Double)? {
        guard case .boolean(.union, let children) = node.content,
              children.count == 2,
              children[0].name == headNodeTag,
              children[1].name == shaftNodeTag,
              case .primitive(let headSpec) = children[0].content,
              case .primitive(let shaftSpec) = children[1].content else {
            return nil
        }
        let weldOverlap = 0.25
        return (headHeight: headSpec.height, shaftLength: max(1.0, shaftSpec.height - weldOverlap))
    }

    /// Resizes ONLY the shaft length of a headed bolt/peg while keeping head height and exact thread pitch intact!
    /// Keeps the head resting at its exact Z bottom position on the bed (or anchored along the chosen end).
    public static func resizeHeadedBoltShaft(
        node: inout PartNode,
        newShaftLengthMM: Double,
        anchorTopInsteadOfHead: Bool = false
    ) -> Bool {
        guard case .boolean(.union, var children) = node.content,
              children.count == 2,
              children[0].name == headNodeTag,
              children[1].name == shaftNodeTag,
              case .primitive(let headSpec) = children[0].content,
              case .primitive(var shaftSpec) = children[1].content else {
            return false
        }

        let weldOverlap = 0.25
        let headH = headSpec.height
        let oldShaftLen = max(1.0, shaftSpec.height - weldOverlap)
        let newShaftLen = max(1.0, newShaftLengthMM)
        let oldTotalH = headH + oldShaftLen
        let newTotalH = headH + newShaftLen

        shaftSpec.height = newShaftLen + weldOverlap
        children[0].transform.position.z = -newTotalH * 0.5 + headH * 0.5
        children[1].transform.position.z = newTotalH * 0.5 - shaftSpec.height * 0.5
        children[1].content = .primitive(shaftSpec)
        node.content = .boolean(op: .union, children: children)

        // Shift parent along its local Z axis so the anchored end (head or tip) stays fixed in world space!
        let localZWorld = node.transform.rotationMatrix.transformDirection(SIMD3<Double>(0, 0, 1))
        let deltaH = newTotalH - oldTotalH
        let shiftSign: Double = anchorTopInsteadOfHead ? -0.5 : 0.5
        node.transform.position += localZWorld * (deltaH * shiftSign)
        return true
    }
}

public enum FitClearancePreset: Double, CaseIterable, Identifiable, Sendable {
    case exact = 0.0
    case tight = 0.1
    case snug = 0.2
    case loose = 0.4

    public var id: Double { rawValue }

    public var label: String {
        switch self {
        case .exact: return "Exact (0.0)"
        case .tight: return "Tight (−0.1)"
        case .snug:  return "Snug (−0.2)"
        case .loose: return "Loose (−0.4)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .exact: return "0.0"
        case .tight: return "−0.1"
        case .snug:  return "−0.2"
        case .loose: return "−0.4"
        }
    }
}

public struct FitHoleResult: Equatable, Sendable {
    public var fittedPartID: UUID
    public var targetDiameterOrWidthMM: Double
    public var targetSecondaryMM: Double
    public var targetHeightMM: Double
    public var clearanceMM: Double
}

public enum FitHoleOperations {
    /// Resizes `movingPartID` to fit cleanly inside `holePreview` (with optional 3D-printer clearance),
    /// optionally matching the hole's depth/thickness and inserting + aligning the object into the hole.
    @discardableResult
    public static func fitPartToHole(
        movingPartID: UUID,
        holePreview: EvaluatedHolePreview,
        hostEvaluatedPart: EvaluatedPart,
        movingEvaluatedPart: EvaluatedPart,
        allEvaluatedParts: [EvaluatedPart] = [],
        clearanceMM: Double = 0.2,
        matchDepth: Bool = true,
        insertIntoHole: Bool = true,
        in parts: inout [PartNode]
    ) -> FitHoleResult? {
        let spanInfo = MultiObjectHoleOperations.combinedSpanForLinkedHole(
            holePreview: holePreview,
            hostEvaluatedPart: hostEvaluatedPart,
            allEvaluatedParts: allEvaluatedParts.isEmpty ? [hostEvaluatedPart] : allEvaluatedParts
        )
        guard !spanInfo.hostPartIDs.contains(movingPartID) else { return nil }
        guard let idx = parts.firstIndex(where: { $0.id == movingPartID }) else { return nil }

        let hole = holePreview.spec
        let clear = max(0.0, clearanceMM)
        let nWorld = simd_length(holePreview.worldNormal) > 1e-6
            ? simd_normalize(holePreview.worldNormal)
            : SIMD3<Double>(0, 0, 1)

        // 1. Compute target hole depth (spans ALL linked objects for multi-object through-holes!)
        let hostThickness = spanInfo.totalThicknessMM
        let holeEffectiveDepth: Double = hole.isThrough
            ? max(1.0, hostThickness)
            : max(0.5, hole.depth)

        // 2. Compute safe target cross-section (targetX, targetY) & height based on hole shape and object kind
        var part = parts[idx]
        let (finalCrossA, finalCrossB, finalHeight) = resizePartForHole(
            part: &part,
            movingEvaluated: movingEvaluatedPart,
            hole: hole,
            clearance: clear,
            holeEffectiveDepth: holeEffectiveDepth,
            matchDepth: matchDepth
        )

        // 2b. If fitting into a Screwified (threaded) round hole, automatically Screwify the object to match!
        if hole.shape == .circle && hole.isThreaded {
            part.thread = ThreadSpec.standard(
                pitch: hole.threadPitch,
                leftHanded: hole.threadLeftHanded
            )
        }

        // 3. Optionally align orientation & insert cleanly into the hole (centered on combined multi-object span)!
        if insertIntoHole {
            let hostRot = hostEvaluatedPart.node.transform.rotationMatrix
            let localAlign = simd_double4x4.aligningPositiveZ(to: hole.surfaceNormal)
            let localTwist = simd_double4x4.rotationZ(hole.rotationDeg * .pi / 180.0)
            let targetRot = hostRot * localAlign * localTwist
            part.transform.rotationDeg = Transform3D.eulerXYZDegrees(from: targetRot)

            if hole.isThrough {
                part.transform.position = spanInfo.worldMidpoint
            } else if matchDepth {
                part.transform.position = holePreview.worldEntryPoint - nWorld * (finalHeight * 0.5)
            } else {
                part.transform.position = holePreview.worldEntryPoint + nWorld * (-holeEffectiveDepth + finalHeight * 0.5)
            }
        } else {
            if case .primitive = part.content {
                part.transform.position.z = finalHeight * 0.5
            }
        }

        parts[idx] = part

        return FitHoleResult(
            fittedPartID: movingPartID,
            targetDiameterOrWidthMM: finalCrossA,
            targetSecondaryMM: finalCrossB,
            targetHeightMM: finalHeight,
            clearanceMM: clear
        )
    }

    private static func resizePartForHole(
        part: inout PartNode,
        movingEvaluated: EvaluatedPart,
        hole: HoleSpec,
        clearance: Double,
        holeEffectiveDepth: Double,
        matchDepth: Bool
    ) -> (crossA: Double, crossB: Double, height: Double) {
        let minDim = 0.6

        // Safe inner clearances of the hole profile
        let hDia = max(minDim, hole.diameter - clearance)
        let hSec = max(minDim, hole.secondarySize - clearance)
        let slotLong = max(hDia, max(hole.diameter, hole.secondarySize) - clearance)

        switch part.content {
        case .primitive(var spec):
            let newHeight = matchDepth ? max(minDim, holeEffectiveDepth) : spec.nominalSize.z

            switch spec.kind {
            case .cylinder:
                let fitDia: Double
                switch hole.shape {
                case .circle: fitDia = hDia
                case .square: fitDia = min(hDia, hSec)
                case .slot:   fitDia = hDia
                case .hex:    fitDia = hDia // Inscribed circle in hex across-flats
                }
                spec.diameter = max(minDim, fitDia)
                spec.width = spec.diameter
                spec.depth = spec.diameter
                spec.height = newHeight
                part.content = .primitive(spec)
                return (spec.diameter, spec.diameter, spec.height)

            case .tube:
                let fitDia: Double
                switch hole.shape {
                case .circle: fitDia = hDia
                case .square: fitDia = min(hDia, hSec)
                case .slot:   fitDia = hDia
                case .hex:    fitDia = hDia
                }
                let ratio = fitDia / max(0.5, spec.diameter)
                spec.diameter = max(1.0, fitDia)
                spec.innerDiameter = min(max(0.3, spec.innerDiameter * ratio), spec.diameter - 0.5)
                spec.width = spec.diameter
                spec.depth = spec.diameter
                spec.height = newHeight
                part.content = .primitive(spec)
                return (spec.diameter, spec.diameter, spec.height)

            case .cone:
                let fitDia: Double
                switch hole.shape {
                case .circle: fitDia = hDia
                case .square: fitDia = min(hDia, hSec)
                case .slot:   fitDia = hDia
                case .hex:    fitDia = hDia
                }
                let ratio = fitDia / max(0.5, spec.diameter)
                spec.diameter = max(minDim, fitDia)
                spec.topDiameter = max(0.0, spec.topDiameter * ratio)
                spec.width = spec.diameter
                spec.depth = spec.diameter
                spec.height = newHeight
                part.content = .primitive(spec)
                return (spec.diameter, spec.diameter, spec.height)

            case .sphere:
                let fitDia: Double
                switch hole.shape {
                case .circle: fitDia = hDia
                case .square: fitDia = min(hDia, hSec)
                case .slot:   fitDia = hDia
                case .hex:    fitDia = hDia
                }
                spec.diameter = max(minDim, fitDia)
                spec.width = spec.diameter
                spec.depth = spec.diameter
                spec.height = spec.diameter
                part.content = .primitive(spec)
                return (spec.diameter, spec.diameter, spec.diameter)

            case .hexPrism:
                let fitAF: Double
                switch hole.shape {
                case .circle:
                    // If hole is threaded, external Screwify turns the shaft circular at majorDia = hDia,
                    // so size across-flats to hDia for full thread engagement; otherwise inscribe cleanly.
                    fitAF = hole.isThreaded ? hDia : (hDia * sqrt(3.0) * 0.5)
                case .hex:
                    fitAF = hDia
                case .square:
                    fitAF = min(hDia, hSec) * sqrt(3.0) * 0.5
                case .slot:
                    fitAF = hDia * sqrt(3.0) * 0.5
                }
                spec.diameter = max(minDim, fitAF)
                spec.width = spec.diameter
                spec.depth = spec.diameter
                spec.height = newHeight
                part.content = .primitive(spec)
                return (spec.diameter, spec.diameter, spec.height)

            case .box, .roundedBox, .wedge:
                let fitW: Double
                let fitD: Double
                switch hole.shape {
                case .circle:
                    // When threaded, external Screwify carves a round Ø hDia threaded bolt out of the shape;
                    // when smooth, inscribe the square cleanly inside the round wall.
                    let side = hole.isThreaded ? hDia : (hDia / sqrt(2.0))
                    fitW = side
                    fitD = side
                case .square:
                    fitW = hDia
                    fitD = hSec
                case .slot:
                    // Exact slot peg! For RoundedBox, also round corners to match the stadium profile!
                    fitW = slotLong
                    fitD = hDia
                    if spec.kind == .roundedBox {
                        spec.cornerRadius = fitD * 0.49
                    }
                case .hex:
                    let side = hDia / sqrt(2.0)
                    fitW = side
                    fitD = side
                }
                spec.width = max(minDim, fitW)
                spec.depth = max(minDim, fitD)
                spec.height = newHeight
                if spec.kind == .roundedBox && hole.shape != .slot {
                    spec.cornerRadius = min(spec.cornerRadius, min(spec.width, spec.depth) * 0.45)
                }
                part.content = .primitive(spec)
                return (spec.width, spec.depth, spec.height)
            }

        case .boolean, .importedMesh, .slice, .mirror, .text3D, .svg3D, .gear:
            // Uniformly scale XY to fit the hole cross-section, and optionally match Z to hole depth
            let localSize = movingEvaluated.hostLocalBoundingBox.isEmpty
                ? movingEvaluated.boundingBox.size
                : movingEvaluated.hostLocalBoundingBox.size
            let curW = max(0.5, localSize.x * part.transform.scale.x)
            let curD = max(0.5, localSize.y * part.transform.scale.y)
            let curH = max(0.5, localSize.z * part.transform.scale.z)

            let targetW: Double
            let targetD: Double
            switch hole.shape {
            case .circle:
                let side = hDia / sqrt(2.0)
                targetW = side; targetD = side
            case .square:
                targetW = hDia; targetD = hSec
            case .slot:
                targetW = slotLong; targetD = hDia
            case .hex:
                let side = hDia / sqrt(2.0)
                targetW = side; targetD = side
            }

            let xyScale = min(targetW / curW, targetD / curD)
            part.transform.scale.x = max(0.05, part.transform.scale.x * xyScale)
            part.transform.scale.y = max(0.05, part.transform.scale.y * xyScale)
            let outH: Double
            if matchDepth {
                let zScale = holeEffectiveDepth / curH
                part.transform.scale.z = max(0.05, part.transform.scale.z * zScale)
                outH = holeEffectiveDepth
            } else {
                outH = curH
            }
            return (curW * xyScale, curD * xyScale, outH)
        }
    }

    public static func hostThicknessAlongHole(hostPart: EvaluatedPart, worldNormal: SIMD3<Double>) -> Double {
        projectedExtent(of: hostPart.boundingBox, along: worldNormal)
    }

    private static func projectedExtent(of box: BoundingBox3D, along axis: SIMD3<Double>) -> Double {
        let a = simd_normalize(axis)
        let mn = box.min
        let mx = box.max
        let corners = [
            SIMD3<Double>(mn.x, mn.y, mn.z), SIMD3<Double>(mx.x, mn.y, mn.z),
            SIMD3<Double>(mn.x, mx.y, mn.z), SIMD3<Double>(mx.x, mx.y, mn.z),
            SIMD3<Double>(mn.x, mn.y, mx.z), SIMD3<Double>(mx.x, mn.y, mx.z),
            SIMD3<Double>(mn.x, mx.y, mx.z), SIMD3<Double>(mx.x, mx.y, mx.z)
        ]
        var lo = Double.infinity
        var hi = -Double.infinity
        for c in corners {
            let p = simd_dot(c, a)
            lo = min(lo, p)
            hi = max(hi, p)
        }
        return max(0.0, hi - lo)
    }
}
