import Foundation
import simd

public enum OrientFaceTarget: String, CaseIterable, Identifiable, Sendable {
    case downOnBed
    case upTop
    case towardFront

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .downOnBed: return "Flat on Bed ↓"
        case .upTop: return "Face Up ↑"
        case .towardFront: return "Face Front"
        }
    }

    public var shortAction: String {
        switch self {
        case .downOnBed: return "Click to Lay Flat on Bed"
        case .upTop: return "Click to Point Side Up"
        case .towardFront: return "Click to Point Side Front"
        }
    }

    public var worldDirection: SIMD3<Double> {
        switch self {
        case .downOnBed: return SIMD3<Double>(0, 0, -1)
        case .upTop: return SIMD3<Double>(0, 0, 1)
        case .towardFront: return SIMD3<Double>(0, -1, 0)
        }
    }
}

public enum OrientFaceOperations {
    /// Rotates `partID` cleanly around its bounding-box center so that the clicked face normal
    /// aligns with `target.worldDirection` (default: straight down onto the print bed `Z = 0`),
    /// and grounds the rotated solid flat onto `Z = 0` when `dropToBed == true`.
    @discardableResult
    public static func orientPartByFace(
        face: FacePick,
        target: OrientFaceTarget = .downOnBed,
        evaluated: EvaluatedPart,
        evaluator: GeometryEvaluator,
        dropToBed: Bool = true,
        in parts: inout [PartNode]
    ) -> Bool {
        guard let idx = parts.firstIndex(where: { $0.id == face.partID }) else {
            return false
        }

        let n = simd_length(face.worldNormal) > 1e-8 ? simd_normalize(face.worldNormal) : SIMD3<Double>(0, 0, 1)
        let targetDir = target.worldDirection
        let pivot = evaluated.boundingBox.center

        let dotVal = max(-1.0, min(1.0, simd_dot(n, targetDir)))
        if dotVal < 0.9999 {
            let deltaRot: simd_double4x4
            if dotVal < -0.9999 {
                // Clean 180-degree flip around an orthogonal cardinal world axis (X for Z flips, Z for horizontal flips)
                let flipAxis: SIMD3<Double> = abs(n.z) > 0.9 ? SIMD3(0, 1, 0) : SIMD3(0, 0, 1)
                deltaRot = simd_double4x4.rotation(axis: flipAxis, angleRad: .pi)
            } else {
                deltaRot = simd_double4x4.rotationAligning(from: n, to: targetDir)
            }
            parts[idx].transform = parts[idx].transform.applyingWorldRotation(deltaRot, around: pivot)
        }

        if dropToBed {
            let updatedEval = evaluator.evaluateTopLevel(part: parts[idx])
            if !updatedEval.boundingBox.isEmpty {
                parts[idx].transform.position.z -= updatedEval.boundingBox.min.z
            }
        }
        return true
    }
}
