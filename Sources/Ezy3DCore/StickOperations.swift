import Foundation
import simd

public struct FacePick: Equatable, Sendable {
    public var partID: UUID
    public var worldPoint: SIMD3<Double>
    public var worldNormal: SIMD3<Double>

    public init(partID: UUID, worldPoint: SIMD3<Double>, worldNormal: SIMD3<Double>) {
        self.partID = partID
        self.worldPoint = worldPoint
        self.worldNormal = simd_length(worldNormal) > 1e-8 ? simd_normalize(worldNormal) : SIMD3<Double>(0, 0, 1)
    }
}

public enum StickOperations {
    /// Sticks `movingPart` onto `anchorPart` so that `movingFace` mates flush (anti-parallel)
    /// against `anchorFace`, optionally centering the two mating faces and optionally fusing them
    /// into a single watertight merged solid.
    ///
    /// Returns the ID of the resulting merged part (if `autoMerge == true`) or `movingFace.partID` (if `autoMerge == false`).
    @discardableResult
    public static func stickParts(
        anchorFace: FacePick,
        movingFace: FacePick,
        evaluatedAnchor: EvaluatedPart,
        evaluatedMoving: EvaluatedPart,
        alignFaceCenters: Bool = true,
        autoMerge: Bool = true,
        weldOverlapMM: Double = 0.02,
        in parts: inout [PartNode]
    ) -> UUID? {
        guard anchorFace.partID != movingFace.partID else { return nil }
        guard parts.contains(where: { $0.id == anchorFace.partID }),
              let movingIdx = parts.firstIndex(where: { $0.id == movingFace.partID }) else {
            return nil
        }

        let nA = simd_normalize(anchorFace.worldNormal)
        let nB = simd_normalize(movingFace.worldNormal)
        let targetNormalForB = -nA

        // 1. Shortest-arc rotation that turns B's chosen face normal to press flush against A's chosen face
        let deltaRot = simd_double4x4.rotationAligning(from: nB, to: targetNormalForB)

        // Pivot rotation around B's world bounding-box center
        let pivotB = evaluatedMoving.boundingBox.center
        var movedPart = parts[movingIdx]
        movedPart.transform = movedPart.transform.applyingWorldRotation(deltaRot, around: pivotB)

        // 2. Compute exact mating points on both faces
        let mateA: SIMD3<Double>
        if alignFaceCenters {
            let centerA = evaluatedAnchor.boundingBox.center
            // Project A's center onto A's chosen face plane (anchorFace.worldPoint, nA)
            let signedDistA = simd_dot(anchorFace.worldPoint - centerA, nA)
            mateA = centerA + nA * signedDistA
        } else {
            mateA = anchorFace.worldPoint
        }

        // Transform movingFace.worldPoint by the same rotation around pivotB
        let rotatedPointB = pivotB + deltaRot.transformPoint(movingFace.worldPoint - pivotB)
        let mateB: SIMD3<Double>
        if alignFaceCenters {
            // Project B's center (pivotB) onto B's rotated face plane (rotatedPointB, targetNormalForB)
            let signedDistB = simd_dot(rotatedPointB - pivotB, targetNormalForB)
            mateB = pivotB + targetNormalForB * signedDistB
        } else {
            mateB = rotatedPointB
        }

        // 3. Translate B so mateB lands flush on mateA (with optional microscopic weld overlap when fusing)
        let overlap = autoMerge ? max(0.0, weldOverlapMM) : 0.0
        let translationDelta = mateA - mateB - nA * overlap
        movedPart.transform.position += translationDelta
        parts[movingIdx] = movedPart

        // 4. Fuse into a single editable watertight solid if requested
        if autoMerge {
            if let merged = DocumentOperations.mergeParts(ids: [anchorFace.partID, movingFace.partID], in: &parts) {
                return merged.id
            }
        }
        return movingFace.partID
    }
}
