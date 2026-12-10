import Foundation
import simd

public enum DocumentOperations {
    // MARK: - Lookup & Mutation (recursive across merged/subtracted trees)

    public static func findNode(id: UUID, in parts: [PartNode]) -> PartNode? {
        for part in parts {
            if part.id == id { return part }
            if case .boolean(_, let children) = part.content {
                if let found = findNode(id: id, in: children) {
                    return found
                }
            } else if case .slice(let base, _, _) = part.content {
                if let found = findNode(id: id, in: [base]) {
                    return found
                }
            } else if case .mirror(let base, _) = part.content {
                if let found = findNode(id: id, in: [base]) {
                    return found
                }
            }
        }
        return nil
    }

    public static func findTopLevelOwner(of nodeID: UUID, in parts: [PartNode]) -> UUID? {
        for part in parts {
            if containsNode(id: nodeID, in: part) {
                return part.id
            }
        }
        return nil
    }

    private static func containsNode(id: UUID, in node: PartNode) -> Bool {
        if node.id == id { return true }
        if case .boolean(_, let children) = node.content {
            return children.contains { containsNode(id: id, in: $0) }
        }
        if case .slice(let base, _, _) = node.content {
            return containsNode(id: id, in: base)
        }
        if case .mirror(let base, _) = node.content {
            return containsNode(id: id, in: base)
        }
        return false
    }

    @discardableResult
    public static func updateNode(id: UUID, in parts: inout [PartNode], _ mutate: (inout PartNode) -> Void) -> Bool {
        for i in parts.indices {
            if parts[i].id == id {
                mutate(&parts[i])
                return true
            }
            if case .boolean(let op, var children) = parts[i].content {
                if updateNode(id: id, in: &children, mutate) {
                    parts[i].content = .boolean(op: op, children: children)
                    return true
                }
            } else if case .slice(var base, let pt, let n) = parts[i].content {
                var arr = [base]
                if updateNode(id: id, in: &arr, mutate) {
                    base = arr[0]
                    parts[i].content = .slice(base: base, planePoint: pt, planeNormal: n)
                    return true
                }
            } else if case .mirror(let base, let axis) = parts[i].content {
                var arr = [base]
                if updateNode(id: id, in: &arr, mutate) {
                    parts[i].content = .mirror(base: arr[0], axis: axis)
                    return true
                }
            }
        }
        return false
    }

    @discardableResult
    public static func removeNode(id: UUID, in parts: inout [PartNode]) -> Bool {
        if let idx = parts.firstIndex(where: { $0.id == id }) {
            parts.remove(at: idx)
            return true
        }
        for i in parts.indices {
            if case .boolean(let op, var children) = parts[i].content {
                if removeNode(id: id, in: &children) {
                    if children.isEmpty {
                        parts.remove(at: i)
                    } else if children.count == 1 && op == .union && parts[i].holes.isEmpty {
                        // Promote sole remaining child up to keep tree tidy
                        var sole = children[0]
                        sole.transform = combineTransforms(parent: parts[i].transform, child: sole.transform)
                        parts[i] = sole
                    } else {
                        parts[i].content = .boolean(op: op, children: children)
                    }
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Hole CRUD

    public static func findHole(holeID: UUID, in parts: [PartNode]) -> (ownerPartID: UUID, hole: HoleSpec)? {
        for part in parts {
            if let hole = part.holes.first(where: { $0.id == holeID }) {
                return (part.id, hole)
            }
            if case .boolean(_, let children) = part.content {
                if let found = findHole(holeID: holeID, in: children) {
                    return found
                }
            } else if case .slice(let base, _, _) = part.content {
                if let found = findHole(holeID: holeID, in: [base]) {
                    return found
                }
            } else if case .mirror(let base, _) = part.content {
                if let found = findHole(holeID: holeID, in: [base]) {
                    return found
                }
            }
        }
        return nil
    }

    @discardableResult
    public static func addHole(_ hole: HoleSpec, toPartID partID: UUID, in parts: inout [PartNode]) -> Bool {
        updateNode(id: partID, in: &parts) { node in
            node.holes.append(hole)
        }
    }

    @discardableResult
    public static func updateHole(holeID: UUID, in parts: inout [PartNode], _ mutate: (inout HoleSpec) -> Void) -> Bool {
        for i in parts.indices {
            if let hIdx = parts[i].holes.firstIndex(where: { $0.id == holeID }) {
                mutate(&parts[i].holes[hIdx])
                return true
            }
            if case .boolean(let op, var children) = parts[i].content {
                if updateHole(holeID: holeID, in: &children, mutate) {
                    parts[i].content = .boolean(op: op, children: children)
                    return true
                }
            } else if case .slice(let base, let pt, let n) = parts[i].content {
                var arr = [base]
                if updateHole(holeID: holeID, in: &arr, mutate) {
                    parts[i].content = .slice(base: arr[0], planePoint: pt, planeNormal: n)
                    return true
                }
            } else if case .mirror(let base, let axis) = parts[i].content {
                var arr = [base]
                if updateHole(holeID: holeID, in: &arr, mutate) {
                    parts[i].content = .mirror(base: arr[0], axis: axis)
                    return true
                }
            }
        }
        return false
    }

    @discardableResult
    public static func removeHole(holeID: UUID, in parts: inout [PartNode]) -> Bool {
        for i in parts.indices {
            if let hIdx = parts[i].holes.firstIndex(where: { $0.id == holeID }) {
                parts[i].holes.remove(at: hIdx)
                return true
            }
            if case .boolean(let op, var children) = parts[i].content {
                if removeHole(holeID: holeID, in: &children) {
                    parts[i].content = .boolean(op: op, children: children)
                    return true
                }
            } else if case .slice(let base, let pt, let n) = parts[i].content {
                var arr = [base]
                if removeHole(holeID: holeID, in: &arr) {
                    parts[i].content = .slice(base: arr[0], planePoint: pt, planeNormal: n)
                    return true
                }
            } else if case .mirror(let base, let axis) = parts[i].content {
                var arr = [base]
                if removeHole(holeID: holeID, in: &arr) {
                    parts[i].content = .mirror(base: arr[0], axis: axis)
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Resize Primitive (keeps blind/through holes anchored to faces cleanly)

    @discardableResult
    public static func resizePrimitive(
        nodeID: UUID,
        axis: Int,
        newValue: Double,
        keepOnBed: Bool = true,
        in parts: inout [PartNode]
    ) -> Bool {
        updateNode(id: nodeID, in: &parts) { node in
            guard case .primitive(var spec) = node.content else { return }
            let oldSize = spec.nominalSize
            spec.setNominalDimension(axis: axis, value: newValue)
            let newSize = spec.nominalSize

            // Keep bottom of the shape resting at the same Z when height changes
            if keepOnBed && axis == 2 {
                let deltaZ = (newSize.z - oldSize.z) * 0.5
                node.transform.position.z += deltaZ
            }

            // Re-anchor face holes, text stamps & honeycombs along their normal axis if that face moved
            for hIdx in node.holes.indices {
                let n = node.holes[hIdx].surfaceNormal
                if abs(n.x) > 0.85, oldSize.x > 1e-4 {
                    node.holes[hIdx].surfacePoint.x = copysign(newSize.x * 0.5, n.x)
                } else if abs(n.y) > 0.85, oldSize.y > 1e-4 {
                    node.holes[hIdx].surfacePoint.y = copysign(newSize.y * 0.5, n.y)
                } else if abs(n.z) > 0.85, oldSize.z > 1e-4 {
                    node.holes[hIdx].surfacePoint.z = copysign(newSize.z * 0.5, n.z)
                }
            }
            for tIdx in node.texts.indices {
                let n = node.texts[tIdx].surfaceNormal
                if abs(n.x) > 0.85, oldSize.x > 1e-4 {
                    node.texts[tIdx].surfacePoint.x = copysign(newSize.x * 0.5, n.x)
                } else if abs(n.y) > 0.85, oldSize.y > 1e-4 {
                    node.texts[tIdx].surfacePoint.y = copysign(newSize.y * 0.5, n.y)
                } else if abs(n.z) > 0.85, oldSize.z > 1e-4 {
                    node.texts[tIdx].surfacePoint.z = copysign(newSize.z * 0.5, n.z)
                }
            }
            for hcIdx in node.honeycombs.indices {
                let n = node.honeycombs[hcIdx].surfaceNormal
                if abs(n.x) > 0.85, oldSize.x > 1e-4 {
                    node.honeycombs[hcIdx].surfacePoint.x = copysign(newSize.x * 0.5, n.x)
                } else if abs(n.y) > 0.85, oldSize.y > 1e-4 {
                    node.honeycombs[hcIdx].surfacePoint.y = copysign(newSize.y * 0.5, n.y)
                } else if abs(n.z) > 0.85, oldSize.z > 1e-4 {
                    node.honeycombs[hcIdx].surfacePoint.z = copysign(newSize.z * 0.5, n.z)
                }
            }
            for stIdx in node.sweetTeeth.indices {
                let n = node.sweetTeeth[stIdx].surfaceNormal
                if abs(n.x) > 0.85, oldSize.x > 1e-4 {
                    node.sweetTeeth[stIdx].surfacePoint.x = copysign(newSize.x * 0.5, n.x)
                } else if abs(n.y) > 0.85, oldSize.y > 1e-4 {
                    node.sweetTeeth[stIdx].surfacePoint.y = copysign(newSize.y * 0.5, n.y)
                } else if abs(n.z) > 0.85, oldSize.z > 1e-4 {
                    node.sweetTeeth[stIdx].surfacePoint.z = copysign(newSize.z * 0.5, n.z)
                }
            }

            node.content = .primitive(spec)
        }
    }

    // MARK: - Merge (Union), Subtract & Unmerge

    @discardableResult
    public static func mergeParts(ids: [UUID], in parts: inout [PartNode]) -> PartNode? {
        let idSet = Set(ids)
        let selected = parts.filter { idSet.contains($0.id) }
        guard selected.count >= 2 else { return nil }

        // Place merged group origin at the average position of selected parts
        let avgPos = selected.reduce(SIMD3<Double>.zero) { $0 + $1.transform.position } / Double(selected.count)
        let adjustedChildren: [PartNode] = selected.map { child in
            var copy = child
            copy.transform.position -= avgPos
            return copy
        }

        let firstColor = selected[0].color
        let mergedName = "Merged (\(selected.count) parts)"
        let merged = PartNode(
            name: mergedName,
            color: firstColor,
            transform: Transform3D(position: avgPos),
            content: .boolean(op: .union, children: adjustedChildren)
        )

        let insertIndex = parts.firstIndex { idSet.contains($0.id) } ?? parts.count
        parts.removeAll { idSet.contains($0.id) }
        parts.insert(merged, at: min(insertIndex, parts.count))
        return merged
    }

    @discardableResult
    public static func subtractParts(baseID: UUID, cutterIDs: [UUID], in parts: inout [PartNode]) -> PartNode? {
        guard let base = parts.first(where: { $0.id == baseID }) else { return nil }
        let cutterSet = Set(cutterIDs).subtracting([baseID])
        let cutters = parts.filter { cutterSet.contains($0.id) }
        guard !cutters.isEmpty else { return nil }

        let baseOrigin = base.transform.position
        var localBase = base
        localBase.transform.position = .zero

        let localCutters: [PartNode] = cutters.map { cutter in
            var copy = cutter
            copy.transform.position -= baseOrigin
            return copy
        }

        let subtracted = PartNode(
            name: "\(base.name) (Cut)",
            color: base.color,
            transform: Transform3D(position: baseOrigin),
            content: .boolean(op: .subtract, children: [localBase] + localCutters)
        )

        let removeSet = cutterSet.union([baseID])
        let insertIndex = parts.firstIndex { $0.id == baseID } ?? parts.count
        parts.removeAll { removeSet.contains($0.id) }
        parts.insert(subtracted, at: min(insertIndex, parts.count))
        return subtracted
    }

    @discardableResult
    public static func unmergePart(id: UUID, in parts: inout [PartNode]) -> [PartNode] {
        guard let idx = parts.firstIndex(where: { $0.id == id }) else { return [] }
        let parent = parts[idx]
        guard case .boolean(_, let children) = parent.content else { return [] }

        let restored: [PartNode] = children.map { child in
            var copy = child
            copy.transform = combineTransforms(parent: parent.transform, child: child.transform)
            return copy
        }

        parts.remove(at: idx)
        parts.insert(contentsOf: restored, at: idx)
        return restored
    }

    @discardableResult
    public static func duplicatePart(id: UUID, offset: SIMD3<Double> = SIMD3<Double>(18, 0, 0), in parts: inout [PartNode]) -> PartNode? {
        guard let original = parts.first(where: { $0.id == id }) else { return nil }
        var cloned = cloneWithFreshIDs(original)
        cloned.name = "\(original.name) Copy"
        cloned.transform.position += offset
        parts.append(cloned)
        return cloned
    }

    public static func dropToBed(partID: UUID, evaluated: EvaluatedPart, in parts: inout [PartNode]) {
        guard !evaluated.boundingBox.isEmpty else { return }
        let minZ = evaluated.boundingBox.min.z
        updateNode(id: partID, in: &parts) { node in
            node.transform.position.z -= minZ
        }
    }

    // MARK: - Helpers

    public static func cloneWithFreshIDs(_ node: PartNode) -> PartNode {
        let newHoles = node.holes.map { h -> HoleSpec in
            var copy = h
            copy.id = UUID()
            return copy
        }
        let newHinges = node.hinges.map { h -> HingeAttachment in
            var copy = h
            copy.id = UUID()
            return copy
        }
        let newSlides = node.slides.map { s -> SlideAttachment in
            var copy = s
            copy.id = UUID()
            return copy
        }
        let newTexts = node.texts.map { t -> TextAttachment in
            var copy = t
            copy.id = UUID()
            return copy
        }
        let newHoneycombs = node.honeycombs.map { hc -> HoneycombAttachment in
            var copy = hc
            copy.id = UUID()
            return copy
        }
        let newSweetTeeth = node.sweetTeeth.map { st -> SweetTeethAttachment in
            var copy = st
            copy.id = UUID()
            return copy
        }
        let newContent: PartContent
        switch node.content {
        case .primitive(let spec):
            newContent = .primitive(spec)
        case .importedMesh(let mesh):
            newContent = .importedMesh(mesh)
        case .boolean(let op, let children):
            newContent = .boolean(op: op, children: children.map { cloneWithFreshIDs($0) })
        case .slice(let base, let pt, let n):
            newContent = .slice(base: cloneWithFreshIDs(base), planePoint: pt, planeNormal: n)
        case .mirror(let base, let axis):
            newContent = .mirror(base: cloneWithFreshIDs(base), axis: axis)
        case .text3D(let spec):
            newContent = .text3D(spec)
        case .svg3D(let spec):
            newContent = .svg3D(spec)
        case .gear(let spec):
            newContent = .gear(spec)
        }
        var newMorpho = node.morpho
        if var m = newMorpho {
            m.sculptStrokes = m.sculptStrokes.map { st in
                var copy = st
                copy.id = UUID()
                return copy
            }
            newMorpho = m
        }
        return PartNode(
            id: UUID(),
            name: node.name,
            color: node.color,
            transform: node.transform,
            content: newContent,
            holes: newHoles,
            thread: node.thread,
            hinges: newHinges,
            slides: newSlides,
            texts: newTexts,
            honeycombs: newHoneycombs,
            sweetTeeth: newSweetTeeth,
            shell: node.shell,
            bevel: node.bevel,
            morpho: newMorpho,
            isVisible: node.isVisible
        )
    }

    private static func combineTransforms(parent: Transform3D, child: Transform3D) -> Transform3D {
        // Fast exact path when parent has no rotation/non-uniform scale (most common in ezy3D)
        let isSimpleParent = simd_length(parent.rotationDeg) < 1e-4 &&
            abs(parent.scale.x - 1) < 1e-4 &&
            abs(parent.scale.y - 1) < 1e-4 &&
            abs(parent.scale.z - 1) < 1e-4
        if isSimpleParent {
            return Transform3D(
                position: parent.position + child.position,
                rotationDeg: child.rotationDeg,
                scale: child.scale
            )
        }
        // General fallback: compose positions via parent matrix and add rotations/scales
        let worldPos = parent.matrix.transformPoint(child.position)
        return Transform3D(
            position: worldPos,
            rotationDeg: parent.rotationDeg + child.rotationDeg,
            scale: parent.scale * child.scale
        )
    }

    // MARK: - Non-Destructive Merged Tree Inspection (for Right-Click Sub-Part Menu & Quick Edit)

    public struct SubNodeEntry: Identifiable, Equatable, Sendable {
        public var id: UUID
        public var topLevelPartID: UUID
        public var name: String
        public var depth: Int
        public var roleLabel: String
        public var isCutter: Bool
        public var isStandaloneText: Bool
        public var textStampCount: Int
        public var holeCount: Int
        public var hasSweetTeeth: Bool
        public var hasHoneycomb: Bool

        public var summaryBadge: String {
            var tags: [String] = []
            if isCutter { tags.append("Cutter −") }
            if isStandaloneText { tags.append("3D Text") }
            if textStampCount > 0 { tags.append(textStampCount == 1 ? "Text" : "\(textStampCount) Texts") }
            if holeCount > 0 { tags.append(holeCount == 1 ? "1 Hole" : "\(holeCount) Holes") }
            if hasSweetTeeth { tags.append("Teeth") }
            if hasHoneycomb { tags.append("Honeycomb") }
            return tags.isEmpty ? roleLabel : tags.joined(separator: " · ")
        }
    }

    public enum EditableTextTarget: Identifiable, Equatable, Sendable {
        case standalone(topLevelPartID: UUID, nodeID: UUID, nodeName: String, spec: Text3DSpec)
        case stamp(topLevelPartID: UUID, ownerNodeID: UUID, ownerName: String, attachment: TextAttachment)

        public var id: String {
            switch self {
            case .standalone(_, let nodeID, _, _): return "standalone_\(nodeID.uuidString)"
            case .stamp(_, let ownerID, _, let att): return "stamp_\(ownerID.uuidString)_\(att.id.uuidString)"
            }
        }

        public var displayText: String {
            switch self {
            case .standalone(_, _, _, let spec): return spec.text
            case .stamp(_, _, _, let att): return att.text
            }
        }

        public var ownerName: String {
            switch self {
            case .standalone(_, _, let name, _): return name
            case .stamp(_, _, let name, _): return name
            }
        }
    }

    /// Recursively lists every sub-part inside a merged/subtracted/sliced/mirrored `PartNode` (excluding `root` itself).
    public static func collectSubNodes(in root: PartNode) -> [SubNodeEntry] {
        var result: [SubNodeEntry] = []
        func walk(_ node: PartNode, depth: Int, isCutter: Bool) {
            let role: String
            var isText = false
            switch node.content {
            case .primitive(let spec): role = spec.kind.displayName
            case .boolean(let op, _):
                switch op {
                case .union:     role = "Merged Group"
                case .subtract:  role = "Subtracted Group"
                case .intersect: role = "Carved 2.5D Group"
                }
            case .importedMesh:        role = "Imported STL"
            case .slice:               role = "Cut Piece"
            case .mirror:              role = "Mirrored"
            case .text3D:              role = "3D Text"; isText = true
            case .svg3D:               role = "SVG Shape"
            case .gear(let g):         role = "\(g.teeth)T Gear"
            }
            if depth > 0 {
                result.append(SubNodeEntry(
                    id: node.id,
                    topLevelPartID: root.id,
                    name: node.name,
                    depth: depth,
                    roleLabel: role,
                    isCutter: isCutter,
                    isStandaloneText: isText,
                    textStampCount: node.texts.count,
                    holeCount: node.holes.count,
                    hasSweetTeeth: !node.sweetTeeth.isEmpty,
                    hasHoneycomb: !node.honeycombs.isEmpty
                ))
            }
            switch node.content {
            case .boolean(let op, let children):
                for (idx, child) in children.enumerated() {
                    let childCutter = isCutter || (op == .subtract && idx > 0)
                    walk(child, depth: depth + 1, isCutter: childCutter)
                }
            case .slice(let base, _, _):
                walk(base, depth: depth + 1, isCutter: isCutter)
            case .mirror(let base, _):
                walk(base, depth: depth + 1, isCutter: isCutter)
            default:
                break
            }
        }
        walk(root, depth: 0, isCutter: false)
        return result
    }

    /// Recursively collects every editable 3D Text (standalone `.text3D` or face `TextAttachment` stamps)
    /// anywhere on `root` or deep inside its merged children!
    public static func collectEditableTexts(in root: PartNode) -> [EditableTextTarget] {
        var out: [EditableTextTarget] = []
        func walk(_ node: PartNode) {
            if case .text3D(let spec) = node.content {
                out.append(.standalone(topLevelPartID: root.id, nodeID: node.id, nodeName: node.name, spec: spec))
            }
            for att in node.texts {
                out.append(.stamp(topLevelPartID: root.id, ownerNodeID: node.id, ownerName: node.name, attachment: att))
            }
            switch node.content {
            case .boolean(_, let children):
                for c in children { walk(c) }
            case .slice(let base, _, _):
                walk(base)
            case .mirror(let base, _):
                walk(base)
            default:
                break
            }
        }
        walk(root)
        return out
    }

    /// Recursively collects every editable Hole anywhere on `root` or deep inside its merged children!
    public static func collectHoles(in root: PartNode) -> [(ownerNodeID: UUID, ownerName: String, hole: HoleSpec)] {
        var out: [(UUID, String, HoleSpec)] = []
        func walk(_ node: PartNode) {
            for h in node.holes {
                out.append((node.id, node.name, h))
            }
            switch node.content {
            case .boolean(_, let children):
                for c in children { walk(c) }
            case .slice(let base, _, _):
                walk(base)
            case .mirror(let base, _):
                walk(base)
            default:
                break
            }
        }
        walk(root)
        return out
    }

    public struct MergedLeafPart: Identifiable, Equatable, Sendable {
        public var id: UUID { node.id }
        public var node: PartNode
        public var isCutter: Bool
    }

    public struct OwnedAttachment<T: Identifiable & Equatable & Sendable>: Identifiable, Equatable, Sendable {
        public var id: String { "\(ownerNodeID.uuidString)_\(String(describing: item.id))" }
        public var ownerNodeID: UUID
        public var ownerName: String
        public var item: T
    }

    /// Recursively returns every leaf sub-part (primitives, 3D text, gears, SVGs, imported meshes)
    /// inside a merged/subtracted/sliced/mirrored `root` (empty if `root` is already a single leaf!).
    public static func collectMergedLeafParts(in root: PartNode) -> [MergedLeafPart] {
        var out: [MergedLeafPart] = []
        func walk(_ node: PartNode, depth: Int, isCutter: Bool) {
            switch node.content {
            case .boolean(let op, let children):
                for (idx, child) in children.enumerated() {
                    let childCutter = isCutter || (op == .subtract && idx > 0)
                    walk(child, depth: depth + 1, isCutter: childCutter)
                }
            case .slice(let base, _, _):
                walk(base, depth: depth + 1, isCutter: isCutter)
            case .mirror(let base, _):
                walk(base, depth: depth + 1, isCutter: isCutter)
            default:
                if depth > 0 {
                    out.append(MergedLeafPart(node: node, isCutter: isCutter))
                }
            }
        }
        walk(root, depth: 0, isCutter: false)
        return out
    }

    /// Recursively collects every Sweet Teeth strip on `root` and all merged children.
    public static func collectSweetTeeth(in root: PartNode) -> [OwnedAttachment<SweetTeethAttachment>] {
        var out: [OwnedAttachment<SweetTeethAttachment>] = []
        func walk(_ node: PartNode) {
            for st in node.sweetTeeth {
                out.append(OwnedAttachment(ownerNodeID: node.id, ownerName: node.name, item: st))
            }
            switch node.content {
            case .boolean(_, let children): for c in children { walk(c) }
            case .slice(let base, _, _): walk(base)
            case .mirror(let base, _): walk(base)
            default: break
            }
        }
        walk(root)
        return out
    }

    /// Recursively collects every Honeycomb grid on `root` and all merged children.
    public static func collectHoneycombs(in root: PartNode) -> [OwnedAttachment<HoneycombAttachment>] {
        var out: [OwnedAttachment<HoneycombAttachment>] = []
        func walk(_ node: PartNode) {
            for hc in node.honeycombs {
                out.append(OwnedAttachment(ownerNodeID: node.id, ownerName: node.name, item: hc))
            }
            switch node.content {
            case .boolean(_, let children): for c in children { walk(c) }
            case .slice(let base, _, _): walk(base)
            case .mirror(let base, _): walk(base)
            default: break
            }
        }
        walk(root)
        return out
    }

    /// Recursively collects every 3D Text stamp on `root` and all merged children.
    public static func collectTextStamps(in root: PartNode) -> [OwnedAttachment<TextAttachment>] {
        var out: [OwnedAttachment<TextAttachment>] = []
        func walk(_ node: PartNode) {
            for t in node.texts {
                out.append(OwnedAttachment(ownerNodeID: node.id, ownerName: node.name, item: t))
            }
            switch node.content {
            case .boolean(_, let children): for c in children { walk(c) }
            case .slice(let base, _, _): walk(base)
            case .mirror(let base, _): walk(base)
            default: break
            }
        }
        walk(root)
        return out
    }

    /// Extracts an independent copy of a merged child `nodeID` at its exact combined world transform so
    /// users can pull a copy of any sub-part out onto the print bed without unmerging the parent!
    public static func extractSubNodeCopy(nodeID: UUID, in root: PartNode) -> PartNode? {
        func findWithTransform(_ node: PartNode, accumulated: Transform3D, isRoot: Bool) -> PartNode? {
            let currentT = isRoot ? node.transform : combineTransforms(parent: accumulated, child: node.transform)
            if node.id == nodeID {
                var cloned = cloneWithFreshIDs(node)
                cloned.transform = currentT
                return cloned
            }
            switch node.content {
            case .boolean(_, let children):
                for c in children {
                    if let hit = findWithTransform(c, accumulated: currentT, isRoot: false) {
                        return hit
                    }
                }
            case .slice(let base, _, _):
                return findWithTransform(base, accumulated: currentT, isRoot: false)
            case .mirror(let base, _):
                return findWithTransform(base, accumulated: currentT, isRoot: false)
            default:
                break
            }
            return nil
        }
        return findWithTransform(root, accumulated: .identity, isRoot: true)
    }
}

public struct UndoStack<State: Equatable & Sendable>: Sendable {
    private var undoStates: [State] = []
    private var redoStates: [State] = []
    private let maxEntries: Int

    public init(maxEntries: Int = 80) {
        self.maxEntries = maxEntries
    }

    public var canUndo: Bool { !undoStates.isEmpty }
    public var canRedo: Bool { !redoStates.isEmpty }

    public mutating func record(_ previousState: State) {
        if undoStates.last == previousState { return }
        undoStates.append(previousState)
        if undoStates.count > maxEntries {
            undoStates.removeFirst(undoStates.count - maxEntries)
        }
        redoStates.removeAll()
    }

    public mutating func undo(current: State) -> State? {
        guard let prev = undoStates.popLast() else { return nil }
        redoStates.append(current)
        return prev
    }

    public mutating func redo(current: State) -> State? {
        guard let next = redoStates.popLast() else { return nil }
        undoStates.append(current)
        return next
    }

    public mutating func clear() {
        undoStates.removeAll()
        redoStates.removeAll()
    }
}
