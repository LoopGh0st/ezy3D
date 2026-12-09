import Foundation
import simd

public enum HoleEdgeReferenceMode: String, CaseIterable, Identifiable, Sendable {
    case center
    case rim

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .center: return "Hole Center"
        case .rim: return "Hole Edge (Wall)"
        }
    }

    public var shortName: String {
        switch self {
        case .center: return "Center"
        case .rim: return "Wall"
        }
    }
}

public enum EdgeGuideSlot: String, CaseIterable, Identifiable, Sendable {
    case uMin
    case uMax
    case vMin
    case vMax

    public var id: String { rawValue }

    public var isPrimaryUAxis: Bool {
        self == .uMin || self == .uMax
    }
}

public struct EdgeGuideSegment: Equatable, Sendable {
    public var slot: EdgeGuideSlot
    public var edgeLabel: String
    /// Distance from object edge to hole center (mm).
    public var centerDistanceMM: Double
    /// Distance from object edge to nearest rim of the hole (mm) — i.e., remaining wall thickness.
    public var rimDistanceMM: Double
    /// World-space endpoints on the object surface (slightly lifted along outward normal for crisp rendering).
    public var worldStart: SIMD3<Double>
    public var worldEnd: SIMD3<Double>
    /// World-space midpoint where the floating millimeter pill is pinned.
    public var worldMidpoint: SIMD3<Double>
    /// Whether this segment is the closer of the two edges along its axis.
    public var isNearestOnAxis: Bool

    public func displayedDistance(mode: HoleEdgeReferenceMode) -> Double {
        mode == .center ? centerDistanceMM : rimDistanceMM
    }
}

public struct HoleEdgeGuides: Equatable, Sendable {
    public var hostPartID: UUID
    public var holeID: UUID?
    public var localOrigin: SIMD3<Double>
    public var localNormal: SIMD3<Double>
    public var localUAxis: SIMD3<Double>
    public var localVAxis: SIMD3<Double>
    public var uMin: Double
    public var uMax: Double
    public var vMin: Double
    public var vMax: Double
    public var worldHoleCenter: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
    public var worldUAxis: SIMD3<Double>
    public var worldVAxis: SIMD3<Double>
    public var segments: [EdgeGuideSegment]
    /// 3D line-segment endpoint pairs (for Metal MTLPrimitiveType.line) on the U axis (edge-to-edge + ticks).
    public var uAxisLineVertices: [SIMD3<Float>]
    /// 3D line-segment endpoint pairs (for Metal MTLPrimitiveType.line) on the V axis (edge-to-edge + ticks).
    public var vAxisLineVertices: [SIMD3<Float>]

    public func segment(for slot: EdgeGuideSlot) -> EdgeGuideSegment? {
        segments.first { $0.slot == slot }
    }

    public var minimumWallThicknessMM: Double {
        segments.map(\.rimDistanceMM).min() ?? 0.0
    }
}

public enum HoleEdgeGuideCalculator {
    /// Computes full edge-to-edge guide lines and exact mm distances from all 4 object edges
    /// for a hole (either hovered preview or existing hole) in its host object's local frame.
    public static func compute(
        hole: HoleSpec,
        holeID: UUID?,
        hostPartID: UUID,
        hostLocalBBox: BoundingBox3D,
        hostLocalToWorld: simd_double4x4
    ) -> HoleEdgeGuides? {
        guard !hostLocalBBox.isEmpty else { return nil }

        let n = simd_length(hole.surfaceNormal) > 1e-6
            ? simd_normalize(hole.surfaceNormal)
            : SIMD3<Double>(0, 0, 1)

        // Choose intuitive face tangent axes & human-readable edge labels from the object's perspective
        let uAxis: SIMD3<Double>
        let vAxis: SIMD3<Double>
        let uMinLabel: String
        let uMaxLabel: String
        let vMinLabel: String
        let vMaxLabel: String

        if abs(n.z) > 0.85 {
            // Top / Bottom face
            uAxis = SIMD3<Double>(1, 0, 0)
            vAxis = SIMD3<Double>(0, 1, 0)
            uMinLabel = "Left"
            uMaxLabel = "Right"
            vMinLabel = "Front"
            vMaxLabel = "Back"
        } else if abs(n.x) > 0.85 {
            // Right / Left side face
            uAxis = SIMD3<Double>(0, 1, 0)
            vAxis = SIMD3<Double>(0, 0, 1)
            uMinLabel = "Front"
            uMaxLabel = "Back"
            vMinLabel = "Bottom"
            vMaxLabel = "Top"
        } else if abs(n.y) > 0.85 {
            // Front / Back side face
            uAxis = SIMD3<Double>(1, 0, 0)
            vAxis = SIMD3<Double>(0, 0, 1)
            uMinLabel = "Left"
            uMaxLabel = "Right"
            vMinLabel = "Bottom"
            vMaxLabel = "Top"
        } else {
            // General angled / curved surface
            let ref = abs(n.z) < 0.9 ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(0, 1, 0)
            uAxis = simd_normalize(simd_cross(ref, n))
            vAxis = simd_normalize(simd_cross(n, uAxis))
            uMinLabel = "Edge A"
            uMaxLabel = "Edge B"
            vMinLabel = "Edge C"
            vMaxLabel = "Edge D"
        }

        // Project all 8 corners of hostLocalBBox onto uAxis and vAxis for exact object bounds
        let bMin = hostLocalBBox.min
        let bMax = hostLocalBBox.max
        let corners = [
            SIMD3<Double>(bMin.x, bMin.y, bMin.z),
            SIMD3<Double>(bMax.x, bMin.y, bMin.z),
            SIMD3<Double>(bMin.x, bMax.y, bMin.z),
            SIMD3<Double>(bMax.x, bMax.y, bMin.z),
            SIMD3<Double>(bMin.x, bMin.y, bMax.z),
            SIMD3<Double>(bMax.x, bMin.y, bMax.z),
            SIMD3<Double>(bMin.x, bMax.y, bMax.z),
            SIMD3<Double>(bMax.x, bMax.y, bMax.z)
        ]

        var uMin = Double.infinity
        var uMax = -Double.infinity
        var vMin = Double.infinity
        var vMax = -Double.infinity
        for c in corners {
            let cu = simd_dot(c, uAxis)
            let cv = simd_dot(c, vAxis)
            uMin = min(uMin, cu)
            uMax = max(uMax, cu)
            vMin = min(vMin, cv)
            vMax = max(vMax, cv)
        }

        let p = hole.surfacePoint
        let uCurr = simd_dot(p, uAxis)
        let vCurr = simd_dot(p, vAxis)

        let distUMin = max(0.0, uCurr - uMin)
        let distUMax = max(0.0, uMax - uCurr)
        let distVMin = max(0.0, vCurr - vMin)
        let distVMax = max(0.0, vMax - vCurr)

        let (radiusU, radiusV) = holeHalfExtentsAlong(hole: hole, normal: n, uAxis: uAxis, vAxis: vAxis)

        // Slight surface lift along outward normal so 3D lines sit crisply above the face
        let lift = n * 0.22
        let pLifted = p + lift
        let uStartLocal = pLifted + uAxis * (uMin - uCurr)
        let uEndLocal   = pLifted + uAxis * (uMax - uCurr)
        let vStartLocal = pLifted + vAxis * (vMin - vCurr)
        let vEndLocal   = pLifted + vAxis * (vMax - vCurr)

        let worldCenter = hostLocalToWorld.transformPoint(pLifted)
        let worldUStart = hostLocalToWorld.transformPoint(uStartLocal)
        let worldUEnd   = hostLocalToWorld.transformPoint(uEndLocal)
        let worldVStart = hostLocalToWorld.transformPoint(vStartLocal)
        let worldVEnd   = hostLocalToWorld.transformPoint(vEndLocal)

        let worldN = hostLocalToWorld.transformDirection(n)
        let worldU = hostLocalToWorld.transformDirection(uAxis)
        let worldV = hostLocalToWorld.transformDirection(vAxis)

        let uMinNearest = distUMin <= distUMax
        let vMinNearest = distVMin <= distVMax

        let segments: [EdgeGuideSegment] = [
            EdgeGuideSegment(
                slot: .uMin,
                edgeLabel: uMinLabel,
                centerDistanceMM: distUMin,
                rimDistanceMM: distUMin - radiusU,
                worldStart: worldUStart,
                worldEnd: worldCenter,
                worldMidpoint: (worldUStart + worldCenter) * 0.5,
                isNearestOnAxis: uMinNearest
            ),
            EdgeGuideSegment(
                slot: .uMax,
                edgeLabel: uMaxLabel,
                centerDistanceMM: distUMax,
                rimDistanceMM: distUMax - radiusU,
                worldStart: worldCenter,
                worldEnd: worldUEnd,
                worldMidpoint: (worldCenter + worldUEnd) * 0.5,
                isNearestOnAxis: !uMinNearest
            ),
            EdgeGuideSegment(
                slot: .vMin,
                edgeLabel: vMinLabel,
                centerDistanceMM: distVMin,
                rimDistanceMM: distVMin - radiusV,
                worldStart: worldVStart,
                worldEnd: worldCenter,
                worldMidpoint: (worldVStart + worldCenter) * 0.5,
                isNearestOnAxis: vMinNearest
            ),
            EdgeGuideSegment(
                slot: .vMax,
                edgeLabel: vMaxLabel,
                centerDistanceMM: distVMax,
                rimDistanceMM: distVMax - radiusV,
                worldStart: worldCenter,
                worldEnd: worldVEnd,
                worldMidpoint: (worldCenter + worldVEnd) * 0.5,
                isNearestOnAxis: !vMinNearest
            )
        ]

        // Build crisp edge-to-edge 3D lines + perpendicular end-cap ticks + center crosshair
        let tickHalf = max(1.2, min(3.0, min(uMax - uMin, vMax - vMin) * 0.06))
        var uVerts: [SIMD3<Float>] = []
        var vVerts: [SIMD3<Float>] = []

        func appendSeg(_ a: SIMD3<Double>, _ b: SIMD3<Double>, to list: inout [SIMD3<Float>]) {
            list.append(SIMD3<Float>(Float(a.x), Float(a.y), Float(a.z)))
            list.append(SIMD3<Float>(Float(b.x), Float(b.y), Float(b.z)))
        }

        // Full edge-to-edge U line + end ticks at Left & Right edges + center tick
        appendSeg(worldUStart, worldUEnd, to: &uVerts)
        appendSeg(worldUStart - worldV * tickHalf, worldUStart + worldV * tickHalf, to: &uVerts)
        appendSeg(worldUEnd - worldV * tickHalf, worldUEnd + worldV * tickHalf, to: &uVerts)
        appendSeg(worldCenter - worldV * (tickHalf * 0.75), worldCenter + worldV * (tickHalf * 0.75), to: &uVerts)

        // Full edge-to-edge V line + end ticks at Front/Bottom & Back/Top edges + center tick
        appendSeg(worldVStart, worldVEnd, to: &vVerts)
        appendSeg(worldVStart - worldU * tickHalf, worldVStart + worldU * tickHalf, to: &vVerts)
        appendSeg(worldVEnd - worldU * tickHalf, worldVEnd + worldU * tickHalf, to: &vVerts)
        appendSeg(worldCenter - worldU * (tickHalf * 0.75), worldCenter + worldU * (tickHalf * 0.75), to: &vVerts)

        return HoleEdgeGuides(
            hostPartID: hostPartID,
            holeID: holeID,
            localOrigin: p,
            localNormal: n,
            localUAxis: uAxis,
            localVAxis: vAxis,
            uMin: uMin,
            uMax: uMax,
            vMin: vMin,
            vMax: vMax,
            worldHoleCenter: worldCenter,
            worldNormal: worldN,
            worldUAxis: worldU,
            worldVAxis: worldV,
            segments: segments,
            uAxisLineVertices: uVerts,
            vAxisLineVertices: vVerts
        )
    }

    /// Computes a new host-local `surfacePoint` that places the hole at an exact millimeter distance
    /// from the chosen object edge (either measured to hole center or to hole rim / wall).
    public static func adjustedSurfacePoint(
        for hole: HoleSpec,
        guides: HoleEdgeGuides,
        slot: EdgeGuideSlot,
        targetDistanceMM: Double,
        referenceMode: HoleEdgeReferenceMode
    ) -> SIMD3<Double> {
        let (radiusU, radiusV) = holeHalfExtentsAlong(
            hole: hole,
            normal: guides.localNormal,
            uAxis: guides.localUAxis,
            vAxis: guides.localVAxis
        )

        let p = hole.surfacePoint
        let uCurr = simd_dot(p, guides.localUAxis)
        let vCurr = simd_dot(p, guides.localVAxis)

        let centerTargetU: Double
        let centerTargetV: Double

        switch slot {
        case .uMin:
            let offset = referenceMode == .center ? targetDistanceMM : (targetDistanceMM + radiusU)
            centerTargetU = guides.uMin + offset
            return p + guides.localUAxis * (centerTargetU - uCurr)

        case .uMax:
            let offset = referenceMode == .center ? targetDistanceMM : (targetDistanceMM + radiusU)
            centerTargetU = guides.uMax - offset
            return p + guides.localUAxis * (centerTargetU - uCurr)

        case .vMin:
            let offset = referenceMode == .center ? targetDistanceMM : (targetDistanceMM + radiusV)
            centerTargetV = guides.vMin + offset
            return p + guides.localVAxis * (centerTargetV - vCurr)

        case .vMax:
            let offset = referenceMode == .center ? targetDistanceMM : (targetDistanceMM + radiusV)
            centerTargetV = guides.vMax - offset
            return p + guides.localVAxis * (centerTargetV - vCurr)
        }
    }

    /// Computes a host-local `surfacePoint` centered along U, V, or both axes of the host face.
    public static func centeredSurfacePoint(
        for hole: HoleSpec,
        guides: HoleEdgeGuides,
        centerU: Bool,
        centerV: Bool
    ) -> SIMD3<Double> {
        var p = hole.surfacePoint
        if centerU {
            let uCurr = simd_dot(p, guides.localUAxis)
            let uMid = (guides.uMin + guides.uMax) * 0.5
            p += guides.localUAxis * (uMid - uCurr)
        }
        if centerV {
            let vCurr = simd_dot(p, guides.localVAxis)
            let vMid = (guides.vMin + guides.vMax) * 0.5
            p += guides.localVAxis * (vMid - vCurr)
        }
        return p
    }

    private static func holeHalfExtentsAlong(
        hole: HoleSpec,
        normal: SIMD3<Double>,
        uAxis: SIMD3<Double>,
        vAxis: SIMD3<Double>
    ) -> (radiusU: Double, radiusV: Double) {
        let baseHalfA: Double
        let baseHalfB: Double
        switch hole.shape {
        case .circle:
            baseHalfA = hole.diameter * 0.5
            baseHalfB = hole.diameter * 0.5
        case .hex:
            // Conservative half-extent across corners / flats
            baseHalfA = hole.diameter * 0.5
            baseHalfB = hole.diameter * 0.5
        case .square:
            baseHalfA = hole.diameter * 0.5
            baseHalfB = hole.secondarySize * 0.5
        case .slot:
            baseHalfA = max(hole.diameter, hole.secondarySize) * 0.5
            baseHalfB = hole.diameter * 0.5
        }

        // Account for hole's local twist & aligningPositiveZ orientation onto (uAxis, vAxis)
        let align = simd_double4x4.aligningPositiveZ(to: normal)
        let twist = simd_double4x4.rotationZ(hole.rotationDeg * .pi / 180.0)
        let rot = align * twist
        let holeX = rot.transformDirection(SIMD3<Double>(1, 0, 0))
        let holeY = rot.transformDirection(SIMD3<Double>(0, 1, 0))

        let rU = abs(simd_dot(holeX, uAxis)) * baseHalfA + abs(simd_dot(holeY, uAxis)) * baseHalfB
        let rV = abs(simd_dot(holeX, vAxis)) * baseHalfA + abs(simd_dot(holeY, vAxis)) * baseHalfB
        return (rU, rV)
    }
}
