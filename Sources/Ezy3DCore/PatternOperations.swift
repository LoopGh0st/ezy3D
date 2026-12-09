import Foundation
import simd

public enum PatternKind: String, CaseIterable, Identifiable, Sendable {
    case linear
    case circular

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .linear:   return "Grid"
        case .circular: return "Circle"
        }
    }
}

public enum PatternOperations {
    // MARK: - Shape Patterns (Linear Grid & Circular Ring)

    /// Creates a linear X × Y grid of copies of `partID`, keeping the original at `(0, 0)` and appending all new copies.
    /// Returns the IDs of all newly spawned parts.
    @discardableResult
    public static func createLinearPartPattern(
        partID: UUID,
        countX: Int,
        countY: Int,
        spacingXMM: Double,
        spacingYMM: Double,
        in parts: inout [PartNode]
    ) -> [UUID] {
        guard let source = parts.first(where: { $0.id == partID }) else { return [] }
        let nx = max(1, min(12, countX))
        let ny = max(1, min(12, countY))
        guard nx * ny > 1 else { return [] }

        var createdIDs: [UUID] = []
        var copyIndex = 1
        for iy in 0..<ny {
            for ix in 0..<nx {
                if ix == 0 && iy == 0 { continue }
                var clone = DocumentOperations.cloneWithFreshIDs(source)
                copyIndex += 1
                clone.name = "\(source.name) \(copyIndex)"
                clone.transform.position.x += Double(ix) * spacingXMM
                clone.transform.position.y += Double(iy) * spacingYMM
                parts.append(clone)
                createdIDs.append(clone.id)
            }
        }
        return createdIDs
    }

    /// Creates a circular ring of `count` total parts evenly spaced around a ring of `radiusMM`,
    /// keeping the original at angle 0° on the ring (or shifted onto the ring) and optionally rotating each copy radially!
    @discardableResult
    public static func createCircularPartPattern(
        partID: UUID,
        count: Int,
        radiusMM: Double,
        rotateCopies: Bool = true,
        in parts: inout [PartNode]
    ) -> [UUID] {
        guard let idx = parts.firstIndex(where: { $0.id == partID }) else { return [] }
        let n = max(2, min(24, count))
        let r = max(2.0, radiusMM)
        let source = parts[idx]
        let ringCenterXY = SIMD2<Double>(source.transform.position.x - r, source.transform.position.y)

        var createdIDs: [UUID] = []
        for k in 1..<n {
            let angleDeg = (360.0 / Double(n)) * Double(k)
            let angleRad = angleDeg * .pi / 180.0
            var clone = DocumentOperations.cloneWithFreshIDs(source)
            clone.name = "\(source.name) \(k + 1)"
            clone.transform.position.x = ringCenterXY.x + r * cos(angleRad)
            clone.transform.position.y = ringCenterXY.y + r * sin(angleRad)
            if rotateCopies {
                let rotMat = simd_double4x4.rotation(axis: SIMD3(0, 0, 1), angleRad: angleRad)
                clone.transform = clone.transform.applyingWorldRotation(
                    rotMat,
                    around: clone.transform.position
                )
            }
            parts.append(clone)
            createdIDs.append(clone.id)
        }
        return createdIDs
    }

    // MARK: - Hole Patterns (Linear Grid & Circular Bolt Circle on the Same Face!)

    /// Repeats a selected hole in a clean `countU × countV` grid along the host face's `(u, v)` tangent plane!
    @discardableResult
    public static func createLinearHolePattern(
        holeID: UUID,
        countU: Int,
        countV: Int,
        spacingUMM: Double,
        spacingVMM: Double,
        in parts: inout [PartNode]
    ) -> [UUID] {
        guard let found = DocumentOperations.findHole(holeID: holeID, in: parts) else { return [] }
        let nu = max(1, min(12, countU))
        let nv = max(1, min(12, countV))
        guard nu * nv > 1 else { return [] }

        let base = found.hole
        let n = simd_length(base.surfaceNormal) > 1e-6 ? simd_normalize(base.surfaceNormal) : SIMD3<Double>(0, 0, 1)
        let basis = faceTangentBasis(for: n)
        let baseCenter = base.surfacePoint
        let halfSpanU = Double(nu - 1) * spacingUMM * 0.5
        let halfSpanV = Double(nv - 1) * spacingVMM * 0.5

        var createdIDs: [UUID] = []
        DocumentOperations.updateNode(id: found.ownerPartID, in: &parts) { node in
            guard let hIdx = node.holes.firstIndex(where: { $0.id == holeID }) else { return }
            // Center the entire grid symmetrically around the original hole's position!
            var isFirst = true
            var num = node.holes.count
            for iv in 0..<nv {
                for iu in 0..<nu {
                    let du = Double(iu) * spacingUMM - halfSpanU
                    let dv = Double(iv) * spacingVMM - halfSpanV
                    let pt = baseCenter + basis.u * du + basis.v * dv
                    if isFirst {
                        node.holes[hIdx].surfacePoint = pt
                        isFirst = false
                    } else {
                        num += 1
                        var copy = base
                        copy.id = UUID()
                        copy.linkGroupID = nil
                        copy.name = "\(base.name) \(num)"
                        copy.surfacePoint = pt
                        node.holes.append(copy)
                        createdIDs.append(copy.id)
                    }
                }
            }
        }
        return createdIDs
    }

    /// Creates an exact circular Bolt Circle (`count` holes evenly spaced at `radiusMM` around the face center
    /// or around the hole's current anchor), rotating slots/squares radially!
    @discardableResult
    public static func createCircularHolePattern(
        holeID: UUID,
        count: Int,
        radiusMM: Double,
        rotateNonCircular: Bool = true,
        in parts: inout [PartNode]
    ) -> [UUID] {
        guard let found = DocumentOperations.findHole(holeID: holeID, in: parts) else { return [] }
        let nCount = max(2, min(24, count))
        let r = max(1.5, radiusMM)

        let base = found.hole
        let n = simd_length(base.surfaceNormal) > 1e-6 ? simd_normalize(base.surfaceNormal) : SIMD3<Double>(0, 0, 1)
        let basis = faceTangentBasis(for: n)
        // Center the bolt circle at the selected hole's current position (projecting onto its face plane)
        let ringCenter = base.surfacePoint

        var createdIDs: [UUID] = []
        DocumentOperations.updateNode(id: found.ownerPartID, in: &parts) { node in
            guard let hIdx = node.holes.firstIndex(where: { $0.id == holeID }) else { return }
            var num = node.holes.count
            for k in 0..<nCount {
                let deg = (360.0 / Double(nCount)) * Double(k)
                let rad = deg * .pi / 180.0
                let pt = ringCenter + basis.u * (r * cos(rad)) + basis.v * (r * sin(rad))
                if k == 0 {
                    node.holes[hIdx].surfacePoint = pt
                } else {
                    num += 1
                    var copy = base
                    copy.id = UUID()
                    copy.linkGroupID = nil
                    copy.name = "\(base.name) \(num)"
                    copy.surfacePoint = pt
                    if rotateNonCircular && copy.shape != .circle {
                        copy.rotationDeg += deg
                    }
                    node.holes.append(copy)
                    createdIDs.append(copy.id)
                }
            }
        }
        return createdIDs
    }

    private static func faceTangentBasis(for normal: SIMD3<Double>) -> (u: SIMD3<Double>, v: SIMD3<Double>) {
        let align = simd_double4x4.aligningPositiveZ(to: normal)
        let u = simd_normalize(SIMD3<Double>(align.columns.0.x, align.columns.0.y, align.columns.0.z))
        let v = simd_normalize(SIMD3<Double>(align.columns.1.x, align.columns.1.y, align.columns.1.z))
        return (u, v)
    }
}
