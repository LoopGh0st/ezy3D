import Foundation
import simd

public enum HingeOrientation: String, CaseIterable, Identifiable, Sendable {
    case vertical
    case horizontal

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .vertical: return "Vertical ↕"
        case .horizontal: return "Horizontal ↔"
        }
    }

    public var toggled: HingeOrientation {
        self == .vertical ? .horizontal : .vertical
    }
}

public struct DirectHingeCandidate: Sendable {
    public var worldCenter: SIMD3<Double>
    public var worldAxisStart: SIMD3<Double>
    public var worldAxisEnd: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
    public var orientation: HingeOrientation
    public var isOnBed: Bool
    public var snappedToSeam: Bool

    public var partAID: UUID?
    public var partBID: UUID?
    public var partAName: String?
    public var partBName: String?
    public var attachmentA: HingeAttachment?
    public var attachmentB: HingeAttachment?

    /// True when Leaf A and Leaf B bridge two distinct objects and clicking will weld the hinge cleanly onto both.
    public var canConnectTwoParts: Bool {
        partAID != nil && partBID != nil && partAID != partBID && attachmentA != nil && attachmentB != nil
    }

    /// True if rotating 90° (`R`) at this exact cursor spot would connect two distinct parts!
    public var wouldConnectIfRotated90: Bool

    public var lengthMM: Double
    public var barrelDiameterMM: Double
    public var knuckleCount: Int
    public var mode: HingeMode

    public var ghostMeshA: RenderMesh
    public var ghostMeshB: RenderMesh
}

public enum DirectHingePlacement {
    /// Computes a live, 60fps 3D hinge placement candidate directly under the user's cursor.
    /// Always strictly obeys `orientation` (Vertical vs Horizontal) so the hinge NEVER rotates sideways unexpectedly.
    public static func resolveHover(
        worldHitPoint: SIMD3<Double>,
        worldHitNormal: SIMD3<Double>,
        isOnBed: Bool,
        orientation: HingeOrientation,
        options: HingeBuildOptions,
        snapStepMM: Double,
        freeMove: Bool,
        evaluatedParts: [EvaluatedPart]
    ) -> DirectHingeCandidate {
        let uOut = snapNearCardinal(worldHitNormal)
        let axes = faceOrientationAxes(normal: uOut, orientation: orientation)
        let uAxis = axes.axis
        let uSep = axes.sep

        let barrelD = max(5.0, options.barrelDiameter ?? 8.0)
        let barrelR = barrelD * 0.5
        let clearance = min(max(0.15, options.clearance), barrelR * 0.25)
        let requestedLen = max(10.0, options.lengthMM ?? 24.0)
        var knuckleCount = max(3, options.knuckleCount)
        if knuckleCount % 2 == 0 { knuckleCount += 1 }
        while knuckleCount > 3 && (requestedLen - Double(knuckleCount - 1) * clearance) / Double(knuckleCount) < 2.2 {
            knuckleCount -= 2
        }

        // Case 1: Hovering empty print bed (Z = 0) -> live Standalone 2-leaf Hinge ghost flat on bed!
        if isOnBed {
            let step = freeMove ? 0.1 : max(0.5, snapStepMM)
            let sx = (worldHitPoint.x / step).rounded() * step
            let sy = (worldHitPoint.y / step).rounded() * step
            let worldCenter = SIMD3<Double>(sx, sy, barrelR)
            let plateW = max(10.0, barrelD * 1.35)
            let plateH = max(3.0, min(barrelD, 4.5))
            let halfL = requestedLen * 0.5

            let ghost = buildStandaloneGhostMeshes(
                worldCenter: worldCenter,
                uAxis: uAxis,
                uSep: uSep,
                uOut: SIMD3<Double>(0, 0, 1),
                length: requestedLen,
                barrelD: barrelD,
                knuckleCount: knuckleCount,
                clearance: clearance,
                plateWidth: plateW,
                plateThickness: plateH
            )

            return DirectHingeCandidate(
                worldCenter: worldCenter,
                worldAxisStart: worldCenter - uAxis * halfL,
                worldAxisEnd: worldCenter + uAxis * halfL,
                worldNormal: SIMD3<Double>(0, 0, 1),
                orientation: orientation,
                isOnBed: true,
                snappedToSeam: false,
                partAID: nil,
                partBID: nil,
                partAName: nil,
                partBName: nil,
                attachmentA: nil,
                attachmentB: nil,
                wouldConnectIfRotated90: false,
                lengthMM: requestedLen,
                barrelDiameterMM: barrelD,
                knuckleCount: knuckleCount,
                mode: options.mode,
                ghostMeshA: ghost.meshA,
                ghostMeshB: ghost.meshB
            )
        }

        // Case 2: Hovering over a 3D surface -> probe strictly along -uSep (Leaf A) and +uSep (Leaf B)
        let probe = probeAcrossSeam(
            origin: worldHitPoint,
            uOut: uOut,
            uSep: uSep,
            evaluatedParts: evaluatedParts
        )

        if let hitA = probe.partA, let hitB = probe.partB, hitA.part.partID != hitB.part.partID {
            let built = buildConnectedCandidate(
                hitA: hitA,
                hitB: hitB,
                cursorPoint: worldHitPoint,
                uOut: uOut,
                uAxis: uAxis,
                uSep: uSep,
                orientation: orientation,
                options: options,
                snapStepMM: snapStepMM,
                freeMove: freeMove
            )
            return built
        }

        // Check if rotating 90° (`R`) right here would immediately bridge two distinct objects!
        let altAxes = faceOrientationAxes(normal: uOut, orientation: orientation.toggled)
        let altProbe = probeAcrossSeam(
            origin: worldHitPoint,
            uOut: uOut,
            uSep: altAxes.sep,
            evaluatedParts: evaluatedParts
        )
        let wouldConnect90 = (altProbe.partA != nil && altProbe.partB != nil && altProbe.partA!.part.partID != altProbe.partB!.part.partID)

        // Show exact 3D ghost right at cursor on the single surface so user sees exact Vertical vs Horizontal orientation!
        let faceOut = simd_dot(worldHitPoint, uOut)
        let worldCenter = worldHitPoint + uOut * (barrelR + clearance)
        _ = faceOut
        let previewAttA = HingeAttachment(
            side: .leafA,
            placement: .sameSideSurface,
            mode: options.mode,
            axisCenter: worldCenter,
            axisDirection: uAxis,
            inwardDirection: -uOut,
            upDirection: uSep,
            length: requestedLen,
            barrelDiameter: barrelD,
            knuckleCount: knuckleCount,
            clearance: clearance,
            pinDiameter: options.pinDiameter,
            edgeOffset: barrelR + clearance,
            tangBottomOffset: -barrelR,
            tangTopOffset: -clearance,
            weldDepth: 1.0
        )
        let previewAttB = HingeAttachment(
            side: .leafB,
            placement: .sameSideSurface,
            mode: options.mode,
            axisCenter: worldCenter,
            axisDirection: uAxis,
            inwardDirection: -uOut,
            upDirection: uSep,
            length: requestedLen,
            barrelDiameter: barrelD,
            knuckleCount: knuckleCount,
            clearance: clearance,
            pinDiameter: options.pinDiameter,
            edgeOffset: barrelR + clearance,
            tangBottomOffset: clearance,
            tangTopOffset: barrelR,
            weldDepth: 1.0
        )
        let ghostA = buildFastGhostMesh(for: previewAttA, worldMatrix: .identity)
        let ghostB = buildFastGhostMesh(for: previewAttB, worldMatrix: .identity)
        let halfL = requestedLen * 0.5

        return DirectHingeCandidate(
            worldCenter: worldCenter,
            worldAxisStart: worldCenter - uAxis * halfL,
            worldAxisEnd: worldCenter + uAxis * halfL,
            worldNormal: uOut,
            orientation: orientation,
            isOnBed: false,
            snappedToSeam: false,
            partAID: probe.partA?.part.partID,
            partBID: probe.partB?.part.partID,
            partAName: probe.partA?.part.node.name,
            partBName: probe.partB?.part.node.name,
            attachmentA: nil,
            attachmentB: nil,
            wouldConnectIfRotated90: wouldConnect90,
            lengthMM: requestedLen,
            barrelDiameterMM: barrelD,
            knuckleCount: knuckleCount,
            mode: options.mode,
            ghostMeshA: ghostA,
            ghostMeshB: ghostB
        )
    }

    /// Commits a hovered `DirectHingeCandidate`:
    /// - If bridging 2 distinct objects, welds Leaf A onto Object A and Leaf B onto Object B with zero movement.
    /// - If on the empty print bed, spawns a standalone 2-leaf Print-in-Place (or Removable Pin) Hinge flat on Z = 0!
    @discardableResult
    public static func commitCandidate(
        _ candidate: DirectHingeCandidate,
        options: HingeBuildOptions,
        leafAColor: PartColor = .studioBlue,
        leafBColor: PartColor = .warmClay,
        pinColor: PartColor = .slate,
        in parts: inout [PartNode]
    ) -> HingeCreationResult? {
        if candidate.canConnectTwoParts,
           let idA = candidate.partAID,
           let idB = candidate.partBID,
           let attA = candidate.attachmentA,
           let attB = candidate.attachmentB,
           let idxA = parts.firstIndex(where: { $0.id == idA }),
           let idxB = parts.firstIndex(where: { $0.id == idB }) {

            var finalA = attA
            var finalB = attB
            let groupID = UUID()
            let hingeIndex = parts[idxA].hinges.count + 1
            let name = hingeIndex == 1 ? "Hinge" : "Hinge \(hingeIndex)"
            finalA.groupID = groupID
            finalB.groupID = groupID
            finalA.name = name
            finalB.name = name

            parts[idxA].hinges.append(finalA)
            parts[idxB].hinges.append(finalB)

            var spawnedPinID: UUID? = nil
            if options.mode == .removablePin && options.spawnMatchingPin {
                let spawnXY = SIMD2<Double>(
                    candidate.worldAxisEnd.x + max(14.0, candidate.barrelDiameterMM * 1.5),
                    candidate.worldAxisEnd.y
                )
                let pin = HingeOperations.makeMatchingPin(for: finalA, spawnXY: spawnXY, color: pinColor)
                parts.append(pin)
                spawnedPinID = pin.id
            }

            return HingeCreationResult(
                groupID: groupID,
                partAID: idA,
                partBID: idB,
                spawnedPinID: spawnedPinID,
                placement: .sameSideSurface,
                lengthMM: candidate.lengthMM,
                barrelDiameterMM: candidate.barrelDiameterMM,
                knuckleCount: candidate.knuckleCount,
                mode: candidate.mode
            )
        }

        if candidate.isOnBed {
            return spawnStandaloneHinge(
                centerXY: SIMD2<Double>(candidate.worldCenter.x, candidate.worldCenter.y),
                orientation: candidate.orientation,
                options: options,
                leafAColor: leafAColor,
                leafBColor: leafBColor,
                pinColor: pinColor,
                in: &parts
            )
        }

        return nil
    }

    /// Spawns a standalone 2-leaf Hinge (`Leaf A` + `Leaf B` with flat mounting wings resting on Z = 0)
    /// that can be printed standalone or positioned and merged onto any part!
    @discardableResult
    public static func spawnStandaloneHinge(
        centerXY: SIMD2<Double>,
        orientation: HingeOrientation,
        options: HingeBuildOptions,
        leafAColor: PartColor = .studioBlue,
        leafBColor: PartColor = .warmClay,
        pinColor: PartColor = .slate,
        in parts: inout [PartNode]
    ) -> HingeCreationResult {
        let barrelD = max(6.0, options.barrelDiameter ?? 8.0)
        let barrelR = barrelD * 0.5
        let clearance = min(max(0.15, options.clearance), barrelR * 0.25)
        let length = max(12.0, options.lengthMM ?? 28.0)
        var knuckleCount = max(3, options.knuckleCount)
        if knuckleCount % 2 == 0 { knuckleCount += 1 }
        while knuckleCount > 3 && (length - Double(knuckleCount - 1) * clearance) / Double(knuckleCount) < 2.2 {
            knuckleCount -= 2
        }

        let wingWidth = max(10.0, barrelD * 1.4)
        let wingThickness = max(3.0, min(barrelD, 4.5))
        let edgeOffset = barrelR + clearance
        let safePinDia = min(barrelD - 1.6, max(1.2, options.pinDiameter))

        // Vertical on bed => barrel along Y, wings along -X / +X
        // Horizontal on bed => barrel along X, wings along -Y / +Y
        let uAxis: SIMD3<Double> = orientation == .vertical ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
        let uSep: SIMD3<Double> = orientation == .vertical ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
        let uUp = SIMD3<Double>(0, 0, 1)

        let worldAxisCenter = SIMD3<Double>(centerXY.x, centerXY.y, barrelR)
        let posA = SIMD3<Double>(centerXY.x, centerXY.y, wingThickness * 0.5) - uSep * (edgeOffset + wingWidth * 0.5)
        let posB = SIMD3<Double>(centerXY.x, centerXY.y, wingThickness * 0.5) + uSep * (edgeOffset + wingWidth * 0.5)

        let wX = orientation == .vertical ? wingWidth : length
        let wY = orientation == .vertical ? length : wingWidth
        let groupID = UUID()

        let attA = HingeAttachment(
            groupID: groupID,
            name: "Hinge",
            side: .leafA,
            placement: .edgeBetween,
            mode: options.mode,
            axisCenter: worldAxisCenter - posA,
            axisDirection: uAxis,
            inwardDirection: -uSep,
            upDirection: uUp,
            length: length,
            barrelDiameter: barrelD,
            knuckleCount: knuckleCount,
            clearance: clearance,
            pinDiameter: safePinDia,
            edgeOffset: edgeOffset,
            tangBottomOffset: -barrelR,
            tangTopOffset: min(barrelR, wingThickness - barrelR),
            weldDepth: 1.2,
            testAngleDeg: 0.0
        )

        let attB = HingeAttachment(
            groupID: groupID,
            name: "Hinge",
            side: .leafB,
            placement: .edgeBetween,
            mode: options.mode,
            axisCenter: worldAxisCenter - posB,
            axisDirection: uAxis,
            inwardDirection: uSep,
            upDirection: uUp,
            length: length,
            barrelDiameter: barrelD,
            knuckleCount: knuckleCount,
            clearance: clearance,
            pinDiameter: safePinDia,
            edgeOffset: edgeOffset,
            tangBottomOffset: -barrelR,
            tangTopOffset: min(barrelR, wingThickness - barrelR),
            weldDepth: 1.2,
            testAngleDeg: 0.0
        )

        let leafA = PartNode(
            name: "Hinge Leaf A",
            color: leafAColor,
            transform: Transform3D(position: posA),
            content: .primitive(PrimitiveSpec(kind: .box, width: wX, depth: wY, height: wingThickness)),
            hinges: [attA]
        )
        let leafB = PartNode(
            name: "Hinge Leaf B",
            color: leafBColor,
            transform: Transform3D(position: posB),
            content: .primitive(PrimitiveSpec(kind: .box, width: wX, depth: wY, height: wingThickness)),
            hinges: [attB]
        )

        parts.append(leafA)
        parts.append(leafB)

        var spawnedPinID: UUID? = nil
        if options.mode == .removablePin && options.spawnMatchingPin {
            let pinWorld = worldAxisCenter + uAxis * (length * 0.5 + max(14.0, barrelD * 1.4))
            let pin = HingeOperations.makeMatchingPin(for: attA, spawnXY: SIMD2<Double>(pinWorld.x, pinWorld.y), color: pinColor)
            parts.append(pin)
            spawnedPinID = pin.id
        }

        return HingeCreationResult(
            groupID: groupID,
            partAID: leafA.id,
            partBID: leafB.id,
            spawnedPinID: spawnedPinID,
            placement: .edgeBetween,
            lengthMM: length,
            barrelDiameterMM: barrelD,
            knuckleCount: knuckleCount,
            mode: options.mode
        )
    }

    /// Nudges a placed hinge along its own barrel axis by `deltaMM` on both linked leaves cleanly.
    public static func nudgeAlongAxis(groupID: UUID, deltaMM: Double, in parts: inout [PartNode]) {
        guard let pair = HingeOperations.findHingePair(groupID: groupID, in: parts) else { return }
        parts[pair.idxA].hinges[pair.hingeIdxA].axisCenter += parts[pair.idxA].hinges[pair.hingeIdxA].axisDirection * deltaMM
        parts[pair.idxB].hinges[pair.hingeIdxB].axisCenter += parts[pair.idxB].hinges[pair.hingeIdxB].axisDirection * deltaMM
    }

    // MARK: - Internal Probing & Fast Ghost Builder

    private struct ProbeHit {
        var part: EvaluatedPart
        var worldPoint: SIMD3<Double>
    }

    private static func probeAcrossSeam(
        origin: SIMD3<Double>,
        uOut: SIMD3<Double>,
        uSep: SIMD3<Double>,
        evaluatedParts: [EvaluatedPart]
    ) -> (partA: ProbeHit?, partB: ProbeHit?) {
        let offsets: [Double] = [1.2, 3.0, 5.5, 8.5, 12.5]
        let rayStartLift = 20.0
        let maxRayDist = 45.0

        func probeSide(sign: Double, avoidPartID: UUID?) -> ProbeHit? {
            var fallbackSame: ProbeHit? = nil
            for d in offsets {
                let rayOrigin = origin + uSep * (sign * d) + uOut * rayStartLift
                let rayDir = -uOut
                var bestHit: (part: EvaluatedPart, dist: Double, pt: SIMD3<Double>)? = nil
                for part in evaluatedParts {
                    guard !part.solid.isEmpty else { continue }
                    if let hit = part.solid.raycast(origin: rayOrigin, direction: rayDir, maxDistance: maxRayDist) {
                        // Must be roughly facing uOut (front/coplanar surface, not deep interior back wall)
                        if simd_dot(hit.normal, uOut) > 0.35 {
                            if bestHit == nil || hit.distance < bestHit!.dist {
                                bestHit = (part, hit.distance, hit.point)
                            }
                        }
                    }
                }
                if let h = bestHit {
                    let candidate = ProbeHit(part: h.part, worldPoint: h.pt)
                    if let avoid = avoidPartID, h.part.partID == avoid {
                        if fallbackSame == nil { fallbackSame = candidate }
                        continue
                    }
                    return candidate
                }
            }
            return fallbackSame
        }

        let hitNeg = probeSide(sign: -1.0, avoidPartID: nil)
        let hitPos = probeSide(sign: +1.0, avoidPartID: hitNeg?.part.partID)
        if let a = hitNeg, let b = hitPos, a.part.partID != b.part.partID {
            return (a, b)
        }
        // Symmetric fallback: probe + first, then - avoiding +
        let hitPosFirst = probeSide(sign: +1.0, avoidPartID: nil)
        let hitNegSecond = probeSide(sign: -1.0, avoidPartID: hitPosFirst?.part.partID)
        if let a = hitNegSecond, let b = hitPosFirst, a.part.partID != b.part.partID {
            return (a, b)
        }
        return (hitNeg ?? hitNegSecond, hitPos ?? hitPosFirst)
    }

    private static func buildConnectedCandidate(
        hitA: ProbeHit,
        hitB: ProbeHit,
        cursorPoint: SIMD3<Double>,
        uOut: SIMD3<Double>,
        uAxis: SIMD3<Double>,
        uSep: SIMD3<Double>,
        orientation: HingeOrientation,
        options: HingeBuildOptions,
        snapStepMM: Double,
        freeMove: Bool
    ) -> DirectHingeCandidate {
        let cornersA = boundingCorners(hitA.part.boundingBox)
        let cornersB = boundingCorners(hitB.part.boundingBox)

        let projOutA = projectionRange(cornersA, onto: uOut)
        let projOutB = projectionRange(cornersB, onto: uOut)
        let projSepA = projectionRange(cornersA, onto: uSep)
        let projSepB = projectionRange(cornersB, onto: uSep)
        let projAxisA = projectionRange(cornersA, onto: uAxis)
        let projAxisB = projectionRange(cornersB, onto: uAxis)

        let depthA = max(2.0, projOutA.max - projOutA.min)
        let depthB = max(2.0, projOutB.max - projOutB.min)
        let spanSepA = max(2.0, projSepA.max - projSepA.min)
        let spanSepB = max(2.0, projSepB.max - projSepB.min)

        let overlapMin = max(projAxisA.min, projAxisB.min)
        let overlapMax = min(projAxisA.max, projAxisB.max)
        let sharedMin = (overlapMax - overlapMin >= 8.0) ? overlapMin : min(projAxisA.min, projAxisB.min)
        let sharedMax = (overlapMax - overlapMin >= 8.0) ? overlapMax : max(projAxisA.max, projAxisB.max)
        let sharedSpan = max(8.0, sharedMax - sharedMin)

        let autoBarrelD = max(6.0, min(10.0, (min(spanSepA, spanSepB) * 0.65 * 2.0).rounded() / 2.0))
        let barrelD = max(5.0, options.barrelDiameter ?? autoBarrelD)
        let barrelR = barrelD * 0.5
        let clearance = min(max(0.15, options.clearance), barrelR * 0.25)

        let rawLength = options.lengthMM.map { max(10.0, min($0, sharedSpan)) } ?? sharedSpan
        let hingeLength = max(8.0, (rawLength * 2.0).rounded() / 2.0)

        var knuckleCount = max(3, options.knuckleCount)
        if knuckleCount % 2 == 0 { knuckleCount += 1 }
        while knuckleCount > 3 && (hingeLength - Double(knuckleCount - 1) * clearance) / Double(knuckleCount) < 2.2 {
            knuckleCount -= 2
        }

        // Exact position along uAxis: right where cursor points (with gentle snap + clamp inside shared span)
        let rawAxisCoord = simd_dot(cursorPoint, uAxis)
        let step = freeMove ? 0.1 : max(0.5, snapStepMM)
        let snappedAxisCoord = (rawAxisCoord / step).rounded() * step
        let loA = sharedMin + hingeLength * 0.5
        let hiA = sharedMax - hingeLength * 0.5
        let centerAxis = (loA <= hiA) ? min(max(snappedAxisCoord, loA), hiA) : (sharedMin + sharedMax) * 0.5

        // Seam position along uSep: magnetically snap to the clean seam between Part A and Part B!
        let cursorSep = simd_dot(cursorPoint, uSep)
        let rawSeamGap = projSepB.min - projSepA.max
        let seamMid = (projSepA.max + projSepB.min) * 0.5
        let snappedToSeam: Bool
        let seamSep: Double
        if !freeMove && rawSeamGap >= -2.5 && rawSeamGap <= barrelD * 2.5 && abs(cursorSep - seamMid) <= 12.0 {
            seamSep = seamMid
            snappedToSeam = true
        } else if rawSeamGap >= -2.5 && rawSeamGap <= barrelD * 2.5 {
            seamSep = seamMid
            snappedToSeam = false
        } else {
            seamSep = (simd_dot(hitA.worldPoint, uSep) + simd_dot(hitB.worldPoint, uSep)) * 0.5
            snappedToSeam = false
        }

        // Barrel outward offset on the shared face
        let faceOutA = simd_dot(hitA.worldPoint, uOut)
        let faceOutB = simd_dot(hitB.worldPoint, uOut)
        let frontOut = max(faceOutA, faceOutB)
        let hingeCenterOut = frontOut + barrelR + clearance

        let edgeOffsetA = max(barrelR + clearance, hingeCenterOut - faceOutA)
        let edgeOffsetB = max(barrelR + clearance, hingeCenterOut - faceOutB)
        let weldDepthA = min(1.5, max(0.7, depthA * 0.22))
        let weldDepthB = min(1.5, max(0.7, depthB * 0.22))

        let edgeA_rel = projSepA.max - seamSep
        let farA_rel = projSepA.min - seamSep
        let edgeB_rel = projSepB.min - seamSep
        let farB_rel = projSepB.max - seamSep

        let tangTopA = min(-clearance, edgeB_rel - clearance)
        let desiredBottomA = min(-barrelR, edgeA_rel - max(2.8, barrelR * 0.85))
        let tangBottomA = min(tangTopA - 1.2, max(farA_rel, desiredBottomA))

        let tangBottomB = max(clearance, edgeA_rel + clearance)
        let desiredTopB = max(barrelR, edgeB_rel + max(2.8, barrelR * 0.85))
        let tangTopB = max(tangBottomB + 1.2, min(farB_rel, desiredTopB))

        let worldAxisCenter = uOut * hingeCenterOut + uSep * seamSep + uAxis * centerAxis
        let safePinDia = min(barrelD - 1.6, max(1.2, options.pinDiameter))

        let invA = hitA.part.node.transform.inverseMatrix
        let invB = hitB.part.node.transform.inverseMatrix

        let attA = HingeAttachment(
            side: .leafA,
            placement: .sameSideSurface,
            mode: options.mode,
            axisCenter: invA.transformPoint(worldAxisCenter),
            axisDirection: invA.transformDirection(uAxis),
            inwardDirection: invA.transformDirection(-uOut),
            upDirection: invA.transformDirection(uSep),
            length: hingeLength,
            barrelDiameter: barrelD,
            knuckleCount: knuckleCount,
            clearance: clearance,
            pinDiameter: safePinDia,
            edgeOffset: edgeOffsetA,
            tangBottomOffset: tangBottomA,
            tangTopOffset: tangTopA,
            weldDepth: weldDepthA,
            testAngleDeg: 0.0
        )

        let attB = HingeAttachment(
            side: .leafB,
            placement: .sameSideSurface,
            mode: options.mode,
            axisCenter: invB.transformPoint(worldAxisCenter),
            axisDirection: invB.transformDirection(uAxis),
            inwardDirection: invB.transformDirection(-uOut),
            upDirection: invB.transformDirection(uSep),
            length: hingeLength,
            barrelDiameter: barrelD,
            knuckleCount: knuckleCount,
            clearance: clearance,
            pinDiameter: safePinDia,
            edgeOffset: edgeOffsetB,
            tangBottomOffset: tangBottomB,
            tangTopOffset: tangTopB,
            weldDepth: weldDepthB,
            testAngleDeg: 0.0
        )

        let ghostA = buildFastGhostMesh(for: attA, worldMatrix: hitA.part.node.transform.matrix)
        let ghostB = buildFastGhostMesh(for: attB, worldMatrix: hitB.part.node.transform.matrix)
        let halfL = hingeLength * 0.5

        return DirectHingeCandidate(
            worldCenter: worldAxisCenter,
            worldAxisStart: worldAxisCenter - uAxis * halfL,
            worldAxisEnd: worldAxisCenter + uAxis * halfL,
            worldNormal: uOut,
            orientation: orientation,
            isOnBed: false,
            snappedToSeam: snappedToSeam,
            partAID: hitA.part.partID,
            partBID: hitB.part.partID,
            partAName: hitA.part.node.name,
            partBName: hitB.part.node.name,
            attachmentA: attA,
            attachmentB: attB,
            wouldConnectIfRotated90: false,
            lengthMM: hingeLength,
            barrelDiameterMM: barrelD,
            knuckleCount: knuckleCount,
            mode: options.mode,
            ghostMeshA: ghostA,
            ghostMeshB: ghostB
        )
    }

    /// Ultra-fast (< 1 ms) preview mesh for live hover ghosts — builds outer knuckles & straps without heavy boolean bores.
    private static func buildFastGhostMesh(for att: HingeAttachment, worldMatrix: simd_double4x4) -> RenderMesh {
        let D = max(5.0, att.barrelDiameter)
        let R = D * 0.5
        let c = min(max(0.15, att.clearance), R * 0.25)
        let L = max(8.0, att.length)

        var N = max(3, att.knuckleCount)
        if N % 2 == 0 { N += 1 }
        while N > 3 && (L - Double(N - 1) * c) / Double(N) < 2.2 {
            N -= 2
        }
        let segLen = max(1.5, (L - Double(N - 1) * c) / Double(N))

        let basis = HingeGeometryBuilder.canonicalBasis(for: att)
        let inSign: Double = simd_dot(basis.inward, basis.x) >= 0 ? 1.0 : -1.0

        let barrelTangBottom = max(-R, min(R - 0.8, att.tangBottomOffset))
        let barrelTangTop = min(R, max(barrelTangBottom + 0.8, att.tangTopOffset))
        let tangHeight = max(0.8, barrelTangTop - barrelTangBottom)
        let tangMidY = (barrelTangBottom + barrelTangTop) * 0.5
        let tangWidth = max(R + 0.4, att.edgeOffset + max(0.5, att.weldDepth))
        let tangMidX = inSign * (tangWidth * 0.5)

        var pieces: [ManifoldSolid] = []
        for i in 0..<N {
            let mine = (att.side == .leafA) ? (i % 2 == 0) : (i % 2 == 1)
            guard mine else { continue }
            let s0 = -L * 0.5 + Double(i) * (segLen + c)
            let mid = s0 + segLen * 0.5
            let barrel = ManifoldSolid.cylinder(bottomDiameter: D, topDiameter: D, height: segLen, segments: 20)
                .transformed(by: .translation(SIMD3<Double>(0, 0, mid)))
            let tang = ManifoldSolid.box(width: tangWidth, depth: tangHeight, height: segLen)
                .transformed(by: .translation(SIMD3<Double>(tangMidX, tangMidY, mid)))
            pieces.append(barrel)
            pieces.append(tang)
        }
        guard !pieces.isEmpty else { return .empty }

        let toHost = simd_double4x4(columns: (
            SIMD4<Double>(basis.x.x, basis.x.y, basis.x.z, 0),
            SIMD4<Double>(basis.y.x, basis.y.y, basis.y.z, 0),
            SIMD4<Double>(basis.z.x, basis.z.y, basis.z.z, 0),
            SIMD4<Double>(att.axisCenter.x, att.axisCenter.y, att.axisCenter.z, 1)
        ))
        let combined = ManifoldSolid.unionBatch(pieces).transformed(by: worldMatrix * toHost)
        return combined.extractRenderMesh(sharpAngleDeg: 45.0, creaseAngleDeg: 35.0)
    }

    private static func buildStandaloneGhostMeshes(
        worldCenter: SIMD3<Double>,
        uAxis: SIMD3<Double>,
        uSep: SIMD3<Double>,
        uOut: SIMD3<Double>,
        length: Double,
        barrelD: Double,
        knuckleCount: Int,
        clearance: Double,
        plateWidth: Double,
        plateThickness: Double
    ) -> (meshA: RenderMesh, meshB: RenderMesh) {
        let barrelR = barrelD * 0.5
        let edgeOffset = barrelR + clearance

        let attA = HingeAttachment(
            side: .leafA,
            placement: .edgeBetween,
            axisCenter: worldCenter,
            axisDirection: uAxis,
            inwardDirection: -uSep,
            upDirection: uOut,
            length: length,
            barrelDiameter: barrelD,
            knuckleCount: knuckleCount,
            clearance: clearance,
            edgeOffset: edgeOffset,
            tangBottomOffset: -barrelR,
            tangTopOffset: min(barrelR, plateThickness - barrelR),
            weldDepth: plateWidth
        )
        let attB = HingeAttachment(
            side: .leafB,
            placement: .edgeBetween,
            axisCenter: worldCenter,
            axisDirection: uAxis,
            inwardDirection: uSep,
            upDirection: uOut,
            length: length,
            barrelDiameter: barrelD,
            knuckleCount: knuckleCount,
            clearance: clearance,
            edgeOffset: edgeOffset,
            tangBottomOffset: -barrelR,
            tangTopOffset: min(barrelR, plateThickness - barrelR),
            weldDepth: plateWidth
        )
        return (
            buildFastGhostMesh(for: attA, worldMatrix: .identity),
            buildFastGhostMesh(for: attB, worldMatrix: .identity)
        )
    }

    public static func faceOrientationAxes(
        normal: SIMD3<Double>,
        orientation: HingeOrientation
    ) -> (axis: SIMD3<Double>, sep: SIMD3<Double>) {
        let n = snapNearCardinal(normal)
        if abs(n.z) < 0.85 {
            // Side wall (Front, Back, Left, Right, angled vertical wall):
            //   Vertical   => barrel axis is +Z (straight UP/DOWN!), leaves span horizontally across wall
            //   Horizontal => barrel axis is horizontal along wall, leaves span vertically (Bottom/Top like Box+Lid)
            let tVert = SIMD3<Double>(0, 0, 1)
            let tHoriz = simd_normalize(simd_cross(tVert, n))
            if orientation == .vertical {
                return (axis: tVert, sep: tHoriz)
            } else {
                return (axis: tHoriz, sep: tVert)
            }
        } else {
            // Top / Bottom horizontal face:
            //   Vertical   => barrel runs Front-to-Back (+Y), leaves span Left-to-Right (+X)
            //   Horizontal => barrel runs Left-to-Right (+X), leaves span Front-to-Back (+Y)
            if orientation == .vertical {
                return (axis: SIMD3(0, 1, 0), sep: SIMD3(1, 0, 0))
            } else {
                return (axis: SIMD3(1, 0, 0), sep: SIMD3(0, 1, 0))
            }
        }
    }

    private static func snapNearCardinal(_ v: SIMD3<Double>) -> SIMD3<Double> {
        let len = simd_length(v)
        guard len > 1e-8 else { return SIMD3(0, 0, 1) }
        let u = v / len
        let cardinals: [SIMD3<Double>] = [
            SIMD3(1, 0, 0), SIMD3(-1, 0, 0),
            SIMD3(0, 1, 0), SIMD3(0, -1, 0),
            SIMD3(0, 0, 1), SIMD3(0, 0, -1)
        ]
        for c in cardinals {
            if simd_dot(u, c) > 0.996 { // within ~5 deg
                return c
            }
        }
        return u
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

    private static func projectionRange(_ points: [SIMD3<Double>], onto axis: SIMD3<Double>) -> (min: Double, max: Double) {
        var lo = Double.greatestFiniteMagnitude
        var hi = -Double.greatestFiniteMagnitude
        for p in points {
            let d = simd_dot(p, axis)
            if d < lo { lo = d }
            if d > hi { hi = d }
        }
        return (lo, hi)
    }
}
