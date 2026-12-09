import Foundation
import simd

// MARK: - Smart Supports Analysis & AI Recommendation Models

public struct PartOrientationScore: Codable, Equatable, Sendable, Identifiable {
    public var id: String { faceName }
    /// Which local face of the part is placed flat on Z = 0 ("bottom" = current orientation).
    public var faceName: String
    /// Local outward normal of that face (in part-local space, aligned to world -Z when laid flat).
    public var localNormalToBed: [Double]
    /// Resulting Euler rotation (deg) if applied to the part.
    public var proposedRotationDeg: [Double]
    public var overhangPercent: Double
    public var overhangAreaMM2: Double
    public var bedContactAreaMM2: Double
    public var heightMM: Double
    /// Height divided by narrowest bed-contact dimension (> 1.4 benefits from Outer Brim).
    public var slendernessRatio: Double
    public var estimatedMinimalPinCount: Int
    public var estimatedSupportGramsPLA: Double
    /// Lower is better (combines support weight, overhang %, stability, and preserves threads/vertical axes).
    public var costScore: Double
}

public struct OverhangIslandInfo: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var partID: String
    public var partName: String
    public var centroid: [Double]
    public var minZ: Double
    public var areaMM2: Double
    public var spanXMM: Double
    public var spanYMM: Double
    /// True when the narrow dimension is <= `maxBridgeSpanMM` (Creality/FDM printers bridge it cleanly with 0 supports!).
    public var isSelfBridging: Bool
    /// Floor Z directly beneath the island (0.0 = build plate, > 0 = lower model face).
    public var floorZ: Double
    /// Minimal surgical support pin coordinates `[[x, y, z]]` needed only if `!isSelfBridging`.
    public var surgicalPins: [[Double]]
}

public struct PartSmartSupportRecommendation: Codable, Equatable, Sendable, Identifiable {
    public var id: String { partID }
    public var partID: String
    public var partName: String
    public var hasVerticalThreads: Bool
    public var currentOverhangPercent: Double
    public var currentAutoSupportCount: Int
    public var currentSupportGramsPLA: Double
    public var recommendedFaceToBed: String
    public var reorientSavesSupports: Bool
    public var reorientedOverhangPercent: Double
    public var reorientedPinCount: Int
    public var minimalPinCountInCurrentPose: Int
    public var minimalSupportGramsInCurrentPose: Double
    public var skippedBridgeCount: Int
    public var recommendedBrim: Bool
    public var recommendedBrimStyle: PrintBrimStyle
    public var recommendedSupportStyle: PrintSupportStyle
    public var reason: String
    public var allOrientations: [PartOrientationScore]
    public var islands: [OverhangIslandInfo]
}

public struct SmartSupportPlan: Codable, Equatable, Sendable {
    public var headline: String
    public var summary: String
    public var usedAIModel: String?
    public var currentSupportCount: Int
    public var currentSupportGramsPLA: Double
    public var optimizedSupportCount: Int
    public var optimizedSupportGramsPLA: Double
    public var reorientedSupportCount: Int
    public var anyReorientationRecommended: Bool
    public var slicerTip: String
    public var parts: [PartSmartSupportRecommendation]
    /// Exact surgical pins ready to apply in the current orientation!
    public var surgicalPinsCurrentPose: [ManualSupportPin]
    /// Per-part target IDs for Brim & Supports!
    public var recommendedBrimPartIDs: [UUID]
    public var recommendedBrimStyle: PrintBrimStyle
    public var recommendedSupportStyle: PrintSupportStyle
    public var recommendedOrientations: [String: String] // partID -> faceName ("bottom", "top", "front", "back", "left", "right")

    public var supportPinReductionPercent: Int {
        guard currentSupportCount > 0 else { return 0 }
        let saved = max(0, currentSupportCount - optimizedSupportCount)
        return Int((Double(saved) / Double(currentSupportCount) * 100.0).rounded())
    }
}

// MARK: - Smart Supports Geometry & Strategy Engine

public enum SmartSupportAnalyzer {

    /// Runs deep local printability, 6-orientation, bridge-skip, and surgical-pin analysis across `evaluatedParts`.
    /// Works instantaneously offline AND produces the exact structured report consumed by BYOK AI APIs and MCP clients!
    public static func analyzeScene(
        parts: [EvaluatedPart],
        currentSpec: PrintPrepSpec,
        overhangAngleDeg: Double = 50.0,
        maxBridgeSpanMM: Double = 13.5
    ) -> SmartSupportPlan {
        guard !parts.isEmpty else {
            return SmartSupportPlan(
                headline: "No parts on the print bed",
                summary: "Add a 3D model to analyze smart support strategies.",
                usedAIModel: nil,
                currentSupportCount: 0,
                currentSupportGramsPLA: 0,
                optimizedSupportCount: 0,
                optimizedSupportGramsPLA: 0,
                reorientedSupportCount: 0,
                anyReorientationRecommended: false,
                slicerTip: "",
                parts: [],
                surgicalPinsCurrentPose: [],
                recommendedBrimPartIDs: [],
                recommendedBrimStyle: .outerBrim,
                recommendedSupportStyle: .tree,
                recommendedOrientations: [:]
            )
        }

        // Measure current dense/default auto support baseline for comparison
        var baselineSpec = currentSpec
        baselineSpec.supports.isEnabled = true
        baselineSpec.supportApplyToAll = true
        let baselinePrep = PrintPrepEngine.evaluate(spec: baselineSpec, parts: parts)

        var recs: [PartSmartSupportRecommendation] = []
        var allSurgicalPins: [ManualSupportPin] = []
        var brimIDs: [UUID] = []
        var orientMap: [String: String] = [:]
        var mouseEarVotes = 0
        var outerBrimVotes = 0
        var totalOptPins = 0
        var totalReorientPins = 0
        var anyReorient = false

        for part in parts where !part.solid.isEmpty {
            let hasThreads = containsThreads(part.node)
            let isGear = isGearPart(part.node)

            // 1. Evaluate all 6 cardinal orientations for this part!
            let orientations = evaluateSixOrientations(
                for: part,
                overhangAngleDeg: overhangAngleDeg,
                hasVerticalThreads: hasThreads || isGear
            )
            let currentOri = orientations.first(where: { $0.faceName == "bottom" }) ?? orientations[0]
            let bestOri = orientations.min(by: { $0.costScore < $1.costScore }) ?? currentOri

            // 2. Detect connected overhang islands in the CURRENT pose, skipping short self-bridging spans & vertical thread flanks!
            let islands = detectOverhangIslands(
                for: part,
                allParts: parts,
                overhangAngleDeg: overhangAngleDeg,
                maxBridgeSpanMM: maxBridgeSpanMM,
                zGapMM: currentSpec.supports.zGapMM,
                hasVerticalThreads: hasThreads
            )

            let skippedBridges = islands.filter(\.isSelfBridging).count
            var partPins: [ManualSupportPin] = []
            for isl in islands where !isl.isSelfBridging {
                for pt in isl.surgicalPins {
                    guard pt.count >= 3 else { continue }
                    let exactFloor = raycastFloorZ(at: SIMD3<Double>(pt[0], pt[1], pt[2] - 0.35), parts: parts)
                    partPins.append(ManualSupportPin(
                        worldTopPoint: SIMD3<Double>(pt[0], pt[1], pt[2]),
                        baseZ: exactFloor,
                        pillarDiameterMM: max(3.0, currentSpec.supports.pillarDiameterMM)
                    ))
                }
            }
            allSurgicalPins.append(contentsOf: partPins)
            totalOptPins += partPins.count

            // Measure part's baseline auto support count
            var singleSpec = baselineSpec
            singleSpec.supportApplyToAll = false
            singleSpec.supportPartIDs = [part.partID]
            let singleBase = PrintPrepEngine.evaluate(spec: singleSpec, parts: [part])

            // 3. Smart Brim / Mouse Ears recommendation per part!
            let needsBrim: Bool
            let brimStyle: PrintBrimStyle
            let bb = part.boundingBox
            let touchesBed = bb.min.z <= 0.45
            if !touchesBed {
                needsBrim = false
                brimStyle = .outerBrim
            } else if currentOri.slendernessRatio >= 1.35 || currentOri.bedContactAreaMM2 < 450.0 {
                // Tall/narrow or small-footprint part (e.g. thumbscrew, vertical pin) -> Outer Brim!
                needsBrim = true
                brimStyle = .outerBrim
                outerBrimVotes += 1
                brimIDs.append(part.partID)
            } else if max(bb.size.x, bb.size.y) >= 85.0 && currentOri.bedContactAreaMM2 >= 900.0 && hasSharpCorners(part) {
                // Large wide boxy part prone to corner lift -> Mouse Ears!
                needsBrim = true
                brimStyle = .mouseEars
                mouseEarVotes += 1
                brimIDs.append(part.partID)
            } else {
                // Wide stable circular/flat base -> Zero brim needed!
                needsBrim = false
                brimStyle = .outerBrim
            }

            // Should we recommend re-orienting this part?
            let reorientWorthwhile = bestOri.faceName != "bottom"
                && !hasThreads
                && !isGear
                && (currentOri.overhangPercent - bestOri.overhangPercent) >= 4.5
                && (bestOri.estimatedMinimalPinCount < partPins.count || bestOri.overhangPercent < 1.5)

            if reorientWorthwhile {
                anyReorient = true
                orientMap[part.partID.uuidString] = bestOri.faceName
                totalReorientPins += bestOri.estimatedMinimalPinCount
            } else {
                orientMap[part.partID.uuidString] = "bottom"
                totalReorientPins += partPins.count
            }

            // Build crisp human-readable engineering rationale
            let supStyle: PrintSupportStyle = partPins.count >= 4 ? .tree : .pillars
            let optGrams = estimatePinsPLA(pins: partPins)
            var reasons: [String] = []
            if hasThreads {
                reasons.append("Keep upright so screw threads print round & clean")
            } else if isGear {
                reasons.append("Keep flat on Z = 0 for accurate gear teeth")
            } else if reorientWorthwhile {
                reasons.append(String(format: "Lay %@ face on bed to drop overhangs %.1f%% → %.1f%%",
                                      bestOri.faceName, currentOri.overhangPercent, bestOri.overhangPercent))
            }

            if partPins.isEmpty {
                if skippedBridges > 0 {
                    reasons.append("0 supports needed (\(skippedBridges) short bridge\(skippedBridges == 1 ? "" : "s") print cleanly without supports)")
                } else {
                    reasons.append("Already support-free")
                }
            } else {
                let savedNote = singleBase.supportContactCount > partPins.count
                    ? " (down from \(singleBase.supportContactCount) grid pillars)"
                    : ""
                let bridgeNote = skippedBridges > 0 ? ", skipping \(skippedBridges) self-bridging span\(skippedBridges == 1 ? "" : "s")" : ""
                reasons.append("\(partPins.count) surgical support pin\(partPins.count == 1 ? "" : "s")\(savedNote)\(bridgeNote)")
            }

            if needsBrim {
                reasons.append(brimStyle == .mouseEars ? "Corner Mouse Ears prevent warping" : "8 mm Outer Brim prevents tipping")
            } else {
                reasons.append("Wide bed base — no brim needed")
            }

            recs.append(PartSmartSupportRecommendation(
                partID: part.partID.uuidString,
                partName: part.node.name,
                hasVerticalThreads: hasThreads,
                currentOverhangPercent: (currentOri.overhangPercent * 10).rounded() / 10,
                currentAutoSupportCount: singleBase.supportContactCount,
                currentSupportGramsPLA: (singleBase.supportGramsPLA * 10).rounded() / 10,
                recommendedFaceToBed: reorientWorthwhile ? bestOri.faceName : "bottom",
                reorientSavesSupports: reorientWorthwhile,
                reorientedOverhangPercent: (bestOri.overhangPercent * 10).rounded() / 10,
                reorientedPinCount: bestOri.estimatedMinimalPinCount,
                minimalPinCountInCurrentPose: partPins.count,
                minimalSupportGramsInCurrentPose: (optGrams * 10).rounded() / 10,
                skippedBridgeCount: skippedBridges,
                recommendedBrim: needsBrim,
                recommendedBrimStyle: brimStyle,
                recommendedSupportStyle: supStyle,
                reason: reasons.joined(separator: " · "),
                allOrientations: orientations,
                islands: islands
            ))
        }

        let optGramsTotal = estimatePinsPLA(pins: allSurgicalPins)
        let savedPins = max(0, baselinePrep.supportContactCount - totalOptPins)
        let pctSaved = baselinePrep.supportContactCount > 0
            ? Int((Double(savedPins) / Double(baselinePrep.supportContactCount) * 100.0).rounded())
            : 0

        let headline: String
        if baselinePrep.supportContactCount == 0 && totalOptPins == 0 {
            headline = "Already Support-Free ✓"
        } else if pctSaved >= 20 {
            headline = "Cut Supports by \(pctSaved)% (\(baselinePrep.supportContactCount) → \(totalOptPins) surgical pins)"
        } else if anyReorient {
            headline = "Re-Orienting Drops Supports to \(totalReorientPins) Pins"
        } else {
            headline = "\(totalOptPins) Targeted Support Pin\(totalOptPins == 1 ? "" : "s") Planned"
        }

        let chosenBrimStyle: PrintBrimStyle = (mouseEarVotes > outerBrimVotes) ? .mouseEars : .outerBrim
        let chosenSupStyle: PrintSupportStyle = (totalOptPins >= 5) ? .tree : .pillars
        // When scene Brim style is Outer Brim, don't wrap wide rock-solid parts (that only wanted Mouse Ears) in a full Outer Brim!
        if chosenBrimStyle == .outerBrim && mouseEarVotes > 0 {
            let outerOnlyIDs = Set(recs.filter { $0.recommendedBrim && $0.recommendedBrimStyle == .outerBrim }.compactMap { UUID(uuidString: $0.partID) })
            brimIDs = brimIDs.filter { outerOnlyIDs.contains($0) }
            for i in recs.indices where recs[i].recommendedBrim && recs[i].recommendedBrimStyle == .mouseEars {
                recs[i].recommendedBrim = false
                recs[i].reason = recs[i].reason.replacingOccurrences(of: "Corner Mouse Ears prevent warping", with: "Wide bed base — no brim needed")
            }
        }

        let summary: String
        if anyReorient {
            let reParts = recs.filter(\.reorientSavesSupports).map { "\($0.partName) (\($0.recommendedFaceToBed) down)" }.joined(separator: ", ")
            summary = "Skip self-bridging holes & short ledges to use just \(totalOptPins) surgical pins (~\(String(format: "%.1f", optGramsTotal)) g PLA), or re-orient \(reParts) to drop supports to \(totalReorientPins) pins!"
        } else {
            summary = "Skipping short bridges & fine thread flanks cuts supports from \(baselinePrep.supportContactCount) to \(totalOptPins) surgical pins (~\(String(format: "%.1f", optGramsTotal)) g PLA), with Brim only on parts that actually need bed grip."
        }

        let slicerTip = "Export .3MF with Creality Slicer's Supports & Brim OFF. Set 'Tree Supports' to 1 wall / 0% infill in Objects tab for effortless snap-off."

        return SmartSupportPlan(
            headline: headline,
            summary: summary,
            usedAIModel: nil,
            currentSupportCount: baselinePrep.supportContactCount,
            currentSupportGramsPLA: (baselinePrep.supportGramsPLA * 10).rounded() / 10,
            optimizedSupportCount: totalOptPins,
            optimizedSupportGramsPLA: (optGramsTotal * 10).rounded() / 10,
            reorientedSupportCount: totalReorientPins,
            anyReorientationRecommended: anyReorient,
            slicerTip: slicerTip,
            parts: recs,
            surgicalPinsCurrentPose: allSurgicalPins,
            recommendedBrimPartIDs: brimIDs,
            recommendedBrimStyle: chosenBrimStyle,
            recommendedSupportStyle: chosenSupStyle,
            recommendedOrientations: orientMap
        )
    }

    // MARK: - Apply Smart Plan (Keep Orientation OR Re-Orient + Surgical Pins + Selective Brim!)

    /// Applies `plan` to `document`:
    /// - If `applyReorientations == true`, lays recommended parts onto their optimal bed face first, then recomputes minimal pins!
    /// - Replaces dense grid auto-supports with surgical bridge-aware pins (`manualPins`) and turns on selective per-part Brim!
    @discardableResult
    public static func applyPlan(
        _ plan: SmartSupportPlan,
        to document: inout DesignDocument,
        evaluator: GeometryEvaluator,
        applyReorientations: Bool,
        customPinsOverride: [ManualSupportPin]? = nil
    ) -> String {
        var reorientedNames: [String] = []
        if applyReorientations {
            let evalsBefore = evaluator.evaluate(document: document)
            for rec in plan.parts where rec.reorientSavesSupports && rec.recommendedFaceToBed != "bottom" {
                guard let uid = UUID(uuidString: rec.partID),
                      let idx = document.parts.firstIndex(where: { $0.id == uid }),
                      let ev = evalsBefore.first(where: { $0.partID == uid }),
                      let ori = rec.allOrientations.first(where: { $0.faceName == rec.recommendedFaceToBed }),
                      ori.localNormalToBed.count == 3 else { continue }

                let localN = simd_normalize(SIMD3<Double>(ori.localNormalToBed[0], ori.localNormalToBed[1], ori.localNormalToBed[2]))
                let worldN = simd_normalize(ev.node.transform.rotationMatrix.transformDirection(localN))
                let rotMat = simd_double4x4.rotationAligning(from: worldN, to: SIMD3<Double>(0, 0, -1))
                var nextT = ev.node.transform.applyingWorldRotation(rotMat, around: ev.boundingBox.center)
                document.parts[idx].transform = nextT
                // Re-ground cleanly onto Z = 0!
                let evMoved = evaluator.evaluateTopLevel(part: document.parts[idx])
                if !evMoved.boundingBox.isEmpty {
                    nextT.position.z -= evMoved.boundingBox.min.z
                    document.parts[idx].transform = nextT
                }
                reorientedNames.append(rec.partName)
            }
        }

        // Recompute surgical pins after any reorientation (or use provided pins!)
        let evalsNow = evaluator.evaluate(document: document)
        let finalPins: [ManualSupportPin]
        let finalBrimIDs: [UUID]
        let finalBrimStyle: PrintBrimStyle
        let finalSupStyle: PrintSupportStyle

        if let custom = customPinsOverride {
            finalPins = custom
            finalBrimIDs = plan.recommendedBrimPartIDs
            finalBrimStyle = plan.recommendedBrimStyle
            finalSupStyle = plan.recommendedSupportStyle
        } else if applyReorientations && !reorientedNames.isEmpty {
            let refreshed = analyzeScene(
                parts: evalsNow,
                currentSpec: document.printPrep,
                overhangAngleDeg: document.printPrep.supports.overhangAngleDeg
            )
            finalPins = refreshed.surgicalPinsCurrentPose
            finalBrimIDs = refreshed.recommendedBrimPartIDs
            finalBrimStyle = refreshed.recommendedBrimStyle
            finalSupStyle = refreshed.recommendedSupportStyle
        } else {
            finalPins = plan.surgicalPinsCurrentPose
            finalBrimIDs = plan.recommendedBrimPartIDs
            finalBrimStyle = plan.recommendedBrimStyle
            finalSupStyle = plan.recommendedSupportStyle
        }

        let allIDs = document.parts.map(\.id)
        // Turn OFF wasteful dense auto-grid and install ONLY the surgical bridge-aware pins!
        document.printPrep.supports.isEnabled = false
        document.printPrep.supportApplyToAll = false
        document.printPrep.supportPartIDs = []
        document.printPrep.supports.excludedAutoCells = []
        document.printPrep.supports.style = finalSupStyle
        document.printPrep.supports.manualPins = finalPins

        // Selective per-part Brim!
        document.printPrep.brim.style = finalBrimStyle
        document.printPrep.setBrim(enabled: false, for: [], allPartIDs: allIDs)
        if !finalBrimIDs.isEmpty {
            document.printPrep.setBrim(enabled: true, for: finalBrimIDs, allPartIDs: allIDs)
        }

        var bits: [String] = []
        if !reorientedNames.isEmpty {
            bits.append("Re-oriented \(reorientedNames.joined(separator: ", "))")
        }
        bits.append("\(finalPins.count) surgical support pin\(finalPins.count == 1 ? "" : "s")")
        if !finalBrimIDs.isEmpty {
            bits.append("\(finalBrimStyle.displayName) on \(finalBrimIDs.count) part\(finalBrimIDs.count == 1 ? "" : "s")")
        }
        return "Applied Smart Plan: " + bits.joined(separator: " · ")
    }

    // MARK: - AI Serialization & Response Merge

    /// Serializes a compact engineering JSON payload for BYOK AI APIs or MCP `smart_supports(mode: "analyze")`.
    public static func serializePlanJSON(_ plan: SmartSupportPlan) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(plan),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    /// Merges an AI model's JSON strategy overrides cleanly onto the verified geometric `SmartSupportPlan`.
    public static func mergingAIAdvice(jsonText: String, into basePlan: SmartSupportPlan) -> SmartSupportPlan {
        // Extract JSON block if wrapped in markdown fences
        var cleaned = jsonText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = cleaned.range(of: "{"),
           let end = cleaned.range(of: "}", options: .backwards),
           start.lowerBound < end.upperBound {
            cleaned = String(cleaned[start.lowerBound..<end.upperBound])
        }
        guard let data = cleaned.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return basePlan
        }

        var merged = basePlan
        if let h = obj["headline"] as? String, !h.isEmpty { merged.headline = h }
        if let s = obj["summary"] as? String, !s.isEmpty { merged.summary = s }
        if let tip = obj["slicerTip"] as? String, !tip.isEmpty { merged.slicerTip = tip }
        if let supStyleStr = (obj["supportStyle"] as? String)?.lowercased() {
            merged.recommendedSupportStyle = supStyleStr.contains("pillar") ? .pillars : .tree
        }
        if let brimStyleStr = (obj["brimStyle"] as? String)?.lowercased() {
            merged.recommendedBrimStyle = (brimStyleStr.contains("ear") || brimStyleStr.contains("mouse")) ? .mouseEars : .outerBrim
        }

        if let partNotes = obj["parts"] as? [[String: Any]] {
            var newBrimIDs: [UUID] = []
            for idx in merged.parts.indices {
                let pName = merged.parts[idx].partName.lowercased()
                let pID = merged.parts[idx].partID.lowercased()
                if let match = partNotes.first(where: {
                    let n = (($0["partName"] as? String) ?? ($0["name"] as? String) ?? "").lowercased()
                    let id = (($0["partID"] as? String) ?? "").lowercased()
                    return n == pName || id == pID
                }) {
                    if let r = match["reason"] as? String, !r.isEmpty {
                        merged.parts[idx].reason = r
                    }
                    if let face = (match["recommendedFaceToBed"] as? String)?.lowercased(),
                       ["bottom", "top", "front", "back", "left", "right"].contains(face) {
                        merged.parts[idx].recommendedFaceToBed = face
                        merged.parts[idx].reorientSavesSupports = (face != "bottom")
                        merged.recommendedOrientations[merged.parts[idx].partID] = face
                    }
                    if let needsBrim = match["recommendedBrim"] as? Bool {
                        merged.parts[idx].recommendedBrim = needsBrim
                    }
                }
                if merged.parts[idx].recommendedBrim, let uid = UUID(uuidString: merged.parts[idx].partID) {
                    newBrimIDs.append(uid)
                }
            }
            merged.recommendedBrimPartIDs = newBrimIDs
            merged.anyReorientationRecommended = merged.parts.contains(where: \.reorientSavesSupports)
        }
        return merged
    }

    // MARK: - 6-Orientation Exact Mesh Evaluator

    private static func evaluateSixOrientations(
        for part: EvaluatedPart,
        overhangAngleDeg: Double,
        hasVerticalThreads: Bool
    ) -> [PartOrientationScore] {
        let verts = part.renderMesh.vertices
        let idxs = part.renderMesh.indices
        let triCount = idxs.count / 3
        let critSin = sin(max(25.0, min(75.0, overhangAngleDeg)) * .pi / 180.0)

        let candidates: [(name: String, worldNormal: SIMD3<Double>)] = [
            ("bottom", SIMD3(0, 0, -1)),
            ("top",    SIMD3(0, 0,  1)),
            ("front",  SIMD3(0, -1, 0)),
            ("back",   SIMD3(0,  1, 0)),
            ("left",   SIMD3(-1, 0, 0)),
            ("right",  SIMD3( 1, 0, 0))
        ]

        var scores: [PartOrientationScore] = []
        let rotToWorld = part.node.transform.rotationMatrix
        let worldToLocal = rotToWorld.transpose

        for cand in candidates {
            let worldN = cand.worldNormal
            let localN = simd_normalize(worldToLocal.transformDirection(worldN))
            let rot = simd_double4x4.rotationAligning(from: worldN, to: SIMD3<Double>(0, 0, -1))
            let proposedRot = Transform3D.eulerXYZDegrees(from: rot * rotToWorld)

            // Fast rotated bounds & triangle overhang + bed-contact integration
            var minP = SIMD3<Double>(repeating: .greatestFiniteMagnitude)
            var maxP = SIMD3<Double>(repeating: -.greatestFiniteMagnitude)
            var rotPositions: [SIMD3<Double>] = []
            rotPositions.reserveCapacity(verts.count)
            for v in verts {
                let p = rot.transformPoint(SIMD3<Double>(Double(v.position.x), Double(v.position.y), Double(v.position.z)))
                rotPositions.append(p)
                minP = simd_min(minP, p)
                maxP = simd_max(maxP, p)
            }
            guard !rotPositions.isEmpty else { continue }
            let zShift = -minP.z
            let span = maxP - minP
            let heightMM = max(0.5, span.z)

            var totalArea = 0.0
            var overhangArea = 0.0
            var bedArea = 0.0
            var minBedX = Double.greatestFiniteMagnitude, maxBedX = -Double.greatestFiniteMagnitude
            var minBedY = Double.greatestFiniteMagnitude, maxBedY = -Double.greatestFiniteMagnitude

            // Track coarse 16 mm overhang grid cells to estimate minimal pin count cleanly
            var overCells: Set<String> = []

            for t in 0..<triCount {
                let i0 = Int(idxs[t * 3])
                let i1 = Int(idxs[t * 3 + 1])
                let i2 = Int(idxs[t * 3 + 2])
                guard i0 < rotPositions.count, i1 < rotPositions.count, i2 < rotPositions.count else { continue }
                let p0 = rotPositions[i0]
                let p1 = rotPositions[i1]
                let p2 = rotPositions[i2]
                let cross = simd_cross(p1 - p0, p2 - p0)
                let len = simd_length(cross)
                guard len > 1e-6 else { continue }
                let area = len * 0.5
                totalArea += area
                let n = cross / len
                let avgZ = (p0.z + p1.z + p2.z) / 3.0 + zShift

                if avgZ <= 0.45 && n.z < -0.85 {
                    bedArea += area
                    for p in [p0, p1, p2] {
                        minBedX = min(minBedX, p.x); maxBedX = max(maxBedX, p.x)
                        minBedY = min(minBedY, p.y); maxBedY = max(maxBedY, p.y)
                    }
                } else if avgZ > 1.6 && (-n.z) >= critSin && area >= 0.25 {
                    overhangArea += area
                    let cx = (p0.x + p1.x + p2.x) / 3.0
                    let cy = (p0.y + p1.y + p2.y) / 3.0
                    let gx = Int(floor(cx / 16.0))
                    let gy = Int(floor(cy / 16.0))
                    overCells.insert("\(gx)_\(gy)")
                }
            }

            let overPct = totalArea > 1e-4 ? (overhangArea / totalArea) * 100.0 : 0.0
            let bedWidthX = maxBedX > minBedX ? (maxBedX - minBedX) : max(1.0, span.x * 0.3)
            let bedWidthY = maxBedY > minBedY ? (maxBedY - minBedY) : max(1.0, span.y * 0.3)
            let narrowBase = max(2.0, min(bedWidthX, bedWidthY))
            let slenderness = heightMM / narrowBase
            let estPins = overCells.count
            let estGrams = Double(estPins) * (heightMM * 0.45) * 0.0055

            // Composite cost: heavily penalize overhang area & poor bed contact; protect vertical threads/gears!
            var cost = overPct * 3.2 + estGrams * 8.0 + max(0.0, slenderness - 1.5) * 4.5
            if bedArea < 120.0 { cost += 25.0 }
            if hasVerticalThreads && cand.name != "bottom" && cand.name != "top" {
                cost += 60.0 // Horizontal screw threads print poorly!
            }
            if cand.name == "bottom" {
                cost -= 1.2 // Slight tie-breaker favoring user's current orientation when nearly equal
            }

            scores.append(PartOrientationScore(
                faceName: cand.name,
                localNormalToBed: [localN.x, localN.y, localN.z],
                proposedRotationDeg: [proposedRot.x, proposedRot.y, proposedRot.z],
                overhangPercent: (overPct * 10).rounded() / 10,
                overhangAreaMM2: (overhangArea * 10).rounded() / 10,
                bedContactAreaMM2: (bedArea * 10).rounded() / 10,
                heightMM: (heightMM * 10).rounded() / 10,
                slendernessRatio: (slenderness * 100).rounded() / 100,
                estimatedMinimalPinCount: estPins,
                estimatedSupportGramsPLA: (estGrams * 10).rounded() / 10,
                costScore: (cost * 10).rounded() / 10
            ))
        }

        return scores
    }

    // MARK: - Bridge-Aware Connected Overhang Island Detector & Surgical Pin Placer

    private static func detectOverhangIslands(
        for part: EvaluatedPart,
        allParts: [EvaluatedPart],
        overhangAngleDeg: Double,
        maxBridgeSpanMM: Double,
        zGapMM: Double,
        hasVerticalThreads: Bool
    ) -> [OverhangIslandInfo] {
        let verts = part.renderMesh.vertices
        let idxs = part.renderMesh.indices
        let triCount = idxs.count / 3
        let critSin = Float(sin(max(25.0, min(75.0, overhangAngleDeg)) * .pi / 180.0))

        struct OverTri {
            var c: SIMD3<Double>
            var area: Double
        }

        var tris: [OverTri] = []
        for t in 0..<triCount {
            let i0 = Int(idxs[t * 3])
            let i1 = Int(idxs[t * 3 + 1])
            let i2 = Int(idxs[t * 3 + 2])
            guard i0 < verts.count, i1 < verts.count, i2 < verts.count else { continue }
            let p0 = verts[i0].position
            let p1 = verts[i1].position
            let p2 = verts[i2].position
            let cross = simd_cross(p1 - p0, p2 - p0)
            let len = simd_length(cross)
            guard len > 1e-6 else { continue }
            let area = Double(len) * 0.5
            guard area >= 0.20 else { continue }
            let n = cross / len
            let c = SIMD3<Double>(
                Double(p0.x + p1.x + p2.x) / 3.0,
                Double(p0.y + p1.y + p2.y) / 3.0,
                Double(p0.z + p1.z + p2.z) / 3.0
            )
            guard c.z > 1.8 && (-n.z) >= critSin else { continue }
            tris.append(OverTri(c: c, area: area))
        }
        guard !tris.isEmpty else { return [] }

        // Spatial grid clustering (6 mm cell connectivity) to group triangles into distinct overhang shelves/islands
        let cellSize = 6.0
        struct CellKey: Hashable { var x: Int; var y: Int; var z: Int }
        var grid: [CellKey: [Int]] = [:]
        for (i, tri) in tris.enumerated() {
            let k = CellKey(
                x: Int(floor(tri.c.x / cellSize)),
                y: Int(floor(tri.c.y / cellSize)),
                z: Int(floor(tri.c.z / 4.0))
            )
            grid[k, default: []].append(i)
        }

        var visitedCells: Set<CellKey> = []
        var islands: [OverhangIslandInfo] = []
        var islandIndex = 1

        for startKey in grid.keys.sorted(by: { ($0.z, $0.x, $0.y) < ($1.z, $1.x, $1.y) }) {
            guard !visitedCells.contains(startKey) else { continue }
            visitedCells.insert(startKey)
            var queue: [CellKey] = [startKey]
            var clusterIndices: [Int] = []
            var head = 0
            while head < queue.count {
                let cur = queue[head]
                head += 1
                if let list = grid[cur] {
                    clusterIndices.append(contentsOf: list)
                }
                for dx in -1...1 {
                    for dy in -1...1 {
                        for dz in -1...1 {
                            let nb = CellKey(x: cur.x + dx, y: cur.y + dy, z: cur.z + dz)
                            if grid[nb] != nil && !visitedCells.contains(nb) {
                                visitedCells.insert(nb)
                                queue.append(nb)
                            }
                        }
                    }
                }
            }

            var totalArea = 0.0
            var weightedSum = SIMD3<Double>.zero
            var minX = Double.greatestFiniteMagnitude, maxX = -Double.greatestFiniteMagnitude
            var minY = Double.greatestFiniteMagnitude, maxY = -Double.greatestFiniteMagnitude
            var minZ = Double.greatestFiniteMagnitude, maxZ = -Double.greatestFiniteMagnitude

            for idx in clusterIndices {
                let tri = tris[idx]
                totalArea += tri.area
                weightedSum += tri.c * tri.area
                minX = min(minX, tri.c.x); maxX = max(maxX, tri.c.x)
                minY = min(minY, tri.c.y); maxY = max(maxY, tri.c.y)
                minZ = min(minZ, tri.c.z); maxZ = max(maxZ, tri.c.z)
            }

            // Skip tiny bevel lips, screw thread flanks, or micro ridges (< 12 mm²)
            guard totalArea >= 12.0 else { continue }
            let centroid = weightedSum / totalArea
            let spanX = max(1.0, maxX - minX)
            let spanY = max(1.0, maxY - minY)
            let narrowSpan = min(spanX, spanY)
            let zSpan = max(0.0, maxZ - minZ)

            // Self-supporting vertical screw thread helix (tall continuous spiral Z-span) OR narrow self-bridging spans print cleanly support-free!
            let isThreadHelix = hasVerticalThreads && zSpan >= 7.0 && narrowSpan <= 28.0
            let isBridge = isThreadHelix || (narrowSpan <= maxBridgeSpanMM && totalArea < 210.0)

            // Find exact floor Z beneath island centroid
            let floorZ = raycastFloorZ(at: SIMD3<Double>(centroid.x, centroid.y, minZ - 0.35), parts: allParts)
            guard (minZ - floorZ) >= max(2.0, zGapMM * 2.0 + 1.2) else { continue }

            // Compute SURGICAL MINIMAL PINS (sparse 22 mm spacing instead of dense 10 mm grid — PLA bridges <= 18 mm between tips cleanly!)
            var pinPoints: [[Double]] = []
            if !isBridge {
                let pinStep = 22.0
                let nx = max(1, Int(ceil(spanX / pinStep)))
                let ny = max(1, Int(ceil(spanY / pinStep)))
                let cappedNX = min(4, nx)
                let cappedNY = min(4, ny)

                for ix in 0..<cappedNX {
                    for iy in 0..<cappedNY {
                        let u = (Double(ix) + 0.5) / Double(cappedNX)
                        let v = (Double(iy) + 0.5) / Double(cappedNY)
                        let targetX = minX + spanX * u
                        let targetY = minY + spanY * v
                        // Snap pin to the closest ACTUAL overhanging triangle centroid inside this island!
                        var closest: OverTri? = nil
                        var bestD = Double.greatestFiniteMagnitude
                        for idx in clusterIndices {
                            let tri = tris[idx]
                            let d = hypot(tri.c.x - targetX, tri.c.y - targetY)
                            if d < bestD {
                                bestD = d
                                closest = tri
                            }
                        }
                        if let pick = closest, bestD <= pinStep * 0.65 {
                            let pinZ = pick.c.z
                            let pinFloor = raycastFloorZ(at: SIMD3<Double>(pick.c.x, pick.c.y, pinZ - 0.35), parts: allParts)
                            if (pinZ - pinFloor) >= max(2.0, zGapMM * 2.0 + 1.2) {
                                // Ensure no duplicate pins closer than 9 mm
                                let dup = pinPoints.contains { hypot($0[0] - pick.c.x, $0[1] - pick.c.y) < 9.0 && abs($0[2] - pinZ) < 5.0 }
                                if !dup {
                                    pinPoints.append([
                                        (pick.c.x * 100).rounded() / 100,
                                        (pick.c.y * 100).rounded() / 100,
                                        (pinZ * 100).rounded() / 100
                                    ])
                                }
                            }
                        }
                    }
                }
            }

            islands.append(OverhangIslandInfo(
                id: "island_\(islandIndex)_\(part.partID.uuidString.prefix(6))",
                partID: part.partID.uuidString,
                partName: part.node.name,
                centroid: [(centroid.x * 10).rounded() / 10, (centroid.y * 10).rounded() / 10, (minZ * 10).rounded() / 10],
                minZ: (minZ * 10).rounded() / 10,
                areaMM2: (totalArea * 10).rounded() / 10,
                spanXMM: (spanX * 10).rounded() / 10,
                spanYMM: (spanY * 10).rounded() / 10,
                isSelfBridging: isBridge,
                floorZ: (floorZ * 10).rounded() / 10,
                surgicalPins: pinPoints
            ))
            islandIndex += 1
        }

        return islands
    }

    private static func raycastFloorZ(at origin: SIMD3<Double>, parts: [EvaluatedPart]) -> Double {
        guard origin.z > 0.25 else { return 0.0 }
        let down = SIMD3<Double>(0, 0, -1)
        var highest = 0.0
        for p in parts where !p.solid.isEmpty {
            let bb = p.boundingBox
            guard origin.x >= bb.min.x - 0.1 && origin.x <= bb.max.x + 0.1 &&
                  origin.y >= bb.min.y - 0.1 && origin.y <= bb.max.y + 0.1 &&
                  bb.min.z < origin.z else { continue }
            if let hit = p.solid.raycast(origin: origin, direction: down, maxDistance: origin.z + 1.0) {
                if hit.point.z > highest && hit.point.z < origin.z - 0.15 {
                    highest = hit.point.z
                }
            }
        }
        return highest
    }

    private static func containsThreads(_ node: PartNode) -> Bool {
        if node.thread != nil { return true }
        if node.holes.contains(where: \.isThreaded) { return true }
        switch node.content {
        case .boolean(_, let children):
            return children.contains(where: containsThreads)
        case .slice(let base, _, _):
            return containsThreads(base)
        case .mirror(let base, _):
            return containsThreads(base)
        default:
            return false
        }
    }

    private static func isGearPart(_ node: PartNode) -> Bool {
        if case .gear = node.content { return true }
        return false
    }

    private static func hasSharpCorners(_ part: EvaluatedPart) -> Bool {
        switch part.node.content {
        case .primitive(let spec):
            return spec.kind == .box || spec.kind == .roundedBox || spec.kind == .wedge
        case .boolean:
            return true
        default:
            return false
        }
    }

    private static func estimatePinsPLA(pins: [ManualSupportPin]) -> Double {
        var totalVolMM3 = 0.0
        for pin in pins {
            let h = max(0.0, pin.worldTopPoint.z - pin.baseZ)
            let r = max(1.0, pin.pillarDiameterMM * 0.5)
            totalVolMM3 += Double.pi * r * r * h
        }
        return (totalVolMM3 / 1000.0) * 0.45
    }
}
