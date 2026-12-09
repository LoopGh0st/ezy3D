import Foundation
import simd

public enum CutMode: String, CaseIterable, Identifiable, Sendable {
    case splitBoth
    case trimSmaller

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .splitBoth: return "Split (Keep Both)"
        case .trimSmaller: return "Trim Smaller"
        }
    }
}

public enum CutDirectionMode: String, CaseIterable, Identifiable, Sendable {
    case screenAutoSnap
    case verticalOnly

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .screenAutoSnap: return "Screen Cut"
        case .verticalOnly: return "Vertical (Z)"
        }
    }
}

public struct CutPlaneSpec: Equatable, Sendable {
    public var worldStart: SIMD3<Double>
    public var worldEnd: SIMD3<Double>
    public var planePoint: SIMD3<Double>
    public var planeNormal: SIMD3<Double>
    public var depthDirection: SIMD3<Double>
    public var segmentLengthMM: Double

    public init(
        worldStart: SIMD3<Double>,
        worldEnd: SIMD3<Double>,
        depthDirection: SIMD3<Double>
    ) {
        self.worldStart = worldStart
        self.worldEnd = worldEnd
        let delta = worldEnd - worldStart
        self.segmentLengthMM = simd_length(delta)
        self.planePoint = (worldStart + worldEnd) * 0.5
        let depth = simd_length(depthDirection) > 1e-8 ? simd_normalize(depthDirection) : SIMD3<Double>(0, 0, -1)
        self.depthDirection = depth
        let lineDir = self.segmentLengthMM > 1e-8 ? (delta / self.segmentLengthMM) : SIMD3<Double>(1, 0, 0)
        let rawNormal = simd_cross(lineDir, depth)
        self.planeNormal = simd_length(rawNormal) > 1e-8 ? simd_normalize(rawNormal) : SIMD3<Double>(0, 1, 0)
    }

    public var lineDirection: SIMD3<Double> {
        segmentLengthMM > 1e-8 ? (worldEnd - worldStart) / segmentLengthMM : SIMD3<Double>(1, 0, 0)
    }
}

public struct CutExecutionResult: Sendable {
    public var cutObjectCount: Int
    public var createdPartIDs: [UUID]
}

public enum CutOperations {
    /// Snaps a camera forward direction cleanly to the nearest cardinal world axis (±X, ±Y, ±Z)
    /// when within `thresholdDeg` (so Top / Front / Right / Left / Back / Bottom ViewCube cuts
    /// are razor-exact 90° cuts instead of inheriting slight gimbal-guard tilt!).
    public static func effectiveCutDepthDirection(
        cameraForward: SIMD3<Double>,
        mode: CutDirectionMode,
        cardinalSnapDeg: Double = 7.5
    ) -> SIMD3<Double> {
        if mode == .verticalOnly {
            return SIMD3<Double>(0, 0, -1)
        }
        let fwd = simd_length(cameraForward) > 1e-8 ? simd_normalize(cameraForward) : SIMD3<Double>(0, 0, -1)
        let cosThresh = cos(cardinalSnapDeg * .pi / 180.0)
        let cardinals: [SIMD3<Double>] = [
            SIMD3(1, 0, 0), SIMD3(-1, 0, 0),
            SIMD3(0, 1, 0), SIMD3(0, -1, 0),
            SIMD3(0, 0, 1), SIMD3(0, 0, -1)
        ]
        for c in cardinals {
            if simd_dot(fwd, c) >= cosThresh {
                return c
            }
        }
        return fwd
    }

    /// Fast bounding-box test returning IDs of objects genuinely crossed by the finite cut line segment
    /// (used for live glowing highlight while dragging the cut line).
    public static func findCandidatePartIDs(
        plane: CutPlaneSpec,
        evaluatedParts: [EvaluatedPart]
    ) -> Set<UUID> {
        guard plane.segmentLengthMM >= 1.0 else { return [] }
        let lineDir = plane.lineDirection
        let n = plane.planeNormal
        var hits: Set<UUID> = []

        for part in evaluatedParts {
            guard !part.boundingBox.isEmpty else { continue }
            let corners = boundingCorners(part.boundingBox)

            var minSide = Double.greatestFiniteMagnitude
            var maxSide = -Double.greatestFiniteMagnitude
            var minT = Double.greatestFiniteMagnitude
            var maxT = -Double.greatestFiniteMagnitude

            for c in corners {
                let d = simd_dot(c - plane.planePoint, n)
                minSide = min(minSide, d)
                maxSide = max(maxSide, d)

                let t = simd_dot(c - plane.worldStart, lineDir)
                minT = min(minT, t)
                maxT = max(maxT, t)
            }

            // Must straddle the cut plane AND overlap the finite drawn segment (with small 1.5 mm margin)
            if minSide < -0.15 && maxSide > 0.15 && maxT >= -1.5 && minT <= plane.segmentLengthMM + 1.5 {
                hits.insert(part.partID)
            }
        }
        return hits
    }

    /// Slices every object crossed by `plane` cleanly into guaranteed-watertight Manifold solids.
    @discardableResult
    public static func cutParts(
        plane: CutPlaneSpec,
        mode: CutMode = .splitBoth,
        separationGapMM: Double = 2.0,
        evaluatedParts: [EvaluatedPart],
        in parts: inout [PartNode]
    ) -> CutExecutionResult {
        let candidateIDs = findCandidatePartIDs(plane: plane, evaluatedParts: evaluatedParts)
        guard !candidateIDs.isEmpty else {
            return CutExecutionResult(cutObjectCount: 0, createdPartIDs: [])
        }

        let evalByID = Dictionary(uniqueKeysWithValues: evaluatedParts.map { ($0.partID, $0) })
        let n = plane.planeNormal
        let pt = plane.planePoint

        var cutCount = 0
        var createdIDs: [UUID] = []
        var newPartsList: [PartNode] = []
        newPartsList.reserveCapacity(parts.count + candidateIDs.count)

        for original in parts {
            guard candidateIDs.contains(original.id),
                  let eval = evalByID[original.id],
                  !eval.solid.isEmpty else {
                newPartsList.append(original)
                continue
            }

            let solidPos = eval.solid.trimmedByPlane(point: pt, normal: n)
            let solidNeg = eval.solid.trimmedByPlane(point: pt, normal: -n)
            let volPos = solidPos.isEmpty ? 0.0 : solidPos.volume
            let volNeg = solidNeg.isEmpty ? 0.0 : solidNeg.volume

            // Only split if the plane genuinely divided the actual solid into two real pieces
            guard volPos > 0.05 && volNeg > 0.05 else {
                newPartsList.append(original)
                continue
            }

            cutCount += 1

            func makeSlicedNode(
                from baseOriginal: PartNode,
                trimmedWorldBox: BoundingBox3D,
                keepNormal: SIMD3<Double>,
                nameSuffix: String,
                worldShift: SIMD3<Double>
            ) -> PartNode {
                let newCenter = trimmedWorldBox.center
                var childBase = DocumentOperations.cloneWithFreshIDs(baseOriginal)
                childBase.transform.position -= newCenter

                let localPlanePoint = pt - newCenter
                return PartNode(
                    id: UUID(),
                    name: "\(baseOriginal.name)\(nameSuffix)",
                    color: baseOriginal.color,
                    transform: Transform3D(position: newCenter + worldShift),
                    content: .slice(
                        base: childBase,
                        planePoint: localPlanePoint,
                        planeNormal: keepNormal
                    ),
                    isVisible: baseOriginal.isVisible
                )
            }

            switch mode {
            case .splitBoth:
                let gap = max(0.0, separationGapMM)
                var shiftPos = SIMD3<Double>.zero
                var shiftNeg = SIMD3<Double>.zero

                if gap > 0.01 {
                    if abs(n.z) > 0.7 {
                        // Horizontal slice: keep the lower half resting flat on the bed and lift only the upper half!
                        if n.z > 0 {
                            shiftPos = SIMD3<Double>(0, 0, gap)
                        } else {
                            shiftNeg = SIMD3<Double>(0, 0, gap)
                        }
                    } else {
                        // Vertical / angled slice: nudge halves apart horizontally so BOTH remain flat on Z = 0!
                        let horiz = SIMD3<Double>(n.x, n.y, 0)
                        let nudgeDir = simd_length(horiz) > 1e-6 ? simd_normalize(horiz) : n
                        shiftPos = nudgeDir * (gap * 0.5)
                        shiftNeg = -nudgeDir * (gap * 0.5)
                    }
                }

                let nodePos = makeSlicedNode(
                    from: original,
                    trimmedWorldBox: solidPos.boundingBox,
                    keepNormal: n,
                    nameSuffix: " A",
                    worldShift: shiftPos
                )
                let nodeNeg = makeSlicedNode(
                    from: original,
                    trimmedWorldBox: solidNeg.boundingBox,
                    keepNormal: -n,
                    nameSuffix: " B",
                    worldShift: shiftNeg
                )
                newPartsList.append(nodePos)
                newPartsList.append(nodeNeg)
                createdIDs.append(nodePos.id)
                createdIDs.append(nodeNeg.id)

            case .trimSmaller:
                let keepPos = volPos >= volNeg
                let kept = makeSlicedNode(
                    from: original,
                    trimmedWorldBox: keepPos ? solidPos.boundingBox : solidNeg.boundingBox,
                    keepNormal: keepPos ? n : -n,
                    nameSuffix: " (Trimmed)",
                    worldShift: .zero
                )
                newPartsList.append(kept)
                createdIDs.append(kept.id)
            }
        }

        if cutCount > 0 {
            parts = newPartsList
        }
        return CutExecutionResult(cutObjectCount: cutCount, createdPartIDs: createdIDs)
    }

    private static func boundingCorners(_ box: BoundingBox3D) -> [SIMD3<Double>] {
        [
            SIMD3<Double>(box.min.x, box.min.y, box.min.z),
            SIMD3<Double>(box.max.x, box.min.y, box.min.z),
            SIMD3<Double>(box.min.x, box.max.y, box.min.z),
            SIMD3<Double>(box.max.x, box.max.y, box.min.z),
            SIMD3<Double>(box.min.x, box.min.y, box.max.z),
            SIMD3<Double>(box.max.x, box.min.y, box.max.z),
            SIMD3<Double>(box.min.x, box.max.y, box.max.z),
            SIMD3<Double>(box.max.x, box.max.y, box.max.z)
        ]
    }
}
