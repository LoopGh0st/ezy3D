import Foundation
import simd

public struct EvaluatedHolePreview: Sendable {
    public var holeID: UUID
    public var ownerPartID: UUID
    public var spec: HoleSpec
    public var worldEntryPoint: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
    public var hostLocalToWorld: simd_double4x4
    public var cutterSolid: ManifoldSolid
    public var renderMesh: RenderMesh
    public var boundingBox: BoundingBox3D
    public var edgeGuides: HoleEdgeGuides?
}

public struct EvaluatedCutterPreview: Sendable {
    public var cutterNodeID: UUID
    public var ownerPartID: UUID
    public var name: String
    public var renderMesh: RenderMesh
    public var boundingBox: BoundingBox3D
}

public struct EvaluatedHingeAxis: Sendable {
    public var hingeID: UUID
    public var groupID: UUID
    public var ownerPartID: UUID
    public var spec: HingeAttachment
    public var worldStart: SIMD3<Double>
    public var worldEnd: SIMD3<Double>
    public var worldCenter: SIMD3<Double>
    public var worldAxisDir: SIMD3<Double>
}

public struct EvaluatedSlideAxis: Sendable {
    public var slideID: UUID
    public var groupID: UUID
    public var ownerPartID: UUID
    public var spec: SlideAttachment
    public var worldStart: SIMD3<Double>
    public var worldEnd: SIMD3<Double>
    public var worldOrigin: SIMD3<Double>
    public var worldSlideDir: SIMD3<Double>
}

public struct EvaluatedPart: Sendable {
    public var partID: UUID
    public var node: PartNode
    public var solid: ManifoldSolid
    public var renderMesh: RenderMesh
    public var boundingBox: BoundingBox3D
    /// Host object's local bounding box (before hole cutouts) for exact edge-to-edge hole guides.
    public var hostLocalBoundingBox: BoundingBox3D
    public var volumeMM3: Double
    public var isWatertight: Bool
    public var holePreviews: [EvaluatedHolePreview]
    public var cutterPreviews: [EvaluatedCutterPreview]
    public var hingeAxes: [EvaluatedHingeAxis]
    public var slideAxes: [EvaluatedSlideAxis]
}

public struct SceneRaycastHit: Sendable {
    public var topLevelPartID: UUID
    public var distance: Double
    public var worldPoint: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
}

public final class GeometryEvaluator {
    private struct CacheEntry {
        var node: PartNode
        var evaluated: EvaluatedPart
    }

    private var cache: [UUID: CacheEntry] = [:]

    public init() {}

    public func clearCache() {
        cache.removeAll()
    }

    public func evaluate(document: DesignDocument) -> [EvaluatedPart] {
        var results: [EvaluatedPart] = []
        results.reserveCapacity(document.parts.count)
        let activeIDs = Set(document.parts.map(\.id))
        cache = cache.filter { activeIDs.contains($0.key) }

        for part in document.parts {
            guard part.isVisible else { continue }
            results.append(evaluateTopLevel(part: part))
        }
        return results
    }

    public func evaluateTopLevel(part: PartNode) -> EvaluatedPart {
        if let cached = cache[part.id], cached.node == part {
            return cached.evaluated
        }

        var holePreviews: [EvaluatedHolePreview] = []
        var cutterPreviews: [EvaluatedCutterPreview] = []
        var hingeAxes: [EvaluatedHingeAxis] = []
        var slideAxes: [EvaluatedSlideAxis] = []
        var topLevelHostLocalBBox: BoundingBox3D = .zero
        let worldSolid = evaluateNode(
            part,
            parentWorldMatrix: .identity,
            isRoot: true,
            rootHostLocalBBox: &topLevelHostLocalBBox,
            holePreviews: &holePreviews,
            cutterPreviews: &cutterPreviews,
            hingeAxes: &hingeAxes,
            slideAxes: &slideAxes
        )

        let renderMesh = worldSolid.extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 28.0)
        let evaluated = EvaluatedPart(
            partID: part.id,
            node: part,
            solid: worldSolid,
            renderMesh: renderMesh,
            boundingBox: worldSolid.boundingBox,
            hostLocalBoundingBox: topLevelHostLocalBBox,
            volumeMM3: worldSolid.volume,
            isWatertight: worldSolid.isValid,
            holePreviews: holePreviews,
            cutterPreviews: cutterPreviews,
            hingeAxes: hingeAxes,
            slideAxes: slideAxes
        )

        cache[part.id] = CacheEntry(node: part, evaluated: evaluated)
        return evaluated
    }

    /// Builds a live ghost preview mesh for the Hole Tool while hovering over a face.
    public func buildHoverHolePreview(
        spec: HoleSpec,
        hostPart: EvaluatedPart
    ) -> RenderMesh {
        let localBBox = hostPart.hostLocalBoundingBox.isEmpty ? computeLocalBBox(for: hostPart) : hostPart.hostLocalBoundingBox
        let localSolid = buildHoleSolid(spec: spec, hostLocalBBox: localBBox)
        let worldSolid = localSolid.transformed(by: hostPart.node.transform.matrix)
        return worldSolid.extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 28.0)
    }

    private func computeLocalBBox(for evaluated: EvaluatedPart) -> BoundingBox3D {
        let inv = evaluated.node.transform.inverseMatrix
        let b = evaluated.boundingBox
        let corners = [
            SIMD3<Double>(b.min.x, b.min.y, b.min.z),
            SIMD3<Double>(b.max.x, b.min.y, b.min.z),
            SIMD3<Double>(b.min.x, b.max.y, b.min.z),
            SIMD3<Double>(b.max.x, b.max.y, b.min.z),
            SIMD3<Double>(b.min.x, b.min.y, b.max.z),
            SIMD3<Double>(b.max.x, b.min.y, b.max.z),
            SIMD3<Double>(b.min.x, b.max.y, b.max.z),
            SIMD3<Double>(b.max.x, b.max.y, b.max.z)
        ].map { inv.transformPoint($0) }

        var mn = corners[0]
        var mx = corners[0]
        for c in corners.dropFirst() {
            mn = SIMD3<Double>(min(mn.x, c.x), min(mn.y, c.y), min(mn.z, c.z))
            mx = SIMD3<Double>(max(mx.x, c.x), max(mx.y, c.y), max(mx.z, c.z))
        }
        return BoundingBox3D(min: mn, max: mx)
    }

    private func evaluateNode(
        _ node: PartNode,
        parentWorldMatrix: simd_double4x4,
        isRoot: Bool = false,
        rootHostLocalBBox: inout BoundingBox3D,
        holePreviews: inout [EvaluatedHolePreview],
        cutterPreviews: inout [EvaluatedCutterPreview],
        hingeAxes: inout [EvaluatedHingeAxis],
        slideAxes: inout [EvaluatedSlideAxis]
    ) -> ManifoldSolid {
        let localToWorld = parentWorldMatrix * node.transform.matrix

        // 1. Evaluate base geometry in node-local space
        var localSolid: ManifoldSolid
        switch node.content {
        case .primitive(let spec):
            localSolid = buildPrimitiveSolid(spec)

        case .importedMesh(let meshData):
            localSolid = ManifoldSolid.fromMesh(positions: meshData.positions, indices: meshData.indices)

        case .text3D(let spec):
            localSolid = Text3DBuilder.buildStandaloneSolid(spec: spec)

        case .svg3D(let spec):
            localSolid = SVGImporter.buildSolid(spec: spec)

        case .gear(let spec):
            localSolid = GearBuilder.buildSolid(spec: spec)

        case .mirror(let base, let axis):
            var unusedBBox = BoundingBox3D.zero
            var baseHoles: [EvaluatedHolePreview] = []
            var baseCutters: [EvaluatedCutterPreview] = []
            var baseHinges: [EvaluatedHingeAxis] = []
            var baseSlides: [EvaluatedSlideAxis] = []
            let baseWorld = evaluateNode(
                base,
                parentWorldMatrix: localToWorld,
                isRoot: false,
                rootHostLocalBBox: &unusedBBox,
                holePreviews: &baseHoles,
                cutterPreviews: &baseCutters,
                hingeAxes: &baseHinges,
                slideAxes: &baseSlides
            )
            let baseLocal = baseWorld.transformed(by: localToWorld.inverse)
            let box = baseLocal.boundingBox
            if box.isEmpty {
                localSolid = baseLocal
            } else {
                let c = box.center
                localSolid = baseLocal
                    .transformed(by: .translation(-c))
                    .mirrored(normal: axis.unitVector)
                    .transformed(by: .translation(c))
            }

        case .slice(let base, let planePoint, let planeNormal):
            var unusedBBox = BoundingBox3D.zero
            var baseHoles: [EvaluatedHolePreview] = []
            var baseCutters: [EvaluatedCutterPreview] = []
            var baseHinges: [EvaluatedHingeAxis] = []
            var baseSlides: [EvaluatedSlideAxis] = []
            let baseWorld = evaluateNode(
                base,
                parentWorldMatrix: localToWorld,
                isRoot: false,
                rootHostLocalBBox: &unusedBBox,
                holePreviews: &baseHoles,
                cutterPreviews: &baseCutters,
                hingeAxes: &baseHinges,
                slideAxes: &baseSlides
            )
            let inv = localToWorld.inverse
            let baseLocal = baseWorld.transformed(by: inv)
            localSolid = baseLocal.trimmedByPlane(point: planePoint, normal: planeNormal)

            let unitN = simd_length(planeNormal) > 1e-8 ? simd_normalize(planeNormal) : SIMD3<Double>(0, 0, 1)
            for hp in baseHoles {
                let localEntry = inv.transformPoint(hp.worldEntryPoint)
                if simd_dot(localEntry - planePoint, unitN) >= -1.0 {
                    holePreviews.append(hp)
                }
            }

        case .boolean(let op, let children):
            let visibleChildren = children.filter(\.isVisible)
            guard !visibleChildren.isEmpty else {
                return .empty()
            }
            var unusedBBox = BoundingBox3D.zero
            switch op {
            case .union:
                let childSolids = visibleChildren.map { child in
                    evaluateNode(
                        child,
                        parentWorldMatrix: localToWorld,
                        isRoot: false,
                        rootHostLocalBBox: &unusedBBox,
                        holePreviews: &holePreviews,
                        cutterPreviews: &cutterPreviews,
                        hingeAxes: &hingeAxes,
                        slideAxes: &slideAxes
                    )
                }
                let worldUnion = ManifoldSolid.unionBatch(childSolids)
                localSolid = worldUnion.transformed(by: localToWorld.inverse)

            case .subtract:
                let baseChild = visibleChildren[0]
                let baseWorld = evaluateNode(
                    baseChild,
                    parentWorldMatrix: localToWorld,
                    isRoot: false,
                    rootHostLocalBBox: &unusedBBox,
                    holePreviews: &holePreviews,
                    cutterPreviews: &cutterPreviews,
                    hingeAxes: &hingeAxes,
                    slideAxes: &slideAxes
                )
                var cutterWorlds: [ManifoldSolid] = []
                for cutter in visibleChildren.dropFirst() {
                    let cutterWorld = evaluateNode(
                        cutter,
                        parentWorldMatrix: localToWorld,
                        isRoot: false,
                        rootHostLocalBBox: &unusedBBox,
                        holePreviews: &holePreviews,
                        cutterPreviews: &cutterPreviews,
                        hingeAxes: &hingeAxes,
                        slideAxes: &slideAxes
                    )
                    if !cutterWorld.isEmpty {
                        cutterWorlds.append(cutterWorld)
                        cutterPreviews.append(
                            EvaluatedCutterPreview(
                                cutterNodeID: cutter.id,
                                ownerPartID: node.id,
                                name: cutter.name,
                                renderMesh: cutterWorld.extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 28.0),
                                boundingBox: cutterWorld.boundingBox
                            )
                        )
                    }
                }
                let resultWorld: ManifoldSolid
                if cutterWorlds.isEmpty {
                    resultWorld = baseWorld
                } else {
                    let combinedCutters = ManifoldSolid.unionBatch(cutterWorlds)
                    resultWorld = baseWorld.subtracting(combinedCutters)
                }
                localSolid = resultWorld.transformed(by: localToWorld.inverse)

            case .intersect:
                var accWorld = evaluateNode(
                    visibleChildren[0],
                    parentWorldMatrix: localToWorld,
                    isRoot: false,
                    rootHostLocalBBox: &unusedBBox,
                    holePreviews: &holePreviews,
                    cutterPreviews: &cutterPreviews,
                    hingeAxes: &hingeAxes,
                    slideAxes: &slideAxes
                )
                for nextChild in visibleChildren.dropFirst() {
                    guard !accWorld.isEmpty else { break }
                    let nextWorld = evaluateNode(
                        nextChild,
                        parentWorldMatrix: localToWorld,
                        isRoot: false,
                        rootHostLocalBBox: &unusedBBox,
                        holePreviews: &holePreviews,
                        cutterPreviews: &cutterPreviews,
                        hingeAxes: &hingeAxes,
                        slideAxes: &slideAxes
                    )
                    if !nextWorld.isEmpty {
                        accWorld = accWorld.intersecting(nextWorld)
                    }
                }
                localSolid = accWorld.transformed(by: localToWorld.inverse)
            }
        }

        // 1a0. Apply non-destructive Morpho organic deformations & 3D clay sculpt strokes
        // Applied BEFORE bevel, shell, holes, honeycombs & texts so functional enclosures & screw holes work cleanly on morphed shapes!
        if let morphoSpec = node.morpho, !morphoSpec.isIdentity, !localSolid.isEmpty {
            localSolid = MorphoBuilder.apply(morphoSpec, to: localSolid)
        }

        if isRoot {
            rootHostLocalBBox = localSolid.boundingBox
        }

        // 1a. Apply non-destructive 45° Edge Chamfer / Bevel (top & bottom perimeters)
        if let bevelSpec = node.bevel, !localSolid.isEmpty {
            localSolid = ShellBevelOperations.applyBevel(bevelSpec, to: localSolid)
        }

        // 1b. Apply non-destructive Screwify helical thread engraving if enabled on this node
        if let threadSpec = node.thread, !localSolid.isEmpty {
            localSolid = applyExternalThread(to: localSolid, spec: threadSpec)
        }

        // 1c. Apply non-destructive Hollow / Shell enclosure modifier (before holes, honeycombs, texts & hinges!)
        if let shellSpec = node.shell, !localSolid.isEmpty {
            localSolid = ShellBevelOperations.applyShell(shellSpec, to: localSolid)
        }

        // 2. Subtract first-class editable holes attached directly to this node (in local space)
        if !node.holes.isEmpty && !localSolid.isEmpty {
            let localBBox = localSolid.boundingBox
            var localHoleSolids: [ManifoldSolid] = []
            localHoleSolids.reserveCapacity(node.holes.count)

            for hole in node.holes {
                let holeLocal = buildHoleSolid(spec: hole, hostLocalBBox: localBBox)
                if !holeLocal.isEmpty {
                    localHoleSolids.append(holeLocal)

                    let holeWorld = holeLocal.transformed(by: localToWorld)
                    let entryWorld = localToWorld.transformPoint(hole.surfacePoint)
                    let normalWorld = localToWorld.transformDirection(hole.surfaceNormal)
                    let guides = HoleEdgeGuideCalculator.compute(
                        hole: hole,
                        holeID: hole.id,
                        hostPartID: node.id,
                        hostLocalBBox: localBBox,
                        hostLocalToWorld: localToWorld
                    )
                    holePreviews.append(
                        EvaluatedHolePreview(
                            holeID: hole.id,
                            ownerPartID: node.id,
                            spec: hole,
                            worldEntryPoint: entryWorld,
                            worldNormal: normalWorld,
                            hostLocalToWorld: localToWorld,
                            cutterSolid: holeWorld,
                            renderMesh: holeWorld.extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 28.0),
                            boundingBox: holeWorld.boundingBox,
                            edgeGuides: guides
                        )
                    )
                }
            }

            if !localHoleSolids.isEmpty {
                let combinedHoles = ManifoldSolid.unionBatch(localHoleSolids)
                localSolid = localSolid.subtracting(combinedHoles)
            }
        }

        // 2a. Apply non-destructive Honeycomb plastic-saver cutouts (after holes so every screw hole keeps a solid protective ring!)
        if !node.honeycombs.isEmpty && !localSolid.isEmpty {
            for hc in node.honeycombs {
                localSolid = HoneycombBuilder.apply(attachment: hc, to: localSolid)
            }
        }

        // 2a2. Apply non-destructive 3D embossed / engraved / cut-through text stamps on faces
        if !node.texts.isEmpty && !localSolid.isEmpty {
            for stamp in node.texts {
                localSolid = Text3DBuilder.apply(attachment: stamp, to: localSolid)
            }
        }

        // 2a3. Apply non-destructive Sweet Teeth strips (Zip-Tie Ratchet, Gear Rack, Grip, Square) on faces
        if !node.sweetTeeth.isEmpty && !localSolid.isEmpty {
            for teeth in node.sweetTeeth {
                localSolid = SweetTeethBuilder.apply(attachment: teeth, to: localSolid)
            }
        }

        // 2b. Union non-destructive barrel hinges attached to this node
        if !node.hinges.isEmpty && !localSolid.isEmpty {
            for hinge in node.hinges {
                localSolid = HingeGeometryBuilder.apply(attachment: hinge, to: localSolid)
                let worldCenter = localToWorld.transformPoint(hinge.axisCenter)
                let worldDir = localToWorld.transformDirection(hinge.axisDirection)
                let halfL = hinge.length * 0.5 + 3.0
                hingeAxes.append(
                    EvaluatedHingeAxis(
                        hingeID: hinge.id,
                        groupID: hinge.groupID,
                        ownerPartID: node.id,
                        spec: hinge,
                        worldStart: worldCenter - worldDir * halfL,
                        worldEnd: worldCenter + worldDir * halfL,
                        worldCenter: worldCenter,
                        worldAxisDir: worldDir
                    )
                )
            }
        }

        // 2c. Apply non-destructive interlocking Dovetail / T-Slot slides (union rail or subtract groove)
        if !node.slides.isEmpty && !localSolid.isEmpty {
            for slide in node.slides {
                localSolid = SlideGeometryBuilder.apply(attachment: slide, to: localSolid)
                let worldOrigin = localToWorld.transformPoint(slide.origin)
                let worldDir = localToWorld.transformDirection(slide.slideDirection)
                let halfL = slide.length * 0.5 + 3.0
                slideAxes.append(
                    EvaluatedSlideAxis(
                        slideID: slide.id,
                        groupID: slide.groupID,
                        ownerPartID: node.id,
                        spec: slide,
                        worldStart: worldOrigin - worldDir * halfL,
                        worldEnd: worldOrigin + worldDir * halfL,
                        worldOrigin: worldOrigin,
                        worldSlideDir: worldDir
                    )
                )
            }
        }

        // 3. Transform into world space
        return localSolid.transformed(by: localToWorld)
    }

    public func buildPrimitiveSolid(_ spec: PrimitiveSpec) -> ManifoldSolid {
        switch spec.kind {
        case .box:
            return ManifoldSolid.box(width: spec.width, depth: spec.depth, height: spec.height)
        case .roundedBox:
            return ManifoldSolid.roundedBox(
                width: spec.width,
                depth: spec.depth,
                height: spec.height,
                cornerRadius: spec.cornerRadius,
                cornerSegments: 10
            )
        case .cylinder:
            return ManifoldSolid.cylinder(
                bottomDiameter: spec.diameter,
                topDiameter: spec.diameter,
                height: spec.height,
                segments: spec.segments
            )
        case .sphere:
            return ManifoldSolid.sphere(diameter: spec.diameter, segments: spec.segments)
        case .cone:
            return ManifoldSolid.cylinder(
                bottomDiameter: spec.diameter,
                topDiameter: spec.topDiameter,
                height: spec.height,
                segments: spec.segments
            )
        case .hexPrism:
            return ManifoldSolid.hexPrism(acrossFlats: spec.diameter, height: spec.height)
        case .tube:
            return ManifoldSolid.tube(
                outerDiameter: spec.diameter,
                innerDiameter: spec.innerDiameter,
                height: spec.height,
                segments: spec.segments
            )
        case .wedge:
            return ManifoldSolid.wedge(width: spec.width, depth: spec.depth, height: spec.height)
        }
    }

    /// Builds a watertight cutter solid for a hole in host-local coordinates.
    public func buildHoleSolid(spec: HoleSpec, hostLocalBBox: BoundingBox3D) -> ManifoldSolid {
        let n = simd_length(spec.surfaceNormal) > 1e-6 ? simd_normalize(spec.surfaceNormal) : SIMD3<Double>(0, 0, 1)
        let diag = max(10.0, simd_length(hostLocalBBox.size))
        let overshoot: Double = 1.5

        let shaftLength: Double
        let shaftCenterOffsetAlongNormal: Double

        if spec.isThrough {
            // Span well past the entire object in both directions centered on the host mid-plane along the hole axis
            // so through-holes remain clean on resize AND phase-locked at the host mid-plane for threaded bolts!
            shaftLength = diag * 2.0 + 4.0
            let hostMidProj = simd_dot(hostLocalBBox.center - spec.surfacePoint, n)
            shaftCenterOffsetAlongNormal = hostMidProj
        } else {
            let cutDepth = max(0.2, spec.depth)
            shaftLength = cutDepth + overshoot
            // Top of cutter sits at +overshoot along normal, bottom sits at -cutDepth
            shaftCenterOffsetAlongNormal = (overshoot - cutDepth) * 0.5
        }

        let shaft: ManifoldSolid
        if spec.shape == .circle && spec.isThreaded {
            // Internal female thread cutter: +0.3mm diametral print clearance & matching 0.36*pitch depth
            // Supports ISO metric pitches down to 0.5mm (M4=0.7, M5=0.8, M6=1.0, M8=1.25, M10=1.5, M12=1.75)
            let pitch = max(0.5, spec.threadPitch)
            let depth = min(spec.diameter * 0.20, max(0.18, ((pitch * 0.36) * 20.0).rounded() / 20.0))
            shaft = ManifoldSolid.threadedCylinder(
                majorDiameter: max(1.2, spec.diameter + 0.3),
                pitch: pitch,
                threadDepth: depth,
                height: shaftLength,
                segmentsPerTurn: 44,
                leftHanded: spec.threadLeftHanded,
                leadInChamfer: false
            )
        } else {
            shaft = buildHoleProfilePrism(shape: spec.shape, diameter: spec.diameter, secondarySize: spec.secondarySize, height: shaftLength)
        }
        let twist = simd_double4x4.rotationZ(spec.rotationDeg * .pi / 180.0)
        // Phase compensation for internal threaded holes:
        // 1) For blind holes, compensate +overshoot/2 center shift
        // 2) For linked multi-object holes, compensate `threadPhaseOffsetMM` relative to the group's shared mid-plane
        //    so threads across multiple stacked objects form ONE continuous unbroken screw helix!
        let phaseCompDeg: Double
        if spec.shape == .circle && spec.isThreaded {
            let blindDelta = spec.isThrough ? 0.0 : (overshoot * 0.5)
            let totalOffsetMM = blindDelta + spec.threadPhaseOffsetMM
            let deg = 360.0 * (totalOffsetMM / max(0.5, spec.threadPitch))
            phaseCompDeg = spec.threadLeftHanded ? -deg : deg
        } else {
            phaseCompDeg = 0.0
        }
        let phaseComp = simd_double4x4.rotationZ(phaseCompDeg * .pi / 180.0)
        let align = simd_double4x4.aligningPositiveZ(to: n)

        let shaftCenter = spec.surfacePoint + n * shaftCenterOffsetAlongNormal
        var cutter = shaft.transformed(by: simd_double4x4.translation(shaftCenter) * align * twist * phaseComp)

        if spec.counterboreEnabled {
            let cbDepth = max(0.2, spec.counterboreDepth)
            let cbDia = max(spec.diameter + 0.4, spec.counterboreDiameter)
            let cbHeight = cbDepth + overshoot
            let cbCenterOffset = (overshoot - cbDepth) * 0.5
            let cbCylinder = ManifoldSolid.cylinder(
                bottomDiameter: cbDia,
                topDiameter: cbDia,
                height: cbHeight,
                segments: 48
            )
            let cbCenter = spec.surfacePoint + n * cbCenterOffset
            let cbWorld = cbCylinder.transformed(by: simd_double4x4.translation(cbCenter) * align)
            cutter = cutter.union(cbWorld)
        }

        return cutter
    }

    private func applyExternalThread(to solid: ManifoldSolid, spec: ThreadSpec) -> ManifoldSolid {
        let bbox = solid.boundingBox
        guard !bbox.isEmpty else { return solid }

        let size = bbox.size
        let center = bbox.center
        let totalH = max(1.0, size.z)
        let majorDia = max(1.5, max(size.x, size.y))
        let pitch = max(0.5, spec.pitch)
        let depth = min(majorDia * 0.22, min(spec.depth, pitch * 0.42))
        let coverage = min(1.0, max(0.2, spec.coverageFraction))

        switch spec.region {
        case .full:
            let threadCyl = ManifoldSolid.threadedCylinder(
                majorDiameter: majorDia,
                pitch: pitch,
                threadDepth: depth,
                height: totalH + 0.04,
                segmentsPerTurn: 44,
                leftHanded: spec.leftHanded,
                leadInChamfer: spec.leadInChamfer
            )
            let positioned = threadCyl.transformed(by: .translation(center))
            return solid.intersecting(positioned)

        case .bottom:
            let threadH = max(pitch, totalH * coverage)
            let smoothH = max(0.5, totalH - threadH)
            let threadCyl = ManifoldSolid.threadedCylinder(
                majorDiameter: majorDia,
                pitch: pitch,
                threadDepth: depth,
                height: threadH + 0.04,
                segmentsPerTurn: 44,
                leftHanded: spec.leftHanded,
                leadInChamfer: spec.leadInChamfer
            )
            let threadCenter = SIMD3<Double>(center.x, center.y, bbox.min.z + threadH * 0.5)
            let smoothBox = ManifoldSolid.box(
                width: size.x + 4.0,
                depth: size.y + 4.0,
                height: smoothH + 1.0
            )
            let smoothCenter = SIMD3<Double>(center.x, center.y, bbox.min.z + threadH + smoothH * 0.5 + 0.45)
            let envelope = threadCyl.transformed(by: .translation(threadCenter))
                .union(smoothBox.transformed(by: .translation(smoothCenter)))
            return solid.intersecting(envelope)

        case .top:
            let threadH = max(pitch, totalH * coverage)
            let smoothH = max(0.5, totalH - threadH)
            let threadCyl = ManifoldSolid.threadedCylinder(
                majorDiameter: majorDia,
                pitch: pitch,
                threadDepth: depth,
                height: threadH + 0.04,
                segmentsPerTurn: 44,
                leftHanded: spec.leftHanded,
                leadInChamfer: spec.leadInChamfer
            )
            let threadCenter = SIMD3<Double>(center.x, center.y, bbox.max.z - threadH * 0.5)
            let smoothBox = ManifoldSolid.box(
                width: size.x + 4.0,
                depth: size.y + 4.0,
                height: smoothH + 1.0
            )
            let smoothCenter = SIMD3<Double>(center.x, center.y, bbox.min.z + smoothH * 0.5 - 0.45)
            let envelope = threadCyl.transformed(by: .translation(threadCenter))
                .union(smoothBox.transformed(by: .translation(smoothCenter)))
            return solid.intersecting(envelope)
        }
    }

    private func buildHoleProfilePrism(shape: HoleShape, diameter: Double, secondarySize: Double, height: Double) -> ManifoldSolid {
        let d = max(0.4, diameter)
        let s = max(0.4, secondarySize)
        switch shape {
        case .circle:
            return ManifoldSolid.cylinder(bottomDiameter: d, topDiameter: d, height: height, segments: 48)
        case .square:
            return ManifoldSolid.box(width: d, depth: s, height: height)
        case .slot:
            return ManifoldSolid.slotPrism(width: d, length: max(d, s), height: height, segments: 32)
        case .hex:
            return ManifoldSolid.hexPrism(acrossFlats: d, height: height)
        }
    }

    /// Raycasts against all evaluated parts and returns the closest hit.
    public func raycast(
        origin: SIMD3<Double>,
        direction: SIMD3<Double>,
        parts: [EvaluatedPart]
    ) -> SceneRaycastHit? {
        var best: SceneRaycastHit?
        for part in parts {
            guard !part.solid.isEmpty else { continue }
            if let hit = part.solid.raycast(origin: origin, direction: direction) {
                if best == nil || hit.distance < best!.distance {
                    best = SceneRaycastHit(
                        topLevelPartID: part.partID,
                        distance: hit.distance,
                        worldPoint: hit.point,
                        worldNormal: hit.normal
                    )
                }
            }
        }
        return best
    }

    /// Recursively raycasts the leaf sub-parts inside a merged/boolean `topLevelNode` to identify
    /// the exact child part directly underneath the user's cursor (e.g. for right-click sub-part editing!).
    /// Returns `nil` if `topLevelNode` has no sub-parts or none of its leaf children were hit.
    public func findClickedSubNodeID(
        in topLevelNode: PartNode,
        rayOrigin: SIMD3<Double>,
        rayDirection: SIMD3<Double>
    ) -> UUID? {
        let subs = DocumentOperations.collectSubNodes(in: topLevelNode)
        guard !subs.isEmpty else { return nil }

        var bestHit: (nodeID: UUID, distance: Double)? = nil

        func testLeaf(_ node: PartNode, parentWorldMatrix: simd_double4x4, isCutter: Bool) {
            let localToWorld = parentWorldMatrix * node.transform.matrix
            switch node.content {
            case .boolean(let op, let children):
                for (idx, child) in children.enumerated() {
                    let childCutter = isCutter || (op == .subtract && idx > 0)
                    testLeaf(child, parentWorldMatrix: localToWorld, isCutter: childCutter)
                }
            case .slice(let base, _, _):
                testLeaf(base, parentWorldMatrix: localToWorld, isCutter: isCutter)
            case .mirror(let base, _):
                testLeaf(base, parentWorldMatrix: localToWorld, isCutter: isCutter)
            default:
                guard !isCutter, node.id != topLevelNode.id else { return }
                var dummyBox = BoundingBox3D.zero
                var dummyHoles: [EvaluatedHolePreview] = []
                var dummyCutters: [EvaluatedCutterPreview] = []
                var dummyHinges: [EvaluatedHingeAxis] = []
                var dummySlides: [EvaluatedSlideAxis] = []
                let solid = evaluateNode(
                    node,
                    parentWorldMatrix: parentWorldMatrix,
                    isRoot: false,
                    rootHostLocalBBox: &dummyBox,
                    holePreviews: &dummyHoles,
                    cutterPreviews: &dummyCutters,
                    hingeAxes: &dummyHinges,
                    slideAxes: &dummySlides
                )
                guard !solid.isEmpty else { return }
                if let hit = solid.raycast(origin: rayOrigin, direction: rayDirection) {
                    if bestHit == nil || hit.distance < bestHit!.distance {
                        bestHit = (node.id, hit.distance)
                    }
                }
            }
        }

        testLeaf(topLevelNode, parentWorldMatrix: .identity, isCutter: false)
        return bestHit?.nodeID
    }

    /// Raycasts specifically against editable hole previews (used to click a hole directly in 3D).
    public func raycastHoles(
        origin: SIMD3<Double>,
        direction: SIMD3<Double>,
        parts: [EvaluatedPart]
    ) -> (partID: UUID, holeID: UUID, distance: Double)? {
        var best: (partID: UUID, holeID: UUID, distance: Double)?
        for part in parts {
            for preview in part.holePreviews {
                if let hit = preview.cutterSolid.raycast(origin: origin, direction: direction) {
                    if best == nil || hit.distance < best!.distance {
                        best = (part.partID, preview.holeID, hit.distance)
                    }
                }
            }
        }
        return best
    }
}
