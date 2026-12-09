import Foundation
import simd

public struct SlideBuildOptions: Equatable, Sendable {
    public var profile: SlideProfile
    public var axisMode: SlideAxisMode
    public var depthMM: Double
    public var headWidthMM: Double
    /// Optional explicit length (mm) for `alongSeam` mode; `nil` spans the full shared seam.
    public var lengthMM: Double?
    public var clearanceMM: Double
    public var hasEndStop: Bool
    public var swapRailGroove: Bool

    public init(
        profile: SlideProfile = .dovetail,
        axisMode: SlideAxisMode = .dropIn,
        depthMM: Double = 5.0,
        headWidthMM: Double = 10.0,
        lengthMM: Double? = nil,
        clearanceMM: Double = 0.30,
        hasEndStop: Bool = false,
        swapRailGroove: Bool = false
    ) {
        self.profile = profile
        self.axisMode = axisMode
        self.depthMM = depthMM
        self.headWidthMM = headWidthMM
        self.lengthMM = lengthMM
        self.clearanceMM = clearanceMM
        self.hasEndStop = hasEndStop
        self.swapRailGroove = swapRailGroove
    }
}

public struct DirectSlideCandidate: Sendable {
    public var worldOrigin: SIMD3<Double>
    public var worldSlideStart: SIMD3<Double>
    public var worldSlideEnd: SIMD3<Double>
    public var worldSlideDir: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
    public var axisMode: SlideAxisMode
    public var profile: SlideProfile

    public var railPartID: UUID?
    public var groovePartID: UUID?
    public var railPartName: String?
    public var groovePartName: String?
    public var railAttachment: SlideAttachment?
    public var grooveAttachment: SlideAttachment?

    public var canConnectTwoParts: Bool {
        railPartID != nil && groovePartID != nil && railPartID != groovePartID && railAttachment != nil && grooveAttachment != nil
    }

    public var depthMM: Double
    public var headWidthMM: Double
    public var lengthMM: Double

    public var railGhostMesh: RenderMesh
    public var grooveGhostMesh: RenderMesh
}

public struct SlideCreationResult: Sendable {
    public var groupID: UUID
    public var railPartID: UUID
    public var groovePartID: UUID
    public var profile: SlideProfile
    public var axisMode: SlideAxisMode
    public var lengthMM: Double
    public var depthMM: Double
    public var headWidthMM: Double
}

public enum SlideGeometryBuilder {
    /// Applies a single `SlideAttachment` to its host solid in host-local coordinates:
    /// - `.rail` unions the protruding interlocking male rail onto `hostSolid`.
    /// - `.groove` subtracts the clearance-matched female groove out of `hostSolid`.
    public static func apply(
        attachment: SlideAttachment,
        to hostSolid: ManifoldSolid
    ) -> ManifoldSolid {
        guard !hostSolid.isEmpty else { return hostSolid }
        let slideSolid = buildLocalSlideSolid(for: attachment)
        guard !slideSolid.isEmpty else { return hostSolid }
        switch attachment.role {
        case .rail:
            return hostSolid.union(slideSolid)
        case .groove:
            return hostSolid.subtracting(slideSolid)
        }
    }

    /// Builds ONLY the local rail or groove cutter solid (guaranteed watertight, zero-reflection basis).
    public static func buildLocalSlideSolid(for att: SlideAttachment) -> ManifoldSolid {
        let d = max(2.0, att.depth)
        let wHead = max(3.0, att.headWidth)
        let halfHead = wHead * 0.5
        let c = min(max(0.10, att.clearance), min(d * 0.28, halfHead * 0.28))
        let L = max(3.0, att.length)
        let seamGap = max(0.0, att.seamGap)
        let weldDepth = max(0.5, att.weldDepth)

        // Compute extrusion Z-range along `slideDirection` (honoring optional End-Stop on -Z!)
        let zMin: Double
        let zMax: Double
        if att.hasEndStop && L >= 5.0 {
            let stopWall = min(max(1.8, L * 0.16), 3.0)
            switch att.role {
            case .rail:
                zMin = -L * 0.5 + stopWall + c
                zMax = L * 0.5
            case .groove:
                zMin = -L * 0.5 + stopWall
                zMax = L * 0.5 + 0.5
            }
        } else {
            switch att.role {
            case .rail:
                zMin = -L * 0.5
                zMax = L * 0.5
            case .groove:
                zMin = -L * 0.5 - 0.5
                zMax = L * 0.5 + 0.5
            }
        }

        let extrudeHeight = max(1.0, zMax - zMin)
        let zCenter = (zMin + zMax) * 0.5

        let poly: [SIMD2<Double>]
        switch att.profile {
        case .dovetail:
            // Self-supporting angled dovetail flare (~22°-35° undercut = zero-support FDM printing!)
            let flare = min(d * 0.48, halfHead * 0.42)
            let halfNeck = max(0.8, halfHead - flare)
            let slope = flare / d

            switch att.role {
            case .rail:
                let xRoot = -(seamGap + weldDepth)
                poly = [
                    SIMD2(xRoot, -halfNeck),
                    SIMD2(0.0, -halfNeck),
                    SIMD2(d, -halfHead),
                    SIMD2(d, halfHead),
                    SIMD2(0.0, halfNeck),
                    SIMD2(xRoot, halfNeck)
                ]
            case .groove:
                let secAlpha = sqrt(1.0 + slope * slope)
                let cy = c * secAlpha
                let xEntry = -0.35
                let xEnd = d + c
                let gHalfNeck = halfNeck + cy
                let gHalfHead = halfHead + cy + slope * c
                poly = [
                    SIMD2(xEntry, -gHalfNeck),
                    SIMD2(0.0, -gHalfNeck),
                    SIMD2(xEnd, -gHalfHead),
                    SIMD2(xEnd, gHalfHead),
                    SIMD2(0.0, gHalfNeck),
                    SIMD2(xEntry, gHalfNeck)
                ]
            }

        case .tSlot:
            let halfStem = max(0.8, halfHead * 0.46)
            let stemLen = max(0.9, d * 0.46)

            switch att.role {
            case .rail:
                let xRoot = -(seamGap + weldDepth)
                poly = [
                    SIMD2(xRoot, -halfStem),
                    SIMD2(stemLen, -halfStem),
                    SIMD2(stemLen, -halfHead),
                    SIMD2(d, -halfHead),
                    SIMD2(d, halfHead),
                    SIMD2(stemLen, halfHead),
                    SIMD2(stemLen, halfStem),
                    SIMD2(xRoot, halfStem)
                ]
            case .groove:
                let xEntry = -0.35
                let gStemStart = max(0.35, stemLen - c)
                let gHalfStem = halfStem + c
                let gHalfHead = halfHead + c
                let gEnd = d + c
                poly = [
                    SIMD2(xEntry, -gHalfStem),
                    SIMD2(gStemStart, -gHalfStem),
                    SIMD2(gStemStart, -gHalfHead),
                    SIMD2(gEnd, -gHalfHead),
                    SIMD2(gEnd, gHalfHead),
                    SIMD2(gStemStart, gHalfHead),
                    SIMD2(gStemStart, gHalfStem),
                    SIMD2(xEntry, gHalfStem)
                ]
            }
        }

        let prism = ManifoldSolid.extrudePolygon(points: poly, height: extrudeHeight)
            .transformed(by: .translation(SIMD3<Double>(0, 0, zCenter)))

        // Right-handed canonical basis:
        //   Z = slideDirection
        //   X = insertDirection (orthogonalized against Z)
        //   Y = cross(Z, X)  => det(X, Y, Z) == +1.0 ALWAYS!
        let basis = canonicalBasis(for: att)
        let toHost = simd_double4x4(columns: (
            SIMD4<Double>(basis.x.x, basis.x.y, basis.x.z, 0),
            SIMD4<Double>(basis.y.x, basis.y.y, basis.y.z, 0),
            SIMD4<Double>(basis.z.x, basis.z.y, basis.z.z, 0),
            SIMD4<Double>(att.origin.x, att.origin.y, att.origin.z, 1)
        ))
        return prism.transformed(by: toHost)
    }

    public static func canonicalBasis(for att: SlideAttachment) -> (x: SIMD3<Double>, y: SIMD3<Double>, z: SIMD3<Double>) {
        let z = simd_length(att.slideDirection) > 1e-6 ? simd_normalize(att.slideDirection) : SIMD3(0, 0, 1)
        var rawX = att.insertDirection - z * simd_dot(att.insertDirection, z)
        if simd_length(rawX) < 1e-6 {
            let fallback: SIMD3<Double> = abs(z.x) < 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
            rawX = fallback - z * simd_dot(fallback, z)
        }
        let x = simd_normalize(rawX)
        let y = simd_normalize(simd_cross(z, x))
        return (x, y, z)
    }
}

public enum DirectSlidePlacement {
    /// Computes a live 60fps interlocking Dovetail / T-Slot slide placement candidate directly under the cursor.
    /// Automatically finds the seam between 2 objects and obeys `options.axisMode` (`Drop-In ↕` vs `Along Seam ↔`)
    /// and `options.swapRailGroove` cleanly!
    public static func resolveHover(
        worldHitPoint: SIMD3<Double>,
        worldHitNormal: SIMD3<Double>,
        options: SlideBuildOptions,
        snapStepMM: Double,
        freeMove: Bool,
        evaluatedParts: [EvaluatedPart]
    ) -> DirectSlideCandidate {
        let uOut = snapNearCardinal(worldHitNormal)
        let ref: SIMD3<Double> = abs(uOut.z) < 0.85 ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0)
        let t1 = simd_normalize(simd_cross(ref, uOut))
        let t2 = simd_normalize(simd_cross(uOut, t1))

        // Probe both orthogonal face axes to find the closest seam bridging two distinct objects!
        let probe1 = probeAcrossAxis(origin: worldHitPoint, uOut: uOut, axis: t1, evaluatedParts: evaluatedParts)
        let probe2 = probeAcrossAxis(origin: worldHitPoint, uOut: uOut, axis: t2, evaluatedParts: evaluatedParts)

        let valid1 = (probe1.neg != nil && probe1.pos != nil && probe1.neg!.part.partID != probe1.pos!.part.partID)
        let valid2 = (probe2.neg != nil && probe2.pos != nil && probe2.neg!.part.partID != probe2.pos!.part.partID)

        if valid1 || valid2 {
            let useAxis1: Bool
            if valid1 && valid2 {
                // Pick whichever seam midpoint is closer to the cursor!
                let d1 = abs(simd_dot(worldHitPoint, t1) - (probe1.neg!.seamCoord + probe1.pos!.seamCoord) * 0.5)
                let d2 = abs(simd_dot(worldHitPoint, t2) - (probe2.neg!.seamCoord + probe2.pos!.seamCoord) * 0.5)
                useAxis1 = d1 <= d2
            } else {
                useAxis1 = valid1
            }

            let uAcross = useAxis1 ? t1 : t2
            let uAlong = useAxis1 ? t2 : t1
            let chosen = useAxis1 ? probe1 : probe2

            let partNeg = chosen.neg!.part
            let partPos = chosen.pos!.part

            let railPart = options.swapRailGroove ? partPos : partNeg
            let groovePart = options.swapRailGroove ? partNeg : partPos
            let uInsert = options.swapRailGroove ? -uAcross : uAcross

            return buildConnectedCandidate(
                railPart: railPart,
                groovePart: groovePart,
                cursorPoint: worldHitPoint,
                uOut: uOut,
                uInsert: uInsert,
                uAlongSeam: uAlong,
                options: options,
                snapStepMM: snapStepMM,
                freeMove: freeMove
            )
        }

        // Not spanning a seam yet: show a live preview ghost right under the cursor so user sees profile & orientation
        let uInsert = options.swapRailGroove ? -t1 : t1
        let uSlide = (options.axisMode == .dropIn) ? uOut : t2
        let depth = max(2.0, options.depthMM)
        let width = max(3.0, options.headWidthMM)
        let length = max(8.0, options.lengthMM ?? 16.0)

        let previewRail = SlideAttachment(
            role: .rail,
            profile: options.profile,
            origin: worldHitPoint,
            insertDirection: uInsert,
            slideDirection: uSlide,
            depth: depth,
            headWidth: width,
            length: length,
            clearance: options.clearanceMM,
            seamGap: 0.0,
            weldDepth: 1.0,
            hasEndStop: options.hasEndStop
        )
        let previewGroove = SlideAttachment(
            role: .groove,
            profile: options.profile,
            origin: worldHitPoint,
            insertDirection: uInsert,
            slideDirection: uSlide,
            depth: depth,
            headWidth: width,
            length: length,
            clearance: options.clearanceMM,
            seamGap: 0.0,
            weldDepth: 1.0,
            hasEndStop: options.hasEndStop
        )
        let railMesh = SlideGeometryBuilder.buildLocalSlideSolid(for: previewRail)
            .extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 32.0)
        let grooveMesh = SlideGeometryBuilder.buildLocalSlideSolid(for: previewGroove)
            .extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 32.0)
        let halfL = length * 0.5

        return DirectSlideCandidate(
            worldOrigin: worldHitPoint,
            worldSlideStart: worldHitPoint - uSlide * halfL,
            worldSlideEnd: worldHitPoint + uSlide * halfL,
            worldSlideDir: uSlide,
            worldNormal: uOut,
            axisMode: options.axisMode,
            profile: options.profile,
            railPartID: nil,
            groovePartID: nil,
            railPartName: nil,
            groovePartName: nil,
            railAttachment: nil,
            grooveAttachment: nil,
            depthMM: depth,
            headWidthMM: width,
            lengthMM: length,
            railGhostMesh: railMesh,
            grooveGhostMesh: grooveMesh
        )
    }

    @discardableResult
    public static func commitCandidate(
        _ candidate: DirectSlideCandidate,
        in parts: inout [PartNode]
    ) -> SlideCreationResult? {
        guard candidate.canConnectTwoParts,
              let railID = candidate.railPartID,
              let grooveID = candidate.groovePartID,
              var railAtt = candidate.railAttachment,
              var grooveAtt = candidate.grooveAttachment,
              let idxR = parts.firstIndex(where: { $0.id == railID }),
              let idxG = parts.firstIndex(where: { $0.id == grooveID }) else {
            return nil
        }

        let groupID = UUID()
        let count = parts[idxR].slides.count + 1
        let name = count == 1 ? "\(railAtt.profile.displayName) Slide" : "\(railAtt.profile.displayName) Slide \(count)"
        railAtt.groupID = groupID
        grooveAtt.groupID = groupID
        railAtt.name = name
        grooveAtt.name = name

        parts[idxR].slides.append(railAtt)
        parts[idxG].slides.append(grooveAtt)

        return SlideCreationResult(
            groupID: groupID,
            railPartID: railID,
            groovePartID: grooveID,
            profile: railAtt.profile,
            axisMode: candidate.axisMode,
            lengthMM: candidate.lengthMM,
            depthMM: candidate.depthMM,
            headWidthMM: candidate.headWidthMM
        )
    }

    // MARK: - Internal Seam Probing & Candidate Assembly

    private struct AxisProbeHit {
        var part: EvaluatedPart
        var worldPoint: SIMD3<Double>
        var seamCoord: Double
    }

    private static func probeAcrossAxis(
        origin: SIMD3<Double>,
        uOut: SIMD3<Double>,
        axis: SIMD3<Double>,
        evaluatedParts: [EvaluatedPart]
    ) -> (neg: AxisProbeHit?, pos: AxisProbeHit?) {
        let offsets: [Double] = [0.8, 2.5, 5.0, 8.0, 12.0]
        let rayLift = 20.0
        let maxDist = 45.0

        func probeSide(sign: Double, avoidPartID: UUID?) -> AxisProbeHit? {
            var fallbackSame: AxisProbeHit? = nil
            for d in offsets {
                let rayOrigin = origin + axis * (sign * d) + uOut * rayLift
                let rayDir = -uOut
                var best: (part: EvaluatedPart, dist: Double, pt: SIMD3<Double>)? = nil
                for part in evaluatedParts {
                    guard !part.solid.isEmpty else { continue }
                    if let hit = part.solid.raycast(origin: rayOrigin, direction: rayDir, maxDistance: maxDist),
                       simd_dot(hit.normal, uOut) > 0.35 {
                        if best == nil || hit.distance < best!.dist {
                            best = (part, hit.distance, hit.point)
                        }
                    }
                }
                if let h = best {
                    let item = AxisProbeHit(part: h.part, worldPoint: h.pt, seamCoord: simd_dot(h.pt, axis))
                    if let avoid = avoidPartID, h.part.partID == avoid {
                        if fallbackSame == nil { fallbackSame = item }
                        continue
                    }
                    return item
                }
            }
            return fallbackSame
        }

        let neg = probeSide(sign: -1.0, avoidPartID: nil)
        let pos = probeSide(sign: +1.0, avoidPartID: neg?.part.partID)
        if let n = neg, let p = pos, n.part.partID != p.part.partID {
            return (n, p)
        }
        let posFirst = probeSide(sign: +1.0, avoidPartID: nil)
        let negSecond = probeSide(sign: -1.0, avoidPartID: posFirst?.part.partID)
        if let n = negSecond, let p = posFirst, n.part.partID != p.part.partID {
            return (n, p)
        }
        return (neg ?? negSecond, pos ?? posFirst)
    }

    private static func buildConnectedCandidate(
        railPart: EvaluatedPart,
        groovePart: EvaluatedPart,
        cursorPoint: SIMD3<Double>,
        uOut: SIMD3<Double>,
        uInsert: SIMD3<Double>,
        uAlongSeam: SIMD3<Double>,
        options: SlideBuildOptions,
        snapStepMM: Double,
        freeMove: Bool
    ) -> DirectSlideCandidate {
        let cornersR = boundingCorners(railPart.boundingBox)
        let cornersG = boundingCorners(groovePart.boundingBox)

        let projInsR = projectionRange(cornersR, onto: uInsert)
        let projInsG = projectionRange(cornersG, onto: uInsert)
        let projOutR = projectionRange(cornersR, onto: uOut)
        let projOutG = projectionRange(cornersG, onto: uOut)
        let projAlongR = projectionRange(cornersR, onto: uAlongSeam)
        let projAlongG = projectionRange(cornersG, onto: uAlongSeam)

        let depthR = max(2.0, projInsR.max - projInsR.min)
        let depthG = max(2.0, projInsG.max - projInsG.min)

        // Exact mating plane on the Groove part's near face + seam gap from Rail part's mating face!
        let faceRail = projInsR.max
        let faceGroove = projInsG.min
        let seamGap = max(0.0, faceGroove - faceRail)
        let maxSafeDepth = max(2.0, depthG - 2.0)
        let depth = min(max(2.0, options.depthMM), maxSafeDepth)

        let commonOutMin = max(projOutR.min, projOutG.min)
        let commonOutMax = min(projOutR.max, projOutG.max)
        let commonOutSpan = max(3.0, (commonOutMax > commonOutMin + 1.0) ? (commonOutMax - commonOutMin) : min(projOutR.max - projOutR.min, projOutG.max - projOutG.min))
        let commonOutMid = (commonOutMax > commonOutMin + 1.0) ? (commonOutMin + commonOutMax) * 0.5 : (projOutG.min + projOutG.max) * 0.5

        let commonAlongMin = max(projAlongR.min, projAlongG.min)
        let commonAlongMax = min(projAlongR.max, projAlongG.max)
        let commonAlongSpan = max(4.0, (commonAlongMax > commonAlongMin + 2.0) ? (commonAlongMax - commonAlongMin) : min(projAlongR.max - projAlongR.min, projAlongG.max - projAlongG.min))
        let commonAlongMid = (commonAlongMax > commonAlongMin + 2.0) ? (commonAlongMin + commonAlongMax) * 0.5 : (projAlongG.min + projAlongG.max) * 0.5

        let step = freeMove ? 0.1 : max(0.5, snapStepMM)
        let cursorAlong = (simd_dot(cursorPoint, uAlongSeam) / step).rounded() * step

        let uSlide: SIMD3<Double>
        let headWidth: Double
        let length: Double
        let worldOrigin: SIMD3<Double>

        switch options.axisMode {
        case .dropIn:
            // Classic drop-in dovetail/T-slot: slides perpendicular to hovered face (uOut),
            // cross-section width lies along the seam right at your cursor!
            uSlide = uOut
            let maxSafeWidth = max(3.5, commonAlongSpan - 2.4)
            headWidth = min(max(3.5, options.headWidthMM), maxSafeWidth)
            length = commonOutSpan

            let lo = commonAlongMin + headWidth * 0.5 + 1.2
            let hi = commonAlongMax - headWidth * 0.5 - 1.2
            let centerAlong = (lo <= hi) ? min(max(cursorAlong, lo), hi) : commonAlongMid
            worldOrigin = uInsert * faceGroove + uAlongSeam * centerAlong + uOut * commonOutMid

        case .alongSeam:
            // Lengthwise sliding rail: slides along the seam (uAlongSeam),
            // cross-section fits cleanly centered inside the common thickness (uOut)!
            uSlide = uAlongSeam
            let maxSafeWidth = max(3.0, commonOutSpan - 2.2)
            headWidth = min(max(3.0, options.headWidthMM), maxSafeWidth)
            let desiredLen = options.lengthMM.map { max(6.0, min($0, commonAlongSpan)) } ?? commonAlongSpan
            length = max(4.0, (desiredLen * 2.0).rounded() / 2.0)

            let lo = commonAlongMin + length * 0.5
            let hi = commonAlongMax - length * 0.5
            let centerAlong = (lo <= hi) ? min(max(cursorAlong, lo), hi) : commonAlongMid
            worldOrigin = uInsert * faceGroove + uAlongSeam * centerAlong + uOut * commonOutMid
        }

        let clearance = min(max(0.10, options.clearanceMM), min(depth * 0.28, headWidth * 0.14))
        let weldDepth = min(1.8, max(0.7, depthR * 0.22))

        let invR = railPart.node.transform.inverseMatrix
        let invG = groovePart.node.transform.inverseMatrix

        let railAtt = SlideAttachment(
            role: .rail,
            profile: options.profile,
            origin: invR.transformPoint(worldOrigin),
            insertDirection: invR.transformDirection(uInsert),
            slideDirection: invR.transformDirection(uSlide),
            depth: depth,
            headWidth: headWidth,
            length: length,
            clearance: clearance,
            seamGap: seamGap,
            weldDepth: weldDepth,
            hasEndStop: options.hasEndStop,
            testSlideMM: 0.0
        )

        let grooveAtt = SlideAttachment(
            role: .groove,
            profile: options.profile,
            origin: invG.transformPoint(worldOrigin),
            insertDirection: invG.transformDirection(uInsert),
            slideDirection: invG.transformDirection(uSlide),
            depth: depth,
            headWidth: headWidth,
            length: length,
            clearance: clearance,
            seamGap: seamGap,
            weldDepth: weldDepth,
            hasEndStop: options.hasEndStop,
            testSlideMM: 0.0
        )

        let railWorldSolid = SlideGeometryBuilder.buildLocalSlideSolid(for: railAtt)
            .transformed(by: railPart.node.transform.matrix)
        let grooveWorldSolid = SlideGeometryBuilder.buildLocalSlideSolid(for: grooveAtt)
            .transformed(by: groovePart.node.transform.matrix)

        let halfL = length * 0.5
        return DirectSlideCandidate(
            worldOrigin: worldOrigin,
            worldSlideStart: worldOrigin - uSlide * halfL,
            worldSlideEnd: worldOrigin + uSlide * halfL,
            worldSlideDir: uSlide,
            worldNormal: uOut,
            axisMode: options.axisMode,
            profile: options.profile,
            railPartID: railPart.partID,
            groovePartID: groovePart.partID,
            railPartName: railPart.node.name,
            groovePartName: groovePart.node.name,
            railAttachment: railAtt,
            grooveAttachment: grooveAtt,
            depthMM: depth,
            headWidthMM: headWidth,
            lengthMM: length,
            railGhostMesh: railWorldSolid.extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 32.0),
            grooveGhostMesh: grooveWorldSolid.extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 32.0)
        )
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
            if simd_dot(u, c) > 0.996 { return c }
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

public enum SlideOperations {
    /// Finds both linked parts (Rail and Groove) belonging to a slide `groupID`.
    public static func findSlidePair(
        groupID: UUID,
        in parts: [PartNode]
    ) -> (idxRail: Int, slideIdxRail: Int, idxGroove: Int, slideIdxGroove: Int)? {
        var foundR: (Int, Int)?
        var foundG: (Int, Int)?
        for (pi, part) in parts.enumerated() {
            for (si, s) in part.slides.enumerated() where s.groupID == groupID {
                if s.role == .rail { foundR = (pi, si) }
                else { foundG = (pi, si) }
            }
        }
        guard let r = foundR, let g = foundG else { return nil }
        return (r.0, r.1, g.0, g.1)
    }

    /// Updates parameters (profile, depth, width, length, clearance, end-stop) across BOTH Rail and Groove in sync!
    public static func updateLinkedSlide(
        groupID: UUID,
        in parts: inout [PartNode],
        mutate: (inout SlideAttachment) -> Void
    ) {
        guard let pair = findSlidePair(groupID: groupID, in: parts) else { return }
        var rail = parts[pair.idxRail].slides[pair.slideIdxRail]
        var groove = parts[pair.idxGroove].slides[pair.slideIdxGroove]

        mutate(&rail)
        rail.depth = max(2.0, rail.depth)
        rail.headWidth = max(3.0, rail.headWidth)
        rail.length = max(3.0, rail.length)
        rail.clearance = min(max(0.10, rail.clearance), min(rail.depth * 0.28, rail.headWidth * 0.14))

        groove.profile = rail.profile
        groove.depth = rail.depth
        groove.headWidth = rail.headWidth
        groove.length = rail.length
        groove.clearance = rail.clearance
        groove.hasEndStop = rail.hasEndStop
        groove.name = rail.name

        parts[pair.idxRail].slides[pair.slideIdxRail] = rail
        parts[pair.idxGroove].slides[pair.slideIdxGroove] = groove
    }

    /// Swaps which object has the protruding Rail vs the recessed Groove cleanly in place!
    public static func swapRailAndGroove(groupID: UUID, in parts: inout [PartNode]) {
        guard let pair = findSlidePair(groupID: groupID, in: parts) else { return }
        // Reset any test slide offset first so swap aligns cleanly at 0 mm
        _ = setTestSlideOffset(groupID: groupID, newOffsetMM: 0.0, in: &parts)

        var oldRail = parts[pair.idxRail].slides[pair.slideIdxRail]
        var oldGroove = parts[pair.idxGroove].slides[pair.slideIdxGroove]

        let gap = oldRail.seamGap
        // Shift origin across seamGap onto the old Rail part's mating face, and flip insertDirection!
        let matR = parts[pair.idxRail].transform.matrix
        let invR = parts[pair.idxRail].transform.inverseMatrix
        let invG = parts[pair.idxGroove].transform.inverseMatrix

        let oldWorldOrigin = matR.transformPoint(oldRail.origin)
        let oldWorldInsert = matR.transformDirection(oldRail.insertDirection)
        let newWorldInsert = -oldWorldInsert
        let newWorldOrigin = oldWorldOrigin - oldWorldInsert * gap

        oldRail.role = .groove
        oldRail.origin = invR.transformPoint(newWorldOrigin)
        oldRail.insertDirection = invR.transformDirection(newWorldInsert)

        oldGroove.role = .rail
        oldGroove.origin = invG.transformPoint(newWorldOrigin)
        oldGroove.insertDirection = invG.transformDirection(newWorldInsert)

        parts[pair.idxRail].slides[pair.slideIdxRail] = oldRail
        parts[pair.idxGroove].slides[pair.slideIdxGroove] = oldGroove
    }

    /// Slides the Rail part smoothly along the exact world slide axis (`0 mm` = locked flush; `+mm` slides out the open end)!
    @discardableResult
    public static func setTestSlideOffset(
        groupID: UUID,
        newOffsetMM: Double,
        in parts: inout [PartNode]
    ) -> Bool {
        guard let pair = findSlidePair(groupID: groupID, in: parts) else { return false }
        let rail = parts[pair.idxRail].slides[pair.slideIdxRail]
        let clamped = max(rail.hasEndStop ? 0.0 : -80.0, min(80.0, newOffsetMM))
        let delta = clamped - rail.testSlideMM
        guard abs(delta) > 1e-5 else { return true }

        let matG = parts[pair.idxGroove].transform.matrix
        let worldSlideDir = matG.transformDirection(parts[pair.idxGroove].slides[pair.slideIdxGroove].slideDirection)
        parts[pair.idxRail].transform.position += worldSlideDir * delta

        parts[pair.idxRail].slides[pair.slideIdxRail].testSlideMM = clamped
        parts[pair.idxGroove].slides[pair.slideIdxGroove].testSlideMM = clamped
        return true
    }

    /// Nudges a placed slide along the seam (perpendicular to insertDirection & slideDirection for Drop-In, or along slideDirection).
    public static func nudgeAlongWidth(groupID: UUID, deltaMM: Double, in parts: inout [PartNode]) {
        guard let pair = findSlidePair(groupID: groupID, in: parts) else { return }
        let basisR = SlideGeometryBuilder.canonicalBasis(for: parts[pair.idxRail].slides[pair.slideIdxRail])
        let basisG = SlideGeometryBuilder.canonicalBasis(for: parts[pair.idxGroove].slides[pair.slideIdxGroove])
        parts[pair.idxRail].slides[pair.slideIdxRail].origin += basisR.y * deltaMM
        parts[pair.idxGroove].slides[pair.slideIdxGroove].origin += basisG.y * deltaMM
    }

    /// Removes both the Rail and Groove sides of a slide cleanly, restoring both parts untouched.
    @discardableResult
    public static func removeSlide(groupID: UUID, in parts: inout [PartNode]) -> Int {
        _ = setTestSlideOffset(groupID: groupID, newOffsetMM: 0.0, in: &parts)
        var removed = 0
        for i in parts.indices {
            let before = parts[i].slides.count
            parts[i].slides.removeAll { $0.groupID == groupID }
            removed += before - parts[i].slides.count
        }
        return removed
    }
}
