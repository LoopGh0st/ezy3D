import Foundation
import simd

public struct PiercedPartHit: Sendable {
    public var part: EvaluatedPart
    /// Entry point on this part's surface along the shared hole line (world space).
    public var worldEntryPoint: SIMD3<Double>
    /// Signed projection of this part's min/max bounds along the shared hole normal relative to `worldOrigin`.
    public var minProjAlongNormal: Double
    public var maxProjAlongNormal: Double
}

public struct MultiObjectHoleSpan: Sendable {
    public var hits: [PiercedPartHit]
    public var combinedMinProj: Double
    public var combinedMaxProj: Double
    public var worldMidpoint: SIMD3<Double>
    public var worldNormal: SIMD3<Double>

    public var totalThicknessMM: Double {
        max(1.0, combinedMaxProj - combinedMinProj)
    }
}

public enum MultiObjectHoleOperations {
    /// Finds every visible evaluated part pierced by the infinite line/cylinder passing through `worldOrigin`
    /// along `worldNormal` (searching both forward and backward along the axis).
    ///
    /// - Parameters:
    ///   - worldOrigin: Point on the hole centerline in world space.
    ///   - worldNormal: Hole axis direction in world space (normalized internally).
    ///   - evaluatedParts: All currently evaluated visible scene parts.
    ///   - holeDiameter: Optional hole diameter (mm). When > 0, also probes around the hole perimeter if the
    ///     centerline ray misses (e.g. hollow Tubes, parts with an existing smaller coaxial hole, or rim-cutting parts),
    ///     projecting any rim hit back onto the exact centerline so all pierced holes stay 100% coaxial.
    ///   - alwaysIncludePartID: Optional part ID that MUST be included in the span even if its solid already has a
    ///     through-hole cut out along this axis (critical when extending an existing through-hole via "Through All").
    ///   - alwaysIncludeEntryPoint: World entry point used for `alwaysIncludePartID` if raycasting misses its hollow bore.
    public static func findPiercedParts(
        worldOrigin: SIMD3<Double>,
        worldNormal: SIMD3<Double>,
        evaluatedParts: [EvaluatedPart],
        holeDiameter: Double = 0.0,
        alwaysIncludePartID: UUID? = nil,
        alwaysIncludeEntryPoint: SIMD3<Double>? = nil
    ) -> MultiObjectHoleSpan {
        let n = simd_length(worldNormal) > 1e-6 ? simd_normalize(worldNormal) : SIMD3<Double>(0, 0, 1)
        let farOffset: Double = 2000.0
        let probeRadius = max(0.0, holeDiameter * 0.42)
        let aabbMargin = max(0.35, holeDiameter * 0.52)

        // Build orthonormal tangent basis perpendicular to `n` for perimeter fallback probes
        let alignBasis = simd_double4x4.aligningPositiveZ(to: n)
        let tangentU = SIMD3<Double>(alignBasis.columns.0.x, alignBasis.columns.0.y, alignBasis.columns.0.z)
        let tangentV = SIMD3<Double>(alignBasis.columns.1.x, alignBasis.columns.1.y, alignBasis.columns.1.z)

        var hits: [PiercedPartHit] = []
        var globalMin = Double.infinity
        var globalMax = -Double.infinity

        for part in evaluatedParts {
            guard !part.solid.isEmpty else { continue }
            let isForced = (alwaysIncludePartID == part.partID)

            // Fast AABB-vs-infinite-cylinder reject unless this part is explicitly forced
            if !isForced && !infiniteLineIntersectsExpandedAABB(
                origin: worldOrigin,
                axis: n,
                box: part.boundingBox,
                expandMargin: aabbMargin
            ) {
                continue
            }

            // 1. Primary centerline raycast (both +n -> -n and -n -> +n)
            var axialEntry = raycastPartAlongAxis(
                part: part,
                rayOriginPoint: worldOrigin,
                axisOrigin: worldOrigin,
                axis: n,
                farOffset: farOffset
            )

            // 2. Rim / perimeter fallback probes (handles hollow Tubes, parts with existing coaxial holes,
            //    and exact diagonal/edge grazing on horizontal/vertical faces!)
            if axialEntry == nil {
                let sampleRadii: [Double] = probeRadius > 0.25 ? [0.15, probeRadius] : [0.15]
                outerProbe: for r in sampleRadii {
                    let count = (r > 0.25) ? 8 : 4
                    for k in 0..<count {
                        let angle = (Double(k) / Double(count)) * (2.0 * .pi) + 0.19
                        let offset = tangentU * (cos(angle) * r) + tangentV * (sin(angle) * r)
                        if let entry = raycastPartAlongAxis(
                            part: part,
                            rayOriginPoint: worldOrigin + offset,
                            axisOrigin: worldOrigin,
                            axis: n,
                            farOffset: farOffset
                        ) {
                            axialEntry = entry
                            break outerProbe
                        }
                    }
                }
            }

            // 3. Guaranteed inclusion for the source part when extending an existing through-hole
            if axialEntry == nil && isForced {
                if let fallback = alwaysIncludeEntryPoint {
                    let proj = simd_dot(fallback - worldOrigin, n)
                    axialEntry = worldOrigin + n * proj
                } else {
                    let (_, pMax) = projectedMinMax(of: part.boundingBox, relativeTo: worldOrigin, along: n)
                    axialEntry = worldOrigin + n * pMax
                }
            }

            guard let entry = axialEntry else { continue }

            let (pMin, pMax) = projectedMinMax(of: part.boundingBox, relativeTo: worldOrigin, along: n)
            globalMin = min(globalMin, pMin)
            globalMax = max(globalMax, pMax)

            hits.append(PiercedPartHit(
                part: part,
                worldEntryPoint: entry,
                minProjAlongNormal: pMin,
                maxProjAlongNormal: pMax
            ))
        }

        if hits.isEmpty {
            return MultiObjectHoleSpan(
                hits: [],
                combinedMinProj: 0,
                combinedMaxProj: 0,
                worldMidpoint: worldOrigin,
                worldNormal: n
            )
        }

        // Order top-to-bottom along +n (highest projection first = entry surface part)
        hits.sort { $0.maxProjAlongNormal > $1.maxProjAlongNormal }
        let midProj = (globalMin + globalMax) * 0.5
        let midPoint = worldOrigin + n * midProj

        return MultiObjectHoleSpan(
            hits: hits,
            combinedMinProj: globalMin,
            combinedMaxProj: globalMax,
            worldMidpoint: midPoint,
            worldNormal: n
        )
    }

    /// Resolves a crisp, aligned hole axis & entry point for hovering on any flat or curved surface.
    ///
    /// - Snaps curved side walls (Cylinder, Tube, Sphere, Cone, Rounded Box fillets) to exact cardinal axes
    ///   when close to a cardinal axis (so horizontal holes never skew diagonally off-axis).
    /// - When `throughAllObjects == true` and `!freeMove`, if the raw normal on a curved/angled side wall
    ///   (such as a Cylinder, Tube, or Hex Prism) only pierces 1 object while the nearest horizontal cardinal
    ///   axis (`±X` / `±Y`, within ~38°) pierces 2+ objects, automatically snaps straight through all aligned
    ///   horizontal objects!
    public static func resolveSnappedWorldAxisAndPoint(
        rawWorldPoint: SIMD3<Double>,
        rawWorldNormal: SIMD3<Double>,
        snappedWorldPoint: SIMD3<Double>,
        snappedToCenter: Bool,
        targetPart: EvaluatedPart,
        evaluatedParts: [EvaluatedPart],
        holeDiameter: Double,
        throughAllObjects: Bool,
        freeMove: Bool
    ) -> (worldPoint: SIMD3<Double>, worldNormal: SIMD3<Double>, span: MultiObjectHoleSpan?) {
        let rawN = simd_length(rawWorldNormal) > 1e-6 ? simd_normalize(rawWorldNormal) : SIMD3<Double>(0, 0, 1)
        var resolvedNormal = rawN
        var resolvedPoint = snappedWorldPoint

        let isCurvedSurface = isHitOnCurvedSide(
            worldNormal: rawN,
            part: targetPart
        )

        // 1. On curved surfaces (or whenever magnetically snapped to a cardinal face center),
        //    snap near-cardinal normals cleanly to exact ±X / ±Y / ±Z and re-project onto the outer wall!
        if !freeMove {
            let cardinals: [SIMD3<Double>] = [
                SIMD3(1, 0, 0), SIMD3(-1, 0, 0),
                SIMD3(0, 1, 0), SIMD3(0, -1, 0),
                SIMD3(0, 0, 1), SIMD3(0, 0, -1)
            ]
            var bestCard = rawN
            var bestDot = -2.0
            for c in cardinals {
                let d = simd_dot(rawN, c)
                if d > bestDot {
                    bestDot = d
                    bestCard = c
                }
            }

            if (isCurvedSurface && bestDot > 0.92) || (snappedToCenter && bestDot > 0.92 && bestDot < 0.9999) {
                resolvedNormal = bestCard
                if let projected = projectPointOntoPartSurface(
                    point: resolvedPoint,
                    alongOutwardNormal: bestCard,
                    part: targetPart
                ) {
                    resolvedPoint = projected
                }
            }
        }

        guard throughAllObjects else {
            return (resolvedPoint, resolvedNormal, nil)
        }

        let initialSpan = findPiercedParts(
            worldOrigin: resolvedPoint,
            worldNormal: resolvedNormal,
            evaluatedParts: evaluatedParts,
            holeDiameter: holeDiameter,
            alwaysIncludePartID: targetPart.partID,
            alwaysIncludeEntryPoint: resolvedPoint
        )

        if initialSpan.hits.count >= 2 || freeMove {
            return (resolvedPoint, resolvedNormal, initialSpan)
        }

        // 2. Multi-object horizontal aim assist: on curved/faceted vertical sides (Cylinders, Tubes,
        //    Hex Prisms, Spheres, Cones, Rounded Box corners), if a nearby horizontal cardinal axis
        //    (±X or ±Y within ~38° of the hit face normal) cleanly pierces 2+ objects, lock straight onto it!
        if abs(rawN.z) < 0.65 {
            let horizCardinals: [SIMD3<Double>] = [
                SIMD3(1, 0, 0), SIMD3(-1, 0, 0),
                SIMD3(0, 1, 0), SIMD3(0, -1, 0)
            ]
            var bestCandidate: (normal: SIMD3<Double>, point: SIMD3<Double>, span: MultiObjectHoleSpan, dotVal: Double)?

            for c in horizCardinals {
                let d = simd_dot(rawN, c)
                // Only consider axes facing roughly the same way as the clicked side wall (<= ~38°)
                guard d > 0.78 else { continue }
                let candidatePt = projectPointOntoPartSurface(
                    point: resolvedPoint,
                    alongOutwardNormal: c,
                    part: targetPart
                ) ?? resolvedPoint
                let candidateSpan = findPiercedParts(
                    worldOrigin: candidatePt,
                    worldNormal: c,
                    evaluatedParts: evaluatedParts,
                    holeDiameter: holeDiameter,
                    alwaysIncludePartID: targetPart.partID,
                    alwaysIncludeEntryPoint: candidatePt
                )
                if candidateSpan.hits.count >= 2 {
                    if bestCandidate == nil || candidateSpan.hits.count > bestCandidate!.span.hits.count ||
                        (candidateSpan.hits.count == bestCandidate!.span.hits.count && d > bestCandidate!.dotVal) {
                        bestCandidate = (c, candidatePt, candidateSpan, d)
                    }
                }
            }

            if let best = bestCandidate {
                return (best.point, best.normal, best.span)
            }
        }

        return (resolvedPoint, resolvedNormal, initialSpan)
    }

    /// Computes the exact local `rotationDeg` for a hole on `part` so its cross-section orientation
    /// (Square/Slot/Hex twist AND Screwify helical thread start angle) matches `targetWorldX` around `nWorld`
    /// regardless of how `part` was rotated or oriented with Spacebar / Rotate!
    public static func compensatedLocalRotationDeg(
        partRotationMatrix: simd_double4x4,
        localNormal: SIMD3<Double>,
        targetWorldX: SIMD3<Double>
    ) -> Double {
        let localBasisInWorld = partRotationMatrix * simd_double4x4.aligningPositiveZ(to: localNormal)
        let partX = SIMD3<Double>(localBasisInWorld.columns.0.x, localBasisInWorld.columns.0.y, localBasisInWorld.columns.0.z)
        let partY = SIMD3<Double>(localBasisInWorld.columns.1.x, localBasisInWorld.columns.1.y, localBasisInWorld.columns.1.z)
        let cosA = simd_dot(partX, targetWorldX)
        let sinA = simd_dot(partY, targetWorldX)
        var deg = atan2(sinA, cosA) * 180.0 / .pi
        if abs(deg) < 1e-6 { deg = 0.0 }
        return deg
    }

    /// Computes the canonical world-space +X cross-section direction of a hole attached to `hostPart`.
    public static func holeWorldCrossSectionX(
        hole: HoleSpec,
        hostRotationMatrix: simd_double4x4
    ) -> SIMD3<Double> {
        let localAlign = simd_double4x4.aligningPositiveZ(to: hole.surfaceNormal)
        let localTwist = simd_double4x4.rotationZ(hole.rotationDeg * .pi / 180.0)
        let worldRot = hostRotationMatrix * localAlign * localTwist
        let x = SIMD3<Double>(worldRot.columns.0.x, worldRot.columns.0.y, worldRot.columns.0.z)
        let len = simd_length(x)
        return len > 1e-8 ? x / len : SIMD3<Double>(1, 0, 0)
    }

    /// Builds a single world-space X-ray preview mesh spanning ALL pierced objects when hovering with
    /// "Through All Objects" enabled in the Hole Tool!
    public static func buildMultiObjectHoverPreview(
        spec: HoleSpec,
        span: MultiObjectHoleSpan
    ) -> RenderMesh {
        guard !span.hits.isEmpty else { return .empty }
        let length = span.totalThicknessMM + 4.0
        let n = span.worldNormal
        let shaft: ManifoldSolid
        if spec.shape == .circle && spec.isThreaded {
            let pitch = max(0.5, spec.threadPitch)
            let depth = min(spec.diameter * 0.20, max(0.18, ((pitch * 0.36) * 20.0).rounded() / 20.0))
            shaft = ManifoldSolid.threadedCylinder(
                majorDiameter: max(1.2, spec.diameter + 0.3),
                pitch: pitch,
                threadDepth: depth,
                height: length,
                segmentsPerTurn: 36,
                leftHanded: spec.threadLeftHanded,
                leadInChamfer: false
            )
        } else {
            let d = max(0.4, spec.diameter)
            let s = max(0.4, spec.secondarySize)
            switch spec.shape {
            case .circle: shaft = ManifoldSolid.cylinder(bottomDiameter: d, topDiameter: d, height: length, segments: 40)
            case .square: shaft = ManifoldSolid.box(width: d, depth: s, height: length)
            case .slot:   shaft = ManifoldSolid.slotPrism(width: d, length: max(d, s), height: length, segments: 28)
            case .hex:    shaft = ManifoldSolid.hexPrism(acrossFlats: d, height: length)
            }
        }
        let align = simd_double4x4.aligningPositiveZ(to: n)
        let twist = simd_double4x4.rotationZ(spec.rotationDeg * .pi / 180.0)
        let worldSolid = shaft.transformed(by: simd_double4x4.translation(span.worldMidpoint) * align * twist)
        return worldSolid.extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 28.0)
    }

    /// Punches linked, coaxial holes through EVERY object intersected along `(worldOrigin, worldNormal)`.
    /// All created holes share a `linkGroupID`, exact world-roll compensation (so rotated / Space-oriented parts
    /// keep identical Square/Slot/Hex orientation and thread start angle), and exact `threadPhaseOffsetMM` so even
    /// Screwified internal threads stay in 100% continuous helical phase across all pierced objects!
    ///
    /// Returns the ID of the primary (top/clicked) hole and total count of pierced parts.
    @discardableResult
    public static func punchHoleAcrossObjects(
        template: HoleSpec,
        worldOrigin: SIMD3<Double>,
        worldNormal: SIMD3<Double>,
        primaryPartID: UUID,
        evaluatedParts: [EvaluatedPart],
        in parts: inout [PartNode]
    ) -> (primaryHoleID: UUID, piercedCount: Int)? {
        let span = findPiercedParts(
            worldOrigin: worldOrigin,
            worldNormal: worldNormal,
            evaluatedParts: evaluatedParts,
            holeDiameter: max(template.diameter, template.shape == .slot ? template.secondarySize : template.diameter),
            alwaysIncludePartID: primaryPartID,
            alwaysIncludeEntryPoint: worldOrigin
        )
        guard !span.hits.isEmpty else { return nil }

        let groupID: UUID? = span.hits.count >= 2 ? UUID() : nil
        let nWorld = span.worldNormal

        // Canonical world cross-section +X axis (matches buildMultiObjectHoverPreview & Bolt fitting!)
        let targetWorldRot = simd_double4x4.aligningPositiveZ(to: nWorld)
            * simd_double4x4.rotationZ(template.rotationDeg * .pi / 180.0)
        let targetWorldX = SIMD3<Double>(targetWorldRot.columns.0.x, targetWorldRot.columns.0.y, targetWorldRot.columns.0.z)

        var primaryHoleID: UUID?

        for (index, hit) in span.hits.enumerated() {
            let part = hit.part
            let invMat = part.node.transform.inverseMatrix
            let localPoint = invMat.transformPoint(hit.worldEntryPoint)
            let localNormal = invMat.transformDirection(nWorld)

            // Compute exact world center of this part's through-hole cutter (which sits at hostLocalBBox.center projected on localNormal)
            let localBBox = part.hostLocalBoundingBox.isEmpty ? part.boundingBox : part.hostLocalBoundingBox
            let hostMidProjLocal = simd_dot(localBBox.center - localPoint, localNormal)
            let cutterCenterLocal = localPoint + localNormal * hostMidProjLocal
            let cutterCenterWorld = part.node.transform.matrix.transformPoint(cutterCenterLocal)

            // Signed offset along shared worldNormal from combined midpoint -> locks continuous helical phase!
            let phaseOffsetMM = simd_dot(cutterCenterWorld - span.worldMidpoint, nWorld)

            // Roll compensation around hole axis -> keeps threads & Square/Slot/Hex perfectly aligned even on rotated parts!
            let localRotDeg = compensatedLocalRotationDeg(
                partRotationMatrix: part.node.transform.rotationMatrix,
                localNormal: localNormal,
                targetWorldX: targetWorldX
            )

            var h = template
            h.id = UUID()
            h.isThrough = true
            // Only apply counterbore on the top-most entry object so inner layers stay clean
            if index > 0 {
                h.counterboreEnabled = false
            }
            h.surfacePoint = localPoint
            h.surfaceNormal = localNormal
            h.rotationDeg = localRotDeg
            h.linkGroupID = groupID
            h.threadPhaseOffsetMM = phaseOffsetMM

            let existingCount = parts.first(where: { $0.id == part.partID })?.holes.count ?? 0
            if template.name == "Hole" || template.name.isEmpty {
                h.name = "\(h.shape.displayName) Hole \(existingCount + 1)"
            }

            DocumentOperations.addHole(h, toPartID: part.partID, in: &parts)
            if part.partID == primaryPartID || primaryHoleID == nil {
                primaryHoleID = h.id
            }
        }

        guard let pid = primaryHoleID else { return nil }
        return (pid, span.hits.count)
    }

    /// Extends an existing single-object hole straight through every other aligned object along its axis,
    /// linking them into a continuous phase-locked group!
    @discardableResult
    public static func extendExistingHoleAcrossAllObjects(
        holeID: UUID,
        evaluatedParts: [EvaluatedPart],
        in parts: inout [PartNode]
    ) -> Int {
        // Find the existing evaluated hole preview & its host part
        var sourcePreview: EvaluatedHolePreview?
        var sourcePart: EvaluatedPart?
        for p in evaluatedParts {
            if let hp = p.holePreviews.first(where: { $0.holeID == holeID }) {
                sourcePreview = hp
                sourcePart = p
                break
            }
        }
        guard let preview = sourcePreview, let srcPart = sourcePart else { return 0 }
        let srcPartID = srcPart.partID

        // Always include `srcPartID` because its evaluated solid already has this through-hole subtracted!
        let span = findPiercedParts(
            worldOrigin: preview.worldEntryPoint,
            worldNormal: preview.worldNormal,
            evaluatedParts: evaluatedParts,
            holeDiameter: max(preview.spec.diameter, preview.spec.shape == .slot ? preview.spec.secondarySize : preview.spec.diameter),
            alwaysIncludePartID: srcPartID,
            alwaysIncludeEntryPoint: preview.worldEntryPoint
        )
        guard span.hits.count >= 2 else { return span.hits.count }

        let groupID = preview.spec.linkGroupID ?? UUID()
        let nWorld = span.worldNormal
        let targetWorldX = holeWorldCrossSectionX(
            hole: preview.spec,
            hostRotationMatrix: srcPart.node.transform.rotationMatrix
        )

        for hit in span.hits {
            let part = hit.part
            let invMat = part.node.transform.inverseMatrix
            let localPoint = invMat.transformPoint(hit.worldEntryPoint)
            let localNormal = invMat.transformDirection(nWorld)

            let localBBox = part.hostLocalBoundingBox.isEmpty ? part.boundingBox : part.hostLocalBoundingBox
            let hostMidProjLocal = simd_dot(localBBox.center - localPoint, localNormal)
            let cutterCenterLocal = localPoint + localNormal * hostMidProjLocal
            let cutterCenterWorld = part.node.transform.matrix.transformPoint(cutterCenterLocal)
            let phaseOffsetMM = simd_dot(cutterCenterWorld - span.worldMidpoint, nWorld)
            let localRotDeg = compensatedLocalRotationDeg(
                partRotationMatrix: part.node.transform.rotationMatrix,
                localNormal: localNormal,
                targetWorldX: targetWorldX
            )

            if part.partID == srcPartID {
                DocumentOperations.updateHole(holeID: holeID, in: &parts) { h in
                    h.isThrough = true
                    h.linkGroupID = groupID
                    h.threadPhaseOffsetMM = phaseOffsetMM
                }
            } else {
                // Skip creating a duplicate if this part already has a hole in this exact link group
                let alreadyLinked = parts.first(where: { $0.id == part.partID })?.holes.contains(where: { $0.linkGroupID == groupID }) ?? false
                if alreadyLinked {
                    if let existingID = parts.first(where: { $0.id == part.partID })?.holes.first(where: { $0.linkGroupID == groupID })?.id {
                        DocumentOperations.updateHole(holeID: existingID, in: &parts) { h in
                            h.isThrough = true
                            h.surfacePoint = localPoint
                            h.surfaceNormal = localNormal
                            h.rotationDeg = localRotDeg
                            h.threadPhaseOffsetMM = phaseOffsetMM
                        }
                    }
                } else {
                    var sibling = preview.spec
                    sibling.id = UUID()
                    sibling.isThrough = true
                    sibling.counterboreEnabled = false
                    sibling.surfacePoint = localPoint
                    sibling.surfaceNormal = localNormal
                    sibling.rotationDeg = localRotDeg
                    sibling.linkGroupID = groupID
                    sibling.threadPhaseOffsetMM = phaseOffsetMM
                    DocumentOperations.addHole(sibling, toPartID: part.partID, in: &parts)
                }
            }
        }
        return span.hits.count
    }

    /// Synchronizes shape, size, Screwify threading, pitch, and relative rotation across all sibling holes sharing `linkGroupID`.
    /// Uses `rotationDeltaDeg` so sibling holes on differently-rotated objects preserve their world-space roll alignment!
    public static func syncLinkedProperties(
        from sourceHoleID: UUID,
        rotationDeltaDeg: Double = 0.0,
        in parts: inout [PartNode]
    ) {
        guard let source = DocumentOperations.findHole(holeID: sourceHoleID, in: parts)?.hole,
              let groupID = source.linkGroupID else {
            return
        }
        applyToGroup(groupID: groupID, excluding: sourceHoleID, in: &parts) { sibling in
            sibling.shape = source.shape
            sibling.diameter = source.diameter
            sibling.secondarySize = source.secondarySize
            if abs(rotationDeltaDeg) > 1e-6 {
                sibling.rotationDeg += rotationDeltaDeg
            }
            sibling.isThreaded = source.isThreaded
            sibling.threadPitch = source.threadPitch
            sibling.threadLeftHanded = source.threadLeftHanded
        }
    }

    /// Translates all sibling holes in `linkGroupID` by the exact same world-space delta so linked holes remain coaxial!
    public static func translateLinkedSiblings(
        leaderHoleID: UUID,
        worldDelta: SIMD3<Double>,
        evaluatedParts: [EvaluatedPart],
        in parts: inout [PartNode]
    ) {
        guard simd_length(worldDelta) > 1e-6,
              let source = DocumentOperations.findHole(holeID: leaderHoleID, in: parts)?.hole,
              let groupID = source.linkGroupID else {
            return
        }
        for evalPart in evaluatedParts {
            for preview in evalPart.holePreviews where preview.spec.linkGroupID == groupID && preview.holeID != leaderHoleID {
                let newWorld = preview.worldEntryPoint + worldDelta
                let newLocal = evalPart.node.transform.inverseMatrix.transformPoint(newWorld)
                DocumentOperations.updateHole(holeID: preview.holeID, in: &parts) { h in
                    h.surfacePoint = newLocal
                }
            }
        }
    }

    /// Removes every hole belonging to `linkGroupID` (or just `holeID` if unlinked).
    public static func removeHoleGroup(holeID: UUID, deleteAllLinked: Bool, in parts: inout [PartNode]) {
        guard deleteAllLinked,
              let groupID = DocumentOperations.findHole(holeID: holeID, in: parts)?.hole.linkGroupID else {
            DocumentOperations.removeHole(holeID: holeID, in: &parts)
            return
        }
        removeAllInGroup(groupID: groupID, in: &parts)
    }

    /// Unlinks a single hole from its multi-object group so it can be edited independently.
    public static func unlinkHole(holeID: UUID, in parts: inout [PartNode]) {
        DocumentOperations.updateHole(holeID: holeID, in: &parts) { h in
            h.linkGroupID = nil
        }
    }

    /// Counts how many holes currently belong to the same linked group as `holeID`.
    public static func linkedHoleCount(for holeID: UUID, in parts: [PartNode]) -> Int {
        guard let groupID = DocumentOperations.findHole(holeID: holeID, in: parts)?.hole.linkGroupID else {
            return 1
        }
        return countGroup(groupID: groupID, in: parts)
    }

    /// Computes the combined thickness & midpoint across ALL objects sharing a linked hole group
    /// (used by Fit Hole and Bolt Builder so a single bolt cleanly spans every pierced object!).
    public static func combinedSpanForLinkedHole(
        holePreview: EvaluatedHolePreview,
        hostEvaluatedPart: EvaluatedPart,
        allEvaluatedParts: [EvaluatedPart]
    ) -> (totalThicknessMM: Double, worldMidpoint: SIMD3<Double>, hostPartIDs: Set<UUID>) {
        let n = simd_length(holePreview.worldNormal) > 1e-6
            ? simd_normalize(holePreview.worldNormal)
            : SIMD3<Double>(0, 0, 1)

        guard let groupID = holePreview.spec.linkGroupID else {
            let (pMin, pMax) = projectedMinMax(of: hostEvaluatedPart.boundingBox, relativeTo: holePreview.worldEntryPoint, along: n)
            let mid = holePreview.worldEntryPoint + n * ((pMin + pMax) * 0.5)
            return (max(1.0, pMax - pMin), mid, [hostEvaluatedPart.partID])
        }

        var gMin = Double.infinity
        var gMax = -Double.infinity
        var hostIDs: Set<UUID> = []

        for part in allEvaluatedParts {
            if part.holePreviews.contains(where: { $0.spec.linkGroupID == groupID }) {
                hostIDs.insert(part.partID)
                let (pMin, pMax) = projectedMinMax(of: part.boundingBox, relativeTo: holePreview.worldEntryPoint, along: n)
                gMin = min(gMin, pMin)
                gMax = max(gMax, pMax)
            }
        }

        guard !hostIDs.isEmpty, gMin.isFinite, gMax.isFinite else {
            let (pMin, pMax) = projectedMinMax(of: hostEvaluatedPart.boundingBox, relativeTo: holePreview.worldEntryPoint, along: n)
            let mid = holePreview.worldEntryPoint + n * ((pMin + pMax) * 0.5)
            return (max(1.0, pMax - pMin), mid, [hostEvaluatedPart.partID])
        }

        let mid = holePreview.worldEntryPoint + n * ((gMin + gMax) * 0.5)
        return (max(1.0, gMax - gMin), mid, hostIDs)
    }

    // MARK: - Private Geometry & Tree Helpers

    private static func raycastPartAlongAxis(
        part: EvaluatedPart,
        rayOriginPoint: SIMD3<Double>,
        axisOrigin: SIMD3<Double>,
        axis: SIMD3<Double>,
        farOffset: Double
    ) -> SIMD3<Double>? {
        let rayStartTop = rayOriginPoint + axis * farOffset
        let rayStartBot = rayOriginPoint - axis * farOffset
        let hitFromTop = part.solid.raycast(origin: rayStartTop, direction: -axis, maxDistance: farOffset * 2.0)
        let hitFromBot = part.solid.raycast(origin: rayStartBot, direction: axis, maxDistance: farOffset * 2.0)
        guard let hitPoint = hitFromTop?.point ?? hitFromBot?.point else { return nil }
        // Project hit back onto the exact centerline `(axisOrigin, axis)` so rim probes stay 100% coaxial!
        let proj = simd_dot(hitPoint - axisOrigin, axis)
        return axisOrigin + axis * proj
    }

    private static func projectPointOntoPartSurface(
        point: SIMD3<Double>,
        alongOutwardNormal n: SIMD3<Double>,
        part: EvaluatedPart
    ) -> SIMD3<Double>? {
        let farOffset: Double = 1000.0
        if let hit = part.solid.raycast(origin: point + n * farOffset, direction: -n, maxDistance: farOffset * 2.0) {
            return hit.point
        }
        if let hit = part.solid.raycast(origin: point - n * farOffset, direction: n, maxDistance: farOffset * 2.0) {
            return hit.point
        }
        return nil
    }

    private static func isHitOnCurvedSide(worldNormal: SIMD3<Double>, part: EvaluatedPart) -> Bool {
        let localN = part.node.transform.inverseMatrix.transformDirection(worldNormal)
        switch part.node.content {
        case .primitive(let spec):
            switch spec.kind {
            case .cylinder, .tube, .cone:
                return abs(localN.z) < 0.85
            case .sphere:
                return true
            case .roundedBox:
                return abs(localN.z) < 0.85 && abs(localN.x) < 0.99 && abs(localN.y) < 0.99
            case .box, .hexPrism, .wedge:
                return false
            }
        default:
            return false
        }
    }

    private static func infiniteLineIntersectsExpandedAABB(
        origin: SIMD3<Double>,
        axis: SIMD3<Double>,
        box: BoundingBox3D,
        expandMargin: Double
    ) -> Bool {
        guard !box.isEmpty else { return false }
        let bMin = box.min - SIMD3<Double>(repeating: expandMargin)
        let bMax = box.max + SIMD3<Double>(repeating: expandMargin)

        var tMin = -Double.infinity
        var tMax = Double.infinity

        for i in 0..<3 {
            let d = axis[i]
            let o = origin[i]
            if abs(d) < 1e-9 {
                if o < bMin[i] || o > bMax[i] {
                    return false
                }
            } else {
                var t1 = (bMin[i] - o) / d
                var t2 = (bMax[i] - o) / d
                if t1 > t2 { swap(&t1, &t2) }
                tMin = max(tMin, t1)
                tMax = min(tMax, t2)
                if tMin > tMax {
                    return false
                }
            }
        }
        return true
    }

    private static func applyToGroup(groupID: UUID, excluding skipID: UUID, in parts: inout [PartNode], _ mutate: (inout HoleSpec) -> Void) {
        for i in parts.indices {
            for hIdx in parts[i].holes.indices {
                if parts[i].holes[hIdx].linkGroupID == groupID && parts[i].holes[hIdx].id != skipID {
                    mutate(&parts[i].holes[hIdx])
                }
            }
            if case .boolean(let op, var children) = parts[i].content {
                applyToGroup(groupID: groupID, excluding: skipID, in: &children, mutate)
                parts[i].content = .boolean(op: op, children: children)
            } else if case .slice(let base, let pt, let n) = parts[i].content {
                var arr = [base]
                applyToGroup(groupID: groupID, excluding: skipID, in: &arr, mutate)
                parts[i].content = .slice(base: arr[0], planePoint: pt, planeNormal: n)
            } else if case .mirror(let base, let axis) = parts[i].content {
                var arr = [base]
                applyToGroup(groupID: groupID, excluding: skipID, in: &arr, mutate)
                parts[i].content = .mirror(base: arr[0], axis: axis)
            }
        }
    }

    private static func removeAllInGroup(groupID: UUID, in parts: inout [PartNode]) {
        for i in parts.indices {
            parts[i].holes.removeAll { $0.linkGroupID == groupID }
            if case .boolean(let op, var children) = parts[i].content {
                removeAllInGroup(groupID: groupID, in: &children)
                parts[i].content = .boolean(op: op, children: children)
            } else if case .slice(let base, let pt, let n) = parts[i].content {
                var arr = [base]
                removeAllInGroup(groupID: groupID, in: &arr)
                parts[i].content = .slice(base: arr[0], planePoint: pt, planeNormal: n)
            } else if case .mirror(let base, let axis) = parts[i].content {
                var arr = [base]
                removeAllInGroup(groupID: groupID, in: &arr)
                parts[i].content = .mirror(base: arr[0], axis: axis)
            }
        }
    }

    private static func countGroup(groupID: UUID, in parts: [PartNode]) -> Int {
        var count = 0
        for p in parts {
            count += p.holes.filter { $0.linkGroupID == groupID }.count
            if case .boolean(_, let children) = p.content {
                count += countGroup(groupID: groupID, in: children)
            } else if case .slice(let base, _, _) = p.content {
                count += countGroup(groupID: groupID, in: [base])
            } else if case .mirror(let base, _) = p.content {
                count += countGroup(groupID: groupID, in: [base])
            }
        }
        return count
    }

    private static func projectedMinMax(
        of box: BoundingBox3D,
        relativeTo origin: SIMD3<Double>,
        along axis: SIMD3<Double>
    ) -> (Double, Double) {
        let mn = box.min
        let mx = box.max
        let corners = [
            SIMD3<Double>(mn.x, mn.y, mn.z), SIMD3<Double>(mx.x, mn.y, mn.z),
            SIMD3<Double>(mn.x, mx.y, mn.z), SIMD3<Double>(mx.x, mx.y, mn.z),
            SIMD3<Double>(mn.x, mn.y, mx.z), SIMD3<Double>(mx.x, mn.y, mx.z),
            SIMD3<Double>(mn.x, mx.y, mx.z), SIMD3<Double>(mx.x, mx.y, mx.z)
        ]
        var lo = Double.infinity
        var hi = -Double.infinity
        for c in corners {
            let p = simd_dot(c - origin, axis)
            lo = min(lo, p)
            hi = max(hi, p)
        }
        return (lo, hi)
    }
}
