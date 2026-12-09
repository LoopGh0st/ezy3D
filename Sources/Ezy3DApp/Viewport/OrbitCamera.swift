import CoreGraphics
import Foundation
import simd

public enum CameraPreset: String, CaseIterable, Identifiable {
    case iso3D = "3D"
    case top = "Top"
    case bottom = "Bottom"
    case front = "Front"
    case back = "Back"
    case left = "Left"
    case right = "Right"

    public var id: String { rawValue }
}

public struct Ray3D {
    public var origin: SIMD3<Double>
    public var direction: SIMD3<Double>

    public init(origin: SIMD3<Double>, direction: SIMD3<Double>) {
        self.origin = origin
        self.direction = simd_normalize(direction)
    }

    public func intersectPlane(planeOrigin: SIMD3<Double>, planeNormal: SIMD3<Double>) -> SIMD3<Double>? {
        let denom = simd_dot(direction, planeNormal)
        guard abs(denom) > 1e-6 else { return nil }
        let t = simd_dot(planeOrigin - origin, planeNormal) / denom
        guard t > 0 else { return nil }
        return origin + direction * t
    }
}

public struct OrbitCamera: Equatable {
    public var target: SIMD3<Double> = SIMD3<Double>(0, 0, 8)
    public var distance: Double = 165.0
    /// Horizontal angle in radians around Z (0 = looking from +X toward origin; -pi/4 = nice front-right 3/4 view).
    public var azimuth: Double = -0.68
    /// Elevation angle in radians above XY bed (clamped to avoid gimbal flip).
    public var elevation: Double = 0.56
    public var fovYDeg: Double = 38.0
    public var nearPlane: Double = 0.5
    public var farPlane: Double = 12000.0

    public init() {}

    public var eyePosition: SIMD3<Double> {
        let cosEl = cos(elevation)
        let x = distance * cosEl * sin(azimuth)
        let y = -distance * cosEl * cos(azimuth)
        let z = distance * sin(elevation)
        return target + SIMD3<Double>(x, y, z)
    }

    public var forward: SIMD3<Double> {
        simd_normalize(target - eyePosition)
    }

    public var right: SIMD3<Double> {
        let upRef = SIMD3<Double>(0, 0, 1)
        let r = simd_cross(forward, upRef)
        let len = simd_length(r)
        if len < 1e-6 {
            return SIMD3<Double>(cos(azimuth), sin(azimuth), 0)
        }
        return r / len
    }

    public var up: SIMD3<Double> {
        simd_normalize(simd_cross(right, forward))
    }

    public var viewMatrix: simd_double4x4 {
        let eye = eyePosition
        let f = forward
        let s = right
        let u = up

        // Right-handed lookAt: camera looks down -Z
        return simd_double4x4(columns: (
            SIMD4<Double>(s.x, u.x, -f.x, 0),
            SIMD4<Double>(s.y, u.y, -f.y, 0),
            SIMD4<Double>(s.z, u.z, -f.z, 0),
            SIMD4<Double>(-simd_dot(s, eye), -simd_dot(u, eye), simd_dot(f, eye), 1)
        ))
    }

    /// Right-handed perspective projection for Metal (NDC Z in [0, 1]) with dynamic near/far planes
    /// for high depth-buffer precision around the active print bed.
    public func projectionMatrix(aspect: Double) -> simd_double4x4 {
        let safeAspect = max(0.05, aspect)
        let f = 1.0 / tan(fovYDeg * .pi / 360.0)
        let dynNear = max(nearPlane, min(12.0, distance * 0.02))
        let dynFar = max(farPlane, distance * 12.0)
        let zRange = dynFar - dynNear
        return simd_double4x4(columns: (
            SIMD4<Double>(f / safeAspect, 0, 0, 0),
            SIMD4<Double>(0, f, 0, 0),
            SIMD4<Double>(0, 0, -dynFar / zRange, -1),
            SIMD4<Double>(0, 0, -(dynFar * dynNear) / zRange, 0)
        ))
    }

    public func viewProjectionMatrix(aspect: Double) -> simd_double4x4 {
        projectionMatrix(aspect: aspect) * viewMatrix
    }

    public mutating func orbit(deltaX: Double, deltaY: Double) {
        azimuth -= deltaX * 0.0075
        elevation = min(max(elevation + deltaY * 0.0075, -1.48), 1.52)
    }

    public mutating func pan(deltaX: Double, deltaY: Double, viewportHeight: Double) {
        let h = max(100.0, viewportHeight)
        let worldPerPixel = (2.0 * distance * tan(fovYDeg * .pi / 360.0)) / h
        target -= right * (deltaX * worldPerPixel)
        target += up * (deltaY * worldPerPixel)
    }

    public mutating func zoom(factor: Double) {
        distance = min(max(distance * factor, 18.0), 3600.0)
    }

    public mutating func apply(preset: CameraPreset, focusTarget: SIMD3<Double>? = nil) {
        if let t = focusTarget {
            target = t
        }
        switch preset {
        case .iso3D:
            azimuth = -0.68
            elevation = 0.56
        case .top:
            azimuth = 0.0
            elevation = 1.52
        case .bottom:
            azimuth = 0.0
            elevation = -1.48
        case .front:
            azimuth = 0.0
            elevation = 0.02
        case .back:
            azimuth = .pi
            elevation = 0.02
        case .left:
            azimuth = -.pi * 0.5
            elevation = 0.02
        case .right:
            azimuth = .pi * 0.5
            elevation = 0.02
        }
    }

    /// Unprojects a view-space point (top-left origin, in points) into a world-space ray.
    public func ray(at point: CGPoint, viewportSize: CGSize) -> Ray3D {
        guard viewportSize.width > 1, viewportSize.height > 1 else {
            return Ray3D(origin: eyePosition, direction: forward)
        }
        let ndcX = (2.0 * Double(point.x) / Double(viewportSize.width)) - 1.0
        let ndcY = 1.0 - (2.0 * Double(point.y) / Double(viewportSize.height))
        let aspect = Double(viewportSize.width / viewportSize.height)
        let invVP = viewProjectionMatrix(aspect: aspect).inverse

        let nearClip = invVP * SIMD4<Double>(ndcX, ndcY, 0.0, 1.0)
        let farClip = invVP * SIMD4<Double>(ndcX, ndcY, 1.0, 1.0)
        let nearWorld = SIMD3<Double>(nearClip.x, nearClip.y, nearClip.z) / nearClip.w
        let farWorld = SIMD3<Double>(farClip.x, farClip.y, farClip.z) / farClip.w

        return Ray3D(origin: nearWorld, direction: farWorld - nearWorld)
    }

    /// Projects a world-space 3D point into SwiftUI view coordinates (top-left origin, in points).
    public func project(_ worldPoint: SIMD3<Double>, viewportSize: CGSize) -> CGPoint? {
        guard viewportSize.width > 1, viewportSize.height > 1 else { return nil }
        let aspect = Double(viewportSize.width / viewportSize.height)
        let vp = viewProjectionMatrix(aspect: aspect)
        let clip = vp * SIMD4<Double>(worldPoint.x, worldPoint.y, worldPoint.z, 1.0)
        guard clip.w > 1e-4 else { return nil }
        let ndcX = clip.x / clip.w
        let ndcY = clip.y / clip.w
        let ndcZ = clip.z / clip.w
        guard ndcZ >= 0.0 && ndcZ <= 1.0 else { return nil }
        let screenX = (ndcX * 0.5 + 0.5) * Double(viewportSize.width)
        let screenY = (1.0 - (ndcY * 0.5 + 0.5)) * Double(viewportSize.height)
        return CGPoint(x: screenX, y: screenY)
    }
}
