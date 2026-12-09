import Foundation
import simd

public struct HingeBuildOptions: Equatable, Sendable {
    public var mode: HingeMode
    /// When `nil`, automatically sizes barrel diameter to fit the thinner part (`7...12 mm`).
    public var barrelDiameter: Double?
    /// When `nil`, spans the full flat shared edge; when set, places a hinge of this exact length centered at your click spot.
    public var lengthMM: Double?
    public var knuckleCount: Int
    public var clearance: Double
    public var pinDiameter: Double
    public var spawnMatchingPin: Bool
    /// For opposing edge picks: snaps Piece 2 cleanly across the barrel gap. Ignored for same-side exterior clicks (which keep both objects in place).
    public var autoAlignParts: Bool

    public init(
        mode: HingeMode = .printInPlace,
        barrelDiameter: Double? = nil,
        lengthMM: Double? = nil,
        knuckleCount: Int = 5,
        clearance: Double = 0.35,
        pinDiameter: Double = 3.0,
        spawnMatchingPin: Bool = true,
        autoAlignParts: Bool = true
    ) {
        self.mode = mode
        self.barrelDiameter = barrelDiameter
        self.lengthMM = lengthMM
        self.knuckleCount = knuckleCount
        self.clearance = clearance
        self.pinDiameter = pinDiameter
        self.spawnMatchingPin = spawnMatchingPin
        self.autoAlignParts = autoAlignParts
    }
}

public struct HingePreviewInfo: Equatable, Sendable {
    public var placement: HingePlacement
    public var worldStart: SIMD3<Double>
    public var worldEnd: SIMD3<Double>
    public var worldCenter: SIMD3<Double>
    public var barrelDiameterMM: Double
    public var lengthMM: Double
}

public struct HingeCreationResult: Sendable {
    public var groupID: UUID
    public var partAID: UUID
    public var partBID: UUID
    public var spawnedPinID: UUID?
    public var placement: HingePlacement
    public var lengthMM: Double
    public var barrelDiameterMM: Double
    public var knuckleCount: Int
    public var mode: HingeMode
}

public enum HingeGeometryBuilder {
    /// Builds the watertight hinge knuckle geometry for a single attachment in host-local coordinates
    /// and unions it cleanly onto `hostSolid`.
    public static func apply(
        attachment: HingeAttachment,
        to hostSolid: ManifoldSolid
    ) -> ManifoldSolid {
        let hingeSolid = buildLocalHingeSolid(for: attachment)
        guard !hingeSolid.isEmpty else { return hostSolid }
        if hostSolid.isEmpty { return hingeSolid }
        return hostSolid.union(hingeSolid)
    }

    /// Builds ONLY the hinge solid in host-local coordinates (useful for previews and testing).
    public static func buildLocalHingeSolid(for att: HingeAttachment) -> ManifoldSolid {
        let D = max(5.0, att.barrelDiameter)
        let R = D * 0.5
        let c = min(max(0.15, att.clearance), R * 0.25)
        let L = max(8.0, att.length)

        // Ensure odd knuckle count >= 3 with sturdy minimum segment length (>= 2.2 mm)
        var N = max(3, att.knuckleCount)
        if N % 2 == 0 { N += 1 }
        while N > 3 && (L - Double(N - 1) * c) / Double(N) < 2.2 {
            N -= 2
        }
        let segLen = max(1.5, (L - Double(N - 1) * c) / Double(N))

        func segBounds(_ i: Int) -> (s0: Double, s1: Double, mid: Double) {
            let s0 = -L * 0.5 + Double(i) * (segLen + c)
            let s1 = s0 + segLen
            return (s0, s1, (s0 + s1) * 0.5)
        }

        // Right-handed canonical hinge frame:
        //   Z = uAxis (barrel axis, identical world direction on Leaf A and Leaf B)
        //   Y = uUp   (bed-up for edge hinges; across-seam A->B direction for same-side surface hinges)
        //   X = cross(Y, Z)  => det(X, Y, Z) == +1.0 ALWAYS (never reflects!)
        let basis = canonicalBasis(for: att)
        let inSign: Double = simd_dot(basis.inward, basis.x) >= 0 ? 1.0 : -1.0

        // Mounting tang vertical span clamped cleanly inside barrel height [-R, +R]
        let barrelTangBottom = max(-R, min(R - 0.8, att.tangBottomOffset))
        let barrelTangTop = min(R, max(barrelTangBottom + 0.8, att.tangTopOffset))
        let tangHeight = max(0.8, barrelTangTop - barrelTangBottom)
        let tangMidY = (barrelTangBottom + barrelTangTop) * 0.5
        let tangWidth = max(R + 0.4, att.edgeOffset + max(0.5, att.weldDepth))
        let tangMidX = inSign * (tangWidth * 0.5)

        // Optional flush mounting foot when bridging a wider gap in same-side surface mode
        let needsLowerFoot = att.placement == .sameSideSurface && (att.tangBottomOffset < -R - 0.2)
        let needsUpperFoot = att.placement == .sameSideSurface && (att.tangTopOffset > R + 0.2)
        let footThicknessX = min(tangWidth, max(2.2, att.weldDepth + 1.8))
        let footMidX = inSign * (tangWidth - footThicknessX * 0.5)

        let radialSegs = 44
        var solidPieces: [ManifoldSolid] = []
        var myIndices: [Int] = []
        for i in 0..<N {
            let belongsToMe = (att.side == .leafA) ? (i % 2 == 0) : (i % 2 == 1)
            if belongsToMe {
                myIndices.append(i)
            }
        }
        guard !myIndices.isEmpty else { return .empty() }

        // 1. Build outer cylindrical barrels + mounting tangs for this leaf's knuckles
        for i in myIndices {
            let seg = segBounds(i)
            let barrel = ManifoldSolid.cylinder(
                bottomDiameter: D,
                topDiameter: D,
                height: segLen,
                segments: radialSegs
            ).transformed(by: .translation(SIMD3<Double>(0, 0, seg.mid)))

            let tang = ManifoldSolid.box(
                width: tangWidth,
                depth: tangHeight,
                height: segLen
            ).transformed(by: .translation(SIMD3<Double>(tangMidX, tangMidY, seg.mid)))

            solidPieces.append(barrel)
            solidPieces.append(tang)

            if needsLowerFoot {
                let footMinY = att.tangBottomOffset
                let footMaxY = min(barrelTangTop, -R + 1.2)
                let fH = max(0.8, footMaxY - footMinY)
                let foot = ManifoldSolid.box(
                    width: footThicknessX,
                    depth: fH,
                    height: segLen
                ).transformed(by: .translation(SIMD3<Double>(footMidX, (footMinY + footMaxY) * 0.5, seg.mid)))
                solidPieces.append(foot)
            }
            if needsUpperFoot {
                let footMinY = max(barrelTangBottom, R - 1.2)
                let footMaxY = att.tangTopOffset
                let fH = max(0.8, footMaxY - footMinY)
                let foot = ManifoldSolid.box(
                    width: footThicknessX,
                    depth: fH,
                    height: segLen
                ).transformed(by: .translation(SIMD3<Double>(footMidX, (footMinY + footMaxY) * 0.5, seg.mid)))
                solidPieces.append(foot)
            }
        }

        var localResult: ManifoldSolid

        switch att.mode {
        case .printInPlace:
            // Self-supporting 45-degree double-cone captive axle:
            //   - Leaf A carries outer knuckles + continuous central axle + 45° reinforcing cones
            //   - Leaf B carries inner hollow knuckles with bore + matching 45° clearance pockets
            let pinR = max(0.9, min(R * 0.44, R - c - 1.15))
            let shoulderR = min(R - c - 0.55, pinR + min(R * 0.22, segLen * 0.28))
            let coneH = max(0.0, shoulderR - pinR)

            if att.side == .leafA {
                let zStart = segBounds(0).mid
                let zEnd = segBounds(N - 1).mid
                let axleLen = max(1.0, zEnd - zStart)
                let axle = ManifoldSolid.cylinder(
                    bottomDiameter: pinR * 2.0,
                    topDiameter: pinR * 2.0,
                    height: axleLen,
                    segments: radialSegs
                ).transformed(by: .translation(SIMD3<Double>(0, 0, (zStart + zEnd) * 0.5)))
                solidPieces.append(axle)

                if coneH > 0.12 {
                    let weldLap = 0.15
                    for i in myIndices {
                        let seg = segBounds(i)
                        if i < N - 1 {
                            let collar = ManifoldSolid.cylinder(
                                bottomDiameter: shoulderR * 2.0,
                                topDiameter: shoulderR * 2.0,
                                height: weldLap,
                                segments: radialSegs
                            ).transformed(by: .translation(SIMD3<Double>(0, 0, seg.s1 - weldLap * 0.5)))
                            let cone = ManifoldSolid.cylinder(
                                bottomDiameter: shoulderR * 2.0,
                                topDiameter: pinR * 2.0,
                                height: coneH,
                                segments: radialSegs
                            ).transformed(by: .translation(SIMD3<Double>(0, 0, seg.s1 + coneH * 0.5)))
                            solidPieces.append(collar)
                            solidPieces.append(cone)
                        }
                        if i > 0 {
                            let collar = ManifoldSolid.cylinder(
                                bottomDiameter: shoulderR * 2.0,
                                topDiameter: shoulderR * 2.0,
                                height: weldLap,
                                segments: radialSegs
                            ).transformed(by: .translation(SIMD3<Double>(0, 0, seg.s0 + weldLap * 0.5)))
                            let cone = ManifoldSolid.cylinder(
                                bottomDiameter: pinR * 2.0,
                                topDiameter: shoulderR * 2.0,
                                height: coneH,
                                segments: radialSegs
                            ).transformed(by: .translation(SIMD3<Double>(0, 0, seg.s0 - coneH * 0.5)))
                            solidPieces.append(collar)
                            solidPieces.append(cone)
                        }
                    }
                }
                localResult = ManifoldSolid.unionBatch(solidPieces)
            } else {
                let rawKnuckles = ManifoldSolid.unionBatch(solidPieces)
                let boreR = pinR + c
                let socketEntryR = shoulderR + 0.42 * c
                let socketH = max(0.0, socketEntryR - boreR)
                let overshoot = 0.25

                var cutters: [ManifoldSolid] = []
                for i in myIndices {
                    let seg = segBounds(i)
                    let bore = ManifoldSolid.cylinder(
                        bottomDiameter: boreR * 2.0,
                        topDiameter: boreR * 2.0,
                        height: segLen + overshoot * 2.0,
                        segments: radialSegs
                    ).transformed(by: .translation(SIMD3<Double>(0, 0, seg.mid)))
                    cutters.append(bore)

                    if socketH > 0.05 {
                        let totalConeH = socketH + overshoot
                        let outerR = socketEntryR + overshoot
                        let leftPocket = ManifoldSolid.cylinder(
                            bottomDiameter: outerR * 2.0,
                            topDiameter: boreR * 2.0,
                            height: totalConeH,
                            segments: radialSegs
                        ).transformed(by: .translation(SIMD3<Double>(0, 0, seg.s0 - overshoot + totalConeH * 0.5)))
                        let rightPocket = ManifoldSolid.cylinder(
                            bottomDiameter: boreR * 2.0,
                            topDiameter: outerR * 2.0,
                            height: totalConeH,
                            segments: radialSegs
                        ).transformed(by: .translation(SIMD3<Double>(0, 0, seg.s1 + overshoot - totalConeH * 0.5)))
                        cutters.append(leftPocket)
                        cutters.append(rightPocket)
                    }
                }
                localResult = rawKnuckles.subtracting(ManifoldSolid.unionBatch(cutters))
            }

        case .removablePin:
            let rawKnuckles = ManifoldSolid.unionBatch(solidPieces)
            let boreDia = min(D - 1.4, max(1.2, att.pinDiameter + c))
            let throughBore = ManifoldSolid.cylinder(
                bottomDiameter: boreDia,
                topDiameter: boreDia,
                height: L + 2.0,
                segments: radialSegs
            )
            localResult = rawKnuckles.subtracting(throughBore)
        }

        let toHost = simd_double4x4(columns: (
            SIMD4<Double>(basis.x.x, basis.x.y, basis.x.z, 0),
            SIMD4<Double>(basis.y.x, basis.y.y, basis.y.z, 0),
            SIMD4<Double>(basis.z.x, basis.z.y, basis.z.z, 0),
            SIMD4<Double>(att.axisCenter.x, att.axisCenter.y, att.axisCenter.z, 1)
        ))
        return localResult.transformed(by: toHost)
    }

    public static func canonicalBasis(for att: HingeAttachment) -> (x: SIMD3<Double>, y: SIMD3<Double>, z: SIMD3<Double>, inward: SIMD3<Double>) {
        let z = simd_length(att.axisDirection) > 1e-6 ? simd_normalize(att.axisDirection) : SIMD3<Double>(0, 1, 0)
        var rawY = att.upDirection - z * simd_dot(att.upDirection, z)
        if simd_length(rawY) < 1e-6 {
            let fallback: SIMD3<Double> = abs(z.z) < 0.9 ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(1, 0, 0)
            rawY = fallback - z * simd_dot(fallback, z)
        }
        let y = simd_normalize(rawY)
        let x = simd_normalize(simd_cross(y, z))

        var rawIn = att.inwardDirection - z * simd_dot(att.inwardDirection, z)
        if simd_length(rawIn) < 1e-6 {
            rawIn = x
        }
        let inward = simd_normalize(rawIn)
        return (x, y, z, inward)
    }
}

public enum HingeOperations {
    /// Detects whether two clicked points represent a **Same-Side Exterior Hinge**
    /// (both clicks on the same shared face plane, e.g. Box + Lid on Front wall, two plates on Top face, Door + Frame)
    /// vs. an **Edge-Between Hinge** (opposing or separate sides).
    public static func detectPlacement(faceA: FacePick, faceB: FacePick) -> HingePlacement {
        let nA = simd_normalize(faceA.worldNormal)
        let nB = simd_normalize(faceB.worldNormal)
        guard simd_dot(nA, nB) > 0.55 else {
            return .edgeBetween
        }
        let uOut = simd_normalize(nA + nB)
        let delta = faceB.worldPoint - faceA.worldPoint
        let stepOut = abs(simd_dot(delta, uOut))
        let tangentDist = simd_length(delta - uOut * simd_dot(delta, uOut))
        if tangentDist > 0.5 && stepOut <= max(12.0, tangentDist * 0.65) {
            return .sameSideSurface
        }
        return .edgeBetween
    }

    /// Lightweight live preview for Step 2 hover showing exactly where the hinge barrel will sit.
    public static func previewConnection(
        faceA: FacePick,
        faceB: FacePick,
        evaluatedA: EvaluatedPart,
        evaluatedB: EvaluatedPart,
        options: HingeBuildOptions
    ) -> HingePreviewInfo? {
        guard faceA.partID != faceB.partID else { return nil }
        let placement = detectPlacement(faceA: faceA, faceB: faceB)

        if placement == .sameSideSurface {
            let geom = computeSameSideGeometry(
                faceA: faceA,
                faceB: faceB,
                evaluatedA: evaluatedA,
                evaluatedB: evaluatedB,
                options: options
            )
            let halfL = geom.hingeLength * 0.5
            return HingePreviewInfo(
                placement: .sameSideSurface,
                worldStart: geom.worldAxisCenter - geom.uAxis * halfL,
                worldEnd: geom.worldAxisCenter + geom.uAxis * halfL,
                worldCenter: geom.worldAxisCenter,
                barrelDiameterMM: geom.barrelD,
                lengthMM: geom.hingeLength
            )
        } else {
            // Preview along Piece A's chosen edge right at the clicked spot
            let nA = simd_normalize(faceA.worldNormal)
            let bedUp = SIMD3<Double>(0, 0, 1)
            let isSideA = abs(nA.z) < 0.72
            let uOut: SIMD3<Double>
            let uUp: SIMD3<Double>
            let uAxis: SIMD3<Double>
            if isSideA {
                let horiz = SIMD3<Double>(nA.x, nA.y, 0)
                uOut = simd_length(horiz) > 1e-6 ? simd_normalize(horiz) : SIMD3<Double>(1, 0, 0)
                uUp = bedUp
                uAxis = simd_normalize(simd_cross(uUp, uOut))
            } else {
                uOut = nA
                let sz = evaluatedA.boundingBox.size
                let horizAxis: SIMD3<Double> = sz.x >= sz.y ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
                uAxis = simd_normalize(horizAxis - uOut * simd_dot(horizAxis, uOut))
                uUp = simd_normalize(simd_cross(uOut, uAxis))
            }

            let cornersA = boundingCorners(evaluatedA.boundingBox)
            let projAxisA = projectionRange(cornersA, onto: uAxis)
            let projUpA = projectionRange(cornersA, onto: uUp)
            let heightA = max(1.0, projUpA.max - projUpA.min)
            let barrelD = max(5.0, options.barrelDiameter ?? max(7.0, min(12.0, (heightA * 2.0).rounded() / 2.0)))
            let barrelR = barrelD * 0.5
            let clearance = min(max(0.15, options.clearance), barrelR * 0.25)

            let spanA = max(4.0, projAxisA.max - projAxisA.min)
            let desiredL = options.lengthMM.map { max(10.0, min($0, spanA)) } ?? spanA
            let clickAxis = simd_dot(faceA.worldPoint, uAxis)
            let clampedAxis = clampCenter(clickAxis, halfSpan: desiredL * 0.5, minBound: projAxisA.min, maxBound: projAxisA.max)

            let faceAU = simd_dot(faceA.worldPoint, uOut)
            let centerU = faceAU + barrelR + clearance

            let clickUp = simd_dot(faceA.worldPoint, uUp)
            let centerUp: Double
            if heightA > barrelD + 2.5 && (clickUp - projUpA.min) > barrelD * 0.85 {
                centerUp = clampCenter(clickUp, halfSpan: barrelR, minBound: projUpA.min, maxBound: projUpA.max)
            } else {
                centerUp = projUpA.min + barrelR
            }

            let center = uOut * centerU + uAxis * clampedAxis + uUp * centerUp
            let halfL = desiredL * 0.5
            return HingePreviewInfo(
                placement: .edgeBetween,
                worldStart: center - uAxis * halfL,
                worldEnd: center + uAxis * halfL,
                worldCenter: center,
                barrelDiameterMM: barrelD,
                lengthMM: desiredL
            )
        }
    }

    /// Connects `faceA` on Piece A and `faceB` on Piece B with a 3D-printable barrel hinge.
    /// - When clicking the **same outer side** on both pieces, keeps both objects right where they sit and builds
    ///   a Same-Side Exterior Hinge centered right where you clicked across the seam!
    /// - When clicking **facing / separate sides**, places the hinge right at your click spot (and optionally
    ///   brings Piece B flush across the barrel gap if `autoAlignParts == true`).
    @discardableResult
    public static func connectWithHinge(
        faceA: FacePick,
        faceB: FacePick,
        evaluatedA: EvaluatedPart,
        evaluatedB: EvaluatedPart,
        options: HingeBuildOptions,
        pinColor: PartColor = .slate,
        in parts: inout [PartNode]
    ) -> HingeCreationResult? {
        guard faceA.partID != faceB.partID else { return nil }
        guard let idxA = parts.firstIndex(where: { $0.id == faceA.partID }),
              let idxB = parts.firstIndex(where: { $0.id == faceB.partID }) else {
            return nil
        }

        let placement = detectPlacement(faceA: faceA, faceB: faceB)
        if placement == .sameSideSurface {
            return connectSameSideSurface(
                faceA: faceA,
                faceB: faceB,
                idxA: idxA,
                idxB: idxB,
                evaluatedA: evaluatedA,
                evaluatedB: evaluatedB,
                options: options,
                pinColor: pinColor,
                in: &parts
            )
        } else {
            return connectEdgeBetween(
                faceA: faceA,
                faceB: faceB,
                idxA: idxA,
                idxB: idxB,
                evaluatedA: evaluatedA,
                evaluatedB: evaluatedB,
                options: options,
                pinColor: pinColor,
                in: &parts
            )
        }
    }

    // MARK: - Placement 1: Same-Side Exterior Surface Hinge (right where clicked, zero movement of objects!)

    private struct SameSideGeom {
        var uOut: SIMD3<Double>
        var uSep: SIMD3<Double>
        var uAxis: SIMD3<Double>
        var worldAxisCenter: SIMD3<Double>
        var barrelD: Double
        var clearance: Double
        var hingeLength: Double
        var knuckleCount: Int
        var edgeOffsetA: Double
        var edgeOffsetB: Double
        var tangBottomA: Double
        var tangTopA: Double
        var tangBottomB: Double
        var tangTopB: Double
        var weldDepthA: Double
        var weldDepthB: Double
    }

    private static func computeSameSideGeometry(
        faceA: FacePick,
        faceB: FacePick,
        evaluatedA: EvaluatedPart,
        evaluatedB: EvaluatedPart,
        options: HingeBuildOptions
    ) -> SameSideGeom {
        let nA = simd_normalize(faceA.worldNormal)
        let nB = simd_normalize(faceB.worldNormal)
        let uOut = simd_normalize(nA + nB)

        // Build clean cardinal-aligned orthogonal tangent axes (t1, t2) on the shared face
        let ref: SIMD3<Double> = abs(uOut.z) < 0.85 ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0)
        let t1 = simd_normalize(simd_cross(ref, uOut))
        let t2 = simd_normalize(simd_cross(uOut, t1))

        let cornersA = boundingCorners(evaluatedA.boundingBox)
        let cornersB = boundingCorners(evaluatedB.boundingBox)

        let clickDelta = faceB.worldPoint - faceA.worldPoint
        let clickTan = clickDelta - uOut * simd_dot(clickDelta, uOut)

        // Determine the true seam-crossing axis `uSep` by checking which tangent axis separates Box A and Box B
        let r1A = projectionRange(cornersA, onto: t1)
        let r1B = projectionRange(cornersB, onto: t1)
        let r2A = projectionRange(cornersA, onto: t2)
        let r2B = projectionRange(cornersB, onto: t2)

        let sep1 = max(r1B.min - r1A.max, r1A.min - r1B.max)
        let sep2 = max(r2B.min - r2A.max, r2A.min - r2B.max)

        let chosenBaseAxis: SIMD3<Double>
        if abs(sep1 - sep2) > 1.0 {
            chosenBaseAxis = sep1 > sep2 ? t1 : t2
        } else {
            chosenBaseAxis = abs(simd_dot(clickTan, t1)) >= abs(simd_dot(clickTan, t2)) ? t1 : t2
        }

        // Orient `uSep` from Piece A toward Piece B
        let dirSign: Double
        let centerDiff = simd_dot(evaluatedB.boundingBox.center - evaluatedA.boundingBox.center, chosenBaseAxis)
        if abs(centerDiff) > 0.2 {
            dirSign = centerDiff >= 0 ? 1.0 : -1.0
        } else {
            dirSign = simd_dot(clickTan, chosenBaseAxis) >= 0 ? 1.0 : -1.0
        }
        let uSep = chosenBaseAxis * dirSign
        let uAxis = simd_normalize(simd_cross(uOut, uSep))

        // Projections along (uOut, uSep, uAxis)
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

        // Shared overlapping span along the hinge barrel axis
        let overlapMin = max(projAxisA.min, projAxisB.min)
        let overlapMax = min(projAxisA.max, projAxisB.max)
        let sharedMin: Double
        let sharedMax: Double
        if overlapMax - overlapMin >= 8.0 {
            sharedMin = overlapMin
            sharedMax = overlapMax
        } else {
            sharedMin = min(projAxisA.min, projAxisB.min)
            sharedMax = max(projAxisA.max, projAxisB.max)
        }
        let cornerMarginA = roundedCornerMargin(for: evaluatedA.node)
        let cornerMarginB = roundedCornerMargin(for: evaluatedB.node)
        let rawSharedSpan = max(8.0, sharedMax - sharedMin)
        let safeMargin = min(max(cornerMarginA, cornerMarginB), max(0.0, (rawSharedSpan - 12.0) * 0.45))
        let flatMin = sharedMin + safeMargin
        let flatMax = sharedMax - safeMargin
        let flatSpan = max(8.0, flatMax - flatMin)

        // Barrel diameter (default compact 7..10 mm suited for exterior mounting, clamped cleanly to available face depth)
        let minFaceWidth = min(spanSepA, spanSepB)
        let autoBarrelD = max(6.0, min(10.0, (minFaceWidth * 0.65 * 2.0).rounded() / 2.0))
        let barrelD = max(5.0, options.barrelDiameter ?? autoBarrelD)
        let barrelR = barrelD * 0.5
        let clearance = min(max(0.15, options.clearance), barrelR * 0.25)

        // Hinge length: honor user's explicit lengthMM (centered right where clicked!) or full flat span
        let rawLength: Double
        if let requested = options.lengthMM {
            rawLength = max(10.0, min(requested, flatSpan))
        } else {
            rawLength = flatSpan
        }
        let hingeLength = max(8.0, (rawLength * 2.0).rounded() / 2.0)

        var knuckleCount = max(3, options.knuckleCount)
        if knuckleCount % 2 == 0 { knuckleCount += 1 }
        while knuckleCount > 3 && (hingeLength - Double(knuckleCount - 1) * clearance) / Double(knuckleCount) < 2.2 {
            knuckleCount -= 2
        }

        // Exact position along uAxis: centered RIGHT at the midpoint of the user's two click points!
        let clickAxisMid = (simd_dot(faceA.worldPoint, uAxis) + simd_dot(faceB.worldPoint, uAxis)) * 0.5
        let hingeCenterAxis = clampCenter(clickAxisMid, halfSpan: hingeLength * 0.5, minBound: flatMin, maxBound: flatMax)

        // Exact seam position along uSep (between Piece A's near edge and Piece B's near edge)
        let seamGap = projSepB.min - projSepA.max
        let seamSep: Double
        if seamGap >= -2.0 && seamGap <= barrelD * 2.5 {
            seamSep = (projSepA.max + projSepB.min) * 0.5
        } else {
            seamSep = (simd_dot(faceA.worldPoint, uSep) + simd_dot(faceB.worldPoint, uSep)) * 0.5
        }

        // Exact outward barrel position along uOut (sits cleanly outside the clicked outer faces by barrelR + clearance)
        let faceOutA = simd_dot(faceA.worldPoint, uOut)
        let faceOutB = simd_dot(faceB.worldPoint, uOut)
        let frontMostOut = max(faceOutA, faceOutB)
        let hingeCenterOut = frontMostOut + barrelR + clearance

        let edgeOffsetA = max(barrelR + clearance, hingeCenterOut - faceOutA)
        let edgeOffsetB = max(barrelR + clearance, hingeCenterOut - faceOutB)
        let weldDepthA = min(1.5, max(0.7, depthA * 0.22))
        let weldDepthB = min(1.5, max(0.7, depthB * 0.22))

        // Tang spans along uSep (local Y):
        //   Leaf A lives strictly on Piece A's (-uSep) side, at least `clearance` away from Piece B!
        //   Leaf B lives strictly on Piece B's (+uSep) side, at least `clearance` away from Piece A!
        let edgeA_rel = projSepA.max - seamSep // <= 0 when separated/touching
        let farA_rel = projSepA.min - seamSep
        let edgeB_rel = projSepB.min - seamSep // >= 0 when separated/touching
        let farB_rel = projSepB.max - seamSep

        let tangTopA = min(-clearance, edgeB_rel - clearance)
        let desiredBottomA = min(-barrelR, edgeA_rel - max(2.8, barrelR * 0.85))
        let tangBottomA = min(tangTopA - 1.2, max(farA_rel, desiredBottomA))

        let tangBottomB = max(clearance, edgeA_rel + clearance)
        let desiredTopB = max(barrelR, edgeB_rel + max(2.8, barrelR * 0.85))
        let tangTopB = max(tangBottomB + 1.2, min(farB_rel, desiredTopB))

        let worldAxisCenter = uOut * hingeCenterOut + uSep * seamSep + uAxis * hingeCenterAxis

        return SameSideGeom(
            uOut: uOut,
            uSep: uSep,
            uAxis: uAxis,
            worldAxisCenter: worldAxisCenter,
            barrelD: barrelD,
            clearance: clearance,
            hingeLength: hingeLength,
            knuckleCount: knuckleCount,
            edgeOffsetA: edgeOffsetA,
            edgeOffsetB: edgeOffsetB,
            tangBottomA: tangBottomA,
            tangTopA: tangTopA,
            tangBottomB: tangBottomB,
            tangTopB: tangTopB,
            weldDepthA: weldDepthA,
            weldDepthB: weldDepthB
        )
    }

    private static func connectSameSideSurface(
        faceA: FacePick,
        faceB: FacePick,
        idxA: Int,
        idxB: Int,
        evaluatedA: EvaluatedPart,
        evaluatedB: EvaluatedPart,
        options: HingeBuildOptions,
        pinColor: PartColor,
        in parts: inout [PartNode]
    ) -> HingeCreationResult {
        let geom = computeSameSideGeometry(
            faceA: faceA,
            faceB: faceB,
            evaluatedA: evaluatedA,
            evaluatedB: evaluatedB,
            options: options
        )

        let invA = parts[idxA].transform.inverseMatrix
        let invB = parts[idxB].transform.inverseMatrix
        let groupID = UUID()
        let hingeIndex = parts[idxA].hinges.count + 1
        let hingeName = hingeIndex == 1 ? "Hinge" : "Hinge \(hingeIndex)"
        let safePinDia = min(geom.barrelD - 1.6, max(1.2, options.pinDiameter))

        // Both Leaf A and Leaf B have inwardDirection = -uOut (into the shared face) and upDirection = uSep (A -> B)!
        let attA = HingeAttachment(
            groupID: groupID,
            name: hingeName,
            side: .leafA,
            placement: .sameSideSurface,
            mode: options.mode,
            axisCenter: invA.transformPoint(geom.worldAxisCenter),
            axisDirection: invA.transformDirection(geom.uAxis),
            inwardDirection: invA.transformDirection(-geom.uOut),
            upDirection: invA.transformDirection(geom.uSep),
            length: geom.hingeLength,
            barrelDiameter: geom.barrelD,
            knuckleCount: geom.knuckleCount,
            clearance: geom.clearance,
            pinDiameter: safePinDia,
            edgeOffset: geom.edgeOffsetA,
            tangBottomOffset: geom.tangBottomA,
            tangTopOffset: geom.tangTopA,
            weldDepth: geom.weldDepthA,
            testAngleDeg: 0.0
        )

        let attB = HingeAttachment(
            groupID: groupID,
            name: hingeName,
            side: .leafB,
            placement: .sameSideSurface,
            mode: options.mode,
            axisCenter: invB.transformPoint(geom.worldAxisCenter),
            axisDirection: invB.transformDirection(geom.uAxis),
            inwardDirection: invB.transformDirection(-geom.uOut),
            upDirection: invB.transformDirection(geom.uSep),
            length: geom.hingeLength,
            barrelDiameter: geom.barrelD,
            knuckleCount: geom.knuckleCount,
            clearance: geom.clearance,
            pinDiameter: safePinDia,
            edgeOffset: geom.edgeOffsetB,
            tangBottomOffset: geom.tangBottomB,
            tangTopOffset: geom.tangTopB,
            weldDepth: geom.weldDepthB,
            testAngleDeg: 0.0
        )

        parts[idxA].hinges.append(attA)
        parts[idxB].hinges.append(attB)

        var spawnedPinID: UUID? = nil
        if options.mode == .removablePin && options.spawnMatchingPin {
            // Place printable pin neatly on bed beside the hinged pair
            let combinedBox = evaluatedA.boundingBox.union(evaluatedB.boundingBox)
            let spawnXY = SIMD2<Double>(combinedBox.max.x + max(14.0, geom.barrelD * 1.4), combinedBox.center.y)
            let pinNode = makeMatchingPin(for: attA, spawnXY: spawnXY, color: pinColor)
            parts.append(pinNode)
            spawnedPinID = pinNode.id
        }

        return HingeCreationResult(
            groupID: groupID,
            partAID: faceA.partID,
            partBID: faceB.partID,
            spawnedPinID: spawnedPinID,
            placement: .sameSideSurface,
            lengthMM: geom.hingeLength,
            barrelDiameterMM: geom.barrelD,
            knuckleCount: geom.knuckleCount,
            mode: options.mode
        )
    }

    // MARK: - Placement 2: Facing-Sides Edge Hinge (respects click position along edge & height!)

    private static func connectEdgeBetween(
        faceA: FacePick,
        faceB: FacePick,
        idxA: Int,
        idxB: Int,
        evaluatedA: EvaluatedPart,
        evaluatedB: EvaluatedPart,
        options: HingeBuildOptions,
        pinColor: PartColor,
        in parts: inout [PartNode]
    ) -> HingeCreationResult {
        let nA = simd_normalize(faceA.worldNormal)
        let nB = simd_normalize(faceB.worldNormal)
        let bedUp = SIMD3<Double>(0, 0, 1)
        let isSideFaceA = abs(nA.z) < 0.72
        let isSideFaceB = abs(nB.z) < 0.72

        let uOut: SIMD3<Double>
        let uUp: SIMD3<Double>
        let uAxis: SIMD3<Double>

        if isSideFaceA {
            let horizA = SIMD3<Double>(nA.x, nA.y, 0)
            uOut = simd_length(horizA) > 1e-6 ? simd_normalize(horizA) : SIMD3<Double>(1, 0, 0)
            uUp = bedUp
            uAxis = simd_normalize(simd_cross(uUp, uOut))
        } else {
            uOut = nA
            let szA = evaluatedA.boundingBox.size
            let horizAxis: SIMD3<Double> = szA.x >= szA.y ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)
            uAxis = simd_normalize(horizAxis - uOut * simd_dot(horizAxis, uOut))
            uUp = simd_normalize(simd_cross(uOut, uAxis))
        }

        var movedB = parts[idxB]
        let pivotB = evaluatedB.boundingBox.center
        var deltaRotB = simd_double4x4.identity

        if options.autoAlignParts {
            let targetNormalB = -uOut
            if isSideFaceA && isSideFaceB {
                let horizB = simd_normalize(SIMD3<Double>(nB.x, nB.y, 0))
                let dotXY = max(-1.0, min(1.0, horizB.x * targetNormalB.x + horizB.y * targetNormalB.y))
                let crossZ = horizB.x * targetNormalB.y - horizB.y * targetNormalB.x
                let yawAngle = atan2(crossZ, dotXY)
                deltaRotB = simd_double4x4.rotationZ(yawAngle)
            } else {
                deltaRotB = simd_double4x4.rotationAligning(from: nB, to: targetNormalB)
            }
            movedB.transform = movedB.transform.applyingWorldRotation(deltaRotB, around: pivotB)
        }

        let cornersA = boundingCorners(evaluatedA.boundingBox)
        let cornersB = boundingCorners(evaluatedB.boundingBox).map { pt in
            pivotB + deltaRotB.transformPoint(pt - pivotB)
        }

        let projAxisA = projectionRange(cornersA, onto: uAxis)
        let projAxisB = projectionRange(cornersB, onto: uAxis)
        let projUpA = projectionRange(cornersA, onto: uUp)
        let projUpB = projectionRange(cornersB, onto: uUp)
        let projOutA = projectionRange(cornersA, onto: uOut)
        let projOutB = projectionRange(cornersB, onto: uOut)

        let heightA = max(1.0, projUpA.max - projUpA.min)
        let heightB = max(1.0, projUpB.max - projUpB.min)
        let depthA = max(2.0, projOutA.max - projOutA.min)
        let depthB = max(2.0, projOutB.max - projOutB.min)
        let spanAxisA = max(4.0, projAxisA.max - projAxisA.min)
        let spanAxisB = max(4.0, projAxisB.max - projAxisB.min)

        let cornerMarginA = roundedCornerMargin(for: parts[idxA])
        let cornerMarginB = roundedCornerMargin(for: movedB)
        let flatSpanA = (spanAxisA - 2.0 * cornerMarginA) >= 12.0 ? (spanAxisA - 2.0 * cornerMarginA) : spanAxisA
        let flatSpanB = (spanAxisB - 2.0 * cornerMarginB) >= 12.0 ? (spanAxisB - 2.0 * cornerMarginB) : spanAxisB
        let maxSharedSpan = min(flatSpanA, flatSpanB)

        let rawLength = options.lengthMM.map { max(10.0, min($0, maxSharedSpan)) } ?? maxSharedSpan
        let hingeLength = max(10.0, (rawLength * 2.0).rounded() / 2.0)

        let minPlateH = min(heightA, heightB)
        let defaultBarrelD = max(7.0, min(12.0, (minPlateH * 2.0).rounded() / 2.0))
        let barrelD = max(5.0, options.barrelDiameter ?? defaultBarrelD)
        let barrelR = barrelD * 0.5
        let clearance = min(max(0.15, options.clearance), barrelR * 0.25)

        var knuckleCount = max(3, options.knuckleCount)
        if knuckleCount % 2 == 0 { knuckleCount += 1 }
        while knuckleCount > 3 && (hingeLength - Double(knuckleCount - 1) * clearance) / Double(knuckleCount) < 2.2 {
            knuckleCount -= 2
        }

        let faceAU = simd_dot(faceA.worldPoint, uOut)
        let rotatedFaceB = pivotB + deltaRotB.transformPoint(faceB.worldPoint - pivotB)
        let faceBU = simd_dot(rotatedFaceB, uOut)

        let edgeOffsetA: Double
        let edgeOffsetB: Double
        let hingeCenterU: Double
        let hingeCenterAxis: Double
        let hingeCenterUp: Double
        let baseBottomUp: Double

        let flatMinA = projAxisA.min + ((spanAxisA - 2.0 * cornerMarginA) >= 12.0 ? cornerMarginA : 0.0)
        let flatMaxA = projAxisA.max - ((spanAxisA - 2.0 * cornerMarginA) >= 12.0 ? cornerMarginA : 0.0)
        let clickAxisA = simd_dot(faceA.worldPoint, uAxis)
        let clickUpA = simd_dot(faceA.worldPoint, uUp)

        if options.autoAlignParts {
            edgeOffsetA = barrelR + clearance
            edgeOffsetB = barrelR + clearance
            hingeCenterU = faceAU + edgeOffsetA

            // Place hinge right at the clicked spot along Piece A's edge!
            let alignedMidA = (projAxisA.min + projAxisA.max) * 0.5
            hingeCenterAxis = options.lengthMM != nil
                ? clampCenter(clickAxisA, halfSpan: hingeLength * 0.5, minBound: flatMinA, maxBound: flatMaxA)
                : alignedMidA

            baseBottomUp = projUpA.min
            // On tall walls, honor clicked Z height; on normal plates keep flush with Z = 0 for support-free printing
            if minPlateH > barrelD + 2.5 && (clickUpA - baseBottomUp) > barrelD * 0.85 {
                hingeCenterUp = clampCenter(clickUpA, halfSpan: barrelR, minBound: baseBottomUp, maxBound: baseBottomUp + minPlateH)
            } else {
                hingeCenterUp = baseBottomUp + barrelR
            }

            let targetFaceBU = hingeCenterU + edgeOffsetB
            let deltaU = targetFaceBU - faceBU
            let deltaAxis = alignedMidA - (projAxisB.min + projAxisB.max) * 0.5
            let deltaUp = baseBottomUp - projUpB.min
            movedB.transform.position += uOut * deltaU + uAxis * deltaAxis + uUp * deltaUp
        } else {
            hingeCenterU = (faceAU + faceBU) * 0.5
            edgeOffsetA = max(barrelR + clearance, abs(hingeCenterU - faceAU))
            edgeOffsetB = max(barrelR + clearance, abs(faceBU - hingeCenterU))

            let clickAxisMid = (clickAxisA + simd_dot(rotatedFaceB, uAxis)) * 0.5
            let sharedMin = max(projAxisA.min, projAxisB.min)
            let sharedMax = min(projAxisA.max, projAxisB.max)
            if sharedMax - sharedMin >= hingeLength {
                hingeCenterAxis = clampCenter(clickAxisMid, halfSpan: hingeLength * 0.5, minBound: sharedMin, maxBound: sharedMax)
            } else {
                hingeCenterAxis = clickAxisMid
            }

            baseBottomUp = max(projUpA.min, projUpB.min)
            let topCommon = min(projUpA.max, projUpB.max)
            let clickUpMid = (clickUpA + simd_dot(rotatedFaceB, uUp)) * 0.5
            if (topCommon - baseBottomUp) > barrelD + 2.5 && (clickUpMid - baseBottomUp) > barrelD * 0.85 {
                hingeCenterUp = clampCenter(clickUpMid, halfSpan: barrelR, minBound: baseBottomUp, maxBound: topCommon)
            } else {
                hingeCenterUp = baseBottomUp + barrelR
            }
        }

        let worldAxisCenter = uOut * hingeCenterU + uAxis * hingeCenterAxis + uUp * hingeCenterUp
        let weldDepthA = min(1.5, max(0.6, depthA * 0.18))
        let weldDepthB = min(1.5, max(0.6, depthB * 0.18))

        let tangBottomA = max(-barrelR, projUpA.min - hingeCenterUp)
        let tangTopA = min(barrelR, projUpA.max - hingeCenterUp)
        let bMinUp = options.autoAlignParts ? baseBottomUp : projUpB.min
        let tangBottomB = max(-barrelR, bMinUp - hingeCenterUp)
        let tangTopB = min(barrelR, (bMinUp + heightB) - hingeCenterUp)

        let invA = parts[idxA].transform.inverseMatrix
        let invB = movedB.transform.inverseMatrix

        let groupID = UUID()
        let hingeIndex = parts[idxA].hinges.count + 1
        let hingeName = hingeIndex == 1 ? "Hinge" : "Hinge \(hingeIndex)"
        let safePinDia = min(barrelD - 1.8, max(1.2, options.pinDiameter))

        let attA = HingeAttachment(
            groupID: groupID,
            name: hingeName,
            side: .leafA,
            placement: .edgeBetween,
            mode: options.mode,
            axisCenter: invA.transformPoint(worldAxisCenter),
            axisDirection: invA.transformDirection(uAxis),
            inwardDirection: invA.transformDirection(-uOut),
            upDirection: invA.transformDirection(uUp),
            length: hingeLength,
            barrelDiameter: barrelD,
            knuckleCount: knuckleCount,
            clearance: clearance,
            pinDiameter: safePinDia,
            edgeOffset: edgeOffsetA,
            tangBottomOffset: tangBottomA,
            tangTopOffset: max(tangBottomA + 1.0, tangTopA),
            weldDepth: weldDepthA,
            testAngleDeg: 0.0
        )

        let attB = HingeAttachment(
            groupID: groupID,
            name: hingeName,
            side: .leafB,
            placement: .edgeBetween,
            mode: options.mode,
            axisCenter: invB.transformPoint(worldAxisCenter),
            axisDirection: invB.transformDirection(uAxis),
            inwardDirection: invB.transformDirection(uOut),
            upDirection: invB.transformDirection(uUp),
            length: hingeLength,
            barrelDiameter: barrelD,
            knuckleCount: knuckleCount,
            clearance: clearance,
            pinDiameter: safePinDia,
            edgeOffset: edgeOffsetB,
            tangBottomOffset: tangBottomB,
            tangTopOffset: max(tangBottomB + 1.0, tangTopB),
            weldDepth: weldDepthB,
            testAngleDeg: 0.0
        )

        parts[idxA].hinges.append(attA)
        movedB.hinges.append(attB)
        parts[idxB] = movedB

        var spawnedPinID: UUID? = nil
        if options.mode == .removablePin && options.spawnMatchingPin {
            let spawnPosWorld = worldAxisCenter + uAxis * (hingeLength * 0.5 + max(14.0, barrelD * 1.4))
            let pinNode = makeMatchingPin(
                for: attA,
                spawnXY: SIMD2<Double>(spawnPosWorld.x, spawnPosWorld.y),
                color: pinColor
            )
            parts.append(pinNode)
            spawnedPinID = pinNode.id
        }

        return HingeCreationResult(
            groupID: groupID,
            partAID: faceA.partID,
            partBID: faceB.partID,
            spawnedPinID: spawnedPinID,
            placement: .edgeBetween,
            lengthMM: hingeLength,
            barrelDiameterMM: barrelD,
            knuckleCount: knuckleCount,
            mode: options.mode
        )
    }

    /// Creates a support-free, head-down 3D-printable hinge pin sized cleanly for `attachment`.
    public static func makeMatchingPin(
        for attachment: HingeAttachment,
        spawnXY: SIMD2<Double>,
        color: PartColor = .slate
    ) -> PartNode {
        let pinDia = max(1.5, min(attachment.barrelDiameter - 1.8, attachment.pinDiameter))
        let headDia = max(pinDia + 2.4, min(attachment.barrelDiameter, pinDia * 1.7))
        let headH = max(2.2, min(4.0, pinDia * 0.75))
        let shaftLen = attachment.length + 1.2
        let tipH = min(1.5, pinDia * 0.35)
        let straightShaftLen = max(2.0, shaftLen - tipH)

        let headNode = PartNode(
            name: "Pin Head",
            color: color,
            transform: Transform3D(position: SIMD3<Double>(0, 0, headH * 0.5)),
            content: .primitive(PrimitiveSpec(
                kind: .cylinder,
                width: headDia,
                depth: headDia,
                height: headH,
                diameter: headDia,
                segments: 40
            ))
        )

        let shaftOverlap = 0.25
        let shaftNode = PartNode(
            name: "Pin Shaft",
            color: color,
            transform: Transform3D(position: SIMD3<Double>(0, 0, headH - shaftOverlap + (straightShaftLen + shaftOverlap) * 0.5)),
            content: .primitive(PrimitiveSpec(
                kind: .cylinder,
                width: pinDia,
                depth: pinDia,
                height: straightShaftLen + shaftOverlap,
                diameter: pinDia,
                segments: 40
            ))
        )

        let tipNode = PartNode(
            name: "Pin Chamfer Tip",
            color: color,
            transform: Transform3D(position: SIMD3<Double>(0, 0, headH + straightShaftLen - 0.05 + (tipH + 0.05) * 0.5)),
            content: .primitive(PrimitiveSpec(
                kind: .cone,
                width: pinDia,
                depth: pinDia,
                height: tipH + 0.05,
                diameter: pinDia,
                topDiameter: max(0.6, pinDia - tipH * 1.4),
                segments: 40
            ))
        )

        return PartNode(
            name: String(format: "Hinge Pin (Ø %.1f × %.0f mm)", pinDia, attachment.length),
            color: color,
            transform: Transform3D(position: SIMD3<Double>(spawnXY.x, spawnXY.y, 0.0)),
            content: .boolean(op: .union, children: [headNode, shaftNode, tipNode])
        )
    }

    /// Updates a linked hinge across BOTH Leaf A and Leaf B simultaneously.
    public static func updateLinkedHinge(
        groupID: UUID,
        in parts: inout [PartNode],
        mutate: (inout HingeAttachment) -> Void
    ) {
        guard let pair = findHingePair(groupID: groupID, in: parts) else { return }
        let oldAttA = parts[pair.idxA].hinges[pair.hingeIdxA]
        let oldAttB = parts[pair.idxB].hinges[pair.hingeIdxB]

        var newAttA = oldAttA
        mutate(&newAttA)
        newAttA.barrelDiameter = max(5.0, newAttA.barrelDiameter)
        newAttA.clearance = min(max(0.15, newAttA.clearance), newAttA.barrelDiameter * 0.125)
        newAttA.length = max(8.0, newAttA.length)
        if newAttA.knuckleCount < 3 { newAttA.knuckleCount = 3 }
        if newAttA.knuckleCount % 2 == 0 { newAttA.knuckleCount += 1 }
        newAttA.pinDiameter = min(newAttA.barrelDiameter - 1.6, max(1.2, newAttA.pinDiameter))

        let oldR = oldAttA.barrelDiameter * 0.5
        let newR = newAttA.barrelDiameter * 0.5
        let deltaR = newR - oldR
        let oldEdgeA = oldAttA.edgeOffset
        let newEdge = newR + newAttA.clearance
        let deltaEdge = newEdge - oldEdgeA

        var newAttB = oldAttB
        newAttB.mode = newAttA.mode
        newAttB.length = newAttA.length
        newAttB.barrelDiameter = newAttA.barrelDiameter
        newAttB.knuckleCount = newAttA.knuckleCount
        newAttB.clearance = newAttA.clearance
        newAttB.pinDiameter = newAttA.pinDiameter
        newAttB.name = newAttA.name

        if abs(deltaEdge) > 1e-6 || abs(deltaR) > 1e-6 {
            if oldAttA.placement == .sameSideSurface {
                // Exterior surface hinge: expand barrel outward off the shared face while keeping BOTH objects completely stationary!
                let deltaOut = (newR + newAttA.clearance) - (oldR + oldAttA.clearance)
                newAttA.edgeOffset = max(newR + newAttA.clearance, oldAttA.edgeOffset + deltaOut)
                newAttA.axisCenter += -newAttA.inwardDirection * deltaOut
                newAttA.tangTopOffset = min(-newAttA.clearance, oldAttA.tangTopOffset)
                newAttA.tangBottomOffset = min(newAttA.tangTopOffset - 1.2, min(-newR, oldAttA.tangBottomOffset))

                newAttB.edgeOffset = max(newR + newAttB.clearance, oldAttB.edgeOffset + deltaOut)
                newAttB.axisCenter += -newAttB.inwardDirection * deltaOut
                newAttB.tangBottomOffset = max(newAttB.clearance, oldAttB.tangBottomOffset)
                newAttB.tangTopOffset = max(newAttB.tangBottomOffset + 1.2, max(newR, oldAttB.tangTopOffset))
            } else {
                // Edge-between hinge: keep barrel bottom flush and shift Leaf B to stay coaxial
                newAttA.edgeOffset = newEdge
                newAttA.axisCenter += -newAttA.inwardDirection * deltaEdge + newAttA.upDirection * deltaR
                newAttA.tangBottomOffset = max(-newR, oldAttA.tangBottomOffset - deltaR)
                newAttA.tangTopOffset = min(newR, max(newAttA.tangBottomOffset + 1.0, oldAttA.tangTopOffset - deltaR))

                newAttB.edgeOffset = newEdge
                newAttB.axisCenter += -newAttB.inwardDirection * deltaEdge + newAttB.upDirection * deltaR
                newAttB.tangBottomOffset = max(-newR, oldAttB.tangBottomOffset - deltaR)
                newAttB.tangTopOffset = min(newR, max(newAttB.tangBottomOffset + 1.0, oldAttB.tangTopOffset - deltaR))

                let worldAxisA = parts[pair.idxA].transform.matrix.transformPoint(newAttA.axisCenter)
                let worldAxisB = parts[pair.idxB].transform.matrix.transformPoint(newAttB.axisCenter)
                parts[pair.idxB].transform.position += (worldAxisA - worldAxisB)
            }
        }

        parts[pair.idxA].hinges[pair.hingeIdxA] = newAttA
        parts[pair.idxB].hinges[pair.hingeIdxB] = newAttB
    }

    /// Smoothly swings Leaf B around the exact hinge axis to `newAngleDeg` (`0°` = placed/print-flat position).
    @discardableResult
    public static func setSwingAngle(
        groupID: UUID,
        newAngleDeg: Double,
        in parts: inout [PartNode]
    ) -> Bool {
        guard let pair = findHingePair(groupID: groupID, in: parts) else { return false }
        let attA = parts[pair.idxA].hinges[pair.hingeIdxA]
        let attB = parts[pair.idxB].hinges[pair.hingeIdxB]

        let clamped = max(-90.0, min(180.0, newAngleDeg))
        let deltaDeg = clamped - attB.testAngleDeg
        guard abs(deltaDeg) > 1e-5 else { return true }

        let matB = parts[pair.idxB].transform.matrix
        let worldAxisOrigin = matB.transformPoint(attB.axisCenter)
        let worldInwardB = matB.transformDirection(attB.inwardDirection)
        let worldUpB = matB.transformDirection(attB.upDirection)

        let foldAxisRaw = simd_cross(worldInwardB, worldUpB)
        let foldAxis = simd_length(foldAxisRaw) > 1e-6
            ? simd_normalize(foldAxisRaw)
            : matB.transformDirection(attB.axisDirection)

        let rotMat = simd_double4x4.rotation(axis: foldAxis, angleRad: deltaDeg * .pi / 180.0)
        parts[pair.idxB].transform = parts[pair.idxB].transform.applyingWorldRotation(rotMat, around: worldAxisOrigin)

        let worldAxisA = parts[pair.idxA].transform.matrix.transformPoint(attA.axisCenter)
        let newWorldAxisB = parts[pair.idxB].transform.matrix.transformPoint(attB.axisCenter)
        parts[pair.idxB].transform.position += (worldAxisA - newWorldAxisB)

        parts[pair.idxA].hinges[pair.hingeIdxA].testAngleDeg = clamped
        parts[pair.idxB].hinges[pair.hingeIdxB].testAngleDeg = clamped
        return true
    }

    /// Removes both sides of a linked hinge cleanly (restoring both parts to their original un-hinged shapes).
    @discardableResult
    public static func removeHinge(groupID: UUID, in parts: inout [PartNode]) -> Int {
        var removed = 0
        for i in parts.indices {
            let before = parts[i].hinges.count
            parts[i].hinges.removeAll { $0.groupID == groupID }
            removed += before - parts[i].hinges.count
        }
        return removed
    }

    /// Finds the top-level part indices and attachment indices for a linked hinge pair.
    public static func findHingePair(
        groupID: UUID,
        in parts: [PartNode]
    ) -> (idxA: Int, hingeIdxA: Int, idxB: Int, hingeIdxB: Int)? {
        var foundA: (Int, Int)?
        var foundB: (Int, Int)?
        for (pi, part) in parts.enumerated() {
            for (hi, h) in part.hinges.enumerated() where h.groupID == groupID {
                if h.side == .leafA { foundA = (pi, hi) }
                else { foundB = (pi, hi) }
            }
        }
        guard let a = foundA, let b = foundB else { return nil }
        return (a.0, a.1, b.0, b.1)
    }

    // MARK: - Helpers

    private static func clampCenter(_ desired: Double, halfSpan: Double, minBound: Double, maxBound: Double) -> Double {
        let lo = minBound + halfSpan
        let hi = maxBound - halfSpan
        if lo <= hi {
            return min(max(desired, lo), hi)
        }
        return (minBound + maxBound) * 0.5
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

    private static func roundedCornerMargin(for node: PartNode) -> Double {
        if case .primitive(let spec) = node.content, spec.kind == .roundedBox {
            return max(0.0, spec.cornerRadius)
        }
        return 0.0
    }
}
