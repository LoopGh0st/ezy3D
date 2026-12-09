import Foundation
import simd

// MARK: - Test-Modelo Joint & Mechanism Models

public enum TestJointKind: String, Codable, Equatable, Sendable {
    case gearTrain
    case hinge
    case slide
    case screw
    case customSpin
    case customSlide

    public var displayName: String {
        switch self {
        case .gearTrain:   return "Gear Train"
        case .hinge:       return "Hinge Swing"
        case .slide:       return "Slide Rail"
        case .screw:       return "Screw Thread"
        case .customSpin:  return "Custom Spin"
        case .customSlide: return "Custom Slide"
        }
    }

    public var symbolName: String {
        switch self {
        case .gearTrain:   return "gearshape.2.fill"
        case .hinge:       return "rectangle.split.2x1.fill"
        case .slide:       return "puzzlepiece.extension.fill"
        case .screw:       return "cylinder.split.1x2.fill"
        case .customSpin:  return "rotate.3d"
        case .customSlide: return "arrow.left.and.right"
        }
    }
}

public struct TestGearMember: Equatable, Sendable {
    public var partID: UUID
    public var name: String
    public var teeth: Int
    public var pivot: SIMD3<Double>
    public var axis: SIMD3<Double>
    /// Signed speed multiplier relative to driver gear (+1.0 = driver, -N1/N2 = meshed mate).
    public var speedRatio: Double
    public var pitchRadiusMM: Double

    public init(
        partID: UUID,
        name: String,
        teeth: Int,
        pivot: SIMD3<Double>,
        axis: SIMD3<Double>,
        speedRatio: Double,
        pitchRadiusMM: Double
    ) {
        self.partID = partID
        self.name = name
        self.teeth = teeth
        self.pivot = pivot
        self.axis = axis
        self.speedRatio = speedRatio
        self.pitchRadiusMM = pitchRadiusMM
    }
}

public struct TestRackMember: Equatable, Sendable {
    public var partID: UUID
    public var name: String
    public var pivot: SIMD3<Double>
    /// Unit world travel direction along the linear gear rack.
    public var travelAxis: SIMD3<Double>
    /// Signed linear travel (mm) per +1 radian rotation of the gear train's driver gear.
    public var mmPerDriverRadian: Double
    /// Safe linear stroke length (mm) while staying meshed with the pinion.
    public var maxStrokeMM: Double

    public init(
        partID: UUID,
        name: String,
        pivot: SIMD3<Double>,
        travelAxis: SIMD3<Double>,
        mmPerDriverRadian: Double,
        maxStrokeMM: Double
    ) {
        self.partID = partID
        self.name = name
        self.pivot = pivot
        self.travelAxis = travelAxis
        self.mmPerDriverRadian = mmPerDriverRadian
        self.maxStrokeMM = maxStrokeMM
    }
}

public struct TestRiderMember: Equatable, Sendable {
    public var partID: UUID
    public var name: String
    public var pivot: SIMD3<Double>
    public var axis: SIMD3<Double>
    public var speedRatio: Double
    /// Vertical liftoff height (mm) for launching flying fans / propellers once spun up (`0` for captive riders).
    public var launchLiftMM: Double

    public init(
        partID: UUID,
        name: String,
        pivot: SIMD3<Double>,
        axis: SIMD3<Double>,
        speedRatio: Double,
        launchLiftMM: Double = 0.0
    ) {
        self.partID = partID
        self.name = name
        self.pivot = pivot
        self.axis = axis
        self.speedRatio = speedRatio
        self.launchLiftMM = launchLiftMM
    }
}

public struct TestMechanism: Identifiable, Equatable, Sendable {
    public var id: String
    public var kind: TestJointKind
    public var title: String
    public var subtitle: String
    public var isEnabled: Bool = true
    /// Primary moving part (for hinge, slide, screw, customSpin, customSlide).
    public var movingPartID: UUID?
    /// Stationary reference part (optional).
    public var fixedPartID: UUID?
    /// World pivot point on the motion axis.
    public var worldPivot: SIMD3<Double>
    /// Unit world motion axis (rotation axis or slide travel direction).
    public var worldAxis: SIMD3<Double>
    /// Visual axis span endpoints for viewport gizmo lines.
    public var visualAxisStart: SIMD3<Double>
    public var visualAxisEnd: SIMD3<Double>
    /// Range of motion:
    /// - gearTrain / customSpin: max degrees per full phase 0→1 (default 360°)
    /// - hinge: max swing degrees (default 135°)
    /// - slide / customSlide: max slide distance in mm
    /// - screw: number of full turns (default 3.0)
    public var rangeMax: Double
    /// Thread pitch in mm for `.screw` mechanisms.
    public var screwPitchMM: Double = 2.0
    /// Left-hand thread flag for `.screw` mechanisms.
    public var screwLeftHanded: Bool = false
    /// Synchronized gear train members (populated when `kind == .gearTrain`).
    public var gearMembers: [TestGearMember] = []
    /// Synchronized linear Gear Rack / Ripcord Pull-Tab members meshing with this gear train!
    public var rackMembers: [TestRackMember] = []
    /// Synchronized coaxial rider / launching rotor parts seated atop high-speed shafts in this gear train!
    public var riderMembers: [TestRiderMember] = []
    /// Optional per-joint manual override phase (`0...1`); when `nil`, follows the master timeline phase.
    public var manualPhaseOverride: Double? = nil

    public var participatingPartIDs: Set<UUID> {
        var ids: Set<UUID> = []
        if let m = movingPartID { ids.insert(m) }
        if let f = fixedPartID { ids.insert(f) }
        for g in gearMembers { ids.insert(g.partID) }
        for r in rackMembers { ids.insert(r.partID) }
        for d in riderMembers { ids.insert(d.partID) }
        return ids
    }
}

// MARK: - 3D Collision / Interference Report Models

public struct TestCollisionPair: Identifiable, Sendable {
    public var id: String { "\(partAID.uuidString)_\(partBID.uuidString)" }
    public var partAID: UUID
    public var partAName: String
    public var partBID: UUID
    public var partBName: String
    public var volumeMM3: Double
    public var renderMesh: RenderMesh

    public init(
        partAID: UUID,
        partAName: String,
        partBID: UUID,
        partBName: String,
        volumeMM3: Double,
        renderMesh: RenderMesh
    ) {
        self.partAID = partAID
        self.partAName = partAName
        self.partBID = partBID
        self.partBName = partBName
        self.volumeMM3 = volumeMM3
        self.renderMesh = renderMesh
    }
}

public struct TestCollisionReport: Sendable {
    public var phase: Double
    public var collisions: [TestCollisionPair]
    public var totalCollisionVolumeMM3: Double
    public var checkedPartCount: Int

    public var hasCollisions: Bool { !collisions.isEmpty }
    public var collidingPartIDs: Set<UUID> {
        var ids: Set<UUID> = []
        for c in collisions {
            ids.insert(c.partAID)
            ids.insert(c.partBID)
        }
        return ids
    }

    public static let empty = TestCollisionReport(phase: 0, collisions: [], totalCollisionVolumeMM3: 0, checkedPartCount: 0)
}

public struct TestMotionSweepReport: Sendable {
    public var samplesTested: Int
    public var worstPhase: Double
    public var peakCollisionVolumeMM3: Double
    public var worstReport: TestCollisionReport

    public var isCleanAcrossFullMotion: Bool { !worstReport.hasCollisions }
}

// MARK: - Interactive 3D Direct Manipulation Handles (Drag Pull-Tabs, Gears, Hinges & Slides Directly!)

public enum TestDragKind: Equatable, Sendable {
    /// Pull or push directly along a 3D world line (e.g., Ripcord Pull-Tab, Dovetail Slide, Screw).
    case linear(axis: SIMD3<Double>, mmPerPhase: Double)
    /// Rotate directly around a 3D world pivot & axis (e.g., Gears, Hinges, Custom Spin, Fan Rotor).
    case rotary(pivot: SIMD3<Double>, axis: SIMD3<Double>, degPerPhase: Double, wrapLoop: Bool)
}

public struct TestInteractiveHandle: Equatable, Sendable {
    public var partID: UUID
    public var partName: String
    public var mechanismID: String
    public var kind: TestJointKind
    public var dragKind: TestDragKind
    public var hasLaunchingRider: Bool
    public var hintLabel: String
}

public struct TestLiveRaycastHit: Sendable {
    public var partID: UUID
    public var worldPoint: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
    public var distance: Double
}

// MARK: - Auto-Detection, Rigid-Body Kinematics & Collision Engine

public enum TestModeloEngine {
    /// Builds a world-space rigid-body transform rotating by `angleRad` around `(pivot, axis)`
    /// and translating by `axialSlideMM` along `axis`.
    public static func rigidTransform(
        pivot: SIMD3<Double>,
        axis: SIMD3<Double>,
        angleRad: Double,
        axialSlideMM: Double = 0.0
    ) -> simd_double4x4 {
        let len = simd_length(axis)
        let u = len > 1e-8 ? (axis / len) : SIMD3<Double>(0, 0, 1)
        let rotMat: simd_double4x4
        if abs(angleRad) > 1e-9 {
            let q = simd_quatd(angle: angleRad, axis: u)
            rotMat = simd_double4x4(q)
        } else {
            rotMat = .identity
        }
        let tToOrigin = simd_double4x4.translation(-pivot)
        let tBack = simd_double4x4.translation(pivot + u * axialSlideMM)
        return tBack * rotMat * tToOrigin
    }

    /// Auto-discovers all mechanical joints and working assemblies in `evaluatedParts`:
    /// 1. Meshing Gear Trains (Spur, Helical, Herringbone — full connected graph with exact N1/N2 ratios!)
    /// 2. Print-in-Place & Pin Hinges (linked by groupID)
    /// 3. Interlocking Dovetail / T-Slot Slides (linked by groupID)
    /// 4. Coaxial Threaded Bolts ↔ Threaded Holes / Locking Nuts (coupled helical rotation + axial pitch advance!)
    public static func detectMechanisms(in evaluatedParts: [EvaluatedPart]) -> [TestMechanism] {
        var detected: [TestMechanism] = []

        // 1. Detect Gear Trains (BFS over meshing gear pairs)
        detected.append(contentsOf: detectGearTrains(in: evaluatedParts))

        // 2. Detect Linked Hinges
        detected.append(contentsOf: detectHinges(in: evaluatedParts))

        // 3. Detect Linked Interlocking Slides
        detected.append(contentsOf: detectSlides(in: evaluatedParts))

        // 4. Detect Threaded Screws / Bolts engaged with Threaded Holes / Locking Nuts
        detected.append(contentsOf: detectScrews(in: evaluatedParts))

        return detected
    }

    private static func detectGearTrains(in evaluatedParts: [EvaluatedPart]) -> [TestMechanism] {
        struct GearInfo {
            var eval: EvaluatedPart
            var spec: GearSpec
            var center: SIMD3<Double>
            var axis: SIMD3<Double>
            var pitchRadius: Double
        }

        var gears: [GearInfo] = []
        for ev in evaluatedParts {
            guard case .gear(let spec) = ev.node.content else { continue }
            let rawAxis = ev.node.transform.matrix.transformDirection(SIMD3<Double>(0, 0, 1))
            let axis = simd_length(rawAxis) > 1e-6 ? simd_normalize(rawAxis) : SIMD3<Double>(0, 0, 1)
            let scaleXY = max(0.05, abs(ev.node.transform.scale.x))
            let rp = 0.5 * spec.moduleMM * Double(spec.teeth) * scaleXY
            gears.append(GearInfo(
                eval: ev,
                spec: spec,
                center: ev.node.transform.position,
                axis: axis,
                pitchRadius: rp
            ))
        }
        guard !gears.isEmpty else { return [] }

        // Build adjacency list of meshing AND coaxial compound-shaft gear pairs!
        enum GearLinkKind { case meshed, coaxial }
        var adj: [[(neighbor: Int, kind: GearLinkKind)]] = Array(repeating: [], count: gears.count)
        for i in 0..<gears.count {
            for j in (i + 1)..<gears.count {
                let a = gears[i]
                let b = gears[j]
                let dotAxis = abs(simd_dot(a.axis, b.axis))
                guard dotAxis > 0.96 else { continue }

                let delta = b.center - a.center
                let axialSep = abs(simd_dot(delta, a.axis))
                let radialVec = delta - a.axis * simd_dot(delta, a.axis)
                let radialDist = simd_length(radialVec)

                // Case A: Coaxial Compound Gear pair sharing the same vertical shaft (spins 1:1 together!)
                let maxCoaxialGap = 0.5 * (a.spec.thicknessMM + b.spec.thicknessMM) + 2.5
                if radialDist <= 0.8 && axialSep > 0.5 && axialSep <= maxCoaxialGap {
                    adj[i].append((j, .coaxial))
                    adj[j].append((i, .coaxial))
                    continue
                }

                // Case B: Side-by-side Meshing Gear pair (same module, distance ≈ r_pA + r_pB!)
                guard abs(a.spec.moduleMM - b.spec.moduleMM) < 0.18 else { continue }
                let maxAxial = 0.5 * (a.spec.thicknessMM + b.spec.thicknessMM) + 1.5
                guard axialSep <= maxAxial else { continue }

                let expectedDist = a.pitchRadius + b.pitchRadius
                let tol = max(1.2, 0.55 * max(a.spec.moduleMM, b.spec.moduleMM))
                if abs(radialDist - expectedDist) <= tol {
                    adj[i].append((j, .meshed))
                    adj[j].append((i, .meshed))
                }
            }
        }

        // Scan all non-gear parts for linear Sweet Teeth Gear Racks (including inside boolean-unioned pull-tabs!)
        struct WorldRackStrip {
            var partID: UUID
            var name: String
            var attachment: SweetTeethAttachment
            var worldOrigin: SIMD3<Double>
            var worldRowDir: SIMD3<Double>
            var worldToothNormal: SIMD3<Double>
        }
        func collectGearRacks(_ node: PartNode, parentMat: simd_double4x4, topPartID: UUID, topName: String, into list: inout [WorldRackStrip]) {
            let mat = parentMat * node.transform.matrix
            for st in node.sweetTeeth where st.profile == .gearRack && st.mode == .raised {
                let frame = SweetTeethBuilder.surfaceFrame(normal: st.surfaceNormal, rotationDeg: st.rotationDeg)
                let wOrigin = mat.transformPoint(st.surfacePoint)
                let wU = simd_normalize(mat.transformDirection(frame.u))
                let wN = simd_normalize(mat.transformDirection(frame.n))
                list.append(WorldRackStrip(
                    partID: topPartID,
                    name: topName,
                    attachment: st,
                    worldOrigin: wOrigin,
                    worldRowDir: wU,
                    worldToothNormal: wN
                ))
            }
            switch node.content {
            case .boolean(_, let children):
                for c in children { collectGearRacks(c, parentMat: mat, topPartID: topPartID, topName: topName, into: &list) }
            case .slice(let base, _, _):
                collectGearRacks(base, parentMat: mat, topPartID: topPartID, topName: topName, into: &list)
            case .mirror(let base, _):
                collectGearRacks(base, parentMat: mat, topPartID: topPartID, topName: topName, into: &list)
            default:
                break
            }
        }
        var worldRacks: [WorldRackStrip] = []
        for ev in evaluatedParts {
            collectGearRacks(ev.node, parentMat: .identity, topPartID: ev.partID, topName: ev.node.name, into: &worldRacks)
        }

        // BFS connected components -> synchronized gear trains (+ racks + coaxial launching riders!)
        var visited = Array(repeating: false, count: gears.count)
        var out: [TestMechanism] = []
        var trainIndex = 1
        let gearPartIDs = Set(gears.map { $0.eval.partID })

        for start in 0..<gears.count where !visited[start] {
            visited[start] = true
            var queue: [(idx: Int, ratio: Double)] = [(start, 1.0)]
            var members: [TestGearMember] = []
            var memberInfos: [(info: GearInfo, ratio: Double)] = []
            var qHead = 0

            while qHead < queue.count {
                let cur = queue[qHead]
                qHead += 1
                let g = gears[cur.idx]
                members.append(TestGearMember(
                    partID: g.eval.partID,
                    name: g.eval.node.name,
                    teeth: g.spec.teeth,
                    pivot: g.center,
                    axis: g.axis,
                    speedRatio: cur.ratio,
                    pitchRadiusMM: g.pitchRadius
                ))
                memberInfos.append((g, cur.ratio))

                for edge in adj[cur.idx] where !visited[edge.neighbor] {
                    visited[edge.neighbor] = true
                    let gNb = gears[edge.neighbor]
                    let sameAxisDir = simd_dot(g.axis, gNb.axis) >= 0.0
                    let nextRatio: Double
                    switch edge.kind {
                    case .coaxial:
                        nextRatio = cur.ratio * (sameAxisDir ? 1.0 : -1.0)
                    case .meshed:
                        let sign = sameAxisDir ? -1.0 : 1.0
                        nextRatio = cur.ratio * sign * (Double(g.spec.teeth) / Double(max(1, gNb.spec.teeth)))
                    }
                    queue.append((edge.neighbor, nextRatio))
                }
            }

            // Detect any Sweet Teeth Gear Rack meshing with a gear in this train!
            var rackMembers: [TestRackMember] = []
            var matchedRackIDs: Set<UUID> = []
            for rStrip in worldRacks where !matchedRackIDs.contains(rStrip.partID) {
                let rackMod = rStrip.attachment.rackModuleMM
                for (gInfo, gRatio) in memberInfos {
                    guard abs(gInfo.spec.moduleMM - rackMod) < 0.25 else { continue }
                    // Gear axis must be perpendicular to both rack row and tooth normal
                    guard abs(simd_dot(gInfo.axis, rStrip.worldRowDir)) < 0.12,
                          abs(simd_dot(gInfo.axis, rStrip.worldToothNormal)) < 0.12 else { continue }
                    let diff = rStrip.worldOrigin - gInfo.center
                    let axialSep = abs(simd_dot(diff, gInfo.axis))
                    guard axialSep <= 0.5 * (rStrip.attachment.stripWidthMM + gInfo.spec.thicknessMM) + 1.5 else { continue }

                    // Distance from gear center along -toothNormal to the rack's pitch line (origin + 0.55 * toothH * n)
                    let pitchPoint = rStrip.worldOrigin + rStrip.worldToothNormal * (rStrip.attachment.toothHeightMM * 0.55)
                    let pitchDist = simd_dot(gInfo.center - pitchPoint, rStrip.worldToothNormal)
                    let tol = max(1.8, 0.75 * gInfo.spec.moduleMM)
                    guard abs(pitchDist - gInfo.pitchRadius) <= tol else { continue }

                    // Check pinion sits within the rack's toothed length
                    let alongRack = simd_dot(gInfo.center - rStrip.worldOrigin, rStrip.worldRowDir)
                    guard abs(alongRack) <= rStrip.attachment.lengthMM * 0.5 + gInfo.spec.moduleMM else { continue }

                    // Exact zero-slip rack-to-pinion sign: contact velocity = cross(g.axis, -n) * dTheta
                    let contactTangent = simd_cross(gInfo.axis, -rStrip.worldToothNormal)
                    let tangSign = simd_dot(contactTangent, rStrip.worldRowDir) >= 0.0 ? 1.0 : -1.0
                    let mmPerDriverRad = tangSign * gInfo.pitchRadius * gRatio

                    // Compute how many mm of toothed rack exist behind the pinion along the pull direction (+u)
                    let availableBehind = max(10.0, (rStrip.attachment.lengthMM * 0.5 + alongRack) - gInfo.spec.moduleMM * 2.0)
                    let availableAhead = max(10.0, (rStrip.attachment.lengthMM * 0.5 - alongRack) - gInfo.spec.moduleMM * 2.0)
                    let strokeMM = (mmPerDriverRad >= 0) ? availableBehind : availableAhead

                    matchedRackIDs.insert(rStrip.partID)
                    rackMembers.append(TestRackMember(
                        partID: rStrip.partID,
                        name: rStrip.name,
                        pivot: rStrip.worldOrigin,
                        travelAxis: rStrip.worldRowDir,
                        mmPerDriverRadian: mmPerDriverRad,
                        maxStrokeMM: max(12.0, min(strokeMM, rStrip.attachment.lengthMM * 0.82))
                    ))
                    break
                }
            }

            // Detect any coaxial spinning rider seated directly ABOVE (launching fan), KEYED INSIDE (compound shaft / prong clutch),
            // OR BELOW (drop Beyblade / top) a gear in this train!
            var riderMembers: [TestRiderMember] = []
            for ev in evaluatedParts where !gearPartIDs.contains(ev.partID) && !matchedRackIDs.contains(ev.partID) && !ev.boundingBox.isEmpty {
                let evCenterXY = ev.boundingBox.center
                let evSpanXY = max(ev.boundingBox.size.x, ev.boundingBox.size.y)
                for (gInfo, gRatio) in memberInfos {
                    let delta = evCenterXY - gInfo.center
                    let radialErr = simd_length(delta - gInfo.axis * simd_dot(delta, gInfo.axis))
                    let zGapAbove = ev.boundingBox.min.z - gInfo.eval.boundingBox.max.z
                    let zGapBelow = gInfo.eval.boundingBox.min.z - ev.boundingBox.max.z
                    let overlapsGearZ = ev.boundingBox.max.z > gInfo.eval.boundingBox.min.z + 1.0 &&
                                        ev.boundingBox.min.z < gInfo.eval.boundingBox.max.z - 1.0
                    let lower = ev.node.name.lowercased()

                    // Case 0: Captive coaxial keyed shaft / drive sleeve / prong clutch engaging INSIDE a gear's bore (spins 1:1, never launches!)
                    if radialErr <= 1.5 && overlapsGearZ && evSpanXY <= gInfo.pitchRadius * 2.8 + 8.0 {
                        riderMembers.append(TestRiderMember(
                            partID: ev.partID,
                            name: ev.node.name,
                            pivot: gInfo.center,
                            axis: gInfo.axis,
                            speedRatio: gRatio,
                            launchLiftMM: 0.0
                        ))
                        break
                    }

                    // Case 1: Coaxial rider ABOVE gear (e.g., Sky Fan Propeller)
                    if radialErr <= 2.0 && zGapAbove >= -0.25 && zGapAbove <= 4.0 {
                        let isFlyer = lower.contains("fan") || lower.contains("prop") || lower.contains("rotor") || lower.contains("heli") || lower.contains("fly")
                        let liftMM: Double = (isFlyer || (!rackMembers.isEmpty && abs(gRatio) >= 1.5)) ? 68.0 : 0.0
                        riderMembers.append(TestRiderMember(
                            partID: ev.partID,
                            name: ev.node.name,
                            pivot: gInfo.center,
                            axis: gInfo.axis,
                            speedRatio: gRatio,
                            launchLiftMM: liftMM
                        ))
                        break
                    }

                    // Case 2: Coaxial rider DOCKED UNDERNEATH launcher gear / prong clutch (e.g., Beyblade / Spinning Top!)
                    if radialErr <= 2.5 && zGapBelow >= -0.25 && zGapBelow <= 6.5 && ev.boundingBox.min.z >= 0.0 {
                        let isDropTop = lower.contains("bey") || lower.contains("blade") || lower.contains("top") || lower.contains("spin")
                        let dropMM: Double = (isDropTop || (!rackMembers.isEmpty && abs(gRatio) >= 1.5)) ? -max(0.5, ev.boundingBox.min.z) : 0.0
                        riderMembers.append(TestRiderMember(
                            partID: ev.partID,
                            name: ev.node.name,
                            pivot: gInfo.center,
                            axis: gInfo.axis,
                            speedRatio: gRatio,
                            launchLiftMM: dropMM
                        ))
                        break
                    }
                }
            }

            let driver = gears[start]
            let halfH = max(10.0, driver.spec.thicknessMM * 0.8 + 4.0)
            let teethDesc = members.map { "\($0.teeth)T" }.joined(separator: " ↔ ")

            // When driven by a Ripcord Gear Rack, size rangeMax (driver degrees) cleanly to match the rack's engaged tooth stroke!
            let rangeMaxDeg: Double
            if let primaryRack = rackMembers.first, abs(primaryRack.mmPerDriverRadian) > 1e-4 {
                let driverRad = primaryRack.maxStrokeMM / abs(primaryRack.mmPerDriverRadian)
                rangeMaxDeg = max(90.0, min(1440.0, driverRad * 180.0 / .pi))
            } else {
                rangeMaxDeg = 360.0
            }

            let hasDropTop = riderMembers.contains(where: { $0.launchLiftMM < -0.1 })
            let hasFlyer = riderMembers.contains(where: { $0.launchLiftMM > 0.1 })
            let ratioText: String
            if !rackMembers.isEmpty {
                let maxBoost = memberInfos.map { abs($0.ratio) }.max() ?? 1.0
                let riderTag = hasDropTop ? " + Drop Beyblade" : (hasFlyer ? " + Launch Fan" : "")
                ratioText = String(format: "Rack → %@ (%.1f×%@)", teethDesc, maxBoost, riderTag)
            } else if members.count >= 2 {
                let maxBoost = memberInfos.map { abs($0.ratio) }.max() ?? 1.0
                ratioText = String(format: "%@ · %.2f:1 mesh", teethDesc, maxBoost)
            } else {
                ratioText = "\(driver.spec.teeth)T · \(driver.spec.style.displayName) spin"
            }

            let title: String
            if !rackMembers.isEmpty && hasDropTop {
                title = "Beyblade Ripcord Launcher"
            } else if !rackMembers.isEmpty && !riderMembers.isEmpty {
                title = "Ripcord Gear & Fan Launcher"
            } else if !rackMembers.isEmpty {
                title = "Rack & Pinion (\(members.count) gear\(members.count == 1 ? "" : "s"))"
            } else if members.count >= 2 {
                title = trainIndex == 1 ? "Gear Train (\(members.count) gears)" : "Gear Train #\(trainIndex)"
            } else {
                title = "Gear Spin: \(driver.eval.node.name)"
            }
            trainIndex += 1

            out.append(TestMechanism(
                id: "gear_\(driver.eval.partID.uuidString)",
                kind: .gearTrain,
                title: title,
                subtitle: ratioText,
                movingPartID: driver.eval.partID,
                fixedPartID: nil,
                worldPivot: driver.center,
                worldAxis: driver.axis,
                visualAxisStart: driver.center - driver.axis * halfH,
                visualAxisEnd: driver.center + driver.axis * halfH,
                rangeMax: rangeMaxDeg,
                gearMembers: members,
                rackMembers: rackMembers,
                riderMembers: riderMembers
            ))
        }
        return out
    }

    private static func detectHinges(in evaluatedParts: [EvaluatedPart]) -> [TestMechanism] {
        var groups: [UUID: [EvaluatedHingeAxis]] = [:]
        for ev in evaluatedParts {
            for h in ev.hingeAxes {
                groups[h.groupID, default: []].append(h)
            }
        }

        var out: [TestMechanism] = []
        for (groupID, axes) in groups.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            guard let leafA = axes.first(where: { $0.spec.side == .leafA }),
                  let leafB = axes.first(where: { $0.spec.side == .leafB }),
                  leafA.ownerPartID != leafB.ownerPartID,
                  let evalA = evaluatedParts.first(where: { $0.partID == leafA.ownerPartID }),
                  let evalB = evaluatedParts.first(where: { $0.partID == leafB.ownerPartID }) else {
                continue
            }

            // Orient axis direction so positive swing lifts Leaf B upward (+Z) away from the print bed!
            var axisDir = simd_length(leafB.worldAxisDir) > 1e-6 ? simd_normalize(leafB.worldAxisDir) : SIMD3<Double>(0, 1, 0)
            let worldInwardB = simd_normalize(evalB.node.transform.matrix.transformDirection(leafB.spec.inwardDirection))
            if simd_cross(axisDir, worldInwardB).z < 0 {
                axisDir = -axisDir
            }

            let defaultSwingDeg = (leafB.spec.placement == .sameSideSurface) ? 135.0 : 90.0
            out.append(TestMechanism(
                id: "hinge_\(groupID.uuidString)",
                kind: .hinge,
                title: "Hinge: \(evalB.node.name)",
                subtitle: "\(evalA.node.name) ↔ \(evalB.node.name) · \(leafB.spec.mode.shortName)",
                movingPartID: leafB.ownerPartID,
                fixedPartID: leafA.ownerPartID,
                worldPivot: leafB.worldCenter,
                worldAxis: axisDir,
                visualAxisStart: leafB.worldStart,
                visualAxisEnd: leafB.worldEnd,
                rangeMax: defaultSwingDeg
            ))
        }
        return out
    }

    private static func detectSlides(in evaluatedParts: [EvaluatedPart]) -> [TestMechanism] {
        var groups: [UUID: [EvaluatedSlideAxis]] = [:]
        for ev in evaluatedParts {
            for s in ev.slideAxes {
                groups[s.groupID, default: []].append(s)
            }
        }

        var out: [TestMechanism] = []
        for (groupID, axes) in groups.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            guard let rail = axes.first(where: { $0.spec.role == .rail }),
                  let groove = axes.first(where: { $0.spec.role == .groove }),
                  rail.ownerPartID != groove.ownerPartID,
                  let evalRail = evaluatedParts.first(where: { $0.partID == rail.ownerPartID }),
                  let evalGroove = evaluatedParts.first(where: { $0.partID == groove.ownerPartID }) else {
                continue
            }

            let travel = max(6.0, rail.spec.length)
            let slideDir = simd_length(rail.worldSlideDir) > 1e-6 ? simd_normalize(rail.worldSlideDir) : SIMD3<Double>(0, 0, 1)
            out.append(TestMechanism(
                id: "slide_\(groupID.uuidString)",
                kind: .slide,
                title: "\(rail.spec.profile.displayName) Slide: \(evalRail.node.name)",
                subtitle: String(format: "%@ in %@ · %.0f mm travel", evalRail.node.name, evalGroove.node.name, travel),
                movingPartID: rail.ownerPartID,
                fixedPartID: groove.ownerPartID,
                worldPivot: rail.worldOrigin,
                worldAxis: slideDir,
                visualAxisStart: rail.worldStart,
                visualAxisEnd: rail.worldEnd,
                rangeMax: travel
            ))
        }
        return out
    }

    private static func detectScrews(in evaluatedParts: [EvaluatedPart]) -> [TestMechanism] {
        var out: [TestMechanism] = []
        var usedBolts: Set<UUID> = []

        for boltEval in evaluatedParts {
            guard let boltThread = BoltBuilder.inspectBoltThread(boltEval.node) else { continue }
            let rawAxis = boltEval.node.transform.matrix.transformDirection(SIMD3<Double>(0, 0, 1))
            let boltAxis = simd_length(rawAxis) > 1e-6 ? simd_normalize(rawAxis) : SIMD3<Double>(0, 0, 1)
            let boltCenter = boltEval.boundingBox.center

            // Check if aligned coaxially with any threaded hole (or locking nut) on another part!
            var matchedHole: (host: EvaluatedPart, hole: EvaluatedHolePreview)? = nil
            for hostEval in evaluatedParts where hostEval.partID != boltEval.partID {
                for hp in hostEval.holePreviews where hp.spec.isThreaded {
                    guard abs(hp.spec.threadPitch - boltThread.pitchMM) < 0.35 else { continue }
                    let holeAxis = simd_length(hp.worldNormal) > 1e-6 ? simd_normalize(hp.worldNormal) : SIMD3<Double>(0, 0, 1)
                    guard abs(simd_dot(boltAxis, holeAxis)) > 0.96 else { continue }

                    let diff = hp.worldEntryPoint - boltCenter
                    let radialErr = simd_length(diff - boltAxis * simd_dot(diff, boltAxis))
                    if radialErr <= max(2.0, hp.spec.diameter * 0.35) {
                        matchedHole = (hostEval, hp)
                        break
                    }
                }
                if matchedHole != nil { break }
            }

            let shaftLen = max(6.0, boltEval.boundingBox.size.z)
            let maxTurns = max(1.5, min(6.0, (shaftLen * 0.45) / max(0.5, boltThread.pitchMM)))
            let halfSpan = max(12.0, shaftLen * 0.65)

            if let match = matchedHole {
                usedBolts.insert(boltEval.partID)
                out.append(TestMechanism(
                    id: "screw_\(boltEval.partID.uuidString)_\(match.host.partID.uuidString)",
                    kind: .screw,
                    title: "Screw: \(boltEval.node.name) ↔ \(match.host.node.name)",
                    subtitle: String(format: "%.1f mm pitch · %.1f turns (helical)", boltThread.pitchMM, maxTurns),
                    movingPartID: boltEval.partID,
                    fixedPartID: match.host.partID,
                    worldPivot: boltCenter,
                    worldAxis: boltAxis,
                    visualAxisStart: boltCenter - boltAxis * halfSpan,
                    visualAxisEnd: boltCenter + boltAxis * halfSpan,
                    rangeMax: maxTurns,
                    screwPitchMM: boltThread.pitchMM,
                    screwLeftHanded: boltThread.leftHanded
                ))
            } else if !usedBolts.contains(boltEval.partID) {
                usedBolts.insert(boltEval.partID)
                out.append(TestMechanism(
                    id: "screw_\(boltEval.partID.uuidString)",
                    kind: .screw,
                    title: "Screw Spin: \(boltEval.node.name)",
                    subtitle: String(format: "%.1f mm pitch · %.1f helical turns", boltThread.pitchMM, maxTurns),
                    movingPartID: boltEval.partID,
                    fixedPartID: nil,
                    worldPivot: boltCenter,
                    worldAxis: boltAxis,
                    visualAxisStart: boltCenter - boltAxis * halfSpan,
                    visualAxisEnd: boltCenter + boltAxis * halfSpan,
                    rangeMax: maxTurns,
                    screwPitchMM: boltThread.pitchMM,
                    screwLeftHanded: boltThread.leftHanded
                ))
            }
        }
        return out
    }

    /// Creates a user-defined custom Spin or Slide test motion on any part in the scene!
    public static func makeCustomMechanism(
        for evaluated: EvaluatedPart,
        isSpin: Bool,
        axis: MirrorAxis = .z,
        rangeMax: Double? = nil
    ) -> TestMechanism {
        let center = evaluated.boundingBox.center
        let u = axis.unitVector
        let halfSpan = max(16.0, simd_length(evaluated.boundingBox.size) * 0.65)
        let defaultRange = isSpin ? 360.0 : max(20.0, evaluated.boundingBox.size[axis.rawValue])
        let maxVal = rangeMax ?? defaultRange
        return TestMechanism(
            id: "custom_\(isSpin ? "spin" : "slide")_\(evaluated.partID.uuidString)_\(axis.label)",
            kind: isSpin ? .customSpin : .customSlide,
            title: "\(isSpin ? "Spin" : "Slide") \(axis.label): \(evaluated.node.name)",
            subtitle: isSpin
                ? String(format: "Rotate %.0f° around %@ axis", maxVal, axis.label)
                : String(format: "Slide %.0f mm along %@ axis", maxVal, axis.label),
            movingPartID: evaluated.partID,
            fixedPartID: nil,
            worldPivot: center,
            worldAxis: u,
            visualAxisStart: center - u * halfSpan,
            visualAxisEnd: center + u * halfSpan,
            rangeMax: maxVal
        )
    }

    /// Computes exact per-part rigid-body world delta matrices for the given `mechanisms`,
    /// master timeline `phase` (`0.0 ... 1.0`), `explodeFactor` (`0.0 ... 1.0`),
    /// and optional interactive `freeFlightOverrides` (per-rider extra vertical launch height & free-spin angle!).
    public static func computeWorldTransforms(
        mechanisms: [TestMechanism],
        evaluatedParts: [EvaluatedPart],
        masterPhase: Double,
        explodeFactor: Double = 0.0,
        freeFlightOverrides: [UUID: (liftMM: Double, extraSpinDeg: Double)] = [:]
    ) -> [UUID: simd_double4x4] {
        var transforms: [UUID: simd_double4x4] = [:]
        let clampedMaster = max(0.0, min(1.0, masterPhase))

        for mech in mechanisms where mech.isEnabled {
            let t = max(0.0, min(1.0, mech.manualPhaseOverride ?? clampedMaster))
            switch mech.kind {
            case .gearTrain:
                let baseDeg = mech.rangeMax * t
                let baseRad = baseDeg * .pi / 180.0
                for g in mech.gearMembers {
                    let deg = baseDeg * g.speedRatio
                    let mat = rigidTransform(pivot: g.pivot, axis: g.axis, angleRad: deg * .pi / 180.0)
                    transforms[g.partID] = mat * (transforms[g.partID] ?? .identity)
                }
                for r in mech.rackMembers {
                    let slideMM = baseRad * r.mmPerDriverRadian
                    let mat = rigidTransform(pivot: r.pivot, axis: r.travelAxis, angleRad: 0.0, axialSlideMM: slideMM)
                    transforms[r.partID] = mat * (transforms[r.partID] ?? .identity)
                }
                for rider in mech.riderMembers {
                    let spinRad: Double
                    let liftMM: Double
                    if let flight = freeFlightOverrides[rider.partID] {
                        spinRad = baseRad * rider.speedRatio + flight.extraSpinDeg * .pi / 180.0
                        liftMM = flight.liftMM
                    } else {
                        spinRad = baseRad * rider.speedRatio
                        if rider.launchLiftMM > 0.1 && t > 0.42 {
                            let u = (t - 0.42) / 0.58
                            liftMM = rider.launchLiftMM * u * u
                        } else if rider.launchLiftMM < -0.1 && t > 0.42 {
                            let u = (t - 0.42) / 0.58
                            liftMM = rider.launchLiftMM * min(1.0, u * u * 1.6)
                        } else {
                            liftMM = 0.0
                        }
                    }
                    let mat = rigidTransform(pivot: rider.pivot, axis: rider.axis, angleRad: spinRad, axialSlideMM: liftMM)
                    transforms[rider.partID] = mat * (transforms[rider.partID] ?? .identity)
                }

            case .hinge, .customSpin:
                guard let pid = mech.movingPartID else { continue }
                let deg = mech.rangeMax * t
                let mat = rigidTransform(pivot: mech.worldPivot, axis: mech.worldAxis, angleRad: deg * .pi / 180.0)
                transforms[pid] = mat * (transforms[pid] ?? .identity)

            case .slide, .customSlide:
                guard let pid = mech.movingPartID else { continue }
                let dist = mech.rangeMax * t
                let mat = rigidTransform(pivot: mech.worldPivot, axis: mech.worldAxis, angleRad: 0.0, axialSlideMM: dist)
                transforms[pid] = mat * (transforms[pid] ?? .identity)

            case .screw:
                guard let pid = mech.movingPartID else { continue }
                let turns = mech.rangeMax * t
                // Right-hand thread: +360° CCW rotation pairs with +pitch axial advance; left-hand inverts rotation sign!
                let rotSign = mech.screwLeftHanded ? -1.0 : 1.0
                let angleRad = rotSign * turns * 2.0 * .pi
                let slideMM = turns * mech.screwPitchMM
                let mat = rigidTransform(pivot: mech.worldPivot, axis: mech.worldAxis, angleRad: angleRad, axialSlideMM: slideMM)
                transforms[pid] = mat * (transforms[pid] ?? .identity)
            }
        }

        // Optional Exploded Assembly View (pushes every part smoothly outward from assembly centroid!)
        let exp = max(0.0, min(1.0, explodeFactor))
        if exp > 1e-4 && evaluatedParts.count >= 2 {
            var sumCenter = SIMD3<Double>.zero
            var count = 0.0
            for ev in evaluatedParts where !ev.boundingBox.isEmpty {
                sumCenter += ev.boundingBox.center
                count += 1.0
            }
            let centroid = count > 0 ? (sumCenter / count) : .zero
            for (idx, ev) in evaluatedParts.enumerated() where !ev.boundingBox.isEmpty {
                var offset = ev.boundingBox.center - centroid
                if simd_length(offset) < 1.0 {
                    offset = SIMD3<Double>(0, 0, Double(idx + 1) * 18.0)
                }
                var shift = offset * (exp * 0.90)
                // Keep bottom from diving below the Z = 0 print bed!
                if ev.boundingBox.min.z + shift.z < 0.0 {
                    shift.z = max(0.0, -ev.boundingBox.min.z)
                }
                let expMat = simd_double4x4.translation(shift)
                transforms[ev.partID] = expMat * (transforms[ev.partID] ?? .identity)
            }
        }

        return transforms
    }

    /// Runs exact watertight C++ Manifold 3D boolean interference / collision inspection across all parts
    /// at the specified rigid-body `transforms` (extracting glowing 3D collision intersection meshes!).
    public static func analyzeCollisions(
        evaluatedParts: [EvaluatedPart],
        transforms: [UUID: simd_double4x4],
        phase: Double = 0.0,
        minCollisionVolumeMM3: Double = 0.05
    ) -> TestCollisionReport {
        guard evaluatedParts.count >= 2 else {
            return TestCollisionReport(phase: phase, collisions: [], totalCollisionVolumeMM3: 0, checkedPartCount: evaluatedParts.count)
        }

        struct TransformedEntry {
            var eval: EvaluatedPart
            var solid: ManifoldSolid
            var bbox: BoundingBox3D
        }

        var entries: [TransformedEntry] = []
        entries.reserveCapacity(evaluatedParts.count)
        for ev in evaluatedParts where !ev.solid.isEmpty {
            let mat = transforms[ev.partID] ?? .identity
            let isIdentity = mat == .identity
            let solid = isIdentity ? ev.solid : ev.solid.transformed(by: mat)
            let bbox = isIdentity ? ev.boundingBox : solid.boundingBox
            entries.append(TransformedEntry(eval: ev, solid: solid, bbox: bbox))
        }

        var pairs: [TestCollisionPair] = []
        var totalVol = 0.0

        for i in 0..<entries.count {
            for j in (i + 1)..<entries.count {
                let a = entries[i]
                let b = entries[j]
                guard boxesOverlap(a.bbox, b.bbox) else { continue }

                let inter = a.solid.intersecting(b.solid)
                let vol = inter.volume
                if vol >= minCollisionVolumeMM3 {
                    totalVol += vol
                    pairs.append(TestCollisionPair(
                        partAID: a.eval.partID,
                        partAName: a.eval.node.name,
                        partBID: b.eval.partID,
                        partBName: b.eval.node.name,
                        volumeMM3: vol,
                        renderMesh: inter.extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 30.0)
                    ))
                }
            }
        }

        return TestCollisionReport(
            phase: phase,
            collisions: pairs,
            totalCollisionVolumeMM3: totalVol,
            checkedPartCount: entries.count
        )
    }

    /// Sweeps across the entire motion range (`0.0 ... 1.0`) in `sampleCount` steps and verifies whether
    /// the assembly operates collision-free throughout its entire cycle — or pinpoints the exact worst collision pose!
    public static func sweepFullMotion(
        mechanisms: [TestMechanism],
        evaluatedParts: [EvaluatedPart],
        sampleCount: Int = 7,
        explodeFactor: Double = 0.0,
        minCollisionVolumeMM3: Double = 0.05
    ) -> TestMotionSweepReport {
        let steps = max(2, min(17, sampleCount))
        var worstReport = TestCollisionReport.empty
        var peakVol = -1.0
        var worstPhase = 0.0

        for k in 0..<steps {
            let t = Double(k) / Double(steps - 1)
            let xforms = computeWorldTransforms(
                mechanisms: mechanisms,
                evaluatedParts: evaluatedParts,
                masterPhase: t,
                explodeFactor: explodeFactor
            )
            let rep = analyzeCollisions(
                evaluatedParts: evaluatedParts,
                transforms: xforms,
                phase: t,
                minCollisionVolumeMM3: minCollisionVolumeMM3
            )
            if rep.totalCollisionVolumeMM3 > peakVol {
                peakVol = rep.totalCollisionVolumeMM3
                worstPhase = t
                worstReport = rep
            }
        }

        return TestMotionSweepReport(
            samplesTested: steps,
            worstPhase: worstPhase,
            peakCollisionVolumeMM3: max(0.0, peakVol),
            worstReport: worstReport
        )
    }

    /// Exact triangle-accurate raycast against parts at their LIVE rigid-body Test-Modelo transforms (0 ms CSG cost!).
    public static func raycastLiveParts(
        rayOrigin: SIMD3<Double>,
        rayDirection: SIMD3<Double>,
        evaluatedParts: [EvaluatedPart],
        transforms: [UUID: simd_double4x4]
    ) -> TestLiveRaycastHit? {
        let dirLen = simd_length(rayDirection)
        guard dirLen > 1e-8 else { return nil }
        let unitDir = rayDirection / dirLen
        var best: TestLiveRaycastHit?

        for ev in evaluatedParts where !ev.solid.isEmpty {
            let mat = transforms[ev.partID] ?? .identity
            let isIdentity = (mat == .identity)
            let localOrigin: SIMD3<Double>
            let localDir: SIMD3<Double>
            if isIdentity {
                localOrigin = rayOrigin
                localDir = unitDir
            } else {
                let inv = mat.inverse
                localOrigin = inv.transformPoint(rayOrigin)
                let dRaw = inv.transformDirection(unitDir)
                let dLen = simd_length(dRaw)
                guard dLen > 1e-8 else { continue }
                localDir = dRaw / dLen
            }

            if let hit = ev.solid.raycast(origin: localOrigin, direction: localDir) {
                let worldPt = isIdentity ? hit.point : mat.transformPoint(hit.point)
                let worldNormRaw = isIdentity ? hit.normal : mat.transformDirection(hit.normal)
                let worldNorm = simd_length(worldNormRaw) > 1e-6 ? simd_normalize(worldNormRaw) : SIMD3<Double>(0, 0, 1)
                let dist = simd_distance(rayOrigin, worldPt)
                if best == nil || dist < best!.distance {
                    best = TestLiveRaycastHit(
                        partID: ev.partID,
                        worldPoint: worldPt,
                        worldNormal: worldNorm,
                        distance: dist
                    )
                }
            }
        }
        return best
    }

    /// Resolves the direct 3D drag interaction handle for `partID` inside active `mechanisms`.
    /// Returns `nil` for stationary frames/chassis so dragging them cleanly orbits the camera instead!
    public static func interactiveHandle(
        forPartID partID: UUID,
        in mechanisms: [TestMechanism]
    ) -> TestInteractiveHandle? {
        for mech in mechanisms where mech.isEnabled {
            let hasLauncherRider = mech.riderMembers.contains { abs($0.launchLiftMM) > 0.1 }
            let isDropLauncher = mech.riderMembers.contains { $0.launchLiftMM < -0.1 }

            // 1. Ripcord / Linear Gear Rack member -> 1:1 linear pull drives the entire gear train & fan/Beyblade!
            if let rack = mech.rackMembers.first(where: { $0.partID == partID }) {
                let mmPerPhase = (mech.rangeMax * .pi / 180.0) * rack.mmPerDriverRadian
                if abs(mmPerPhase) > 1e-3 {
                    let hint: String
                    if isDropLauncher {
                        hint = "Drag \(rack.name) to rev up & LET IT RIP! (Yank fast to drop & spin Beyblade!)"
                    } else if hasLauncherRider {
                        hint = "Drag \(rack.name) to spin gears & launch fan! (Yank fast for higher flight!)"
                    } else {
                        hint = "Drag \(rack.name) to drive meshing gears live!"
                    }
                    return TestInteractiveHandle(
                        partID: partID,
                        partName: rack.name,
                        mechanismID: mech.id,
                        kind: .gearTrain,
                        dragKind: .linear(axis: rack.travelAxis, mmPerPhase: mmPerPhase),
                        hasLaunchingRider: hasLauncherRider,
                        hintLabel: hint
                    )
                }
            }

            // 2. Any Gear in a Gear Train -> direct rotary grab spins the whole train (and moves any meshed rack!)
            if let gear = mech.gearMembers.first(where: { $0.partID == partID }) {
                let degPerPhase = mech.rangeMax * gear.speedRatio
                if abs(degPerPhase) > 1e-3 {
                    let wrap = mech.rackMembers.isEmpty
                    return TestInteractiveHandle(
                        partID: partID,
                        partName: gear.name,
                        mechanismID: mech.id,
                        kind: .gearTrain,
                        dragKind: .rotary(pivot: gear.pivot, axis: gear.axis, degPerPhase: degPerPhase, wrapLoop: wrap),
                        hasLaunchingRider: hasLauncherRider,
                        hintLabel: "Rotate \(gear.name) directly to drive the gear train!"
                    )
                }
            }

            // 3. Coaxial Rider / Fan / Beyblade -> grabbing and spinning back-drives the gears!
            if let rider = mech.riderMembers.first(where: { $0.partID == partID }) {
                let degPerPhase = mech.rangeMax * rider.speedRatio
                if abs(degPerPhase) > 1e-3 {
                    let wrap = mech.rackMembers.isEmpty
                    return TestInteractiveHandle(
                        partID: partID,
                        partName: rider.name,
                        mechanismID: mech.id,
                        kind: .gearTrain,
                        dragKind: .rotary(pivot: rider.pivot, axis: rider.axis, degPerPhase: degPerPhase, wrapLoop: wrap),
                        hasLaunchingRider: hasLauncherRider,
                        hintLabel: "Spin \(rider.name) directly to turn the gearbox!"
                    )
                }
            }

            // 4. Hinge, Slide, Screw, Custom Spin, Custom Slide
            if mech.movingPartID == partID {
                switch mech.kind {
                case .hinge:
                    return TestInteractiveHandle(
                        partID: partID,
                        partName: mech.title,
                        mechanismID: mech.id,
                        kind: .hinge,
                        dragKind: .rotary(pivot: mech.worldPivot, axis: mech.worldAxis, degPerPhase: mech.rangeMax, wrapLoop: false),
                        hasLaunchingRider: false,
                        hintLabel: "Drag \(mech.title) to swing hinge open & closed!"
                    )
                case .customSpin:
                    return TestInteractiveHandle(
                        partID: partID,
                        partName: mech.title,
                        mechanismID: mech.id,
                        kind: .customSpin,
                        dragKind: .rotary(pivot: mech.worldPivot, axis: mech.worldAxis, degPerPhase: mech.rangeMax, wrapLoop: true),
                        hasLaunchingRider: false,
                        hintLabel: "Drag to spin \(mech.title)!"
                    )
                case .slide, .customSlide:
                    return TestInteractiveHandle(
                        partID: partID,
                        partName: mech.title,
                        mechanismID: mech.id,
                        kind: mech.kind,
                        dragKind: .linear(axis: mech.worldAxis, mmPerPhase: mech.rangeMax),
                        hasLaunchingRider: false,
                        hintLabel: "Drag along track to slide \(mech.title)!"
                    )
                case .screw:
                    let totalSlideMM = mech.rangeMax * mech.screwPitchMM
                    return TestInteractiveHandle(
                        partID: partID,
                        partName: mech.title,
                        mechanismID: mech.id,
                        kind: .screw,
                        dragKind: .linear(axis: mech.worldAxis, mmPerPhase: totalSlideMM),
                        hasLaunchingRider: false,
                        hintLabel: "Drag along axis to screw \(mech.title) in & out!"
                    )
                case .gearTrain:
                    break
                }
            }
        }
        return nil
    }

    private static func boxesOverlap(_ a: BoundingBox3D, _ b: BoundingBox3D) -> Bool {
        let eps = 0.01
        return a.min.x < b.max.x - eps && a.max.x > b.min.x + eps &&
               a.min.y < b.max.y - eps && a.max.y > b.min.y + eps &&
               a.min.z < b.max.z - eps && a.max.z > b.min.z + eps
    }
}
