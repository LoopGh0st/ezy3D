import Foundation
import simd

/// Builds guaranteed-watertight 3D tooth strips (Zip-Tie Ratchet, Gear Rack, Grip Serrations, Square Timing/Detent)
/// directly onto any face of any 3D object, either Raised (unioned) or Cut-In (subtracted).
public enum SweetTeethBuilder {
    /// Computes an orthonormal, strictly right-handed surface frame `(u, n, v)` on a face with outward normal `normal`:
    /// - `u`: tooth row length direction (local +X), rotated by `rotationDeg` in the face plane
    /// - `n`: tooth protrusion direction (local +Y)
    /// - `v`: tooth strip width direction (local +Z) = `cross(u, n)` so `det([u, n, v]) = +1`!
    public static func surfaceFrame(
        normal: SIMD3<Double>,
        rotationDeg: Double
    ) -> (u: SIMD3<Double>, n: SIMD3<Double>, v: SIMD3<Double>) {
        let n = simd_length(normal) > 1e-6 ? simd_normalize(normal) : SIMD3<Double>(0, 0, 1)

        // Choose predictable default row direction `u0` along the horizontal face axis:
        // - Top/Bottom faces: +X
        // - Front/Back faces (±Y): +X (so linear gear racks run horizontally along X, width along Z!)
        // - Left/Right faces (±X): +Y (so linear teeth run horizontally along Y, width along Z!)
        let u0: SIMD3<Double>
        if abs(n.z) > 0.85 {
            u0 = SIMD3<Double>(1, 0, 0)
        } else if abs(n.y) > 0.85 {
            u0 = SIMD3<Double>(1, 0, 0)
        } else if abs(n.x) > 0.85 {
            u0 = SIMD3<Double>(0, 1, 0)
        } else {
            let ref = abs(n.z) < 0.9 ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(1, 0, 0)
            u0 = simd_normalize(simd_cross(ref, n))
        }
        // Project u0 perpendicular to n cleanly
        let uOrtho = simd_normalize(u0 - n * simd_dot(u0, n))
        let wOrtho = simd_normalize(simd_cross(n, uOrtho))

        let rad = rotationDeg * .pi / 180.0
        let u = simd_normalize(uOrtho * cos(rad) + wOrtho * sin(rad))
        let v = simd_normalize(simd_cross(u, n))
        return (u, n, v)
    }

    /// Generates the exact CCW 2D cross-section polygon in `(X = length, Y = height)` for one Sweet Teeth strip.
    public static func buildProfilePolygon(
        profile: SweetTeethProfile,
        pitchMM: Double,
        toothHeightMM: Double,
        lengthMM: Double,
        flipDirection: Bool,
        backingDepthMM: Double
    ) -> [SIMD2<Double>] {
        let p = max(0.8, min(25.0, pitchMM))
        let h = max(0.35, min(18.0, toothHeightMM))
        let rawLen = max(p, min(300.0, lengthMM))
        let count = max(1, Int(floor(rawLen / p + 1e-6)))
        let actualLen = Double(count) * p
        let halfL = actualLen * 0.5
        let baseD = max(0.2, backingDepthMM)

        var topPts: [SIMD2<Double>] = []
        topPts.reserveCapacity(count * 6 + 4)

        func pushTop(_ x: Double, _ y: Double) {
            if let last = topPts.last {
                let dx = x - last.x
                let dy = y - last.y
                if dx * dx + dy * dy < 1e-8 { return }
            }
            topPts.append(SIMD2<Double>(x, y))
        }

        pushTop(-halfL, 0.0)

        for i in 0..<count {
            let x0 = -halfL + Double(i) * p
            switch profile {
            case .ratchet:
                // One-way sawtooth: gentle ramp up + printable tip flat + steep locking face!
                if !flipDirection {
                    pushTop(x0 + 0.06 * p, 0.0)
                    pushTop(x0 + 0.78 * p, h)
                    pushTop(x0 + 0.89 * p, h)
                    pushTop(x0 + 0.96 * p, 0.0)
                } else {
                    pushTop(x0 + 0.04 * p, 0.0)
                    pushTop(x0 + 0.11 * p, h)
                    pushTop(x0 + 0.22 * p, h)
                    pushTop(x0 + 0.94 * p, 0.0)
                }

            case .gearRack:
                // Precision ISO 20° linear rack tooth profile (meshes with ezy3D Involute Gears!)
                let backlash = min(0.18, 0.06 * p)
                let wPitch = max(0.24 * p, 0.5 * p - backlash)
                let tan20 = 0.36397023426620234
                let flankRun = min(0.22 * p, h * tan20)
                let uBaseL = max(0.03, 0.5 - (wPitch * 0.5 + flankRun * 0.55) / p)
                let uTipL  = max(uBaseL + 0.04, 0.5 - (wPitch * 0.5 - flankRun * 0.45) / p)
                let uTipR  = min(0.97 - 0.04, 0.5 + (wPitch * 0.5 - flankRun * 0.45) / p)
                let uBaseR = min(0.97, 0.5 + (wPitch * 0.5 + flankRun * 0.55) / p)
                let safeTipL = min(uTipL, 0.47)
                let safeTipR = max(uTipR, 0.53)
                pushTop(x0 + uBaseL * p, 0.0)
                pushTop(x0 + safeTipL * p, h)
                pushTop(x0 + safeTipR * p, h)
                pushTop(x0 + uBaseR * p, 0.0)

            case .grip:
                // Crisp symmetric V-serrations with printable flat crest for clamps, pliers & thumb grips
                pushTop(x0 + 0.06 * p, 0.0)
                pushTop(x0 + 0.43 * p, h)
                pushTop(x0 + 0.57 * p, h)
                pushTop(x0 + 0.94 * p, 0.0)

            case .square:
                // Timing belt / detent rectangular teeth with subtle 8° release draft
                pushTop(x0 + 0.17 * p, 0.0)
                pushTop(x0 + 0.23 * p, h)
                pushTop(x0 + 0.77 * p, h)
                pushTop(x0 + 0.83 * p, 0.0)
            }
        }

        pushTop(halfL, 0.0)

        // Assemble strictly CCW closed polygon: bottom left -> bottom right -> top edge reversed (right-to-left)
        var poly: [SIMD2<Double>] = []
        poly.reserveCapacity(topPts.count + 2)
        poly.append(SIMD2<Double>(-halfL, -baseD))
        poly.append(SIMD2<Double>(halfL, -baseD))
        for pt in topPts.reversed() {
            poly.append(pt)
        }
        return poly
    }

    /// Builds the oriented 3D watertight tooth strip solid in host-local coordinates.
    public static func buildLocalSolid(attachment: SweetTeethAttachment) -> ManifoldSolid {
        let isCut = (attachment.mode == .recessed)
        // Weld 0.85 mm inside host for Raised; extend 0.85 mm outside host face for Cut-In so boolean slices cleanly with zero Z-fighting!
        let backingDepth = 0.85
        let poly = buildProfilePolygon(
            profile: attachment.profile,
            pitchMM: attachment.pitchMM,
            toothHeightMM: attachment.toothHeightMM,
            lengthMM: attachment.lengthMM,
            flipDirection: attachment.flipDirection,
            backingDepthMM: backingDepth
        )
        guard poly.count >= 3 else { return .empty() }

        let rawSolid = ManifoldSolid.extrudePolygon(points: poly, height: max(1.0, attachment.stripWidthMM))
        guard !rawSolid.isEmpty else { return .empty() }

        // Orient local (X = u, Y = protrusionDir, Z = cross(u, protrusionDir)) onto surfacePoint
        let baseFrame = surfaceFrame(normal: attachment.surfaceNormal, rotationDeg: attachment.rotationDeg)
        let colX = baseFrame.u
        let colY = isCut ? -baseFrame.n : baseFrame.n
        let colZ = simd_normalize(simd_cross(colX, colY))
        let origin = attachment.surfacePoint

        let mat = simd_double4x4(columns: (
            SIMD4<Double>(colX.x, colX.y, colX.z, 0),
            SIMD4<Double>(colY.x, colY.y, colY.z, 0),
            SIMD4<Double>(colZ.x, colZ.y, colZ.z, 0),
            SIMD4<Double>(origin.x, origin.y, origin.z, 1)
        ))
        return rawSolid.transformed(by: mat)
    }

    /// Applies a Sweet Teeth attachment non-destructively onto `hostLocalSolid` (union if Raised, subtract if Cut-In).
    public static func apply(attachment: SweetTeethAttachment, to hostLocalSolid: ManifoldSolid) -> ManifoldSolid {
        guard !hostLocalSolid.isEmpty else { return hostLocalSolid }
        let strip = buildLocalSolid(attachment: attachment)
        guard !strip.isEmpty else { return hostLocalSolid }
        switch attachment.mode {
        case .raised:
            let merged = hostLocalSolid.union(strip)
            return merged.isEmpty ? hostLocalSolid : merged
        case .recessed:
            let cut = hostLocalSolid.subtracting(strip)
            return cut.isEmpty ? hostLocalSolid : cut
        }
    }

    /// Computes automatic face-fitting strip length & width along `(u, v)` from the host's local bounding box.
    public static func autoFitStripDimensions(
        hostLocalBBox: BoundingBox3D,
        localNormal: SIMD3<Double>,
        rotationDeg: Double
    ) -> (lengthMM: Double, stripWidthMM: Double) {
        let frame = surfaceFrame(normal: localNormal, rotationDeg: rotationDeg)
        let sz = hostLocalBBox.size
        let spanU = abs(frame.u.x) * sz.x + abs(frame.u.y) * sz.y + abs(frame.u.z) * sz.z
        let spanV = abs(frame.v.x) * sz.x + abs(frame.v.y) * sz.y + abs(frame.v.z) * sz.z
        return (max(8.0, (spanU * 0.92).rounded()), max(4.0, (spanV * 0.88).rounded()))
    }
}
