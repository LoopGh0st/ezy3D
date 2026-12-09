import Foundation
import simd

public enum SectionAxis: Int, CaseIterable, Identifiable, Sendable {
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
        case .x: return SIMD3(1, 0, 0)
        case .y: return SIMD3(0, 1, 0)
        case .z: return SIMD3(0, 0, 1)
        }
    }
}

public enum MeasureSnapKind: String, Equatable, Sendable {
    case holeCenter
    case faceCenter
    case surface
}

public struct MeasureAnchor: Equatable, Sendable {
    public var worldPoint: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
    public var partID: UUID
    public var snapKind: MeasureSnapKind
    public var label: String

    public init(
        worldPoint: SIMD3<Double>,
        worldNormal: SIMD3<Double>,
        partID: UUID,
        snapKind: MeasureSnapKind,
        label: String
    ) {
        self.worldPoint = worldPoint
        self.worldNormal = worldNormal
        self.partID = partID
        self.snapKind = snapKind
        self.label = label
    }
}

public struct MeasureReading: Equatable, Sendable {
    public var start: MeasureAnchor
    public var end: MeasureAnchor

    public init(start: MeasureAnchor, end: MeasureAnchor) {
        self.start = start
        self.end = end
    }

    public var delta: SIMD3<Double> {
        end.worldPoint - start.worldPoint
    }

    public var directDistanceMM: Double {
        simd_length(delta)
    }

    public var dxMM: Double { abs(delta.x) }
    public var dyMM: Double { abs(delta.y) }
    public var dzMM: Double { abs(delta.z) }

    public var midpoint: SIMD3<Double> {
        (start.worldPoint + end.worldPoint) * 0.5
    }

    public var primaryLabel: String {
        String(format: "%.2f mm", directDistanceMM)
    }

    public var breakdownLabel: String {
        String(format: "ΔX %.1f · ΔY %.1f · ΔZ %.1f mm", dxMM, dyMM, dzMM)
    }
}

public enum MeasureOperations {
    /// Picks a crisp 3D measurement anchor along `ray`, automatically snapping to hole centers
    /// (within 2.5 mm) or planar face centers (within 2.2 mm) unless `freeSnap == true`.
    public static func pickAnchor(
        rayOrigin: SIMD3<Double>,
        rayDirection: SIMD3<Double>,
        evaluatedParts: [EvaluatedPart],
        freeSnap: Bool = false
    ) -> MeasureAnchor? {
        let dir = simd_length(rayDirection) > 1e-8 ? simd_normalize(rayDirection) : SIMD3(0, 0, -1)

        // 1. Check direct raycast against solid scene first
        var bestHit: (part: EvaluatedPart, dist: Double, pt: SIMD3<Double>, normal: SIMD3<Double>)?
        for part in evaluatedParts {
            guard !part.solid.isEmpty else { continue }
            if let hit = part.solid.raycast(origin: rayOrigin, direction: dir) {
                if bestHit == nil || hit.distance < bestHit!.dist {
                    bestHit = (part, hit.distance, hit.point, hit.normal)
                }
            }
        }

        // 2. Also check hole centers (lets users measure center-to-center between two holes accurately!)
        if !freeSnap {
            var bestHole: (partID: UUID, entry: SIMD3<Double>, normal: SIMD3<Double>, rayDist: Double, label: String)?
            for part in evaluatedParts {
                for hp in part.holePreviews {
                    // Distance from hole entry center to ray
                    let toCenter = hp.worldEntryPoint - rayOrigin
                    let t = simd_dot(toCenter, dir)
                    guard t > 0 else { continue }
                    let closestOnRay = rayOrigin + dir * t
                    let radialErr = simd_length(hp.worldEntryPoint - closestOnRay)
                    let snapRadius = max(2.4, min(6.0, hp.spec.diameter * 0.45))
                    guard radialErr <= snapRadius else { continue }
                    // Must not be hidden far behind the solid hit
                    if let sh = bestHit, t > sh.dist + 4.0 { continue }
                    if bestHole == nil || t < bestHole!.rayDist {
                        bestHole = (part.partID, hp.worldEntryPoint, hp.worldNormal, t, "Hole Center")
                    }
                }
            }
            if let bh = bestHole {
                return MeasureAnchor(
                    worldPoint: bh.entry,
                    worldNormal: bh.normal,
                    partID: bh.partID,
                    snapKind: .holeCenter,
                    label: bh.label
                )
            }
        }

        guard let hit = bestHit else { return nil }

        // 3. Snap gently to axis-aligned face center on local bounding box if close!
        if !freeSnap {
            let inv = hit.part.node.transform.inverseMatrix
            let localPt = inv.transformPoint(hit.pt)
            let localN = simd_normalize(inv.transformDirection(hit.normal))
            let lb = hit.part.hostLocalBoundingBox.isEmpty ? hit.part.boundingBox : hit.part.hostLocalBoundingBox
            if !lb.isEmpty {
                let c = lb.center
                var snappedLocal = localPt
                var didSnap = false
                if abs(localN.z) > 0.92 && hypot(localPt.x - c.x, localPt.y - c.y) < 2.2 {
                    snappedLocal = SIMD3(c.x, c.y, localPt.z)
                    didSnap = true
                } else if abs(localN.x) > 0.92 && hypot(localPt.y - c.y, localPt.z - c.z) < 2.2 {
                    snappedLocal = SIMD3(localPt.x, c.y, c.z)
                    didSnap = true
                } else if abs(localN.y) > 0.92 && hypot(localPt.x - c.x, localPt.z - c.z) < 2.2 {
                    snappedLocal = SIMD3(c.x, localPt.y, c.z)
                    didSnap = true
                }
                if didSnap {
                    let worldSnapped = hit.part.node.transform.matrix.transformPoint(snappedLocal)
                    return MeasureAnchor(
                        worldPoint: worldSnapped,
                        worldNormal: hit.normal,
                        partID: hit.part.partID,
                        snapKind: .faceCenter,
                        label: "Face Center"
                    )
                }
            }
        }

        return MeasureAnchor(
            worldPoint: hit.pt,
            worldNormal: hit.normal,
            partID: hit.part.partID,
            snapKind: .surface,
            label: hit.part.node.name
        )
    }
}
