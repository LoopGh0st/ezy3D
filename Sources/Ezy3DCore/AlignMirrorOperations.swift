import Foundation
import simd

public enum AlignAxis: Int, CaseIterable, Identifiable, Sendable {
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
}

public enum AlignMode: String, CaseIterable, Identifiable, Sendable {
    case min
    case center
    case max

    public var id: String { rawValue }

    public func label(for axis: AlignAxis) -> String {
        switch (axis, self) {
        case (.x, .min):    return "Left"
        case (.x, .center): return "Center X"
        case (.x, .max):    return "Right"
        case (.y, .min):    return "Front"
        case (.y, .center): return "Center Y"
        case (.y, .max):    return "Back"
        case (.z, .min):    return "Bottom"
        case (.z, .center): return "Center Z"
        case (.z, .max):    return "Top"
        }
    }
}

public enum AlignMirrorOperations {
    /// Aligns all selected top-level parts to the combined group's Min, Center, or Max along `axis`.
    @discardableResult
    public static func alignParts(
        partIDs: Set<UUID>,
        axis: AlignAxis,
        mode: AlignMode,
        evaluatedParts: [EvaluatedPart],
        in parts: inout [PartNode]
    ) -> Int {
        let targets = evaluatedParts.filter { partIDs.contains($0.partID) && !$0.boundingBox.isEmpty }
        guard targets.count >= 2 else { return 0 }

        var groupMin = Double.infinity
        var groupMax = -Double.infinity
        for t in targets {
            groupMin = min(groupMin, t.boundingBox.min[axis.rawValue])
            groupMax = max(groupMax, t.boundingBox.max[axis.rawValue])
        }
        let targetVal: Double
        switch mode {
        case .min:    targetVal = groupMin
        case .center: targetVal = (groupMin + groupMax) * 0.5
        case .max:    targetVal = groupMax
        }

        var moved = 0
        for t in targets {
            let currentVal: Double
            switch mode {
            case .min:    currentVal = t.boundingBox.min[axis.rawValue]
            case .center: currentVal = t.boundingBox.center[axis.rawValue]
            case .max:    currentVal = t.boundingBox.max[axis.rawValue]
            }
            let delta = targetVal - currentVal
            if abs(delta) > 1e-6, let idx = parts.firstIndex(where: { $0.id == t.partID }) {
                parts[idx].transform.position[axis.rawValue] += delta
                moved += 1
            }
        }
        return moved
    }

    /// Evenly distributes 3+ selected parts along `axis` with identical edge-to-edge gaps, keeping the outermost two anchored.
    @discardableResult
    public static func distributeParts(
        partIDs: Set<UUID>,
        axis: AlignAxis,
        evaluatedParts: [EvaluatedPart],
        in parts: inout [PartNode]
    ) -> Int {
        let sorted = evaluatedParts
            .filter { partIDs.contains($0.partID) && !$0.boundingBox.isEmpty }
            .sorted { $0.boundingBox.center[axis.rawValue] < $1.boundingBox.center[axis.rawValue] }
        guard sorted.count >= 3 else { return 0 }

        let totalSpan = sorted.last!.boundingBox.max[axis.rawValue] - sorted.first!.boundingBox.min[axis.rawValue]
        let sumSizes = sorted.reduce(0.0) { $0 + $1.boundingBox.size[axis.rawValue] }
        let gap = (totalSpan - sumSizes) / Double(sorted.count - 1)

        var cursor = sorted.first!.boundingBox.max[axis.rawValue] + gap
        var moved = 0
        for i in 1..<(sorted.count - 1) {
            let t = sorted[i]
            let size = t.boundingBox.size[axis.rawValue]
            let desiredMin = cursor
            let delta = desiredMin - t.boundingBox.min[axis.rawValue]
            if abs(delta) > 1e-6, let idx = parts.firstIndex(where: { $0.id == t.partID }) {
                parts[idx].transform.position[axis.rawValue] += delta
                moved += 1
            }
            cursor = desiredMin + size + gap
        }
        return moved
    }

    /// Mirrors a part in-place around its current world bounding-box center along `axis` (keeping it watertight & flat on bed if grounded).
    /// Mirroring twice on the same axis cleanly unwraps back to the original geometry!
    @discardableResult
    public static func mirrorPartInPlace(
        partID: UUID,
        axis: MirrorAxis,
        evaluated: EvaluatedPart,
        evaluator: GeometryEvaluator,
        in parts: inout [PartNode]
    ) -> Bool {
        guard let idx = parts.firstIndex(where: { $0.id == partID }), !evaluated.boundingBox.isEmpty else {
            return false
        }
        let targetCenter = evaluated.boundingBox.center
        let wasGrounded = abs(evaluated.boundingBox.min.z) < 0.15

        let original = parts[idx]
        var updated = wrapOrUnwrapMirror(original, axis: axis, preserveID: true)
        // Re-center so the mirrored solid occupies the exact same world footprint
        let evalNew = evaluator.evaluateTopLevel(part: updated)
        if !evalNew.boundingBox.isEmpty {
            updated.transform.position += (targetCenter - evalNew.boundingBox.center)
            if wasGrounded {
                let reEval = evaluator.evaluateTopLevel(part: updated)
                updated.transform.position.z -= reEval.boundingBox.min.z
            }
        }
        parts[idx] = updated
        return true
    }

    /// Spawns a mirrored twin of `partID` right beside the original along `axis` with `gapMM` spacing on the print bed!
    @discardableResult
    public static func mirrorCopyPart(
        partID: UUID,
        axis: MirrorAxis,
        gapMM: Double = 6.0,
        evaluated: EvaluatedPart,
        evaluator: GeometryEvaluator,
        in parts: inout [PartNode]
    ) -> PartNode? {
        guard let original = parts.first(where: { $0.id == partID }), !evaluated.boundingBox.isEmpty else {
            return nil
        }

        let cloned = DocumentOperations.cloneWithFreshIDs(original)
        var twin = wrapOrUnwrapMirror(cloned, axis: axis, preserveID: false)
        twin.name = "\(original.name) Mirrored \(axis.label)"

        let evalTwin = evaluator.evaluateTopLevel(part: twin)
        guard !evalTwin.boundingBox.isEmpty else { return nil }

        let origBox = evaluated.boundingBox
        let twinBox = evalTwin.boundingBox

        var desiredCenter = origBox.center
        let safeGap = max(0.0, gapMM)
        switch axis {
        case .x:
            desiredCenter.x = origBox.max.x + safeGap + twinBox.size.x * 0.5
        case .y:
            desiredCenter.y = origBox.max.y + safeGap + twinBox.size.y * 0.5
        case .z:
            // For Z-mirror copy, place beside in +X on the print bed so both print flat at Z = 0!
            desiredCenter.x = origBox.max.x + safeGap + twinBox.size.x * 0.5
        }
        twin.transform.position += (desiredCenter - twinBox.center)

        // Keep grounded cleanly at the same Z base (or Z = 0 when Z-mirrored)
        let evalMoved = evaluator.evaluateTopLevel(part: twin)
        if axis == .z || abs(origBox.min.z) < 0.15 {
            twin.transform.position.z -= evalMoved.boundingBox.min.z
        }

        parts.append(twin)
        return twin
    }

    private static func wrapOrUnwrapMirror(_ node: PartNode, axis: MirrorAxis, preserveID: Bool) -> PartNode {
        // Double-mirror on the exact same axis cancels cleanly if no outer holes/hinges/slides/texts/honeycombs were added on the wrapper
        if case .mirror(var inner, let existingAxis) = node.content,
           existingAxis == axis,
           node.holes.isEmpty,
           node.hinges.isEmpty,
           node.slides.isEmpty,
           node.texts.isEmpty,
           node.honeycombs.isEmpty,
           node.sweetTeeth.isEmpty,
           node.shell == nil,
           node.bevel == nil,
           node.morpho == nil,
           node.thread == nil {
            inner.id = preserveID ? node.id : UUID()
            inner.name = node.name
            inner.color = node.color
            inner.transform.position += node.transform.position
            return inner
        }

        // Move node's transform onto the outer wrapper so the inner base evaluates cleanly at local origin
        var localBase = node
        localBase.id = UUID()
        let parentPos = node.transform.position
        localBase.transform.position = .zero

        return PartNode(
            id: preserveID ? node.id : UUID(),
            name: node.name,
            color: node.color,
            transform: Transform3D(position: parentPos),
            content: .mirror(base: localBase, axis: axis),
            isVisible: node.isVisible
        )
    }
}
