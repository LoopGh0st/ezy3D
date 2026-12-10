import Foundation
import simd

// MARK: - 2.5D Orthographic View Planes

/// The six orthographic 2D drawing planes surrounding a 3D sketch volume.
/// Coordinates match ezy3D's right-handed world space: `+X` right, `+Y` back/depth, `+Z` up.
public enum SketchViewPlane: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case top
    case front
    case right
    case left
    case back
    case bottom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .top:    return "Top"
        case .front:  return "Front"
        case .right:  return "Right"
        case .left:   return "Left"
        case .back:   return "Back"
        case .bottom: return "Bottom"
        }
    }

    public var shortLabel: String {
        switch self {
        case .top:    return "TOP"
        case .front:  return "FRONT"
        case .right:  return "RIGHT"
        case .left:   return "LEFT"
        case .back:   return "BACK"
        case .bottom: return "BOTTOM"
        }
    }

    public var axisLabels: (u: String, v: String, depth: String) {
        switch self {
        case .top:    return ("X", "Y", "Z")
        case .bottom: return ("X", "-Y", "-Z")
        case .front:  return ("X", "Z", "-Y")
        case .back:   return ("-X", "Z", "Y")
        case .right:  return ("Y", "Z", "X")
        case .left:   return ("-Y", "Z", "-X")
        }
    }

    /// Orthonormal right-handed basis `(uAxis, vAxis, outwardNormal)` in 3D millimeter space.
    /// `cross(uAxis, vAxis) == outwardNormal` for all six planes.
    public var basis: (u: SIMD3<Double>, v: SIMD3<Double>, normal: SIMD3<Double>) {
        switch self {
        case .top:
            return (SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1))
        case .bottom:
            return (SIMD3(1, 0, 0), SIMD3(0, -1, 0), SIMD3(0, 0, -1))
        case .front:
            return (SIMD3(1, 0, 0), SIMD3(0, 0, 1), SIMD3(0, -1, 0))
        case .back:
            return (SIMD3(-1, 0, 0), SIMD3(0, 0, 1), SIMD3(0, 1, 0))
        case .right:
            return (SIMD3(0, 1, 0), SIMD3(0, 0, 1), SIMD3(1, 0, 0))
        case .left:
            return (SIMD3(0, -1, 0), SIMD3(0, 0, 1), SIMD3(-1, 0, 0))
        }
    }

    /// Euler XYZ degrees (`Transform3D.rotationDeg`) mapping local `(X, Y, Z)` -> `(u, v, normal)`.
    /// Matches `Transform3D.matrix` (`Rz * Ry * Rx`).
    public var localToWorldRotationDeg: SIMD3<Double> {
        switch self {
        case .top:    return SIMD3(0, 0, 0)
        case .bottom: return SIMD3(180, 0, 0)
        case .front:  return SIMD3(90, 0, 0)
        case .back:   return SIMD3(90, 0, 180)
        case .right:  return SIMD3(90, 0, 90)
        case .left:   return SIMD3(90, 0, -90)
        }
    }

    /// Maps a 2D point `(u, v)` on this plane plus a signed `depthAlongNormal` (relative to the sketch origin)
    /// into 3D sketch-local millimeter space.
    /// Note: For side views (`front`, `back`, `left`, `right`), `v = 0` corresponds to the print bed (`Z = 0`),
    /// whereas for `top`/`bottom`, `(0, 0)` is centered over the sketch origin.
    public func point3D(uv: SIMD2<Double>, depthAlongNormal: Double) -> SIMD3<Double> {
        let b = basis
        return b.u * uv.x + b.v * uv.y + b.normal * depthAlongNormal
    }

    /// Projects a 3D point in sketch-local space onto this plane's 2D `(u, v)` coordinates.
    public func project(point3D p: SIMD3<Double>) -> SIMD2<Double> {
        let b = basis
        return SIMD2(simd_dot(p, b.u), simd_dot(p, b.v))
    }

    /// Opposite orthographic face (e.g. `top` <-> `bottom`, `left` <-> `right`).
    public var opposite: SketchViewPlane {
        switch self {
        case .top:    return .bottom
        case .bottom: return .top
        case .front:  return .back
        case .back:   return .front
        case .right:  return .left
        case .left:   return .right
        }
    }

    /// True if this plane is vertical (Z is the vertical `v` axis).
    public var isSideElevation: Bool {
        switch self {
        case .front, .back, .left, .right: return true
        case .top, .bottom: return false
        }
    }
}

// MARK: - Semantic CAD Item Types

public enum SketchItemKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case solid
    case hole
    case screwHole
    case screw
    case gear
    case hinge
    case note

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .solid:     return "Solid"
        case .hole:      return "Hole"
        case .screwHole: return "Screw Hole"
        case .screw:     return "Screw"
        case .gear:      return "Gear"
        case .hinge:     return "Hinge"
        case .note:      return "Note"
        }
    }

    public var symbolName: String {
        switch self {
        case .solid:     return "square.on.square"
        case .hole:      return "circle.dashed"
        case .screwHole: return "record.circle"
        case .screw:     return "cylinder.split.1x2"
        case .gear:      return "gearshape.fill"
        case .hinge:     return "rectangle.split.2x1"
        case .note:      return "text.bubble"
        }
    }

    /// Consistent studio palette RGBA for canvas drawing, 3D Angled view, and exported AI/MCP sheets.
    public var colorRGBA: (r: Double, g: Double, b: Double, a: Double) {
        switch self {
        case .solid:     return (0.28, 0.58, 0.96, 1.0) // Studio Blue
        case .hole:      return (0.95, 0.34, 0.32, 1.0) // Crimson Red
        case .screwHole: return (0.98, 0.52, 0.22, 1.0) // Deep Orange
        case .screw:     return (1.00, 0.70, 0.20, 1.0) // Warm Gold-Orange
        case .gear:      return (0.94, 0.78, 0.24, 1.0) // Amber Yellow
        case .hinge:     return (0.26, 0.80, 0.52, 1.0) // Mint Green
        case .note:      return (0.86, 0.44, 0.94, 1.0) // Lavender Pink
        }
    }
}

/// How a `.solid` item on a 2D view combines with solids on other views inside the same sketch.
public enum SketchSolidMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case add
    case carve

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .add:   return "Add to Face"
        case .carve: return "Carve Silhouette"
        }
    }
}

// MARK: - 2D Shape Geometry (Exact Millimeters on a View Plane)

public enum SketchShapeGeometry: Codable, Equatable, Hashable, Sendable {
    case rectangle(center: SIMD2<Double>, size: SIMD2<Double>, cornerRadius: Double)
    case circle(center: SIMD2<Double>, diameter: Double)
    case polygon(points: [SIMD2<Double>], isClosed: Bool)
    case line(start: SIMD2<Double>, end: SIMD2<Double>)

    public var bounds2D: (min: SIMD2<Double>, max: SIMD2<Double>) {
        switch self {
        case .rectangle(let c, let s, _):
            let half = SIMD2(max(0.5, abs(s.x)) * 0.5, max(0.5, abs(s.y)) * 0.5)
            return (c - half, c + half)
        case .circle(let c, let d):
            let r = max(0.5, abs(d) * 0.5)
            return (c - SIMD2(r, r), c + SIMD2(r, r))
        case .polygon(let pts, _):
            guard let first = pts.first else {
                return (.zero, .zero)
            }
            var mn = first
            var mx = first
            for p in pts.dropFirst() {
                mn = SIMD2(min(mn.x, p.x), min(mn.y, p.y))
                mx = SIMD2(max(mx.x, p.x), max(mx.y, p.y))
            }
            return (mn, mx)
        case .line(let a, let b):
            return (SIMD2(min(a.x, b.x), min(a.y, b.y)), SIMD2(max(a.x, b.x), max(a.y, b.y)))
        }
    }

    public var center2D: SIMD2<Double> {
        let b = bounds2D
        return (b.min + b.max) * 0.5
    }

    public var size2D: SIMD2<Double> {
        let b = bounds2D
        return b.max - b.min
    }

    public mutating func translate(by delta: SIMD2<Double>) {
        switch self {
        case .rectangle(let c, let s, let r):
            self = .rectangle(center: c + delta, size: s, cornerRadius: r)
        case .circle(let c, let d):
            self = .circle(center: c + delta, diameter: d)
        case .polygon(let pts, let closed):
            self = .polygon(points: pts.map { $0 + delta }, isClosed: closed)
        case .line(let a, let b):
            self = .line(start: a + delta, end: b + delta)
        }
    }

    /// Samples the 2D shape into a clean polyline for 3D Angled projection, rendering, and hit-testing.
    public func sampledOutline(circleSegments: Int = 36) -> (points: [SIMD2<Double>], isClosed: Bool) {
        switch self {
        case .rectangle(let c, let s, let cr):
            let hw = max(0.5, abs(s.x) * 0.5)
            let hh = max(0.5, abs(s.y) * 0.5)
            let r = min(max(0, cr), min(hw, hh) * 0.95)
            if r < 0.2 {
                return ([
                    SIMD2(c.x - hw, c.y - hh),
                    SIMD2(c.x + hw, c.y - hh),
                    SIMD2(c.x + hw, c.y + hh),
                    SIMD2(c.x - hw, c.y + hh)
                ], true)
            }
            var pts: [SIMD2<Double>] = []
            let segs = 6
            let corners: [(SIMD2<Double>, Double)] = [
                (SIMD2(c.x + hw - r, c.y - hh + r), -Double.pi * 0.5),
                (SIMD2(c.x + hw - r, c.y + hh - r), 0.0),
                (SIMD2(c.x - hw + r, c.y + hh - r), Double.pi * 0.5),
                (SIMD2(c.x - hw + r, c.y - hh + r), Double.pi)
            ]
            for (center, startAng) in corners {
                for i in 0...segs {
                    let a = startAng + (Double(i) / Double(segs)) * (Double.pi * 0.5)
                    pts.append(center + SIMD2(cos(a) * r, sin(a) * r))
                }
            }
            return (pts, true)

        case .circle(let c, let d):
            let r = max(0.5, abs(d) * 0.5)
            let n = max(12, circleSegments)
            var pts: [SIMD2<Double>] = []
            pts.reserveCapacity(n)
            for i in 0..<n {
                let a = (Double(i) / Double(n)) * Double.pi * 2.0
                pts.append(c + SIMD2(cos(a) * r, sin(a) * r))
            }
            return (pts, true)

        case .polygon(let pts, let closed):
            return (pts, closed)

        case .line(let a, let b):
            return ([a, b], false)
        }
    }

    public func hitTest(point p: SIMD2<Double>, toleranceMM: Double) -> Bool {
        switch self {
        case .rectangle(let c, let s, _):
            let hw = max(0.5, abs(s.x) * 0.5) + toleranceMM
            let hh = max(0.5, abs(s.y) * 0.5) + toleranceMM
            return abs(p.x - c.x) <= hw && abs(p.y - c.y) <= hh

        case .circle(let c, let d):
            let r = max(0.5, abs(d) * 0.5) + toleranceMM
            return hypot(p.x - c.x, p.y - c.y) <= r

        case .line(let a, let b):
            return Self.distancePointToSegment(p, a, b) <= toleranceMM

        case .polygon(let pts, let closed):
            guard !pts.isEmpty else { return false }
            if pts.count == 1 { return hypot(p.x - pts[0].x, p.y - pts[0].y) <= toleranceMM }
            let count = closed ? pts.count : pts.count - 1
            for i in 0..<count {
                let a = pts[i]
                let b = pts[(i + 1) % pts.count]
                if Self.distancePointToSegment(p, a, b) <= toleranceMM { return true }
            }
            if closed, Self.pointInPolygon(p, polygon: pts) { return true }
            return false
        }
    }

    private static func distancePointToSegment(_ p: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        let ab = b - a
        let len2 = simd_length_squared(ab)
        guard len2 > 1e-10 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = min(1.0, max(0.0, simd_dot(p - a, ab) / len2))
        let proj = a + ab * t
        return hypot(p.x - proj.x, p.y - proj.y)
    }

    private static func pointInPolygon(_ p: SIMD2<Double>, polygon: [SIMD2<Double>]) -> Bool {
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let pi = polygon[i]
            let pj = polygon[j]
            if ((pi.y > p.y) != (pj.y > p.y)) &&
                (p.x < (pj.x - pi.x) * (p.y - pi.y) / ((pj.y - pi.y) + 1e-12) + pi.x) {
                inside.toggle()
            }
            j = i
        }
        return inside
    }
}

// MARK: - Sketch Item

public struct SketchItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var plane: SketchViewPlane
    public var kind: SketchItemKind
    public var label: String
    public var geometry: SketchShapeGeometry

    // Extrusion & depth controls
    public var thicknessMM: Double
    public var isThrough: Bool
    public var solidMode: SketchSolidMode
    /// Optional signed offset along the plane's outward normal (mm).
    public var planeOffsetMM: Double

    // Screw / Screw Hole parameters
    public var metricSize: MetricScrewSize?
    public var screwHoleStyle: ScrewHoleStyle
    public var customDiameterMM: Double?
    public var threadPitchMM: Double
    public var screwLengthMM: Double

    // Gear parameters
    public var gearTeeth: Int
    public var gearModuleMM: Double
    public var gearStyle: GearStyle
    public var gearBoreMM: Double

    // Hinge parameters
    public var hingeKnuckles: Int
    public var hingeBarrelDiameterMM: Double
    public var hingeClearanceMM: Double

    // Freeform note text for AI/MCP
    public var noteText: String

    public init(
        id: UUID = UUID(),
        plane: SketchViewPlane,
        kind: SketchItemKind,
        label: String = "",
        geometry: SketchShapeGeometry,
        thicknessMM: Double = 12.0,
        isThrough: Bool = true,
        solidMode: SketchSolidMode = .add,
        planeOffsetMM: Double = 0.0,
        metricSize: MetricScrewSize? = .m4,
        screwHoleStyle: ScrewHoleStyle = .clearance,
        customDiameterMM: Double? = nil,
        threadPitchMM: Double = 1.25,
        screwLengthMM: Double = 16.0,
        gearTeeth: Int = 20,
        gearModuleMM: Double = 1.5,
        gearStyle: GearStyle = .herringbone,
        gearBoreMM: Double = 5.0,
        hingeKnuckles: Int = 5,
        hingeBarrelDiameterMM: Double = 6.0,
        hingeClearanceMM: Double = 0.35,
        noteText: String = ""
    ) {
        self.id = id
        self.plane = plane
        self.kind = kind
        self.label = label
        self.geometry = geometry
        self.thicknessMM = thicknessMM
        self.isThrough = isThrough
        self.solidMode = solidMode
        self.planeOffsetMM = planeOffsetMM
        self.metricSize = metricSize
        self.screwHoleStyle = screwHoleStyle
        self.customDiameterMM = customDiameterMM
        self.threadPitchMM = threadPitchMM
        self.screwLengthMM = screwLengthMM
        self.gearTeeth = gearTeeth
        self.gearModuleMM = gearModuleMM
        self.gearStyle = gearStyle
        self.gearBoreMM = gearBoreMM
        self.hingeKnuckles = hingeKnuckles
        self.hingeBarrelDiameterMM = hingeBarrelDiameterMM
        self.hingeClearanceMM = hingeClearanceMM
        self.noteText = noteText
    }

    public var resolvedTitle: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        switch kind {
        case .solid:
            let sz = geometry.size2D
            return String(format: "Solid %.0f×%.0f", sz.x, sz.y)
        case .hole:
            if case .circle(_, let d) = geometry {
                return String(format: "Hole Ø%.1f", d)
            }
            let sz = geometry.size2D
            return String(format: "Cutout %.0f×%.0f", sz.x, sz.y)
        case .screwHole:
            if let m = metricSize { return "\(m.displayName) Screw Hole" }
            let d = customDiameterMM ?? max(2.0, geometry.size2D.x)
            return String(format: "Screw Hole Ø%.1f", d)
        case .screw:
            if let m = metricSize { return "\(m.displayName) Screw" }
            let d = customDiameterMM ?? max(2.0, geometry.size2D.x)
            return String(format: "Screw Ø%.1f", d)
        case .gear:
            return "\(gearTeeth)T \(gearStyle.displayName) Gear"
        case .hinge:
            return "Hinge (\(hingeKnuckles)k)"
        case .note:
            let n = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
            return n.isEmpty ? "Note" : n
        }
    }

    public var effectiveDiameterMM: Double {
        if let custom = customDiameterMM, custom >= 1.5 { return custom }
        if kind == .screw, let m = metricSize { return m.nominalDiameterMM }
        if kind == .screwHole, let m = metricSize {
            switch screwHoleStyle {
            case .clearance:     return m.clearanceDiameterMM
            case .selfTapping:   return m.selfTappingDiameterMM
            case .heatSetInsert: return m.heatSetInsertSpec.diameterMM
            case .printedThread: return m.nominalDiameterMM + 0.45
            }
        }
        if case .circle(_, let d) = geometry { return max(1.5, d) }
        return max(1.5, min(geometry.size2D.x, geometry.size2D.y))
    }

    public var dimensionSummary: String {
        switch kind {
        case .solid:
            let s = geometry.size2D
            return String(format: "%.1f×%.1f×%.1f mm (%@)", s.x, s.y, thicknessMM, solidMode == .carve ? "Carve" : "Add")
        case .hole:
            if case .circle(_, let d) = geometry {
                return isThrough ? String(format: "Ø%.1f mm thru", d) : String(format: "Ø%.1f × %.1f mm", d, thicknessMM)
            }
            let s = geometry.size2D
            return isThrough ? String(format: "%.1f×%.1f mm thru", s.x, s.y) : String(format: "%.1f×%.1f × %.1f mm", s.x, s.y, thicknessMM)
        case .screwHole:
            let tag = metricSize?.displayName ?? String(format: "Ø%.1f", effectiveDiameterMM)
            return "\(tag) \(screwHoleStyle.displayName)"
        case .screw:
            let tag = metricSize?.displayName ?? String(format: "Ø%.1f", effectiveDiameterMM)
            return String(format: "%@ × %.0f mm", tag, screwLengthMM)
        case .gear:
            let pitchD = Double(gearTeeth) * gearModuleMM
            return String(format: "%dT m=%.2f Ø%.1f × %.1f mm", gearTeeth, gearModuleMM, pitchD, thicknessMM)
        case .hinge:
            let len: Double
            if case .line(let a, let b) = geometry { len = hypot(b.x - a.x, b.y - a.y) }
            else { len = max(geometry.size2D.x, geometry.size2D.y) }
            return String(format: "%.1f mm · %d knuckles", len, hingeKnuckles)
        case .note:
            return noteText.isEmpty ? "AI Annotation" : noteText
        }
    }
}

// MARK: - Reference Image (First-Class Per-View Photo & 3D Snapshot Underlay)

public struct SketchReferenceImage: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var fileName: String
    public var mimeType: String
    /// Compressed PNG or JPEG encoded as Base64 so `.ezy3d` projects & MCP snapshots are 100% self-contained.
    public var imageDataBase64: String
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Position of the image center on the 2D orthographic millimeter canvas.
    public var centerMM: SIMD2<Double>
    /// Real-world millimeter dimensions (calibrated via the 1-Line Scale Ruler!).
    public var widthMM: Double
    public var heightMM: Double
    public var opacity: Double
    public var rotationDeg: Double
    public var flipHorizontal: Bool
    public var isVisible: Bool
    public var isSnapshotFrom3D: Bool

    public init(
        id: UUID = UUID(),
        fileName: String,
        mimeType: String = "image/jpeg",
        imageDataBase64: String,
        pixelWidth: Int,
        pixelHeight: Int,
        centerMM: SIMD2<Double> = .zero,
        widthMM: Double = 80.0,
        heightMM: Double = 80.0,
        opacity: Double = 0.55,
        rotationDeg: Double = 0.0,
        flipHorizontal: Bool = false,
        isVisible: Bool = true,
        isSnapshotFrom3D: Bool = false
    ) {
        self.id = id
        self.fileName = fileName
        self.mimeType = mimeType
        self.imageDataBase64 = imageDataBase64
        self.pixelWidth = max(1, pixelWidth)
        self.pixelHeight = max(1, pixelHeight)
        self.centerMM = centerMM
        self.widthMM = max(5.0, widthMM)
        self.heightMM = max(5.0, heightMM)
        self.opacity = min(1.0, max(0.05, opacity))
        self.rotationDeg = rotationDeg
        self.flipHorizontal = flipHorizontal
        self.isVisible = isVisible
        self.isSnapshotFrom3D = isSnapshotFrom3D
    }

    public var decodedData: Data? {
        Data(base64Encoded: imageDataBase64)
    }

    /// Applies 1-line real-world scale calibration: if the user clicked two points `drawnDistanceMM` apart
    /// on the canvas and entered `realWorldLengthMM`, scales width & height uniformly around `centerMM`.
    public mutating func calibrateScale(drawnDistanceMM: Double, realWorldLengthMM: Double) {
        guard drawnDistanceMM > 0.25, realWorldLengthMM > 0.25 else { return }
        let factor = min(20.0, max(0.05, realWorldLengthMM / drawnDistanceMM))
        widthMM = max(5.0, widthMM * factor)
        heightMM = max(5.0, heightMM * factor)
    }
}

// MARK: - Multi-Sketch Layer (One Logical Part / Sub-Assembly inside Sketch Me)

public struct SketchLayer: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var color: PartColor
    public var isVisible: Bool
    public var notes: String
    /// 3D world offset (mm) of this sketch relative to the workspace origin.
    public var offsetMM: SIMD3<Double>
    /// Default extrusion depth (mm) for solids drawn in this sketch.
    public var defaultThicknessMM: Double
    /// Visual card position (points) on the Multi-Sketch `Board` connection overview.
    public var boardCardPosition: SIMD2<Double>
    public var items: [SketchItem]
    /// Optional reference photo or 3D snapshot attached per orthographic view plane.
    public var referenceImages: [String: SketchReferenceImage] // keyed by SketchViewPlane.rawValue for clean JSON Codable!

    public init(
        id: UUID = UUID(),
        name: String = "Sketch 1",
        color: PartColor = .studioBlue,
        isVisible: Bool = true,
        notes: String = "",
        offsetMM: SIMD3<Double> = .zero,
        defaultThicknessMM: Double = 16.0,
        boardCardPosition: SIMD2<Double> = SIMD2(180, 220),
        items: [SketchItem] = [],
        referenceImages: [String: SketchReferenceImage] = [:]
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.isVisible = isVisible
        self.notes = notes
        self.offsetMM = offsetMM
        self.defaultThicknessMM = max(1.0, defaultThicknessMM)
        self.boardCardPosition = boardCardPosition
        self.items = items
        self.referenceImages = referenceImages
    }

    public func referenceImage(for plane: SketchViewPlane) -> SketchReferenceImage? {
        referenceImages[plane.rawValue]
    }

    public mutating func setReferenceImage(_ image: SketchReferenceImage?, for plane: SketchViewPlane) {
        if let image {
            referenceImages[plane.rawValue] = image
        } else {
            referenceImages.removeValue(forKey: plane.rawValue)
        }
    }

    public func items(on plane: SketchViewPlane) -> [SketchItem] {
        items.filter { $0.plane == plane }
    }

    public var activePlanes: [SketchViewPlane] {
        SketchViewPlane.allCases.filter { plane in
            items.contains(where: { $0.plane == plane }) || referenceImages[plane.rawValue] != nil
        }
    }

    public var imageCount: Int {
        referenceImages.count
    }

    /// Estimates the 3D sketch-local bounding volume implied by all 2D items across the 6 views.
    /// Used to position the 6 faces accurately in the live `3D Angled` view and ghost guides.
    public func estimatedLocalBounds3D() -> BoundingBox3D {
        var minX = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude
        var maxY = -Double.greatestFiniteMagnitude
        var minZ = Double.greatestFiniteMagnitude
        var maxZ = -Double.greatestFiniteMagnitude

        func includeX(_ a: Double, _ b: Double) { minX = min(minX, a); maxX = max(maxX, b) }
        func includeY(_ a: Double, _ b: Double) { minY = min(minY, a); maxY = max(maxY, b) }
        func includeZ(_ a: Double, _ b: Double) { minZ = min(minZ, a); maxZ = max(maxZ, b) }

        for item in items where item.kind != .note {
            let b = item.geometry.bounds2D
            let t = max(1.0, item.thicknessMM)
            switch item.plane {
            case .top:
                includeX(b.min.x, b.max.x)
                includeY(b.min.y, b.max.y)
                if item.kind == .solid || item.kind == .gear {
                    includeZ(item.planeOffsetMM, item.planeOffsetMM + t)
                }
            case .bottom:
                includeX(b.min.x, b.max.x)
                includeY(-b.max.y, -b.min.y)
                if item.kind == .solid || item.kind == .gear {
                    includeZ(item.planeOffsetMM, item.planeOffsetMM + t)
                }
            case .front:
                includeX(b.min.x, b.max.x)
                includeZ(b.min.y, b.max.y)
                if item.kind == .solid || item.kind == .gear {
                    includeY(-t * 0.5, t * 0.5)
                }
            case .back:
                includeX(-b.max.x, -b.min.x)
                includeZ(b.min.y, b.max.y)
                if item.kind == .solid || item.kind == .gear {
                    includeY(-t * 0.5, t * 0.5)
                }
            case .right:
                includeY(b.min.x, b.max.x)
                includeZ(b.min.y, b.max.y)
                if item.kind == .solid || item.kind == .gear {
                    includeX(-t * 0.5, t * 0.5)
                }
            case .left:
                includeY(-b.max.x, -b.min.x)
                includeZ(b.min.y, b.max.y)
                if item.kind == .solid || item.kind == .gear {
                    includeX(-t * 0.5, t * 0.5)
                }
            }
        }

        // Fall back to calibrated reference images if no shapes drawn yet
        if minX > maxX {
            for (raw, img) in referenceImages {
                guard let plane = SketchViewPlane(rawValue: raw) else { continue }
                let hw = img.widthMM * 0.5
                let hh = img.heightMM * 0.5
                let lo = img.centerMM - SIMD2(hw, hh)
                let hi = img.centerMM + SIMD2(hw, hh)
                switch plane {
                case .top, .bottom:
                    includeX(lo.x, hi.x)
                    includeY(lo.y, hi.y)
                case .front, .back:
                    includeX(lo.x, hi.x)
                    includeZ(max(0, lo.y), max(defaultThicknessMM, hi.y))
                case .right, .left:
                    includeY(lo.x, hi.x)
                    includeZ(max(0, lo.y), max(defaultThicknessMM, hi.y))
                }
            }
        }

        let fx0 = minX <= maxX ? minX : -30.0
        let fx1 = minX <= maxX ? maxX : 30.0
        let fy0 = minY <= maxY ? minY : -22.0
        let fy1 = minY <= maxY ? maxY : 22.0
        let fz0 = minZ <= maxZ ? minZ : 0.0
        let fz1 = minZ <= maxZ ? max(fz0 + 2.0, maxZ) : max(6.0, defaultThicknessMM)

        return BoundingBox3D(
            min: SIMD3(fx0, fy0, fz0),
            max: SIMD3(fx1, fy1, fz1)
        )
    }

    /// World-space 3D center of a specific item (or the whole sketch if `itemID == nil`),
    /// used for 3D Angled connection arcs and cross-sketch alignment.
    public func worldPoint3D(for itemID: UUID?) -> SIMD3<Double> {
        let localBounds = estimatedLocalBounds3D()
        guard let itemID, let item = items.first(where: { $0.id == itemID }) else {
            return localBounds.center + offsetMM
        }
        let uv = item.geometry.center2D
        let depth = faceDepthAlongNormal(for: item.plane, localBounds: localBounds) + item.planeOffsetMM
        return item.plane.point3D(uv: uv, depthAlongNormal: depth) + offsetMM
    }

    /// Signed distance along `plane.basis.normal` where that face of `localBounds` sits.
    public func faceDepthAlongNormal(for plane: SketchViewPlane, localBounds: BoundingBox3D) -> Double {
        switch plane {
        case .top:    return localBounds.max.z
        case .bottom: return -localBounds.min.z
        case .front:  return -localBounds.min.y
        case .back:   return localBounds.max.y
        case .right:  return localBounds.max.x
        case .left:   return -localBounds.min.x
        }
    }
}

// MARK: - Cross-Sketch & Semantic Relationship Arrows

public enum SketchConnectionKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case screwFit
    case gearMesh
    case hingeJoin
    case slideJoin
    case align
    case note

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .screwFit:  return "Screw → Hole Fit"
        case .gearMesh:  return "Gear ↔ Gear Mesh"
        case .hingeJoin: return "Hinge Joint"
        case .slideJoin: return "Slide Rail"
        case .align:     return "Align / Connect"
        case .note:      return "AI Instruction"
        }
    }

    public var shortTag: String {
        switch self {
        case .screwFit:  return "Screw Fit"
        case .gearMesh:  return "Gear Mesh"
        case .hingeJoin: return "Hinge"
        case .slideJoin: return "Slide"
        case .align:     return "Connect"
        case .note:      return "Note"
        }
    }

    public var symbolName: String {
        switch self {
        case .screwFit:  return "arrow.down.circle.fill"
        case .gearMesh:  return "gearshape.2.fill"
        case .hingeJoin: return "rectangle.split.2x1.fill"
        case .slideJoin: return "puzzlepiece.extension.fill"
        case .align:     return "link.circle.fill"
        case .note:      return "arrow.up.right.circle.fill"
        }
    }

    /// Automatically infers the smartest connection kind when the user drags an arrow from `source` to `target`.
    public static func infer(from source: SketchItem?, to target: SketchItem?) -> SketchConnectionKind {
        guard let a = source, let b = target else { return .align }
        if (a.kind == .screw && b.kind == .screwHole) || (a.kind == .screwHole && b.kind == .screw) ||
           (a.kind == .screw && b.kind == .hole) || (a.kind == .hole && b.kind == .screw) {
            return .screwFit
        }
        if a.kind == .gear && b.kind == .gear {
            return .gearMesh
        }
        if a.kind == .hinge || b.kind == .hinge {
            return .hingeJoin
        }
        if a.kind == .note || b.kind == .note {
            return .note
        }
        return .align
    }
}

public struct SketchConnection: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var kind: SketchConnectionKind
    public var fromSketchID: UUID
    public var fromItemID: UUID?
    public var toSketchID: UUID
    public var toItemID: UUID?
    public var viewPlane: SketchViewPlane?
    public var label: String

    public init(
        id: UUID = UUID(),
        kind: SketchConnectionKind = .align,
        fromSketchID: UUID,
        fromItemID: UUID? = nil,
        toSketchID: UUID,
        toItemID: UUID? = nil,
        viewPlane: SketchViewPlane? = nil,
        label: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.fromSketchID = fromSketchID
        self.fromItemID = fromItemID
        self.toSketchID = toSketchID
        self.toItemID = toItemID
        self.viewPlane = viewPlane
        self.label = label
    }

    public func resolvedLabel(in doc: SketchDocument) -> String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return kind.shortTag
    }
}

// MARK: - Complete Multi-Sketch Studio Document

public struct SketchDocument: Codable, Equatable, Hashable, Sendable {
    public var sketches: [SketchLayer]
    public var connections: [SketchConnection]
    public var globalPrompt: String
    public var savedForMCPAt: Date?
    public var canvasGridMM: Double
    public var snapToGrid: Bool
    public var autoSnapFreehand: Bool

    public init(
        sketches: [SketchLayer] = [SketchLayer(name: "Sketch 1", color: .studioBlue)],
        connections: [SketchConnection] = [],
        globalPrompt: String = "",
        savedForMCPAt: Date? = nil,
        canvasGridMM: Double = 5.0,
        snapToGrid: Bool = true,
        autoSnapFreehand: Bool = true
    ) {
        self.sketches = sketches.isEmpty ? [SketchLayer(name: "Sketch 1", color: .studioBlue)] : sketches
        self.connections = connections
        self.globalPrompt = globalPrompt
        self.savedForMCPAt = savedForMCPAt
        self.canvasGridMM = max(1.0, canvasGridMM)
        self.snapToGrid = snapToGrid
        self.autoSnapFreehand = autoSnapFreehand
    }

    public var totalItemCount: Int {
        sketches.reduce(0) { $0 + $1.items.count }
    }

    public var totalReferenceImageCount: Int {
        sketches.reduce(0) { $0 + $1.referenceImages.count }
    }

    public var hasAnyContent: Bool {
        totalItemCount > 0 || totalReferenceImageCount > 0 || !connections.isEmpty ||
            !globalPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func sketch(id: UUID) -> SketchLayer? {
        sketches.first(where: { $0.id == id })
    }

    public func item(sketchID: UUID, itemID: UUID?) -> SketchItem? {
        guard let itemID, let s = sketch(id: sketchID) else { return nil }
        return s.items.first(where: { $0.id == itemID })
    }

    public static func defaultPaletteColor(forIndex index: Int) -> PartColor {
        let order: [PartColor] = [.studioBlue, .amber, .sageGreen, .coral, .lavender, .warmClay, .slate, .ivory]
        return order[abs(index) % order.count]
    }
}

// MARK: - Structured Millimeter JSON Blueprint Serializer (For MCP `get_sketch` & ezy3D AI!)

public enum SketchBlueprintSerializer {
    public static func serializeJSON(document: SketchDocument) -> String {
        func r2(_ v: Double) -> Double { (v * 100.0).rounded() / 100.0 }

        var sketchPayloads: [[String: Any]] = []
        for sketch in document.sketches {
            let bounds = sketch.estimatedLocalBounds3D()
            var itemsJSON: [[String: Any]] = []
            for item in sketch.items {
                let b = item.geometry.bounds2D
                let worldPt = sketch.worldPoint3D(for: item.id)
                var geomDict: [String: Any] = [:]
                switch item.geometry {
                case .rectangle(let c, let s, let cr):
                    geomDict = [
                        "type": "rectangle",
                        "centerUV_mm": [r2(c.x), r2(c.y)],
                        "sizeUV_mm": [r2(s.x), r2(s.y)],
                        "cornerRadius_mm": r2(cr)
                    ]
                case .circle(let c, let d):
                    geomDict = [
                        "type": "circle",
                        "centerUV_mm": [r2(c.x), r2(c.y)],
                        "diameter_mm": r2(d)
                    ]
                case .polygon(let pts, let closed):
                    // Keep compact precision for LLM token efficiency
                    let capped = pts.count > 64
                        ? stride(from: 0, to: pts.count, by: max(1, pts.count / 48)).map { pts[$0] }
                        : pts
                    geomDict = [
                        "type": "polygon",
                        "isClosed": closed,
                        "pointCount": pts.count,
                        "pointsUV_mm": capped.map { [r2($0.x), r2($0.y)] }
                    ]
                case .line(let a, let b):
                    geomDict = [
                        "type": "line",
                        "startUV_mm": [r2(a.x), r2(a.y)],
                        "endUV_mm": [r2(b.x), r2(b.y)],
                        "length_mm": r2(hypot(b.x - a.x, b.y - a.y))
                    ]
                }

                var d: [String: Any] = [
                    "id": item.id.uuidString,
                    "view": item.plane.rawValue,
                    "kind": item.kind.rawValue,
                    "label": item.resolvedTitle,
                    "geometry": geomDict,
                    "boundsUV_mm": [
                        "min": [r2(b.min.x), r2(b.min.y)],
                        "max": [r2(b.max.x), r2(b.max.y)]
                    ],
                    "estimatedWorld3D_mm": [r2(worldPt.x), r2(worldPt.y), r2(worldPt.z)],
                    "thickness_mm": r2(item.thicknessMM),
                    "isThrough": item.isThrough
                ]
                if item.kind == .solid {
                    d["solidMode"] = item.solidMode.rawValue
                }
                if item.kind == .screwHole || item.kind == .screw {
                    d["metricSize"] = item.metricSize?.rawValue ?? "custom"
                    d["effectiveDiameter_mm"] = r2(item.effectiveDiameterMM)
                    d["threadPitch_mm"] = r2(item.threadPitchMM)
                    if item.kind == .screwHole {
                        d["screwHoleStyle"] = item.screwHoleStyle.rawValue
                    } else {
                        d["screwLength_mm"] = r2(item.screwLengthMM)
                    }
                }
                if item.kind == .gear {
                    d["gearTeeth"] = item.gearTeeth
                    d["gearModule_mm"] = r2(item.gearModuleMM)
                    d["gearStyle"] = item.gearStyle.rawValue
                    d["gearBore_mm"] = r2(item.gearBoreMM)
                }
                if item.kind == .hinge {
                    d["hingeKnuckles"] = item.hingeKnuckles
                    d["hingeBarrelDiameter_mm"] = r2(item.hingeBarrelDiameterMM)
                    d["hingeClearance_mm"] = r2(item.hingeClearanceMM)
                }
                if !item.noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    d["noteText"] = item.noteText
                }
                itemsJSON.append(d)
            }

            var imagesJSON: [[String: Any]] = []
            for plane in SketchViewPlane.allCases {
                if let img = sketch.referenceImage(for: plane) {
                    imagesJSON.append([
                        "view": plane.rawValue,
                        "fileName": img.fileName,
                        "isSnapshotFrom3D": img.isSnapshotFrom3D,
                        "calibratedSize_mm": [r2(img.widthMM), r2(img.heightMM)],
                        "centerUV_mm": [r2(img.centerMM.x), r2(img.centerMM.y)],
                        "opacity": r2(img.opacity),
                        "rotationDeg": r2(img.rotationDeg),
                        "isVisible": img.isVisible
                    ])
                }
            }

            sketchPayloads.append([
                "id": sketch.id.uuidString,
                "name": sketch.name,
                "color": sketch.color.rawValue,
                "isVisible": sketch.isVisible,
                "notes": sketch.notes,
                "offset3D_mm": [r2(sketch.offsetMM.x), r2(sketch.offsetMM.y), r2(sketch.offsetMM.z)],
                "defaultThickness_mm": r2(sketch.defaultThicknessMM),
                "estimatedSize3D_mm": [r2(bounds.size.x), r2(bounds.size.y), r2(bounds.size.z)],
                "activeViews": sketch.activePlanes.map(\.rawValue),
                "referenceImages": imagesJSON,
                "items": itemsJSON
            ])
        }

        var connPayloads: [[String: Any]] = []
        for (idx, conn) in document.connections.enumerated() {
            let fromSketch = document.sketch(id: conn.fromSketchID)
            let toSketch = document.sketch(id: conn.toSketchID)
            let fromItem = document.item(sketchID: conn.fromSketchID, itemID: conn.fromItemID)
            let toItem = document.item(sketchID: conn.toSketchID, itemID: conn.toItemID)

            var cDict: [String: Any] = [
                "index": idx + 1,
                "id": conn.id.uuidString,
                "kind": conn.kind.rawValue,
                "label": conn.resolvedLabel(in: document),
                "fromSketch": fromSketch?.name ?? "Unknown",
                "fromSketchID": conn.fromSketchID.uuidString,
                "toSketch": toSketch?.name ?? "Unknown",
                "toSketchID": conn.toSketchID.uuidString
            ]
            if let fi = fromItem {
                cDict["fromItem"] = fi.resolvedTitle
                cDict["fromItemKind"] = fi.kind.rawValue
                cDict["fromItemView"] = fi.plane.rawValue
            }
            if let ti = toItem {
                cDict["toItem"] = ti.resolvedTitle
                cDict["toItemKind"] = ti.kind.rawValue
                cDict["toItemView"] = ti.plane.rawValue
            }
            if let vp = conn.viewPlane {
                cDict["drawnOnView"] = vp.rawValue
            }
            connPayloads.append(cDict)
        }

        var root: [String: Any] = [
            "format": "ezy3d-sketch-me-2.5d-v1",
            "coordinateConvention": "Right-handed millimeters: +X right, +Y back/depth, +Z up (print bed Z=0). Side views (front/back/left/right) use V=+Z.",
            "globalPrompt": document.globalPrompt,
            "sketchCount": document.sketches.count,
            "connectionCount": document.connections.count,
            "referenceImageCount": document.totalReferenceImageCount,
            "sketches": sketchPayloads,
            "connections": connPayloads
        ]
        if let saved = document.savedForMCPAt {
            root["savedForMCPAt"] = ISO8601DateFormatter().string(from: saved)
        }

        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }
}
