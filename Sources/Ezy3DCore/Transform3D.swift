import Foundation
import simd

public struct Transform3D: Codable, Equatable, Hashable, Sendable {
    public var position: SIMD3<Double>
    /// Euler rotation angles in degrees (X, Y, Z applied in XYZ intrinsic / ZYX extrinsic order).
    public var rotationDeg: SIMD3<Double>
    public var scale: SIMD3<Double>

    public init(
        position: SIMD3<Double> = .zero,
        rotationDeg: SIMD3<Double> = .zero,
        scale: SIMD3<Double> = SIMD3<Double>(1, 1, 1)
    ) {
        self.position = position
        self.rotationDeg = rotationDeg
        self.scale = scale
    }

    public static let identity = Transform3D()

    public var matrix: simd_double4x4 {
        let t = simd_double4x4.translation(position)
        let rz = simd_double4x4.rotationZ(rotationDeg.z * .pi / 180.0)
        let ry = simd_double4x4.rotationY(rotationDeg.y * .pi / 180.0)
        let rx = simd_double4x4.rotationX(rotationDeg.x * .pi / 180.0)
        let s = simd_double4x4.scale(scale)
        return t * rz * ry * rx * s
    }

    public var inverseMatrix: simd_double4x4 {
        matrix.inverse
    }

    public var rotationMatrix: simd_double4x4 {
        let rz = simd_double4x4.rotationZ(rotationDeg.z * .pi / 180.0)
        let ry = simd_double4x4.rotationY(rotationDeg.y * .pi / 180.0)
        let rx = simd_double4x4.rotationX(rotationDeg.x * .pi / 180.0)
        return rz * ry * rx
    }

    /// Applies an incremental world-space rotation matrix around `pivot`, preserving scale and
    /// cleanly updating `position` and `rotationDeg`.
    public func applyingWorldRotation(_ deltaRot: simd_double4x4, around pivot: SIMD3<Double>) -> Transform3D {
        let newRotMat = deltaRot * rotationMatrix
        let offset = position - pivot
        let rotOffset = deltaRot.transformPoint(offset)
        var out = self
        out.position = pivot + rotOffset
        out.rotationDeg = Self.eulerXYZDegrees(from: newRotMat)
        return out
    }

    /// Decomposes a pure rotation matrix `R = Rz(z) * Ry(y) * Rx(x)` into Euler angles in degrees.
    public static func eulerXYZDegrees(from m: simd_double4x4) -> SIMD3<Double> {
        // With column-major simd_double4x4: m[col][row]
        // R = Rz * Ry * Rx =>
        // m[0][0] = cy*cz,  m[1][0] = sx*sy*cz - cx*sz,  m[2][0] = cx*sy*cz + sx*sz
        // m[0][1] = cy*sz,  m[1][1] = sx*sy*sz + cx*cz,  m[2][1] = cx*sy*sz - sx*cz
        // m[0][2] = -sy,    m[1][2] = sx*cy,             m[2][2] = cx*cy
        let r20 = max(-1.0, min(1.0, m.columns.0.z))
        let sy = -r20
        let ry: Double
        let rx: Double
        let rz: Double

        if abs(sy) < 0.99999 {
            ry = asin(max(-1.0, min(1.0, sy)))
            rx = atan2(m.columns.1.z, m.columns.2.z)
            rz = atan2(m.columns.0.y, m.columns.0.x)
        } else {
            // Gimbal lock: cy ~= 0
            ry = sy > 0 ? (.pi * 0.5) : (-.pi * 0.5)
            rx = atan2(-m.columns.2.y, m.columns.1.y)
            rz = 0.0
        }

        func cleanDeg(_ rad: Double) -> Double {
            var d = rad * 180.0 / .pi
            // Snap tiny numerical noise near multiples of 90 or 0
            let snapped = (d * 1000.0).rounded() / 1000.0
            if abs(snapped) < 1e-3 { d = 0.0 }
            else if abs(abs(snapped) - 180.0) < 1e-3 { d = 180.0 }
            else { d = snapped }
            return d
        }

        return SIMD3<Double>(cleanDeg(rx), cleanDeg(ry), cleanDeg(rz))
    }
}

public extension simd_double4x4 {
    static let identity = matrix_identity_double4x4

    static func translation(_ t: SIMD3<Double>) -> simd_double4x4 {
        var m = matrix_identity_double4x4
        m.columns.3 = SIMD4<Double>(t.x, t.y, t.z, 1)
        return m
    }

    static func scale(_ s: SIMD3<Double>) -> simd_double4x4 {
        var m = matrix_identity_double4x4
        m.columns.0.x = s.x
        m.columns.1.y = s.y
        m.columns.2.z = s.z
        return m
    }

    static func rotationX(_ rad: Double) -> simd_double4x4 {
        let c = cos(rad), s = sin(rad)
        return simd_double4x4(columns: (
            SIMD4<Double>(1, 0, 0, 0),
            SIMD4<Double>(0, c, s, 0),
            SIMD4<Double>(0, -s, c, 0),
            SIMD4<Double>(0, 0, 0, 1)
        ))
    }

    static func rotationY(_ rad: Double) -> simd_double4x4 {
        let c = cos(rad), s = sin(rad)
        return simd_double4x4(columns: (
            SIMD4<Double>(c, 0, -s, 0),
            SIMD4<Double>(0, 1, 0, 0),
            SIMD4<Double>(s, 0, c, 0),
            SIMD4<Double>(0, 0, 0, 1)
        ))
    }

    static func rotationZ(_ rad: Double) -> simd_double4x4 {
        let c = cos(rad), s = sin(rad)
        return simd_double4x4(columns: (
            SIMD4<Double>(c, s, 0, 0),
            SIMD4<Double>(-s, c, 0, 0),
            SIMD4<Double>(0, 0, 1, 0),
            SIMD4<Double>(0, 0, 0, 1)
        ))
    }

    /// Rodrigues rotation matrix around an arbitrary unit axis by `angleRad` radians.
    static func rotation(axis: SIMD3<Double>, angleRad: Double) -> simd_double4x4 {
        let len = simd_length(axis)
        guard len > 1e-8 else { return .identity }
        let a = axis / len
        let c = cos(angleRad)
        let s = sin(angleRad)
        let t = 1.0 - c

        let c0 = SIMD4<Double>(t * a.x * a.x + c,       t * a.x * a.y + s * a.z, t * a.x * a.z - s * a.y, 0)
        let c1 = SIMD4<Double>(t * a.x * a.y - s * a.z, t * a.y * a.y + c,       t * a.y * a.z + s * a.x, 0)
        let c2 = SIMD4<Double>(t * a.x * a.z + s * a.y, t * a.y * a.z - s * a.x, t * a.z * a.z + c,       0)
        let c3 = SIMD4<Double>(0, 0, 0, 1)
        return simd_double4x4(columns: (c0, c1, c2, c3))
    }

    /// Shortest-arc rotation matrix aligning unit vector `from` to unit vector `to`.
    static func rotationAligning(from: SIMD3<Double>, to: SIMD3<Double>) -> simd_double4x4 {
        let fLen = simd_length(from)
        let tLen = simd_length(to)
        guard fLen > 1e-8, tLen > 1e-8 else { return .identity }
        let f = from / fLen
        let t = to / tLen
        let d = max(-1.0, min(1.0, simd_dot(f, t)))

        if d > 0.99999 {
            return .identity
        }
        if d < -0.99999 {
            // 180-degree flip around a clean orthogonal world axis
            let perpRef: SIMD3<Double> = abs(f.z) < 0.9 ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(1, 0, 0)
            let axis = simd_normalize(simd_cross(f, perpRef))
            return rotation(axis: axis, angleRad: .pi)
        }
        let axis = simd_normalize(simd_cross(f, t))
        let angle = acos(d)
        return rotation(axis: axis, angleRad: angle)
    }

    /// Builds an orthonormal rotation matrix whose +Z axis aligns with `targetAxis` (unit length).
    static func aligningPositiveZ(to targetAxis: SIMD3<Double>) -> simd_double4x4 {
        let len = simd_length(targetAxis)
        guard len > 1e-8 else { return .identity }
        let z = targetAxis / len
        // Pick a stable reference vector that is not parallel to z
        let ref: SIMD3<Double> = abs(z.z) < 0.9 ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(0, 1, 0)
        let x = simd_normalize(simd_cross(ref, z))
        let y = simd_cross(z, x)
        return simd_double4x4(columns: (
            SIMD4<Double>(x.x, x.y, x.z, 0),
            SIMD4<Double>(y.x, y.y, y.z, 0),
            SIMD4<Double>(z.x, z.y, z.z, 0),
            SIMD4<Double>(0, 0, 0, 1)
        ))
    }

    func transformPoint(_ p: SIMD3<Double>) -> SIMD3<Double> {
        let v = self * SIMD4<Double>(p.x, p.y, p.z, 1.0)
        return SIMD3<Double>(v.x, v.y, v.z)
    }

    func transformDirection(_ d: SIMD3<Double>) -> SIMD3<Double> {
        let v = self * SIMD4<Double>(d.x, d.y, d.z, 0.0)
        let out = SIMD3<Double>(v.x, v.y, v.z)
        let len = simd_length(out)
        return len > 1e-12 ? out / len : SIMD3<Double>(0, 0, 1)
    }

    func toFloat4x4() -> simd_float4x4 {
        simd_float4x4(columns: (
            SIMD4<Float>(Float(columns.0.x), Float(columns.0.y), Float(columns.0.z), Float(columns.0.w)),
            SIMD4<Float>(Float(columns.1.x), Float(columns.1.y), Float(columns.1.z), Float(columns.1.w)),
            SIMD4<Float>(Float(columns.2.x), Float(columns.2.y), Float(columns.2.z), Float(columns.2.w)),
            SIMD4<Float>(Float(columns.3.x), Float(columns.3.y), Float(columns.3.z), Float(columns.3.w))
        ))
    }
}
