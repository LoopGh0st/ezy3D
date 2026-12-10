import Foundation
import simd

public enum ShapeKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case box
    case roundedBox
    case cylinder
    case sphere
    case cone
    case hexPrism
    case tube
    case wedge

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .box: return "Box"
        case .roundedBox: return "Rounded Box"
        case .cylinder: return "Cylinder"
        case .sphere: return "Sphere"
        case .cone: return "Cone"
        case .hexPrism: return "Hex Prism"
        case .tube: return "Tube / Ring"
        case .wedge: return "Wedge"
        }
    }

    public var subtitle: String {
        switch self {
        case .box: return "Plates, brackets & enclosures"
        case .roundedBox: return "Smooth-corner bases & cases"
        case .cylinder: return "Pegs, standoffs & hubs"
        case .sphere: return "Knobs, domes & ball joints"
        case .cone: return "Funnels, nozzles & tapers"
        case .hexPrism: return "Nuts, shafts & hex keys"
        case .tube: return "Spacers, bushings & rings"
        case .wedge: return "Ramps, supports & gussets"
        }
    }

    public var symbolName: String {
        switch self {
        case .box: return "cube"
        case .roundedBox: return "app"
        case .cylinder: return "cylinder"
        case .sphere: return "circle.fill"
        case .cone: return "cone"
        case .hexPrism: return "hexagon"
        case .tube: return "circle.circle"
        case .wedge: return "triangle"
        }
    }
}

public struct PrimitiveSpec: Codable, Equatable, Hashable, Sendable {
    public var kind: ShapeKind
    public var width: Double          // X (mm)
    public var depth: Double          // Y (mm)
    public var height: Double         // Z (mm)
    public var diameter: Double       // Primary diameter (mm)
    public var topDiameter: Double    // Cone top diameter (mm)
    public var innerDiameter: Double  // Tube inner diameter (mm)
    public var cornerRadius: Double   // RoundedBox corner radius (mm)
    public var segments: Int

    public init(
        kind: ShapeKind,
        width: Double = 40,
        depth: Double = 30,
        height: Double = 12,
        diameter: Double = 30,
        topDiameter: Double = 0,
        innerDiameter: Double = 18,
        cornerRadius: Double = 5,
        segments: Int = 56
    ) {
        self.kind = kind
        self.width = width
        self.depth = depth
        self.height = height
        self.diameter = diameter
        self.topDiameter = topDiameter
        self.innerDiameter = innerDiameter
        self.cornerRadius = cornerRadius
        self.segments = segments
    }

    public static func defaultSpec(for kind: ShapeKind) -> PrimitiveSpec {
        switch kind {
        case .box:
            return PrimitiveSpec(kind: .box, width: 50, depth: 36, height: 12)
        case .roundedBox:
            return PrimitiveSpec(kind: .roundedBox, width: 50, depth: 36, height: 12, cornerRadius: 6)
        case .cylinder:
            return PrimitiveSpec(kind: .cylinder, width: 32, depth: 32, height: 24, diameter: 32)
        case .sphere:
            return PrimitiveSpec(kind: .sphere, width: 30, depth: 30, height: 30, diameter: 30, segments: 40)
        case .cone:
            return PrimitiveSpec(kind: .cone, width: 32, depth: 32, height: 28, diameter: 32, topDiameter: 0)
        case .hexPrism:
            return PrimitiveSpec(kind: .hexPrism, width: 28, depth: 28, height: 16, diameter: 28)
        case .tube:
            return PrimitiveSpec(kind: .tube, width: 36, depth: 36, height: 18, diameter: 36, innerDiameter: 22)
        case .wedge:
            return PrimitiveSpec(kind: .wedge, width: 44, depth: 30, height: 20)
        }
    }

    /// Logical overall bounding dimensions in local mm (X, Y, Z).
    public var nominalSize: SIMD3<Double> {
        switch kind {
        case .box, .roundedBox, .wedge:
            return SIMD3<Double>(width, depth, height)
        case .cylinder, .tube:
            return SIMD3<Double>(diameter, diameter, height)
        case .cone:
            let d = max(diameter, topDiameter)
            return SIMD3<Double>(d, d, height)
        case .sphere:
            return SIMD3<Double>(diameter, diameter, diameter)
        case .hexPrism:
            let circumDiameter = diameter * 2.0 / sqrt(3.0)
            return SIMD3<Double>(circumDiameter, diameter, height)
        }
    }

    /// Updates the primitive cleanly when the user edits an overall X, Y, or Z dimension pill.
    public mutating func setNominalDimension(axis: Int, value: Double) {
        let clamped = max(0.5, value)
        switch kind {
        case .box, .wedge:
            if axis == 0 { width = clamped }
            else if axis == 1 { depth = clamped }
            else { height = clamped }
        case .roundedBox:
            if axis == 0 { width = clamped }
            else if axis == 1 { depth = clamped }
            else { height = clamped }
            cornerRadius = min(cornerRadius, min(width, depth) * 0.49)
        case .cylinder:
            if axis == 2 { height = clamped }
            else { diameter = clamped; width = clamped; depth = clamped }
        case .tube:
            if axis == 2 {
                height = clamped
            } else {
                diameter = max(clamped, innerDiameter + 0.5)
                width = diameter
                depth = diameter
            }
        case .cone:
            if axis == 2 { height = clamped }
            else { diameter = clamped; width = clamped; depth = clamped }
        case .sphere:
            diameter = clamped
            width = clamped; depth = clamped; height = clamped
        case .hexPrism:
            if axis == 2 { height = clamped }
            else { diameter = clamped; width = clamped; depth = clamped }
        }
    }
}

public enum HoleShape: String, Codable, CaseIterable, Identifiable, Sendable {
    case circle
    case square
    case slot
    case hex

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .circle: return "Round"
        case .square: return "Square"
        case .slot: return "Slot"
        case .hex: return "Hex"
        }
    }

    public var symbolName: String {
        switch self {
        case .circle: return "circle"
        case .square: return "square"
        case .slot: return "capsule"
        case .hex: return "hexagon"
        }
    }
}

public struct HoleSpec: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var shape: HoleShape
    /// Round: diameter; Square: width; Slot: width; Hex: across-flats (mm).
    public var diameter: Double
    /// Square: length; Slot: overall length (mm).
    public var secondarySize: Double
    public var isThrough: Bool
    /// Depth from entry surface (mm) when `isThrough == false`.
    public var depth: Double
    /// Optional recessed counterbore pocket for flush screw heads.
    public var counterboreEnabled: Bool
    public var counterboreDiameter: Double
    public var counterboreDepth: Double
    /// Anchor point on the host part's surface in host-local coordinates (mm).
    public var surfacePoint: SIMD3<Double>
    /// Outward surface normal in host-local coordinates (unit length).
    public var surfaceNormal: SIMD3<Double>
    /// Rotation around the hole axis (degrees) for square/slot/hex orientation.
    public var rotationDeg: Double
    /// Internal screw thread engraving (applies to round holes).
    public var isThreaded: Bool
    /// Thread pitch in mm when `isThreaded == true`.
    public var threadPitch: Double
    /// Left-hand thread direction when `isThreaded == true`.
    public var threadLeftHanded: Bool
    /// Optional shared group ID linking coaxial holes punched across multiple separate objects.
    public var linkGroupID: UUID?
    /// Signed offset (mm) of this hole cutter's center from the linked group's shared mid-plane along the hole axis,
    /// keeping internal Screwify threads in 100% continuous helical phase across multiple stacked objects.
    public var threadPhaseOffsetMM: Double

    public init(
        id: UUID = UUID(),
        name: String = "Hole",
        shape: HoleShape = .circle,
        diameter: Double = 6.0,
        secondarySize: Double = 12.0,
        isThrough: Bool = true,
        depth: Double = 6.0,
        counterboreEnabled: Bool = false,
        counterboreDiameter: Double = 10.0,
        counterboreDepth: Double = 3.0,
        surfacePoint: SIMD3<Double> = SIMD3<Double>(0, 0, 6),
        surfaceNormal: SIMD3<Double> = SIMD3<Double>(0, 0, 1),
        rotationDeg: Double = 0.0,
        isThreaded: Bool = false,
        threadPitch: Double = 2.5,
        threadLeftHanded: Bool = false,
        linkGroupID: UUID? = nil,
        threadPhaseOffsetMM: Double = 0.0
    ) {
        self.id = id
        self.name = name
        self.shape = shape
        self.diameter = diameter
        self.secondarySize = secondarySize
        self.isThrough = isThrough
        self.depth = depth
        self.counterboreEnabled = counterboreEnabled
        self.counterboreDiameter = counterboreDiameter
        self.counterboreDepth = counterboreDepth
        self.surfacePoint = surfacePoint
        self.surfaceNormal = simd_length(surfaceNormal) > 1e-6 ? simd_normalize(surfaceNormal) : SIMD3<Double>(0, 0, 1)
        self.rotationDeg = rotationDeg
        self.isThreaded = isThreaded
        self.threadPitch = threadPitch
        self.threadLeftHanded = threadLeftHanded
        self.linkGroupID = linkGroupID
        self.threadPhaseOffsetMM = threadPhaseOffsetMM
    }

    public var measurementLabel: String {
        switch shape {
        case .circle:
            if isThreaded {
                return String(format: "M%.1f × %.1f", diameter, threadPitch)
            }
            return String(format: "Ø %.1f mm", diameter)
        case .square:
            return String(format: "%.1f × %.1f mm", diameter, secondarySize)
        case .slot:
            return String(format: "Slot %.1f × %.1f mm", diameter, max(diameter, secondarySize))
        case .hex:
            return String(format: "Hex %.1f mm", diameter)
        }
    }

    public var depthLabel: String {
        isThrough ? "Through" : String(format: "Depth %.1f mm", depth)
    }
}

public enum BooleanOp: String, Codable, Equatable, Hashable, Sendable {
    case union
    case subtract
    case intersect
}

public struct ImportedMeshData: Codable, Equatable, Hashable, Sendable {
    public var sourceFileName: String
    public var positions: [Float]
    public var indices: [UInt32]

    public init(sourceFileName: String, positions: [Float], indices: [UInt32]) {
        self.sourceFileName = sourceFileName
        self.positions = positions
        self.indices = indices
    }
}

public enum MirrorAxis: Int, Codable, CaseIterable, Identifiable, Sendable {
    case x = 0
    case y = 1
    case z = 2

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .x: return "X"
        case .y: return "Y"
        case .z: return "Z"
        }
    }

    public var unitVector: SIMD3<Double> {
        switch self {
        case .x: return SIMD3<Double>(1, 0, 0)
        case .y: return SIMD3<Double>(0, 1, 0)
        case .z: return SIMD3<Double>(0, 0, 1)
        }
    }
}

public enum TextFontStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case boldSans
    case rounded
    case serif
    case mono

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .boldSans: return "Bold"
        case .rounded:  return "Rounded"
        case .serif:    return "Serif"
        case .mono:     return "Tech"
        }
    }

    public var postScriptName: String {
        switch self {
        case .boldSans: return "HelveticaNeue-Bold"
        case .rounded:  return "ArialRoundedMTBold"
        case .serif:    return "Georgia-Bold"
        case .mono:     return "Menlo-Bold"
        }
    }
}

public enum TextStampMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case emboss
    case engrave
    case cutThrough

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .emboss:     return "Raised"
        case .engrave:    return "Engraved"
        case .cutThrough: return "Cut-Through"
        }
    }
}

public struct Text3DSpec: Codable, Equatable, Hashable, Sendable {
    public var text: String
    public var fontStyle: TextFontStyle
    /// Optional installed macOS font family or PostScript name (e.g. "Geeza Pro", "Damascus", "Diwan Thuluth", "Avenir Next", "Snell Roundhand").
    /// When `nil` or empty, falls back cleanly to `fontStyle`.
    public var customFontName: String?
    /// Cap height of letters in millimeters.
    public var sizeMM: Double
    /// Extrusion thickness (Z height) of the letters in millimeters.
    public var heightMM: Double
    /// Optional rounded base plaque underneath so disconnected letters stay joined as one printable piece.
    public var hasBackingPlate: Bool
    public var backingThicknessMM: Double
    public var backingPaddingMM: Double

    public var effectiveFontDisplayName: String {
        if let custom = customFontName?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return SystemFontCatalog.shared.displayName(for: custom)
        }
        return fontStyle.displayName
    }

    public init(
        text: String = "ezy3D",
        fontStyle: TextFontStyle = .boldSans,
        customFontName: String? = nil,
        sizeMM: Double = 14.0,
        heightMM: Double = 4.0,
        hasBackingPlate: Bool = true,
        backingThicknessMM: Double = 2.0,
        backingPaddingMM: Double = 3.5
    ) {
        self.text = text
        self.fontStyle = fontStyle
        let cleaned = customFontName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customFontName = (cleaned?.isEmpty == false) ? cleaned : nil
        self.sizeMM = sizeMM
        self.heightMM = heightMM
        self.hasBackingPlate = hasBackingPlate
        self.backingThicknessMM = backingThicknessMM
        self.backingPaddingMM = backingPaddingMM
    }
}

public struct TextAttachment: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    public var fontStyle: TextFontStyle
    /// Optional installed macOS font family or PostScript name (Arabic, English, or any Font Book font).
    public var customFontName: String?
    public var mode: TextStampMode
    public var sizeMM: Double
    public var depthMM: Double
    public var rotationDeg: Double
    public var surfacePoint: SIMD3<Double>
    public var surfaceNormal: SIMD3<Double>

    public var effectiveFontDisplayName: String {
        if let custom = customFontName?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return SystemFontCatalog.shared.displayName(for: custom)
        }
        return fontStyle.displayName
    }

    public init(
        id: UUID = UUID(),
        text: String = "ezy3D",
        fontStyle: TextFontStyle = .boldSans,
        customFontName: String? = nil,
        mode: TextStampMode = .emboss,
        sizeMM: Double = 10.0,
        depthMM: Double = 1.6,
        rotationDeg: Double = 0.0,
        surfacePoint: SIMD3<Double> = .zero,
        surfaceNormal: SIMD3<Double> = SIMD3<Double>(0, 0, 1)
    ) {
        self.id = id
        self.text = text
        self.fontStyle = fontStyle
        let cleaned = customFontName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customFontName = (cleaned?.isEmpty == false) ? cleaned : nil
        self.mode = mode
        self.sizeMM = sizeMM
        self.depthMM = depthMM
        self.rotationDeg = rotationDeg
        self.surfacePoint = surfacePoint
        self.surfaceNormal = simd_length(surfaceNormal) > 1e-6 ? simd_normalize(surfaceNormal) : SIMD3<Double>(0, 0, 1)
    }
}

public enum SweetTeethProfile: String, Codable, CaseIterable, Identifiable, Sendable {
    case ratchet
    case gearRack
    case grip
    case square

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ratchet:  return "Ratchet"
        case .gearRack: return "Gear Rack"
        case .grip:     return "Grip"
        case .square:   return "Square"
        }
    }

    public var subtitle: String {
        switch self {
        case .ratchet:  return "One-way zip-tie & clamp lock teeth"
        case .gearRack: return "Linear 20° rack (meshes with gears!)"
        case .grip:     return "V-serrations for pliers, clamps & thumb grips"
        case .square:   return "Timing belt & indexing detent teeth"
        }
    }

    public var defaultPitchMM: Double {
        switch self {
        case .ratchet:  return 2.5
        case .gearRack: return Double.pi * 2.0 // exact M2.0 metric rack pitch (6.283 mm)
        case .grip:     return 2.4
        case .square:   return 3.0
        }
    }

    public var defaultHeightMM: Double {
        switch self {
        case .ratchet:  return 1.4
        case .gearRack: return 4.5 // 2.25 × M2.0
        case .grip:     return 1.5
        case .square:   return 1.6
        }
    }
}

public enum SweetTeethMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case raised
    case recessed

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .raised:   return "Raised"
        case .recessed: return "Cut-In"
        }
    }
}

public struct SweetTeethAttachment: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var profile: SweetTeethProfile
    public var mode: SweetTeethMode
    /// Tooth-to-tooth pitch along the row in mm (for Gear Rack, pitch = π × Module).
    public var pitchMM: Double
    /// Tooth height protruding from (or cut into) the surface in mm.
    public var toothHeightMM: Double
    /// Total length of the toothed strip along the row in mm.
    public var lengthMM: Double
    /// Width of the toothed strip across the tooth crests in mm.
    public var stripWidthMM: Double
    /// Rotation angle within the face plane (degrees; 0° or 90°).
    public var rotationDeg: Double
    /// Reverses one-way Ratchet / Zip-Tie locking direction.
    public var flipDirection: Bool
    /// Anchor point on the host part's surface in host-local coordinates (mm).
    public var surfacePoint: SIMD3<Double>
    /// Outward surface normal in host-local coordinates (unit length).
    public var surfaceNormal: SIMD3<Double>

    public init(
        id: UUID = UUID(),
        name: String = "Sweet Teeth",
        profile: SweetTeethProfile = .ratchet,
        mode: SweetTeethMode = .raised,
        pitchMM: Double = 2.5,
        toothHeightMM: Double = 1.4,
        lengthMM: Double = 36.0,
        stripWidthMM: Double = 10.0,
        rotationDeg: Double = 0.0,
        flipDirection: Bool = false,
        surfacePoint: SIMD3<Double> = .zero,
        surfaceNormal: SIMD3<Double> = SIMD3<Double>(0, 0, 1)
    ) {
        self.id = id
        self.name = name
        self.profile = profile
        self.mode = mode
        self.pitchMM = max(0.8, min(25.0, pitchMM))
        self.toothHeightMM = max(0.4, min(18.0, toothHeightMM))
        self.lengthMM = max(3.0, min(300.0, lengthMM))
        self.stripWidthMM = max(1.0, min(200.0, stripWidthMM))
        self.rotationDeg = rotationDeg
        self.flipDirection = flipDirection
        self.surfacePoint = surfacePoint
        self.surfaceNormal = simd_length(surfaceNormal) > 1e-6 ? simd_normalize(surfaceNormal) : SIMD3<Double>(0, 0, 1)
    }

    public var toothCount: Int {
        max(1, Int(floor(lengthMM / max(0.8, pitchMM))))
    }

    public var rackModuleMM: Double {
        pitchMM / Double.pi
    }
}

public struct HoneycombAttachment: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var surfacePoint: SIMD3<Double>
    public var surfaceNormal: SIMD3<Double>
    /// Hexagon cell opening width across parallel flats (mm).
    public var cellSizeMM: Double
    /// Solid plastic web thickness between adjacent hexagon cells (mm).
    public var wallThicknessMM: Double
    /// Solid outer perimeter frame (and protective ring around existing holes) in mm.
    public var outerBorderMM: Double
    /// When true, punches completely through the object to maximize plastic savings; when false, cuts a recessed honeycomb pocket.
    public var isThrough: Bool
    /// Pocket depth (mm) when `isThrough == false`.
    public var depthMM: Double
    /// Pattern rotation in degrees (0° = flat-top, 30° = pointy-top).
    public var rotationDeg: Double

    public init(
        id: UUID = UUID(),
        name: String = "Honeycomb",
        surfacePoint: SIMD3<Double> = .zero,
        surfaceNormal: SIMD3<Double> = SIMD3<Double>(0, 0, 1),
        cellSizeMM: Double = 8.0,
        wallThicknessMM: Double = 1.8,
        outerBorderMM: Double = 3.5,
        isThrough: Bool = true,
        depthMM: Double = 3.0,
        rotationDeg: Double = 0.0
    ) {
        self.id = id
        self.name = name
        self.surfacePoint = surfacePoint
        self.surfaceNormal = simd_length(surfaceNormal) > 1e-6 ? simd_normalize(surfaceNormal) : SIMD3<Double>(0, 0, 1)
        self.cellSizeMM = cellSizeMM
        self.wallThicknessMM = wallThicknessMM
        self.outerBorderMM = outerBorderMM
        self.isThrough = isThrough
        self.depthMM = depthMM
        self.rotationDeg = rotationDeg
    }
}

public enum ShellOpenFace: String, Codable, CaseIterable, Identifiable, Sendable {
    case top
    case bottom
    case front
    case back
    case left
    case right
    case closed

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .top:    return "Top"
        case .bottom: return "Bottom"
        case .front:  return "Front"
        case .back:   return "Back"
        case .left:   return "Left"
        case .right:  return "Right"
        case .closed: return "Closed"
        }
    }

    /// Outward normal in local space pointing toward the opened side (or +Z for closed cavity).
    public var localNormal: SIMD3<Double> {
        switch self {
        case .top, .closed: return SIMD3<Double>(0, 0, 1)
        case .bottom:       return SIMD3<Double>(0, 0, -1)
        case .front:        return SIMD3<Double>(0, -1, 0)
        case .back:         return SIMD3<Double>(0, 1, 0)
        case .left:         return SIMD3<Double>(-1, 0, 0)
        case .right:        return SIMD3<Double>(1, 0, 0)
        }
    }
}

public struct ShellSpec: Codable, Equatable, Hashable, Sendable {
    public var wallThicknessMM: Double
    public var floorThicknessMM: Double
    public var openFace: ShellOpenFace

    public init(
        wallThicknessMM: Double = 2.4,
        floorThicknessMM: Double = 2.4,
        openFace: ShellOpenFace = .top
    ) {
        self.wallThicknessMM = wallThicknessMM
        self.floorThicknessMM = floorThicknessMM
        self.openFace = openFace
    }
}

public struct EdgeBevelSpec: Codable, Equatable, Hashable, Sendable {
    public var sizeMM: Double
    public var applyTop: Bool
    public var applyBottom: Bool

    public init(
        sizeMM: Double = 1.2,
        applyTop: Bool = true,
        applyBottom: Bool = true
    ) {
        self.sizeMM = sizeMM
        self.applyTop = applyTop
        self.applyBottom = applyBottom
    }
}

public enum GearStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case spur
    case helical
    case herringbone

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .spur:        return "Spur"
        case .helical:     return "Helical"
        case .herringbone: return "Herringbone"
        }
    }

    public var kernelCode: Int {
        switch self {
        case .spur:        return 0
        case .helical:     return 1
        case .herringbone: return 2
        }
    }
}

public enum GearBoreStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case round
    case dShaft
    case hex

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none:   return "Solid"
        case .round:  return "Round"
        case .dShaft: return "D-Shaft"
        case .hex:    return "Hex"
        }
    }

    public var kernelCode: Int {
        switch self {
        case .none:   return 0
        case .round:  return 1
        case .dShaft: return 2
        case .hex:    return 3
        }
    }
}

public struct GearSpec: Codable, Equatable, Hashable, Sendable {
    public var teeth: Int
    public var moduleMM: Double
    public var thicknessMM: Double
    public var pressureAngleDeg: Double
    public var backlashMM: Double
    public var style: GearStyle
    public var helixAngleDeg: Double
    public var boreStyle: GearBoreStyle
    public var boreDiameterMM: Double
    public var lightenHoles: Bool

    public init(
        teeth: Int = 20,
        moduleMM: Double = 2.0,
        thicknessMM: Double = 8.0,
        pressureAngleDeg: Double = 20.0,
        backlashMM: Double = 0.15,
        style: GearStyle = .spur,
        helixAngleDeg: Double = 22.0,
        boreStyle: GearBoreStyle = .round,
        boreDiameterMM: Double = 5.2,
        lightenHoles: Bool = false
    ) {
        self.teeth = max(6, min(120, teeth))
        self.moduleMM = max(0.5, min(8.0, moduleMM))
        self.thicknessMM = max(1.0, min(120.0, thicknessMM))
        self.pressureAngleDeg = max(14.5, min(28.0, pressureAngleDeg))
        self.backlashMM = max(0.0, min(0.8, backlashMM))
        self.style = style
        self.helixAngleDeg = max(-45.0, min(45.0, helixAngleDeg))
        self.boreStyle = boreStyle
        self.boreDiameterMM = max(0.0, boreDiameterMM)
        self.lightenHoles = lightenHoles
    }

    public var pitchDiameterMM: Double { moduleMM * Double(teeth) }
    public var outerDiameterMM: Double { moduleMM * Double(teeth + 2) }
    public var rootDiameterMM: Double { max(pitchDiameterMM * 0.35, moduleMM * (Double(teeth) - 2.5)) }
}

public enum MorphoWaveMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case radialFlutes
    case horizontalRipples
    case spiral

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .radialFlutes:      return "Flutes"
        case .horizontalRipples: return "Ripples"
        case .spiral:            return "Spiral"
        }
    }

    public var kernelCode: Int {
        switch self {
        case .radialFlutes:      return 0
        case .horizontalRipples: return 1
        case .spiral:            return 2
        }
    }
}

public enum MorphoBrushMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case pushOut
    case pushIn

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pushOut: return "Push Out"
        case .pushIn:  return "Push In"
        }
    }

    public var symbolName: String {
        switch self {
        case .pushOut: return "plus.circle.fill"
        case .pushIn:  return "minus.circle.fill"
        }
    }

    public var toggled: MorphoBrushMode {
        self == .pushOut ? .pushIn : .pushOut
    }
}

public struct MorphoSculptStroke: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var localCenter: SIMD3<Double>
    public var localDirection: SIMD3<Double>
    public var radiusMM: Double
    public var strengthMM: Double

    public init(
        id: UUID = UUID(),
        localCenter: SIMD3<Double>,
        localDirection: SIMD3<Double>,
        radiusMM: Double = 14.0,
        strengthMM: Double = 3.5
    ) {
        self.id = id
        self.localCenter = localCenter
        self.localDirection = simd_length(localDirection) > 1e-6 ? simd_normalize(localDirection) : SIMD3<Double>(0, 0, 1)
        self.radiusMM = max(2.0, min(80.0, radiusMM))
        self.strengthMM = max(-25.0, min(25.0, strengthMM))
    }
}

public enum MorphoPreset: String, CaseIterable, Identifiable, Sendable {
    case twistedVase
    case hourglass
    case ribbedGrip
    case curvedArch
    case spiralShell
    case rippleForm

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .twistedVase: return "Twisted Vase"
        case .hourglass:   return "Hourglass"
        case .ribbedGrip:  return "Ribbed Grip"
        case .curvedArch:  return "Curved Arch"
        case .spiralShell: return "Spiral Shell"
        case .rippleForm:  return "Ripple Form"
        }
    }

    public var spec: MorphoSpec {
        switch self {
        case .twistedVase:
            return MorphoSpec(twistDeg: 110, taperPercent: 22, bulgePercent: 28, bendDeg: 0, waveAmplitudeMM: 1.4, waveFrequency: 8, waveMode: .radialFlutes)
        case .hourglass:
            return MorphoSpec(twistDeg: 45, taperPercent: 0, bulgePercent: -34, bendDeg: 0, waveAmplitudeMM: 0, waveFrequency: 8, waveMode: .radialFlutes)
        case .ribbedGrip:
            return MorphoSpec(twistDeg: 0, taperPercent: 0, bulgePercent: 12, bendDeg: 0, waveAmplitudeMM: 1.3, waveFrequency: 14, waveMode: .radialFlutes)
        case .curvedArch:
            return MorphoSpec(twistDeg: 0, taperPercent: 0, bulgePercent: 0, bendDeg: 95, waveAmplitudeMM: 0, waveFrequency: 8, waveMode: .radialFlutes)
        case .spiralShell:
            return MorphoSpec(twistDeg: 85, taperPercent: -28, bulgePercent: 20, bendDeg: 0, waveAmplitudeMM: 1.5, waveFrequency: 6, waveMode: .spiral)
        case .rippleForm:
            return MorphoSpec(twistDeg: 0, taperPercent: 28, bulgePercent: 8, bendDeg: 0, waveAmplitudeMM: 1.6, waveFrequency: 5, waveMode: .horizontalRipples)
        }
    }
}

public struct MorphoSpec: Codable, Equatable, Hashable, Sendable {
    /// Helical twist from bottom (0°) to top (twistDeg) around local Z.
    public var twistDeg: Double
    /// Linear taper percent from bottom (0%) to top (`-75 ... +100`).
    public var taperPercent: Double
    /// Smooth mid-height bulge (+) or hourglass pinch (-) percent (`-60 ... +80`).
    public var bulgePercent: Double
    /// Smooth circular bend along X-Z (`-180 ... +180` degrees).
    public var bendDeg: Double
    /// Organic wave / flute / ripple radial amplitude in mm (`0 ... 8`).
    public var waveAmplitudeMM: Double
    /// Number of flutes / ripples (`2 ... 18`).
    public var waveFrequency: Int
    public var waveMode: MorphoWaveMode
    /// Non-destructive interactive 3D clay sculpt strokes applied in local space.
    public var sculptStrokes: [MorphoSculptStroke]

    public init(
        twistDeg: Double = 0.0,
        taperPercent: Double = 0.0,
        bulgePercent: Double = 0.0,
        bendDeg: Double = 0.0,
        waveAmplitudeMM: Double = 0.0,
        waveFrequency: Int = 8,
        waveMode: MorphoWaveMode = .radialFlutes,
        sculptStrokes: [MorphoSculptStroke] = []
    ) {
        self.twistDeg = max(-360.0, min(360.0, twistDeg))
        self.taperPercent = max(-75.0, min(100.0, taperPercent))
        self.bulgePercent = max(-60.0, min(80.0, bulgePercent))
        self.bendDeg = max(-180.0, min(180.0, bendDeg))
        self.waveAmplitudeMM = max(0.0, min(8.0, waveAmplitudeMM))
        self.waveFrequency = max(2, min(18, waveFrequency))
        self.waveMode = waveMode
        self.sculptStrokes = sculptStrokes
    }

    public var isIdentity: Bool {
        abs(twistDeg) < 0.1 &&
        abs(taperPercent) < 0.2 &&
        abs(bulgePercent) < 0.2 &&
        abs(bendDeg) < 0.1 &&
        abs(waveAmplitudeMM) < 0.02 &&
        sculptStrokes.isEmpty
    }

    public var summaryLabel: String {
        var tags: [String] = []
        if abs(twistDeg) >= 0.5 { tags.append(String(format: "Twist %.0f°", twistDeg)) }
        if abs(taperPercent) >= 0.5 { tags.append(String(format: "Taper %+.0f%%", taperPercent)) }
        if abs(bulgePercent) >= 0.5 { tags.append(String(format: "Bulge %+.0f%%", bulgePercent)) }
        if abs(bendDeg) >= 0.5 { tags.append(String(format: "Bend %.0f°", bendDeg)) }
        if abs(waveAmplitudeMM) >= 0.05 { tags.append(String(format: "%@ %.1fmm", waveMode.displayName, waveAmplitudeMM)) }
        if !sculptStrokes.isEmpty { tags.append("\(sculptStrokes.count) sculpt\(sculptStrokes.count == 1 ? "" : "s")") }
        return tags.isEmpty ? "No Morpho active" : tags.joined(separator: " · ")
    }
}

public indirect enum PartContent: Codable, Equatable, Hashable, Sendable {
    case primitive(PrimitiveSpec)
    case boolean(op: BooleanOp, children: [PartNode])
    case importedMesh(ImportedMeshData)
    /// Non-destructive planar slice keeping the half-space `dot(p - planePoint, planeNormal) >= 0` in node-local coordinates.
    case slice(base: PartNode, planePoint: SIMD3<Double>, planeNormal: SIMD3<Double>)
    /// Non-destructive 3D mirror reflection of `base` across `axis` (keeping outward watertight manifold winding).
    case mirror(base: PartNode, axis: MirrorAxis)
    /// Standalone 3D extruded text object resting flat on Z = 0.
    case text3D(Text3DSpec)
    /// Non-destructive 3D extruded SVG logo/outline resting flat on Z = 0.
    case svg3D(SVG3DSpec)
    /// Precision 3D-printable parametric Involute Gear (Spur, Helical, or Herringbone).
    case gear(GearSpec)
}

public enum PartColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case studioBlue
    case warmClay
    case sageGreen
    case coral
    case slate
    case amber
    case lavender
    case ivory

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .studioBlue: return "Studio Blue"
        case .warmClay: return "Warm Clay"
        case .sageGreen: return "Sage"
        case .coral: return "Terracotta"
        case .slate: return "Graphite"
        case .amber: return "Sand"
        case .lavender: return "Iris"
        case .ivory: return "Matte White"
        }
    }

    public var rgba: SIMD4<Float> {
        switch self {
        case .studioBlue: return SIMD4<Float>(0.34, 0.56, 0.88, 1.0)
        case .warmClay:   return SIMD4<Float>(0.83, 0.58, 0.45, 1.0)
        case .sageGreen:  return SIMD4<Float>(0.45, 0.72, 0.58, 1.0)
        case .coral:      return SIMD4<Float>(0.86, 0.44, 0.39, 1.0)
        case .slate:      return SIMD4<Float>(0.42, 0.46, 0.52, 1.0)
        case .amber:      return SIMD4<Float>(0.88, 0.73, 0.40, 1.0)
        case .lavender:   return SIMD4<Float>(0.62, 0.53, 0.84, 1.0)
        case .ivory:      return SIMD4<Float>(0.88, 0.89, 0.91, 1.0)
        }
    }

    /// Computes a high-contrast inverted color pair (U-axis and V-axis) guaranteed to stand out
    /// sharply against this part's surface color.
    public var invertedGuideColors: (u: SIMD4<Float>, v: SIMD4<Float>) {
        let r = Double(rgba.x)
        let g = Double(rgba.y)
        let b = Double(rgba.z)
        let baseLuma = 0.299 * r + 0.587 * g + 0.114 * b

        // Pure RGB complement
        let ir = 1.0 - r
        let ig = 1.0 - g
        let ib = 1.0 - b
        let (h, s, _) = Self.rgbToHSV(r: ir, g: ig, b: ib)

        // Low-chroma neutral colors (e.g. Graphite, Matte White): use crisp inverted dark/bright tones
        if s < 0.22 {
            if baseLuma > 0.55 {
                // Light object -> deep high-contrast dark guides
                return (
                    u: SIMD4<Float>(0.05, 0.28, 0.88, 1.0),
                    v: SIMD4<Float>(0.82, 0.14, 0.18, 1.0)
                )
            } else {
                // Dark neutral object -> bright luminous guides
                return (
                    u: SIMD4<Float>(0.18, 0.92, 1.00, 1.0),
                    v: SIMD4<Float>(1.00, 0.82, 0.16, 1.0)
                )
            }
        }

        // Colored objects: boost the true RGB inverse to high saturation & contrasting brightness,
        // and offset the second axis by +42° so both perpendicular axes stay opposite the object's hue
        // while remaining clearly distinct from each other.
        let targetV = baseLuma > 0.62 ? 0.82 : 1.0
        let targetS = 0.92
        let uRGB = Self.hsvToRGB(h: h, s: targetS, v: targetV)
        let vHue = (h + 42.0 / 360.0).truncatingRemainder(dividingBy: 1.0)
        let vRGB = Self.hsvToRGB(h: vHue, s: targetS, v: targetV)
        return (
            u: SIMD4<Float>(Float(uRGB.r), Float(uRGB.g), Float(uRGB.b), 1.0),
            v: SIMD4<Float>(Float(vRGB.r), Float(vRGB.g), Float(vRGB.b), 1.0)
        )
    }

    private static func rgbToHSV(r: Double, g: Double, b: Double) -> (h: Double, s: Double, v: Double) {
        let mx = max(r, max(g, b))
        let mn = min(r, min(g, b))
        let d = mx - mn
        let v = mx
        let s = mx > 1e-6 ? d / mx : 0.0
        var h = 0.0
        if d > 1e-6 {
            if mx == r {
                h = ((g - b) / d).truncatingRemainder(dividingBy: 6.0)
            } else if mx == g {
                h = (b - r) / d + 2.0
            } else {
                h = (r - g) / d + 4.0
            }
            h /= 6.0
            if h < 0 { h += 1.0 }
        }
        return (h, s, v)
    }

    private static func hsvToRGB(h: Double, s: Double, v: Double) -> (r: Double, g: Double, b: Double) {
        let hh = (h - floor(h)) * 6.0
        let i = Int(floor(hh)) % 6
        let f = hh - floor(hh)
        let p = v * (1.0 - s)
        let q = v * (1.0 - f * s)
        let t = v * (1.0 - (1.0 - f) * s)
        switch i {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }
}

public enum ThreadRegion: String, Codable, CaseIterable, Identifiable, Sendable {
    case full
    case bottom
    case top

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .full: return "Full"
        case .bottom: return "Bottom"
        case .top: return "Top"
        }
    }
}

public enum ThreadPitchPreset: Double, CaseIterable, Identifiable, Sendable {
    case fine = 1.5
    case standard = 2.5
    case coarse = 3.5

    public var id: Double { rawValue }

    public var label: String {
        switch self {
        case .fine: return "Fine (1.5)"
        case .standard: return "Std (2.5)"
        case .coarse: return "Coarse (3.5)"
        }
    }
}

public struct ThreadSpec: Codable, Equatable, Hashable, Sendable {
    public var pitch: Double          // mm per full turn (e.g. 2.5 mm prints cleanly on 0.4mm nozzles)
    public var depth: Double          // radial groove depth in mm (~0.36 * pitch for 45° overhang)
    public var region: ThreadRegion   // full height, bottom portion, or top portion
    public var coverageFraction: Double // fraction (0.2..1.0) when region is .bottom or .top
    public var leadInChamfer: Bool    // clean 45° bevel at thread entry/exit
    public var leftHanded: Bool

    public init(
        pitch: Double = 2.5,
        depth: Double = 0.9,
        region: ThreadRegion = .full,
        coverageFraction: Double = 0.65,
        leadInChamfer: Bool = true,
        leftHanded: Bool = false
    ) {
        self.pitch = pitch
        self.depth = depth
        self.region = region
        self.coverageFraction = coverageFraction
        self.leadInChamfer = leadInChamfer
        self.leftHanded = leftHanded
    }

    public static func standard(pitch: Double = 2.5, leftHanded: Bool = false) -> ThreadSpec {
        let p = max(0.5, pitch)
        return ThreadSpec(
            pitch: p,
            depth: max(0.18, ((p * 0.36) * 20.0).rounded() / 20.0),
            region: .full,
            coverageFraction: 0.65,
            leadInChamfer: true,
            leftHanded: leftHanded
        )
    }
}

public enum HingeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case printInPlace
    case removablePin

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .printInPlace: return "Print-in-Place"
        case .removablePin: return "Removable Pin"
        }
    }

    public var shortName: String {
        switch self {
        case .printInPlace: return "Print-in-Place"
        case .removablePin: return "Pin / Bolt"
        }
    }
}

public enum HingeSide: String, Codable, Equatable, Hashable, Sendable {
    case leafA
    case leafB
}

public enum HingePlacement: String, Codable, Equatable, Hashable, Sendable {
    /// Hinge barrel sits between two opposing edges of Piece A and Piece B.
    case edgeBetween
    /// Hinge barrel mounts on the exterior of the SAME shared face on Piece A and Piece B (e.g. Box + Lid, Door + Frame).
    case sameSideSurface
}

public enum HingeClearancePreset: Double, CaseIterable, Identifiable, Sendable {
    case tight = 0.25
    case standard = 0.35
    case loose = 0.45

    public var id: Double { rawValue }

    public var label: String {
        switch self {
        case .tight: return "Tight (0.25)"
        case .standard: return "Std (0.35)"
        case .loose: return "Loose (0.45)"
        }
    }
}

public enum HingePinPreset: Double, CaseIterable, Identifiable, Sendable {
    case filament = 1.75
    case m3 = 3.0
    case m4 = 4.0
    case printed5 = 5.0

    public var id: Double { rawValue }

    public var label: String {
        switch self {
        case .filament: return "1.75 Fil."
        case .m3: return "M3 (3.0)"
        case .m4: return "M4 (4.0)"
        case .printed5: return "5.0 mm"
        }
    }
}

public struct HingeAttachment: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var groupID: UUID
    public var name: String
    public var side: HingeSide
    public var placement: HingePlacement
    public var mode: HingeMode

    /// Center of the hinge barrel axis in host-local coordinates (mm).
    public var axisCenter: SIMD3<Double>
    /// Unit vector along the hinge barrel axis in host-local coordinates (same world direction on both leaves).
    public var axisDirection: SIMD3<Double>
    /// Unit vector pointing from the hinge axis back into this host part's mating face.
    public var inwardDirection: SIMD3<Double>
    /// Unit vector pointing toward the print-bed UP direction when the hinge is flat (0°).
    public var upDirection: SIMD3<Double>

    public var length: Double
    public var barrelDiameter: Double
    public var knuckleCount: Int
    public var clearance: Double
    public var pinDiameter: Double
    /// Distance from hinge axis center to the host part's mating face along `inwardDirection` (mm).
    public var edgeOffset: Double
    /// Bottom and top offsets (along `upDirection` from `axisCenter`) of the connecting mounting tang.
    public var tangBottomOffset: Double
    public var tangTopOffset: Double
    /// Depth the mounting tang extends past the mating face into the host solid for clean manifold welding.
    public var weldDepth: Double
    /// Current test swing angle (degrees, 0° = flat on bed for printing).
    public var testAngleDeg: Double

    public init(
        id: UUID = UUID(),
        groupID: UUID = UUID(),
        name: String = "Hinge",
        side: HingeSide,
        placement: HingePlacement = .edgeBetween,
        mode: HingeMode = .printInPlace,
        axisCenter: SIMD3<Double>,
        axisDirection: SIMD3<Double>,
        inwardDirection: SIMD3<Double>,
        upDirection: SIMD3<Double>,
        length: Double = 30.0,
        barrelDiameter: Double = 8.0,
        knuckleCount: Int = 5,
        clearance: Double = 0.35,
        pinDiameter: Double = 3.0,
        edgeOffset: Double = 4.35,
        tangBottomOffset: Double = -4.0,
        tangTopOffset: Double = 4.0,
        weldDepth: Double = 1.2,
        testAngleDeg: Double = 0.0
    ) {
        self.id = id
        self.groupID = groupID
        self.name = name
        self.side = side
        self.placement = placement
        self.mode = mode
        self.axisCenter = axisCenter
        self.axisDirection = simd_length(axisDirection) > 1e-6 ? simd_normalize(axisDirection) : SIMD3<Double>(0, 1, 0)
        self.inwardDirection = simd_length(inwardDirection) > 1e-6 ? simd_normalize(inwardDirection) : SIMD3<Double>(-1, 0, 0)
        self.upDirection = simd_length(upDirection) > 1e-6 ? simd_normalize(upDirection) : SIMD3<Double>(0, 0, 1)
        self.length = length
        self.barrelDiameter = barrelDiameter
        self.knuckleCount = knuckleCount
        self.clearance = clearance
        self.pinDiameter = pinDiameter
        self.edgeOffset = edgeOffset
        self.tangBottomOffset = tangBottomOffset
        self.tangTopOffset = tangTopOffset
        self.weldDepth = weldDepth
        self.testAngleDeg = testAngleDeg
    }

    public var summaryLabel: String {
        String(format: "%@ · Ø %.1f mm · %d knuckles", mode.shortName, barrelDiameter, knuckleCount)
    }
}

public enum SlideProfile: String, Codable, CaseIterable, Identifiable, Sendable {
    case dovetail
    case tSlot

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dovetail: return "Dovetail"
        case .tSlot: return "T-Slot"
        }
    }
}

public enum SlideRole: String, Codable, Equatable, Hashable, Sendable {
    case rail    // protruding male tongue (unioned onto host)
    case groove  // recessed female slot (subtracted from host)

    public var toggled: SlideRole {
        self == .rail ? .groove : .rail
    }
}

public enum SlideAxisMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case dropIn      // slides perpendicular to hovered face (e.g. classic flat XY dovetail dropping vertically in Z!)
    case alongSeam   // slides lengthwise along the seam line (e.g. sliding box lid or drawer rail!)

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .dropIn: return "Drop-In ↕"
        case .alongSeam: return "Along Seam ↔"
        }
    }

    public var toggled: SlideAxisMode {
        self == .dropIn ? .alongSeam : .dropIn
    }
}

public enum SlideClearancePreset: Double, CaseIterable, Identifiable, Sendable {
    case tight = 0.20
    case standard = 0.30
    case loose = 0.40

    public var id: Double { rawValue }

    public var label: String {
        switch self {
        case .tight: return "Tight (0.20)"
        case .standard: return "Std (0.30)"
        case .loose: return "Loose (0.40)"
        }
    }
}

public struct SlideAttachment: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var groupID: UUID
    public var name: String
    public var role: SlideRole
    public var profile: SlideProfile

    /// Origin on the Groove part's mating face plane at the center of the slide (host-local mm).
    public var origin: SIMD3<Double>
    /// Unit vector pointing FROM the Rail part INTO the Groove part (insertion depth direction +X).
    public var insertDirection: SIMD3<Double>
    /// Unit vector along which the two parts slide together/apart (slide travel axis +Z).
    public var slideDirection: SIMD3<Double>

    /// How deep the rail protrudes into the groove (mm).
    public var depth: Double
    /// Widest head width of the dovetail/T-slot cross-section (mm).
    public var headWidth: Double
    /// Total length of the rail & groove along `slideDirection` (mm).
    public var length: Double
    /// Print clearance on all mating walls (mm).
    public var clearance: Double
    /// Existing gap between Rail part's mating face and Groove part's mating face (0 if touching flush).
    public var seamGap: Double
    /// Anchor depth extending back into the Rail host solid for seamless manifold union (mm).
    public var weldDepth: Double
    /// When true, closes the `-slideDirection` end of the groove so the sliding piece stops flush and cannot slip out the far end.
    public var hasEndStop: Bool
    /// Current test-slide travel offset along `slideDirection` (mm; 0 = locked flush).
    public var testSlideMM: Double

    public init(
        id: UUID = UUID(),
        groupID: UUID = UUID(),
        name: String = "Slide",
        role: SlideRole,
        profile: SlideProfile = .dovetail,
        origin: SIMD3<Double>,
        insertDirection: SIMD3<Double>,
        slideDirection: SIMD3<Double>,
        depth: Double = 5.0,
        headWidth: Double = 10.0,
        length: Double = 24.0,
        clearance: Double = 0.30,
        seamGap: Double = 0.0,
        weldDepth: Double = 1.2,
        hasEndStop: Bool = false,
        testSlideMM: Double = 0.0
    ) {
        self.id = id
        self.groupID = groupID
        self.name = name
        self.role = role
        self.profile = profile
        self.origin = origin
        self.insertDirection = simd_length(insertDirection) > 1e-6 ? simd_normalize(insertDirection) : SIMD3(1, 0, 0)
        self.slideDirection = simd_length(slideDirection) > 1e-6 ? simd_normalize(slideDirection) : SIMD3(0, 0, 1)
        self.depth = depth
        self.headWidth = headWidth
        self.length = length
        self.clearance = clearance
        self.seamGap = seamGap
        self.weldDepth = weldDepth
        self.hasEndStop = hasEndStop
        self.testSlideMM = testSlideMM
    }
}

public struct PartNode: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var color: PartColor
    public var transform: Transform3D
    public var content: PartContent
    public var holes: [HoleSpec]
    /// Optional non-destructive Screwify helical thread engraving on this object's outer perimeter.
    public var thread: ThreadSpec?
    /// Non-destructive 3D-printable barrel hinges attached to edges of this object.
    public var hinges: [HingeAttachment]
    /// Non-destructive interlocking Dovetail / T-Slot slide rails & grooves attached to this object.
    public var slides: [SlideAttachment]
    /// Non-destructive 3D embossed, engraved, or cut-through text stamped on faces of this object.
    public var texts: [TextAttachment]
    /// Non-destructive honeycomb plastic-saver cutout grids applied to faces of this object.
    public var honeycombs: [HoneycombAttachment]
    /// Non-destructive Sweet Teeth strips (Zip-Tie Ratchet, Gear Rack, Grip Serrations, Square Detents) on faces.
    public var sweetTeeth: [SweetTeethAttachment]
    /// Optional non-destructive Hollow / Shell enclosure modifier (exact wall & floor thickness).
    public var shell: ShellSpec?
    /// Optional non-destructive 45° top/bottom edge chamfer (eliminates sharp corners & elephant's foot).
    public var bevel: EdgeBevelSpec?
    /// Optional non-destructive Morpho organic deformation & 3D clay sculpt stack.
    public var morpho: MorphoSpec?
    public var isVisible: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        color: PartColor = .studioBlue,
        transform: Transform3D = .identity,
        content: PartContent,
        holes: [HoleSpec] = [],
        thread: ThreadSpec? = nil,
        hinges: [HingeAttachment] = [],
        slides: [SlideAttachment] = [],
        texts: [TextAttachment] = [],
        honeycombs: [HoneycombAttachment] = [],
        sweetTeeth: [SweetTeethAttachment] = [],
        shell: ShellSpec? = nil,
        bevel: EdgeBevelSpec? = nil,
        morpho: MorphoSpec? = nil,
        isVisible: Bool = true
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.transform = transform
        self.content = content
        self.holes = holes
        self.thread = thread
        self.hinges = hinges
        self.slides = slides
        self.texts = texts
        self.honeycombs = honeycombs
        self.sweetTeeth = sweetTeeth
        self.shell = shell
        self.bevel = bevel
        self.morpho = morpho
        self.isVisible = isVisible
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, color, transform, content, holes, thread, hinges, slides, texts, honeycombs, sweetTeeth, shell, bevel, morpho, isVisible
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Part"
        self.color = try c.decodeIfPresent(PartColor.self, forKey: .color) ?? .studioBlue
        self.transform = try c.decodeIfPresent(Transform3D.self, forKey: .transform) ?? .identity
        self.content = try c.decode(PartContent.self, forKey: .content)
        self.holes = try c.decodeIfPresent([HoleSpec].self, forKey: .holes) ?? []
        self.thread = try c.decodeIfPresent(ThreadSpec.self, forKey: .thread)
        self.hinges = try c.decodeIfPresent([HingeAttachment].self, forKey: .hinges) ?? []
        self.slides = try c.decodeIfPresent([SlideAttachment].self, forKey: .slides) ?? []
        self.texts = try c.decodeIfPresent([TextAttachment].self, forKey: .texts) ?? []
        self.honeycombs = try c.decodeIfPresent([HoneycombAttachment].self, forKey: .honeycombs) ?? []
        self.sweetTeeth = try c.decodeIfPresent([SweetTeethAttachment].self, forKey: .sweetTeeth) ?? []
        self.shell = try c.decodeIfPresent(ShellSpec.self, forKey: .shell)
        self.bevel = try c.decodeIfPresent(EdgeBevelSpec.self, forKey: .bevel)
        self.morpho = try c.decodeIfPresent(MorphoSpec.self, forKey: .morpho)
        self.isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
    }

    public static func makePrimitive(
        kind: ShapeKind,
        name: String? = nil,
        color: PartColor = .studioBlue,
        positionXY: SIMD2<Double> = .zero
    ) -> PartNode {
        let spec = PrimitiveSpec.defaultSpec(for: kind)
        let height = spec.nominalSize.z
        return PartNode(
            name: name ?? kind.displayName,
            color: color,
            transform: Transform3D(position: SIMD3<Double>(positionXY.x, positionXY.y, height * 0.5)),
            content: .primitive(spec)
        )
    }

    /// Spawns a ready-to-print lightweight Honeycomb Plate (60 × 44 × 6 mm) with an editable honeycomb grid!
    public static func makeHoneycombPlate(
        name: String = "Honeycomb Plate",
        color: PartColor = .amber,
        positionXY: SIMD2<Double> = .zero
    ) -> PartNode {
        let spec = PrimitiveSpec(kind: .roundedBox, width: 60, depth: 44, height: 6, cornerRadius: 4)
        let hc = HoneycombAttachment(
            name: "Honeycomb Grid",
            surfacePoint: SIMD3<Double>(0, 0, 3.0),
            surfaceNormal: SIMD3<Double>(0, 0, 1),
            cellSizeMM: 8.0,
            wallThicknessMM: 1.8,
            outerBorderMM: 3.5,
            isThrough: true
        )
        return PartNode(
            name: name,
            color: color,
            transform: Transform3D(position: SIMD3<Double>(positionXY.x, positionXY.y, 3.0)),
            content: .primitive(spec),
            honeycombs: [hc]
        )
    }

    /// Spawns standalone 3D-printable text resting flat on Z = 0 (with optional backing plaque).
    public static func makeStandaloneText(
        spec: Text3DSpec = Text3DSpec(),
        name: String? = nil,
        color: PartColor = .studioBlue,
        positionXY: SIMD2<Double> = .zero
    ) -> PartNode {
        let totalH = spec.hasBackingPlate ? (max(0.8, spec.backingThicknessMM) + max(0.8, spec.heightMM)) : max(0.8, spec.heightMM)
        let cleanTitle = spec.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return PartNode(
            name: name ?? (cleanTitle.isEmpty ? "3D Text" : "Text \"\(cleanTitle)\""),
            color: color,
            transform: Transform3D(position: SIMD3<Double>(positionXY.x, positionXY.y, totalH * 0.5)),
            content: .text3D(spec)
        )
    }

    /// Spawns a precision 3D-printable Involute Gear resting flat on Z = 0.
    public static func makeGear(
        spec: GearSpec = GearSpec(),
        name: String? = nil,
        color: PartColor = .amber,
        positionXY: SIMD2<Double> = .zero
    ) -> PartNode {
        let styleTag = spec.style == .spur ? "Gear" : "\(spec.style.displayName) Gear"
        return PartNode(
            name: name ?? "\(styleTag) \(spec.teeth)T",
            color: color,
            transform: Transform3D(position: SIMD3<Double>(positionXY.x, positionXY.y, spec.thicknessMM * 0.5)),
            content: .gear(spec)
        )
    }

    /// Spawns a 1-piece 3D-printable Zip-Tie Strap resting flat on Z = 0 with Ratchet Sweet Teeth & Locking Head!
    public static func makeZipTie(
        lengthMM: Double = 110.0,
        widthMM: Double = 8.0,
        thicknessMM: Double = 1.6,
        name: String = "Zip-Tie Strap",
        color: PartColor = .coral,
        positionXY: SIMD2<Double> = .zero
    ) -> PartNode {
        let strapLen = max(40.0, lengthMM)
        let strapW = max(4.0, widthMM)
        let strapH = max(1.0, thicknessMM)
        let headLen = max(8.5, strapW + 2.0)
        let headW = strapW + 4.4
        let headH = strapH + 5.2

        let strap = PartNode(
            name: "Zip-Tie Strap Body",
            color: color,
            transform: Transform3D(position: SIMD3<Double>(0, 0, strapH * 0.5)),
            content: .primitive(PrimitiveSpec(kind: .roundedBox, width: strapLen, depth: strapW, height: strapH, cornerRadius: min(2.0, strapW * 0.35)))
        )

        // Locking head with rectangular feed-through slot on the -X end
        let headX = -(strapLen * 0.5 + headLen * 0.5 - 2.0)
        let feedSlot = HoleSpec(
            name: "Strap Pass-Through",
            shape: .square,
            diameter: strapH + 1.4, // Z slot height (clears strap + ratchet teeth!)
            secondarySize: strapW + 0.8, // Y slot width
            isThrough: true,
            surfacePoint: SIMD3<Double>(headLen * 0.5, 0, 0.5),
            surfaceNormal: SIMD3<Double>(1, 0, 0),
            rotationDeg: 0.0
        )
        let head = PartNode(
            name: "Locking Head",
            color: color,
            transform: Transform3D(position: SIMD3<Double>(headX, 0, headH * 0.5)),
            content: .primitive(PrimitiveSpec(kind: .roundedBox, width: headLen, depth: headW, height: headH, cornerRadius: 2.0)),
            holes: [feedSlot]
        )

        let teethStrip = SweetTeethAttachment(
            name: "Zip-Tie Ratchet Teeth",
            profile: .ratchet,
            mode: .raised,
            pitchMM: 2.2,
            toothHeightMM: 1.0,
            lengthMM: max(20.0, strapLen - 16.0),
            stripWidthMM: max(2.0, strapW - 1.2),
            rotationDeg: 0.0,
            flipDirection: false,
            surfacePoint: SIMD3<Double>(4.0, 0, strapH),
            surfaceNormal: SIMD3<Double>(0, 0, 1)
        )

        return PartNode(
            name: name,
            color: color,
            transform: Transform3D(position: SIMD3<Double>(positionXY.x, positionXY.y, 0.0)),
            content: .boolean(op: .union, children: [strap, head]),
            sweetTeeth: [teethStrip]
        )
    }

    /// Spawns a precision 3D-printable Linear Gear Rack resting flat on Z = 0 (meshes directly with same-module Involute Gears!).
    public static func makeGearRack(
        moduleMM: Double = 2.0,
        teethCount: Int = 12,
        barDepthMM: Double = 9.0,
        thicknessMM: Double = 8.0,
        name: String? = nil,
        color: PartColor = .studioBlue,
        positionXY: SIMD2<Double> = .zero
    ) -> PartNode {
        let m = max(0.8, min(6.0, moduleMM))
        let count = max(4, min(60, teethCount))
        let pitch = Double.pi * m
        let totalLen = Double(count) * pitch
        let toothH = 2.25 * m
        let barD = max(4.0, barDepthMM)
        let thick = max(2.0, thicknessMM)

        let rackTeeth = SweetTeethAttachment(
            name: String(format: "M%.1f Gear Rack (%dT)", m, count),
            profile: .gearRack,
            mode: .raised,
            pitchMM: pitch,
            toothHeightMM: toothH,
            lengthMM: totalLen,
            stripWidthMM: thick,
            rotationDeg: 0.0,
            flipDirection: false,
            surfacePoint: SIMD3<Double>(0, barD * 0.5, 0),
            surfaceNormal: SIMD3<Double>(0, 1, 0)
        )

        return PartNode(
            name: name ?? String(format: "Gear Rack M%.1f (%dT)", m, count),
            color: color,
            transform: Transform3D(position: SIMD3<Double>(positionXY.x, positionXY.y, thick * 0.5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: totalLen, depth: barD, height: thick)),
            sweetTeeth: [rackTeeth]
        )
    }

    public var isBoolean: Bool {
        if case .boolean = content { return true }
        return false
    }

    public var primitiveSpec: PrimitiveSpec? {
        if case .primitive(let spec) = content { return spec }
        return nil
    }
}

public struct PrintBedSpec: Codable, Equatable, Hashable, Sendable {
    public var name: String
    public var width: Double
    public var depth: Double
    public var height: Double

    public init(name: String, width: Double, depth: Double, height: Double) {
        self.name = name
        self.width = width
        self.depth = depth
        self.height = height
    }

    public static let compact180 = PrintBedSpec(name: "180 × 180 mm", width: 180, depth: 180, height: 180)
    public static let standard220 = PrintBedSpec(name: "220 × 220 mm", width: 220, depth: 220, height: 250)
    public static let bambu256 = PrintBedSpec(name: "256 × 256 mm", width: 256, depth: 256, height: 256)
    public static let large300 = PrintBedSpec(name: "300 × 300 mm", width: 300, depth: 300, height: 300)

    public static let presets: [PrintBedSpec] = [.compact180, .standard220, .bambu256, .large300]

    /// Visual spacing (mm) between side-by-side build plates in the live 3D studio.
    public static let plateGapMM: Double = 45.0
    public static let maxPlatesPerRow: Int = 3
    public static let maxBedCount: Int = 6

    /// Returns the world XY center of build plate `index` (`0`-based). Plate 0 is always at `(0, 0)`;
    /// plates 1..2 sit beside it along `+X`, and plates 3..5 wrap neatly into a second row behind along `+Y`.
    public static func plateCenterXY(index: Int, bedWidth: Double, bedDepth: Double) -> SIMD2<Double> {
        let safeIdx = max(0, index)
        let col = safeIdx % maxPlatesPerRow
        let row = safeIdx / maxPlatesPerRow
        let x = Double(col) * (bedWidth + plateGapMM)
        let y = Double(row) * (bedDepth + plateGapMM)
        return SIMD2<Double>(x, y)
    }

    public func plateCenterXY(index: Int) -> SIMD2<Double> {
        Self.plateCenterXY(index: index, bedWidth: width, bedDepth: depth)
    }

    /// Returns the plate index (`0..<bedCount`) whose XY bounds contain `pointXY`, or `nil` if outside all plates.
    public func plateIndex(containing pointXY: SIMD2<Double>, bedCount: Int, marginMM: Double = 0.0) -> Int? {
        let count = max(1, min(Self.maxBedCount, bedCount))
        let halfW = width * 0.5 + marginMM
        let halfD = depth * 0.5 + marginMM
        for i in 0..<count {
            let c = plateCenterXY(index: i)
            if abs(pointXY.x - c.x) <= halfW && abs(pointXY.y - c.y) <= halfD {
                return i
            }
        }
        return nil
    }

    /// Returns the closest plate index (`0..<bedCount`) to `pointXY`.
    public func nearestPlateIndex(to pointXY: SIMD2<Double>, bedCount: Int) -> Int {
        let count = max(1, min(Self.maxBedCount, bedCount))
        var bestIdx = 0
        var bestDist = Double.greatestFiniteMagnitude
        for i in 0..<count {
            let c = plateCenterXY(index: i)
            let d = hypot(pointXY.x - c.x, pointXY.y - c.y)
            if d < bestDist {
                bestDist = d
                bestIdx = i
            }
        }
        return bestIdx
    }

    /// Returns true if `box` sits completely within build plate `index` (including Z height).
    public func fits(box: BoundingBox3D, onPlate index: Int) -> Bool {
        guard !box.isEmpty else { return true }
        let c = plateCenterXY(index: index)
        let halfW = width * 0.5 + 0.2
        let halfD = depth * 0.5 + 0.2
        let maxH = height + 0.2
        return box.min.x >= c.x - halfW && box.max.x <= c.x + halfW &&
               box.min.y >= c.y - halfD && box.max.y <= c.y + halfD &&
               box.min.z >= -0.25 && box.max.z <= maxH
    }

    /// Returns the index of the first build plate (`0..<bedCount`) that completely fits `box`, or `nil`.
    public func fitsAnyPlate(box: BoundingBox3D, bedCount: Int) -> Int? {
        let count = max(1, min(Self.maxBedCount, bedCount))
        for i in 0..<count {
            if fits(box: box, onPlate: i) {
                return i
            }
        }
        return nil
    }

    /// Combined world bounding box enclosing all `bedCount` side-by-side build plates at Z = 0.
    public func combinedBounds(bedCount: Int) -> BoundingBox3D {
        let count = max(1, min(Self.maxBedCount, bedCount))
        var minP = SIMD3<Double>(repeating: .greatestFiniteMagnitude)
        var maxP = SIMD3<Double>(repeating: -.greatestFiniteMagnitude)
        let halfW = width * 0.5
        let halfD = depth * 0.5
        for i in 0..<count {
            let c = plateCenterXY(index: i)
            minP = simd_min(minP, SIMD3<Double>(c.x - halfW, c.y - halfD, 0))
            maxP = simd_max(maxP, SIMD3<Double>(c.x + halfW, c.y + halfD, 0))
        }
        return BoundingBox3D(min: minP, max: maxP)
    }
}

public struct DesignDocument: Codable, Equatable, Sendable {
    public var name: String
    public var printBed: PrintBedSpec
    /// Number of side-by-side build plates visible in the live 3D workspace (`1...6`).
    public var bedCount: Int
    public var parts: [PartNode]
    /// Assemblo saved assembled transforms (keyed by PartNode.id.uuidString) so users can toggle seamlessly
    /// between "Assembled View" and "Flat on Print Bed" without ever losing their assembled layout!
    public var assembledPoseSnapshots: [String: Transform3D]
    /// Whether the document is currently showing its flat-on-bed Print Layout (toggleable back to Assembled!).
    public var isPrintLayoutActive: Bool
    /// v1.5.0 Print Prep settings (built-in 3D-printable Brim / Mouse Ears & Breakaway Supports exported into STL/3MF!).
    public var printPrep: PrintPrepSpec
    /// v1.9.0 Sketch Me 2.5D multi-sketch & reference-image blueprint workspace saved right inside the `.ezy3d` project.
    public var sketchStudio: SketchDocument

    public init(
        name: String = "Untitled",
        printBed: PrintBedSpec = .standard220,
        bedCount: Int = 1,
        parts: [PartNode] = [],
        assembledPoseSnapshots: [String: Transform3D] = [:],
        isPrintLayoutActive: Bool = false,
        printPrep: PrintPrepSpec = PrintPrepSpec(),
        sketchStudio: SketchDocument = SketchDocument()
    ) {
        self.name = name
        self.printBed = printBed
        self.bedCount = max(1, min(PrintBedSpec.maxBedCount, bedCount))
        self.parts = parts
        self.assembledPoseSnapshots = assembledPoseSnapshots
        self.isPrintLayoutActive = isPrintLayoutActive
        self.printPrep = printPrep
        self.sketchStudio = sketchStudio
    }

    private enum CodingKeys: String, CodingKey {
        case name, printBed, bedCount, parts, assembledPoseSnapshots, isPrintLayoutActive, printPrep, sketchStudio
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled"
        printBed = try c.decodeIfPresent(PrintBedSpec.self, forKey: .printBed) ?? .standard220
        bedCount = max(1, min(PrintBedSpec.maxBedCount, try c.decodeIfPresent(Int.self, forKey: .bedCount) ?? 1))
        parts = try c.decodeIfPresent([PartNode].self, forKey: .parts) ?? []
        assembledPoseSnapshots = try c.decodeIfPresent([String: Transform3D].self, forKey: .assembledPoseSnapshots) ?? [:]
        isPrintLayoutActive = try c.decodeIfPresent(Bool.self, forKey: .isPrintLayoutActive) ?? false
        printPrep = try c.decodeIfPresent(PrintPrepSpec.self, forKey: .printPrep) ?? PrintPrepSpec()
        sketchStudio = try c.decodeIfPresent(SketchDocument.self, forKey: .sketchStudio) ?? SketchDocument()
    }
}
