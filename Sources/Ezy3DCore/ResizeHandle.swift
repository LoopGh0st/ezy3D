import Foundation
import simd

public enum ResizeHandleKind: Equatable, Hashable, Sendable {
    /// Scales all 3 axes uniformly so the object keeps its exact shape while growing/shrinking.
    case corner(signX: Int, signY: Int, signZ: Int)
    /// Resizes along a single local axis (0 = X, 1 = Y, 2 = Z) while keeping the opposite side anchored.
    case edge(axis: Int, sign: Int)

    public var isCorner: Bool {
        if case .corner = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .corner:
            return "Scale (Keep Shape)"
        case .edge(let axis, _):
            switch axis {
            case 0: return "Width"
            case 1: return "Depth"
            default: return "Height"
            }
        }
    }
}

public struct ResizeHandle: Identifiable, Equatable, Sendable {
    public var id: String
    public var partID: UUID
    public var kind: ResizeHandleKind
    public var localPosition: SIMD3<Double>
    public var localOppositeAnchor: SIMD3<Double>
    public var worldPosition: SIMD3<Double>
    public var worldOppositeAnchor: SIMD3<Double>
    /// Outward unit drag direction in world space (diagonal for corners, face normal for edges).
    public var worldDragAxis: SIMD3<Double>
    /// Initial world-space distance from opposite anchor to handle.
    public var initialSpanMM: Double
}

public enum ResizeHandleBuilder {
    /// Generates 8 corner handles (uniform proportional scale) and 6 side/edge handles
    /// (single-axis stretch/shrink) placed accurately on the object's true oriented bounding box.
    public static func handles(for evaluated: EvaluatedPart) -> [ResizeHandle] {
        let localBBox = evaluated.hostLocalBoundingBox.isEmpty
            ? evaluated.boundingBox
            : evaluated.hostLocalBoundingBox
        guard !localBBox.isEmpty else { return [] }

        let mat = evaluated.node.transform.matrix
        let mn = localBBox.min
        let mx = localBBox.max
        let mid = localBBox.center

        var out: [ResizeHandle] = []
        out.reserveCapacity(14)

        // 1. 8 Corner dots (proportional uniform scaling — keeps the exact same shape!)
        for sx in [-1, 1] {
            for sy in [-1, 1] {
                for sz in [-1, 1] {
                    let localPos = SIMD3<Double>(
                        sx < 0 ? mn.x : mx.x,
                        sy < 0 ? mn.y : mx.y,
                        sz < 0 ? mn.z : mx.z
                    )
                    // For bottom corners (sz == -1), keep Z anchored at bottom plane so the part stays seated on Z=0
                    let localOpp = SIMD3<Double>(
                        sx < 0 ? mx.x : mn.x,
                        sy < 0 ? mx.y : mn.y,
                        sz < 0 ? mn.z : mn.z
                    )
                    let worldPos = mat.transformPoint(localPos)
                    let worldOpp = mat.transformPoint(localOpp)
                    let diff = worldPos - worldOpp
                    let span = simd_length(diff)
                    guard span > 1e-4 else { continue }

                    out.append(ResizeHandle(
                        id: "corner_\(sx)_\(sy)_\(sz)",
                        partID: evaluated.partID,
                        kind: .corner(signX: sx, signY: sy, signZ: sz),
                        localPosition: localPos,
                        localOppositeAnchor: localOpp,
                        worldPosition: worldPos,
                        worldOppositeAnchor: worldOpp,
                        worldDragAxis: diff / span,
                        initialSpanMM: span
                    ))
                }
            }
        }

        // 2. 6 Side / Edge midpoint dots (directional single-axis resize!)
        let sideDefs: [(axis: Int, sign: Int, pos: SIMD3<Double>, opp: SIMD3<Double>)] = [
            (0, -1, SIMD3<Double>(mn.x, mid.y, mid.z), SIMD3<Double>(mx.x, mid.y, mid.z)),
            (0,  1, SIMD3<Double>(mx.x, mid.y, mid.z), SIMD3<Double>(mn.x, mid.y, mid.z)),
            (1, -1, SIMD3<Double>(mid.x, mn.y, mid.z), SIMD3<Double>(mid.x, mx.y, mid.z)),
            (1,  1, SIMD3<Double>(mid.x, mx.y, mid.z), SIMD3<Double>(mid.x, mn.y, mid.z)),
            (2,  1, SIMD3<Double>(mid.x, mid.y, mx.z), SIMD3<Double>(mid.x, mid.y, mn.z)),
            (2, -1, SIMD3<Double>(mid.x, mid.y, mn.z), SIMD3<Double>(mid.x, mid.y, mx.z))
        ]

        for def in sideDefs {
            let worldPos = mat.transformPoint(def.pos)
            let worldOpp = mat.transformPoint(def.opp)
            let diff = worldPos - worldOpp
            let span = simd_length(diff)
            guard span > 1e-4 else { continue }

            out.append(ResizeHandle(
                id: "edge_\(def.axis)_\(def.sign)",
                partID: evaluated.partID,
                kind: .edge(axis: def.axis, sign: def.sign),
                localPosition: def.pos,
                localOppositeAnchor: def.opp,
                worldPosition: worldPos,
                worldOppositeAnchor: worldOpp,
                worldDragAxis: diff / span,
                initialSpanMM: span
            ))
        }

        return out
    }

    /// Computes parameter `t` along line `lineOrigin + t * lineDir` closest to ray `rayOrigin + s * rayDir`.
    public static func closestParameterOnLine(
        lineOrigin: SIMD3<Double>,
        lineDir: SIMD3<Double>,
        rayOrigin: SIMD3<Double>,
        rayDir: SIMD3<Double>
    ) -> Double? {
        let u = simd_normalize(lineDir)
        let d = simd_normalize(rayDir)
        let w0 = lineOrigin - rayOrigin
        let b = simd_dot(u, d)
        let denom = 1.0 - b * b
        guard denom > 1e-5 else { return nil }
        let du = simd_dot(u, w0)
        let dd = simd_dot(d, w0)
        return (b * dd - du) / denom
    }
}

public extension DocumentOperations {
    /// Uniformly scales a part (corner resize) by `factor`, keeping the exact same shape while
    /// anchoring `handle.worldOppositeAnchor` in place!
    static func applyCornerUniformResize(
        initialNode: PartNode,
        handle: ResizeHandle,
        scaleFactor: Double,
        in parts: inout [PartNode]
    ) {
        let f = max(0.08, min(20.0, scaleFactor))

        updateNode(id: initialNode.id, in: &parts) { node in
            var updated = initialNode

            switch initialNode.content {
            case .primitive(var spec):
                spec.width = max(0.5, spec.width * f)
                spec.depth = max(0.5, spec.depth * f)
                spec.height = max(0.5, spec.height * f)
                spec.diameter = max(0.5, spec.diameter * f)
                spec.topDiameter = max(0.0, spec.topDiameter * f)
                spec.innerDiameter = min(max(0.2, spec.innerDiameter * f), max(0.5, spec.diameter - 0.5))
                spec.cornerRadius = min(spec.cornerRadius * f, min(spec.width, spec.depth) * 0.49)
                updated.content = .primitive(spec)

                // Scale hole, text & honeycomb anchor coordinates proportionally so features stay seated on faces
                for i in updated.holes.indices {
                    updated.holes[i].surfacePoint *= f
                }
                for i in updated.texts.indices {
                    updated.texts[i].surfacePoint *= f
                }
                for i in updated.honeycombs.indices {
                    updated.honeycombs[i].surfacePoint *= f
                }
                for i in updated.sweetTeeth.indices {
                    updated.sweetTeeth[i].surfacePoint *= f
                }

            case .boolean, .importedMesh, .slice, .mirror, .text3D, .svg3D, .gear:
                updated.transform.scale = initialNode.transform.scale * f
            }

            // Re-anchor opposite corner cleanly in world space!
            // Before scaling, anchor was at `initialMatrix * localOppositeAnchor`.
            // After scaling local space by `f`, that corner moves to `newMatrix * (localOppositeAnchor * f)` for primitives
            // (or `newMatrix * localOppositeAnchor` when scale is stored on transform).
            let anchorBefore = initialNode.transform.matrix.transformPoint(handle.localOppositeAnchor)
            let localAnchorAfter: SIMD3<Double>
            if case .primitive = initialNode.content {
                localAnchorAfter = handle.localOppositeAnchor * f
            } else {
                localAnchorAfter = handle.localOppositeAnchor
            }
            let anchorAfter = updated.transform.matrix.transformPoint(localAnchorAfter)
            updated.transform.position += (anchorBefore - anchorAfter)

            node = updated
        }
    }

    /// Resizes a part along a single side/edge axis (edge resize) to `targetSpanMM`,
    /// keeping the opposite side completely anchored in world space!
    static func applyEdgeDirectionalResize(
        initialNode: PartNode,
        handle: ResizeHandle,
        targetSpanMM: Double,
        in parts: inout [PartNode]
    ) {
        guard case .edge(let axis, let sign) = handle.kind else { return }
        let clampedSpan = max(1.0, targetSpanMM)
        let ratio = clampedSpan / max(0.1, handle.initialSpanMM)

        updateNode(id: initialNode.id, in: &parts) { node in
            var updated = initialNode

            // Smart pitch-preserving shaft stretch when dragging Z on a headed Bolt/Peg with Control!
            if axis == 2, let boltInfo = BoltBuilder.inspectHeadedBolt(initialNode) {
                let desiredShaft = max(1.0, clampedSpan - boltInfo.headHeight)
                if BoltBuilder.resizeHeadedBoltShaft(
                    node: &updated,
                    newShaftLengthMM: desiredShaft,
                    anchorTopInsteadOfHead: (sign < 0)
                ) {
                    node = updated
                    return
                }
            }

            switch initialNode.content {
            case .primitive(var spec):
                let oldSize = spec.nominalSize
                spec.setNominalDimension(axis: axis, value: clampedSpan)
                let newSize = spec.nominalSize
                updated.content = .primitive(spec)

                // Re-anchor face holes, texts & honeycombs along moved face axes
                for hIdx in updated.holes.indices {
                    let n = updated.holes[hIdx].surfaceNormal
                    if abs(n.x) > 0.85, oldSize.x > 1e-4 {
                        updated.holes[hIdx].surfacePoint.x = copysign(newSize.x * 0.5, n.x)
                    } else if abs(n.y) > 0.85, oldSize.y > 1e-4 {
                        updated.holes[hIdx].surfacePoint.y = copysign(newSize.y * 0.5, n.y)
                    } else if abs(n.z) > 0.85, oldSize.z > 1e-4 {
                        updated.holes[hIdx].surfacePoint.z = copysign(newSize.z * 0.5, n.z)
                    }
                }
                for tIdx in updated.texts.indices {
                    let n = updated.texts[tIdx].surfaceNormal
                    if abs(n.x) > 0.85, oldSize.x > 1e-4 {
                        updated.texts[tIdx].surfacePoint.x = copysign(newSize.x * 0.5, n.x)
                    } else if abs(n.y) > 0.85, oldSize.y > 1e-4 {
                        updated.texts[tIdx].surfacePoint.y = copysign(newSize.y * 0.5, n.y)
                    } else if abs(n.z) > 0.85, oldSize.z > 1e-4 {
                        updated.texts[tIdx].surfacePoint.z = copysign(newSize.z * 0.5, n.z)
                    }
                }
                for hcIdx in updated.honeycombs.indices {
                    let n = updated.honeycombs[hcIdx].surfaceNormal
                    if abs(n.x) > 0.85, oldSize.x > 1e-4 {
                        updated.honeycombs[hcIdx].surfacePoint.x = copysign(newSize.x * 0.5, n.x)
                    } else if abs(n.y) > 0.85, oldSize.y > 1e-4 {
                        updated.honeycombs[hcIdx].surfacePoint.y = copysign(newSize.y * 0.5, n.y)
                    } else if abs(n.z) > 0.85, oldSize.z > 1e-4 {
                        updated.honeycombs[hcIdx].surfacePoint.z = copysign(newSize.z * 0.5, n.z)
                    }
                }
                for stIdx in updated.sweetTeeth.indices {
                    let n = updated.sweetTeeth[stIdx].surfaceNormal
                    if abs(n.x) > 0.85, oldSize.x > 1e-4 {
                        updated.sweetTeeth[stIdx].surfacePoint.x = copysign(newSize.x * 0.5, n.x)
                    } else if abs(n.y) > 0.85, oldSize.y > 1e-4 {
                        updated.sweetTeeth[stIdx].surfacePoint.y = copysign(newSize.y * 0.5, n.y)
                    } else if abs(n.z) > 0.85, oldSize.z > 1e-4 {
                        updated.sweetTeeth[stIdx].surfacePoint.z = copysign(newSize.z * 0.5, n.z)
                    }
                }

                // Shift position so the opposite face stays completely fixed in world space!
                let oldHalf = oldSize * 0.5
                let newHalf = newSize * 0.5
                var localOppAfter = handle.localOppositeAnchor
                if oldHalf.x > 1e-4 { localOppAfter.x = handle.localOppositeAnchor.x * (newHalf.x / oldHalf.x) }
                if oldHalf.y > 1e-4 { localOppAfter.y = handle.localOppositeAnchor.y * (newHalf.y / oldHalf.y) }
                if oldHalf.z > 1e-4 { localOppAfter.z = handle.localOppositeAnchor.z * (newHalf.z / oldHalf.z) }

                let oppWorldBefore = initialNode.transform.matrix.transformPoint(handle.localOppositeAnchor)
                let oppWorldAfter = updated.transform.matrix.transformPoint(localOppAfter)
                updated.transform.position += (oppWorldBefore - oppWorldAfter)

            case .boolean, .importedMesh, .slice, .mirror, .text3D, .svg3D, .gear:
                if axis == 0 { updated.transform.scale.x = max(0.08, initialNode.transform.scale.x * ratio) }
                else if axis == 1 { updated.transform.scale.y = max(0.08, initialNode.transform.scale.y * ratio) }
                else { updated.transform.scale.z = max(0.08, initialNode.transform.scale.z * ratio) }

                let oppWorldBefore = initialNode.transform.matrix.transformPoint(handle.localOppositeAnchor)
                let oppWorldAfter = updated.transform.matrix.transformPoint(handle.localOppositeAnchor)
                updated.transform.position += (oppWorldBefore - oppWorldAfter)
            }

            node = updated
        }
    }
}

// MARK: - Hold-Control Tactile Hole Resize Handles

public enum HoleResizeHandleKind: Equatable, Hashable, Sendable {
    /// Resizes round diameter or hex across-flats symmetrically around the hole center.
    case diameter
    /// Resizes width (`diameter`) on a square or slot hole symmetrically around the hole center.
    case width
    /// Resizes length (`secondarySize`) on a square or slot hole symmetrically around the hole center.
    case length
    /// Scales both width and length of a square/rectangular hole proportionally.
    case uniformScale
    /// Resizes a blind hole's depth along its inward normal.
    case depth

    public var isCircularDot: Bool {
        switch self {
        case .diameter, .uniformScale: return true
        case .width, .length, .depth: return false
        }
    }

    public var label: String {
        switch self {
        case .diameter:     return "Resize Ø"
        case .width:        return "Resize Width"
        case .length:       return "Resize Length"
        case .uniformScale: return "Scale Hole"
        case .depth:        return "Resize Depth"
        }
    }
}

public struct HoleResizeHandle: Identifiable, Equatable, Sendable {
    public var id: String
    public var partID: UUID
    public var holeID: UUID
    public var kind: HoleResizeHandleKind
    public var worldCenter: SIMD3<Double>
    public var worldPosition: SIMD3<Double>
    /// Outward unit drag axis in world space.
    public var worldDragAxis: SIMD3<Double>
    /// Initial world-space distance from `worldCenter` to `worldPosition` (mm).
    public var initialRadiusMM: Double
}

public enum HoleResizeHandleBuilder {
    /// Generates tactile Hold-Control resize dots positioned directly on a selected hole's
    /// true walls/corners (accounting for surface normal, hole rotation, and host transforms),
    /// plus a floor depth dot when the hole is a blind hole.
    public static func handles(for preview: EvaluatedHolePreview) -> [HoleResizeHandle] {
        let spec = preview.spec
        let nLocal = simd_length(spec.surfaceNormal) > 1e-6
            ? simd_normalize(spec.surfaceNormal)
            : SIMD3<Double>(0, 0, 1)
        let align = simd_double4x4.aligningPositiveZ(to: nLocal)
        let twist = simd_double4x4.rotationZ(spec.rotationDeg * .pi / 180.0)
        let holeLocalFrame = simd_double4x4.translation(spec.surfacePoint) * align * twist
        let holeToWorld = preview.hostLocalToWorld * holeLocalFrame
        let worldCenter = holeToWorld.transformPoint(.zero)

        var out: [HoleResizeHandle] = []

        func appendHandle(id: String, kind: HoleResizeHandleKind, localOffset: SIMD3<Double>) {
            let worldPos = holeToWorld.transformPoint(localOffset)
            let diff = worldPos - worldCenter
            let dist = simd_length(diff)
            guard dist > 1e-4 else { return }
            out.append(HoleResizeHandle(
                id: "hole_\(preview.holeID.uuidString)_\(id)",
                partID: preview.ownerPartID,
                holeID: preview.holeID,
                kind: kind,
                worldCenter: worldCenter,
                worldPosition: worldPos,
                worldDragAxis: diff / dist,
                initialRadiusMM: dist
            ))
        }

        switch spec.shape {
        case .circle:
            let r = max(0.25, spec.diameter * 0.5)
            appendHandle(id: "dia_px", kind: .diameter, localOffset: SIMD3( r,  0, 0))
            appendHandle(id: "dia_nx", kind: .diameter, localOffset: SIMD3(-r,  0, 0))
            appendHandle(id: "dia_py", kind: .diameter, localOffset: SIMD3( 0,  r, 0))
            appendHandle(id: "dia_ny", kind: .diameter, localOffset: SIMD3( 0, -r, 0))

        case .hex:
            // Hex flats are along ±Y (distance AF/2); vertices are along ±X (distance AF/sqrt(3))
            let halfAF = max(0.25, spec.diameter * 0.5)
            let cornerR = max(0.25, spec.diameter / sqrt(3.0))
            appendHandle(id: "hex_py", kind: .diameter, localOffset: SIMD3(0,  halfAF, 0))
            appendHandle(id: "hex_ny", kind: .diameter, localOffset: SIMD3(0, -halfAF, 0))
            appendHandle(id: "hex_px", kind: .diameter, localOffset: SIMD3( cornerR, 0, 0))
            appendHandle(id: "hex_nx", kind: .diameter, localOffset: SIMD3(-cornerR, 0, 0))

        case .square:
            let hw = max(0.25, spec.diameter * 0.5)
            let hl = max(0.25, spec.secondarySize * 0.5)
            // 4 edge dots (Width along ±X, Length along ±Y)
            appendHandle(id: "w_px", kind: .width,  localOffset: SIMD3( hw,  0, 0))
            appendHandle(id: "w_nx", kind: .width,  localOffset: SIMD3(-hw,  0, 0))
            appendHandle(id: "l_py", kind: .length, localOffset: SIMD3( 0,  hl, 0))
            appendHandle(id: "l_ny", kind: .length, localOffset: SIMD3( 0, -hl, 0))
            // 4 corner dots (proportional scale)
            appendHandle(id: "c_pp", kind: .uniformScale, localOffset: SIMD3( hw,  hl, 0))
            appendHandle(id: "c_pn", kind: .uniformScale, localOffset: SIMD3( hw, -hl, 0))
            appendHandle(id: "c_np", kind: .uniformScale, localOffset: SIMD3(-hw,  hl, 0))
            appendHandle(id: "c_nn", kind: .uniformScale, localOffset: SIMD3(-hw, -hl, 0))

        case .slot:
            // In ezy_manifold_slot_prism: length is along ±X, width is along ±Y
            let halfLen = max(0.25, max(spec.diameter, spec.secondarySize) * 0.5)
            let halfWid = max(0.25, spec.diameter * 0.5)
            appendHandle(id: "slot_len_px", kind: .length, localOffset: SIMD3( halfLen, 0, 0))
            appendHandle(id: "slot_len_nx", kind: .length, localOffset: SIMD3(-halfLen, 0, 0))
            appendHandle(id: "slot_wid_py", kind: .width,  localOffset: SIMD3(0,  halfWid, 0))
            appendHandle(id: "slot_wid_ny", kind: .width,  localOffset: SIMD3(0, -halfWid, 0))
        }

        // Blind hole floor dot along -Z in hole frame so the user can drag depth live too!
        if !spec.isThrough {
            let d = max(0.4, spec.depth)
            appendHandle(id: "depth", kind: .depth, localOffset: SIMD3(0, 0, -d))
        }

        return out
    }

    /// Computes an updated `HoleSpec` and concise live readout string from a Control-resize drag delta.
    public static func resizedHole(
        from initialHole: HoleSpec,
        handle: HoleResizeHandle,
        deltaMM: Double,
        snapStepMM: Double = 0.5
    ) -> (hole: HoleSpec, readout: String) {
        var updated = initialHole
        let step = max(0.05, snapStepMM)
        func snapVal(_ v: Double) -> Double {
            (v / step).rounded() * step
        }

        let newRadiusWorld = max(0.25, handle.initialRadiusMM + deltaMM)
        let ratio = newRadiusWorld / max(0.05, handle.initialRadiusMM)

        switch handle.kind {
        case .diameter:
            let newDia = max(0.5, snapVal(initialHole.diameter * ratio))
            updated.diameter = newDia
            if updated.counterboreEnabled && updated.counterboreDiameter <= newDia + 0.6 {
                updated.counterboreDiameter = newDia + 3.0
            }
            let prefix = updated.shape == .hex ? "Hex AF" : "Ø"
            return (updated, String(format: "%@ %.1f mm", prefix, newDia))

        case .width:
            let newWidth = max(0.5, snapVal(initialHole.diameter * ratio))
            updated.diameter = newWidth
            if updated.shape == .slot && updated.secondarySize < newWidth {
                updated.secondarySize = newWidth
            }
            if updated.counterboreEnabled && updated.counterboreDiameter <= newWidth + 0.6 {
                updated.counterboreDiameter = newWidth + 3.0
            }
            return (updated, String(format: "Width %.1f mm (%.1f × %.1f)", newWidth, updated.diameter, updated.secondarySize))

        case .length:
            let baseLen = updated.shape == .slot
                ? max(initialHole.diameter, initialHole.secondarySize)
                : initialHole.secondarySize
            let minLen = updated.shape == .slot ? updated.diameter : 0.5
            let newLen = max(minLen, snapVal(baseLen * ratio))
            updated.secondarySize = newLen
            return (updated, String(format: "Length %.1f mm (%.1f × %.1f)", newLen, updated.diameter, updated.secondarySize))

        case .uniformScale:
            let newW = max(0.5, snapVal(initialHole.diameter * ratio))
            let actualRatio = newW / max(0.1, initialHole.diameter)
            let newL = max(0.5, snapVal(initialHole.secondarySize * actualRatio))
            updated.diameter = newW
            updated.secondarySize = newL
            return (updated, String(format: "%.1f × %.1f mm", newW, newL))

        case .depth:
            let newDepth = max(0.4, snapVal(initialHole.depth * ratio))
            updated.depth = newDepth
            return (updated, String(format: "Depth %.1f mm", newDepth))
        }
    }
}
