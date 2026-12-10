import Foundation
import simd

// MARK: - Freehand Auto-Snap Shape Classifier

public enum SketchAutoSnap {
    /// Classifies a raw freehand stroke (`points` in mm) into a crisp circle, rectangle, line, or simplified polygon.
    /// When `enableShapeSnap == false`, simplifies the stroke cleanly with Ramer-Douglas-Peucker while preserving organic curves.
    public static func classify(
        points rawPoints: [SIMD2<Double>],
        preferClosed: Bool = true,
        enableShapeSnap: Bool = true
    ) -> SketchShapeGeometry {
        let cleaned = deduplicate(rawPoints, minStep: 0.4)
        guard cleaned.count >= 2 else {
            let p = cleaned.first ?? .zero
            return .circle(center: p, diameter: 10.0)
        }
        if cleaned.count == 2 {
            return .line(start: cleaned[0], end: cleaned[1])
        }

        // Compute bounds & stroke metrics
        var mn = cleaned[0]
        var mx = cleaned[0]
        var pathLen = 0.0
        for i in 0..<cleaned.count {
            mn = SIMD2(min(mn.x, cleaned[i].x), min(mn.y, cleaned[i].y))
            mx = SIMD2(max(mx.x, cleaned[i].x), max(mx.y, cleaned[i].y))
            if i > 0 {
                pathLen += hypot(cleaned[i].x - cleaned[i - 1].x, cleaned[i].y - cleaned[i - 1].y)
            }
        }
        let size = mx - mn
        let diag = hypot(size.x, size.y)
        let endDist = hypot(cleaned.last!.x - cleaned.first!.x, cleaned.last!.y - cleaned.first!.y)

        if diag < 1.5 {
            return .circle(center: (mn + mx) * 0.5, diameter: 8.0)
        }

        let isEffectivelyClosed = preferClosed || (endDist <= max(6.0, diag * 0.28))

        // 1. Straight line check (open stroke whose path length ≈ endpoint distance)
        if !preferClosed && endDist > diag * 0.75 && pathLen <= endDist * 1.12 {
            return .line(start: cleaned.first!, end: cleaned.last!)
        }

        if enableShapeSnap && isEffectivelyClosed && cleaned.count >= 8 {
            let center = (mn + mx) * 0.5
            let aspect = min(size.x, size.y) / max(0.001, max(size.x, size.y))

            // 2. Circle check: uniform radial distance from center + near-1:1 aspect ratio
            if aspect >= 0.72 {
                let radii = cleaned.map { hypot($0.x - center.x, $0.y - center.y) }
                let meanR = radii.reduce(0.0, +) / Double(radii.count)
                if meanR > 1.5 {
                    let variance = radii.reduce(0.0) { $0 + pow($1 - meanR, 2) } / Double(radii.count)
                    let cv = sqrt(variance) / meanR
                    if cv < 0.16 {
                        return .circle(center: center, diameter: ((meanR * 2.0) * 2.0).rounded() / 2.0)
                    }
                }
            }

            // 3. Rectangle check: polygon area close to bounding-box area & simplified to ~4 corners
            let simplified = rdpSimplify(cleaned, epsilon: max(1.0, diag * 0.045))
            let polyArea = abs(signedArea(cleaned))
            let boxArea = max(0.001, size.x * size.y)
            let fillRatio = polyArea / boxArea
            if fillRatio >= 0.76 && fillRatio <= 1.08 && simplified.count >= 4 && simplified.count <= 7 {
                let cornerR = fillRatio < 0.90 ? min(size.x, size.y) * 0.14 : 0.0
                return .rectangle(
                    center: center,
                    size: SIMD2(max(2.0, (size.x * 2.0).rounded() / 2.0), max(2.0, (size.y * 2.0).rounded() / 2.0)),
                    cornerRadius: (cornerR * 2.0).rounded() / 2.0
                )
            }
        }

        // 4. Preserve organic curve as a smooth simplified polygon
        let eps = max(0.6, diag * 0.018)
        let simplified = rdpSimplify(cleaned, epsilon: eps)
        let finalPts = ensureCounterClockwise(simplified.count >= 3 ? simplified : cleaned)
        return .polygon(points: finalPts, isClosed: isEffectivelyClosed)
    }

    public static func deduplicate(_ pts: [SIMD2<Double>], minStep: Double) -> [SIMD2<Double>] {
        var out: [SIMD2<Double>] = []
        for p in pts {
            if let last = out.last, hypot(p.x - last.x, p.y - last.y) < minStep { continue }
            out.append(p)
        }
        return out
    }

    public static func rdpSimplify(_ pts: [SIMD2<Double>], epsilon: Double) -> [SIMD2<Double>] {
        guard pts.count > 2 else { return pts }
        var maxDist = 0.0
        var maxIdx = 0
        let a = pts.first!
        let b = pts.last!
        let ab = b - a
        let len = hypot(ab.x, ab.y)
        for i in 1..<(pts.count - 1) {
            let d: Double
            if len < 1e-8 {
                d = hypot(pts[i].x - a.x, pts[i].y - a.y)
            } else {
                d = abs((pts[i].x - a.x) * ab.y - (pts[i].y - a.y) * ab.x) / len
            }
            if d > maxDist {
                maxDist = d
                maxIdx = i
            }
        }
        if maxDist > epsilon {
            let left = rdpSimplify(Array(pts[0...maxIdx]), epsilon: epsilon)
            let right = rdpSimplify(Array(pts[maxIdx..<pts.count]), epsilon: epsilon)
            return Array(left.dropLast()) + right
        }
        return [a, b]
    }

    public static func signedArea(_ pts: [SIMD2<Double>]) -> Double {
        guard pts.count >= 3 else { return 0 }
        var sum = 0.0
        for i in 0..<pts.count {
            let a = pts[i]
            let b = pts[(i + 1) % pts.count]
            sum += a.x * b.y - b.x * a.y
        }
        return sum * 0.5
    }

    public static func ensureCounterClockwise(_ pts: [SIMD2<Double>]) -> [SIMD2<Double>] {
        guard pts.count >= 3 else { return pts }
        return signedArea(pts) < 0 ? pts.reversed() : pts
    }
}

// MARK: - Build Report

public struct SketchBuildReport: Sendable {
    public var generatedParts: [PartNode]
    public var appliedConnections: [String]
    public var warnings: [String]

    public init(
        generatedParts: [PartNode] = [],
        appliedConnections: [String] = [],
        warnings: [String] = []
    ) {
        self.generatedParts = generatedParts
        self.appliedConnections = appliedConnections
        self.warnings = warnings
    }
}

// MARK: - 2.5D Multi-Sketch Offline In-Engine CAD Compiler

public enum SketchMeBuilder {
    private struct ScrewLinkTarget {
        var holeSketchID: UUID
        var holeItemID: UUID
        var pitchMM: Double
        var diameterMM: Double
    }

    /// Compiles a multi-sketch 2.5D `SketchDocument` (including semantic holes, screw holes, screws,
    /// gears, hinges, 2-view silhouette carving, and cross-sketch relationship arrows) into watertight `PartNode`s.
    public static func build(
        document rawDoc: SketchDocument,
        evaluator: GeometryEvaluator = GeometryEvaluator()
    ) -> SketchBuildReport {
        var doc = rawDoc
        var appliedConnections: [String] = []
        var warnings: [String] = []

        // ---------------------------------------------------------------------
        // PASS 1: Resolve Relationship Arrows (Screw -> Screw Hole, Gear <-> Gear)
        // ---------------------------------------------------------------------
        var screwFitOverrides: [UUID: ScrewLinkTarget] = [:] // screwItemID -> target hole info
        var gearPhaseDegOverrides: [UUID: Double] = [:]
        var gearHelixSignOverrides: [UUID: Double] = [:]

        for conn in doc.connections {
            switch conn.kind {
            case .screwFit:
                guard let fromIdx = doc.sketches.firstIndex(where: { $0.id == conn.fromSketchID }),
                      let toIdx = doc.sketches.firstIndex(where: { $0.id == conn.toSketchID }) else { continue }
                let fromItemIdx = doc.sketches[fromIdx].items.firstIndex(where: { $0.id == conn.fromItemID })
                let toItemIdx = doc.sketches[toIdx].items.firstIndex(where: { $0.id == conn.toItemID })

                // Identify which endpoint is the screw and which is the hole
                let pair: (sSketch: Int, sItem: Int, hSketch: Int, hItem: Int)? = {
                    if let fi = fromItemIdx, let ti = toItemIdx {
                        let a = doc.sketches[fromIdx].items[fi]
                        let b = doc.sketches[toIdx].items[ti]
                        if a.kind == .screw && (b.kind == .screwHole || b.kind == .hole) {
                            return (fromIdx, fi, toIdx, ti)
                        }
                        if b.kind == .screw && (a.kind == .screwHole || a.kind == .hole) {
                            return (toIdx, ti, fromIdx, fi)
                        }
                    }
                    // Fallback: first screw in fromSketch -> first screwHole/hole in toSketch
                    if let fi = doc.sketches[fromIdx].items.firstIndex(where: { $0.kind == .screw }),
                       let ti = doc.sketches[toIdx].items.firstIndex(where: { $0.kind == .screwHole || $0.kind == .hole }) {
                        return (fromIdx, fi, toIdx, ti)
                    }
                    if let fi = doc.sketches[toIdx].items.firstIndex(where: { $0.kind == .screw }),
                       let ti = doc.sketches[fromIdx].items.firstIndex(where: { $0.kind == .screwHole || $0.kind == .hole }) {
                        return (toIdx, fi, fromIdx, ti)
                    }
                    return nil
                }()

                if let p = pair {
                    var holeItem = doc.sketches[p.hSketch].items[p.hItem]
                    var screwItem = doc.sketches[p.sSketch].items[p.sItem]

                    // Match thread size & pitch between Screw and Screw Hole!
                    let nominalD: Double
                    let pitch: Double
                    if let metric = holeItem.metricSize ?? screwItem.metricSize {
                        holeItem.metricSize = metric
                        screwItem.metricSize = metric
                        nominalD = metric.nominalDiameterMM
                        pitch = max(0.8, metric.isoPitchMM)
                        if holeItem.kind == .hole { holeItem.kind = .screwHole }
                        if metric.supportsDirectPrintedThread {
                            holeItem.screwHoleStyle = .printedThread
                        }
                    } else {
                        nominalD = max(3.0, holeItem.customDiameterMM ?? screwItem.effectiveDiameterMM)
                        pitch = max(0.8, holeItem.threadPitchMM)
                        holeItem.customDiameterMM = nominalD + 0.45
                        screwItem.customDiameterMM = nominalD
                    }
                    holeItem.threadPitchMM = pitch
                    screwItem.threadPitchMM = pitch
                    screwItem.geometry = .circle(center: screwItem.geometry.center2D, diameter: nominalD)

                    doc.sketches[p.hSketch].items[p.hItem] = holeItem
                    doc.sketches[p.sSketch].items[p.sItem] = screwItem

                    screwFitOverrides[screwItem.id] = ScrewLinkTarget(
                        holeSketchID: doc.sketches[p.hSketch].id,
                        holeItemID: holeItem.id,
                        pitchMM: pitch,
                        diameterMM: nominalD
                    )
                    appliedConnections.append("Fitted \(screwItem.resolvedTitle) → \(holeItem.resolvedTitle) (Ø\(String(format: "%.1f", nominalD)) mm, pitch \(String(format: "%.2f", pitch)) mm)")
                }

            case .gearMesh:
                guard let aS = doc.sketches.firstIndex(where: { $0.id == conn.fromSketchID }),
                      let bS = doc.sketches.firstIndex(where: { $0.id == conn.toSketchID }),
                      let aI = doc.sketches[aS].items.firstIndex(where: { $0.id == conn.fromItemID }) ?? doc.sketches[aS].items.firstIndex(where: { $0.kind == .gear }),
                      let bI = doc.sketches[bS].items.firstIndex(where: { $0.id == conn.toItemID }) ?? doc.sketches[bS].items.firstIndex(where: { $0.kind == .gear }) else {
                    continue
                }
                if aS == bS && aI == bI { continue }

                let gearA = doc.sketches[aS].items[aI]
                var gearB = doc.sketches[bS].items[bI]
                gearB.gearModuleMM = gearA.gearModuleMM
                gearB.gearStyle = gearA.gearStyle
                gearB.thicknessMM = gearA.thicknessMM

                // Compute exact involute meshing center distance & place Gear B along the drawn vector!
                let radClear = 0.35
                let centerDist = 0.5 * gearA.gearModuleMM * Double(gearA.gearTeeth + gearB.gearTeeth) + radClear
                if gearA.plane == gearB.plane {
                    let cA = gearA.geometry.center2D + gearA.plane.project(point3D: doc.sketches[aS].offsetMM)
                    let cB = gearB.geometry.center2D + gearB.plane.project(point3D: doc.sketches[bS].offsetMM)
                    let delta = cB - cA
                    let dir = simd_length(delta) > 1e-4 ? simd_normalize(delta) : SIMD2<Double>(1, 0)
                    let newWorldUV = cA + dir * centerDist
                    let localUV = newWorldUV - gearB.plane.project(point3D: doc.sketches[bS].offsetMM)
                    let pitchD = Double(gearB.gearTeeth) * gearB.gearModuleMM
                    gearB.geometry = .circle(center: localUV, diameter: pitchD)

                    let lineAngleDeg = atan2(dir.y, dir.x) * 180.0 / .pi
                    let valleyOffset = (gearB.gearTeeth % 2 == 0) ? (180.0 / Double(gearB.gearTeeth)) : 0.0
                    gearPhaseDegOverrides[gearA.id] = lineAngleDeg
                    gearPhaseDegOverrides[gearB.id] = lineAngleDeg + valleyOffset
                    gearHelixSignOverrides[gearA.id] = 1.0
                    gearHelixSignOverrides[gearB.id] = -1.0
                }
                doc.sketches[bS].items[bI] = gearB
                appliedConnections.append("Meshed \(gearA.gearTeeth)T ↔ \(gearB.gearTeeth)T gears (m=\(String(format: "%.2f", gearA.gearModuleMM)), CD=\(String(format: "%.2f", centerDist)) mm)")

            case .hingeJoin, .slideJoin, .align, .note:
                break
            }
        }

        // ---------------------------------------------------------------------
        // PASS 2: Compile Each Visible SketchLayer into Watertight 3D PartNode(s)
        // ---------------------------------------------------------------------
        var sketchPrimaryParts: [UUID: PartNode] = [:]
        var standaloneExtras: [PartNode] = []
        var sketchLocalBoundsMap: [UUID: BoundingBox3D] = [:]

        for sketch in doc.sketches where sketch.isVisible {
            let localBounds = sketch.estimatedLocalBounds3D()
            sketchLocalBoundsMap[sketch.id] = localBounds

            let solidItems = sketch.items.filter { $0.kind == .solid }
            let gearItems = sketch.items.filter { $0.kind == .gear }
            let screwItems = sketch.items.filter { $0.kind == .screw }
            let holeItems = sketch.items.filter { $0.kind == .hole || $0.kind == .screwHole }
            let hingeItems = sketch.items.filter { $0.kind == .hinge }

            var addNodes: [PartNode] = []
            var carveNodes: [PartNode] = []

            for item in solidItems {
                guard let node = buildSolidNode(item: item, sketch: sketch, localBounds: localBounds) else { continue }
                if item.solidMode == .carve {
                    carveNodes.append(node)
                } else {
                    addNodes.append(node)
                }
            }

            // Build gears belonging to this sketch
            var gearNodes: [PartNode] = []
            for item in gearItems {
                let phase = gearPhaseDegOverrides[item.id] ?? 0.0
                let helixSign = gearHelixSignOverrides[item.id] ?? 1.0
                let gNode = buildGearNode(
                    item: item,
                    sketch: sketch,
                    localBounds: localBounds,
                    phaseDeg: phase,
                    helixSign: helixSign
                )
                gearNodes.append(gNode)
            }

            // Assemble primary body for this sketch
            var primaryPart: PartNode?
            if !addNodes.isEmpty {
                let baseBody: PartNode
                if addNodes.count == 1 {
                    baseBody = addNodes[0]
                } else {
                    baseBody = PartNode(
                        name: sketch.name,
                        color: sketch.color,
                        transform: .identity,
                        content: .boolean(op: .union, children: addNodes)
                    )
                }

                if !carveNodes.isEmpty {
                    primaryPart = PartNode(
                        name: sketch.name,
                        color: sketch.color,
                        transform: .identity,
                        content: .boolean(op: .intersect, children: [baseBody] + carveNodes)
                    )
                } else {
                    var renamed = baseBody
                    renamed.name = sketch.name
                    renamed.color = sketch.color
                    primaryPart = renamed
                }

                // If there are gears drawn inside a solid sketch, decide whether to keep them standalone (if multiple gears or meshed!)
                // vs merged into the body. Keeping meshed gears as separate printable parts ensures they spin freely!
                for gNode in gearNodes {
                    standaloneExtras.append(gNode)
                }
            } else if !gearNodes.isEmpty {
                if gearNodes.count == 1 {
                    var g = gearNodes[0]
                    g.name = sketch.name
                    primaryPart = g
                } else {
                    standaloneExtras.append(contentsOf: gearNodes)
                }
            } else if !carveNodes.isEmpty {
                primaryPart = PartNode(
                    name: sketch.name,
                    color: sketch.color,
                    transform: .identity,
                    content: carveNodes.count == 1 ? carveNodes[0].content : .boolean(op: .intersect, children: carveNodes)
                )
            }

            // Attach holes & screw holes cleanly to the primary part of this sketch
            if var body = primaryPart {
                let bodyOffset = sketch.offsetMM
                if bodyOffset != .zero {
                    body.transform.position += bodyOffset
                }
                let evalBody = evaluator.evaluateTopLevel(part: body)
                let hostLocalBox = evalBody.hostLocalBoundingBox.isEmpty ? evalBody.boundingBox : evalBody.hostLocalBoundingBox
                let invWorld = body.transform.matrix.inverse

                for hItem in holeItems {
                    let hSpec = buildHoleSpec(
                        item: hItem,
                        sketch: sketch,
                        localBounds: localBounds,
                        hostWorldToLocal: invWorld,
                        hostLocalBox: hostLocalBox
                    )
                    body.holes.append(hSpec)
                }

                for hingeItem in hingeItems {
                    if let hingeAtt = buildHingeAttachment(
                        item: hingeItem,
                        sketch: sketch,
                        localBounds: localBounds,
                        hostWorldToLocal: invWorld,
                        side: .leafA,
                        groupID: hingeItem.id
                    ) {
                        body.hinges.append(hingeAtt)
                    }
                }

                sketchPrimaryParts[sketch.id] = body
            } else if !holeItems.isEmpty {
                warnings.append("\"\(sketch.name)\" has holes without a solid body — add a Solid shape on Top/Front/Right.")
            }

            // Build 3D-printable threaded Screws drawn in this sketch!
            for sItem in screwItems {
                let bolt = buildScrewPart(
                    item: sItem,
                    sketch: sketch,
                    localBounds: localBounds,
                    linkedTarget: screwFitOverrides[sItem.id],
                    allDoc: doc,
                    sketchBoundsMap: sketchLocalBoundsMap
                )
                standaloneExtras.append(bolt)
            }
        }

        // ---------------------------------------------------------------------
        // PASS 3: Apply Cross-Sketch Mechanical Joins (Hinge & Slide Arrows)
        // ---------------------------------------------------------------------
        for conn in doc.connections {
            guard conn.fromSketchID != conn.toSketchID,
                  var partA = sketchPrimaryParts[conn.fromSketchID],
                  var partB = sketchPrimaryParts[conn.toSketchID] else { continue }

            let evalA = evaluator.evaluateTopLevel(part: partA)
            let evalB = evaluator.evaluateTopLevel(part: partB)
            let boxA = evalA.boundingBox
            let boxB = evalB.boundingBox
            guard !boxA.isEmpty, !boxB.isEmpty else { continue }

            let centerDelta = boxB.center - boxA.center
            let horizDir = simd_length(SIMD2(centerDelta.x, centerDelta.y)) > 1e-4
                ? simd_normalize(SIMD3<Double>(centerDelta.x, centerDelta.y, 0))
                : SIMD3<Double>(1, 0, 0)
            let axisDir = simd_normalize(simd_cross(SIMD3<Double>(0, 0, 1), horizDir))
            let midWorld = (boxA.center + boxB.center) * 0.5
            let seamZ = min(boxA.max.z, boxB.max.z) * 0.5 + max(boxA.min.z, boxB.min.z) * 0.5
            let jointWorld = SIMD3<Double>(midWorld.x, midWorld.y, max(4.0, seamZ))

            switch conn.kind {
            case .hingeJoin:
                let groupID = conn.id
                let len = max(14.0, min(min(boxA.size.x, boxA.size.y), min(boxB.size.x, boxB.size.y)) * 0.72)
                let invA = partA.transform.matrix.inverse
                let invB = partB.transform.matrix.inverse
                let attA = HingeAttachment(
                    groupID: groupID,
                    name: "Sketch Hinge A",
                    side: .leafA,
                    placement: .edgeBetween,
                    mode: .printInPlace,
                    axisCenter: invA.transformPoint(jointWorld),
                    axisDirection: invA.transformDirection(axisDir),
                    inwardDirection: invA.transformDirection(-horizDir),
                    upDirection: invA.transformDirection(SIMD3(0, 0, 1)),
                    length: len,
                    barrelDiameter: 7.0,
                    knuckleCount: 5,
                    clearance: 0.35
                )
                let attB = HingeAttachment(
                    groupID: groupID,
                    name: "Sketch Hinge B",
                    side: .leafB,
                    placement: .edgeBetween,
                    mode: .printInPlace,
                    axisCenter: invB.transformPoint(jointWorld),
                    axisDirection: invB.transformDirection(axisDir),
                    inwardDirection: invB.transformDirection(horizDir),
                    upDirection: invB.transformDirection(SIMD3(0, 0, 1)),
                    length: len,
                    barrelDiameter: 7.0,
                    knuckleCount: 5,
                    clearance: 0.35
                )
                partA.hinges.append(attA)
                partB.hinges.append(attB)
                sketchPrimaryParts[conn.fromSketchID] = partA
                sketchPrimaryParts[conn.toSketchID] = partB
                appliedConnections.append("Added print-in-place hinge connecting \(partA.name) ↔ \(partB.name)")

            case .slideJoin:
                let groupID = conn.id
                let len = max(14.0, min(boxA.size.z, boxB.size.z) * 0.85)
                let invA = partA.transform.matrix.inverse
                let invB = partB.transform.matrix.inverse
                let railA = SlideAttachment(
                    groupID: groupID,
                    name: "Sketch Slide Rail",
                    role: .rail,
                    profile: .dovetail,
                    origin: invA.transformPoint(jointWorld),
                    insertDirection: invA.transformDirection(horizDir),
                    slideDirection: invA.transformDirection(SIMD3(0, 0, 1)),
                    depth: 4.5,
                    headWidth: 9.0,
                    length: len,
                    clearance: 0.30
                )
                let grooveB = SlideAttachment(
                    groupID: groupID,
                    name: "Sketch Slide Groove",
                    role: .groove,
                    profile: .dovetail,
                    origin: invB.transformPoint(jointWorld),
                    insertDirection: invB.transformDirection(horizDir),
                    slideDirection: invB.transformDirection(SIMD3(0, 0, 1)),
                    depth: 4.5,
                    headWidth: 9.0,
                    length: len,
                    clearance: 0.30
                )
                partA.slides.append(railA)
                partB.slides.append(grooveB)
                sketchPrimaryParts[conn.fromSketchID] = partA
                sketchPrimaryParts[conn.toSketchID] = partB
                appliedConnections.append("Added dovetail slide connecting \(partA.name) → \(partB.name)")

            default:
                break
            }
        }

        // Preserve sketch ordering & ground parts safely onto Z >= 0 print bed!
        var output: [PartNode] = []
        for sketch in doc.sketches {
            if let p = sketchPrimaryParts[sketch.id] {
                output.append(groundOnBedIfBelow(part: p, evaluator: evaluator))
            }
        }
        for extra in standaloneExtras {
            output.append(groundOnBedIfBelow(part: extra, evaluator: evaluator))
        }

        return SketchBuildReport(
            generatedParts: output,
            appliedConnections: appliedConnections,
            warnings: warnings
        )
    }

    // MARK: - Private Geometry Builders

    private static func buildSolidNode(
        item: SketchItem,
        sketch: SketchLayer,
        localBounds: BoundingBox3D
    ) -> PartNode? {
        let isCarve = (item.solidMode == .carve)
        let depthSpan: Double = {
            if isCarve {
                // Carve silhouette spans generously through the entire sketch volume so intersection cleanly sculpts!
                let maxDim = max(localBounds.size.x, max(localBounds.size.y, localBounds.size.z))
                return max(maxDim + 40.0, max(item.thicknessMM, 60.0))
            }
            return max(1.0, item.thicknessMM)
        }()

        // Determine extrusion center depth along plane's normal
        let centerNormalDepth: Double = {
            if isCarve {
                return simd_dot(localBounds.center, item.plane.basis.normal)
            }
            switch item.plane {
            case .top:
                return item.planeOffsetMM + depthSpan * 0.5
            case .bottom:
                return -(item.planeOffsetMM + depthSpan * 0.5)
            case .front, .back, .left, .right:
                return item.planeOffsetMM
            }
        }()

        let rotDeg = item.plane.localToWorldRotationDeg

        switch item.geometry {
        case .rectangle(let c, let s, let cr):
            let w = max(1.0, abs(s.x))
            let d = max(1.0, abs(s.y))
            let pos = item.plane.point3D(uv: c, depthAlongNormal: centerNormalDepth)
            let spec: PrimitiveSpec
            if cr > 0.25 {
                spec = PrimitiveSpec(
                    kind: .roundedBox,
                    width: w,
                    depth: d,
                    height: depthSpan,
                    cornerRadius: min(cr, min(w, d) * 0.48)
                )
            } else {
                spec = PrimitiveSpec(kind: .box, width: w, depth: d, height: depthSpan)
            }
            return PartNode(
                name: item.resolvedTitle,
                color: sketch.color,
                transform: Transform3D(position: pos, rotationDeg: rotDeg),
                content: .primitive(spec)
            )

        case .circle(let c, let dia):
            let d = max(1.0, abs(dia))
            let pos = item.plane.point3D(uv: c, depthAlongNormal: centerNormalDepth)
            let spec = PrimitiveSpec(kind: .cylinder, width: d, depth: d, height: depthSpan, diameter: d, segments: 48)
            return PartNode(
                name: item.resolvedTitle,
                color: sketch.color,
                transform: Transform3D(position: pos, rotationDeg: rotDeg),
                content: .primitive(spec)
            )

        case .polygon(let rawPts, _):
            guard rawPts.count >= 3 else { return nil }
            let pts = SketchAutoSnap.ensureCounterClockwise(rawPts)
            let b = item.geometry.bounds2D
            let center = (b.min + b.max) * 0.5
            let maxExtent = max(0.5, max(b.max.x - b.min.x, b.max.y - b.min.y))
            let normalized = pts.map { ($0 - center) / maxExtent }
            let svgSpec = SVG3DSpec(
                sourceFileName: item.resolvedTitle,
                normalizedContours: [normalized],
                targetSizeMM: maxExtent,
                heightMM: depthSpan,
                useNonZeroFill: true,
                hasBackingPlate: false
            )
            let pos = item.plane.point3D(uv: center, depthAlongNormal: centerNormalDepth)
            return PartNode(
                name: item.resolvedTitle,
                color: sketch.color,
                transform: Transform3D(position: pos, rotationDeg: rotDeg),
                content: .svg3D(svgSpec)
            )

        case .line(let a, let b):
            // Thicken an open solid line into a structural wall rib!
            let dir = b - a
            let len = hypot(dir.x, dir.y)
            guard len >= 1.0 else { return nil }
            let mid = (a + b) * 0.5
            let angDeg = atan2(dir.y, dir.x) * 180.0 / .pi
            let pos = item.plane.point3D(uv: mid, depthAlongNormal: centerNormalDepth)
            let wallT = max(2.4, min(10.0, item.thicknessMM * 0.25))
            let childBox = PartNode(
                name: item.resolvedTitle,
                color: sketch.color,
                transform: Transform3D(position: .zero, rotationDeg: SIMD3(0, 0, angDeg)),
                content: .primitive(PrimitiveSpec(kind: .box, width: len, depth: wallT, height: depthSpan))
            )
            return PartNode(
                name: item.resolvedTitle,
                color: sketch.color,
                transform: Transform3D(position: pos, rotationDeg: rotDeg),
                content: .boolean(op: .union, children: [childBox])
            )
        }
    }

    private static func buildGearNode(
        item: SketchItem,
        sketch: SketchLayer,
        localBounds: BoundingBox3D,
        phaseDeg: Double,
        helixSign: Double
    ) -> PartNode {
        let thick = max(2.0, item.thicknessMM)
        let depth: Double = {
            switch item.plane {
            case .top:    return item.planeOffsetMM + thick * 0.5
            case .bottom: return -(item.planeOffsetMM + thick * 0.5)
            default:      return sketch.faceDepthAlongNormal(for: item.plane, localBounds: localBounds) + item.planeOffsetMM + thick * 0.5
            }
        }()
        let pos = item.plane.point3D(uv: item.geometry.center2D, depthAlongNormal: depth) + sketch.offsetMM
        let spec = GearSpec(
            teeth: item.gearTeeth,
            moduleMM: item.gearModuleMM,
            thicknessMM: thick,
            pressureAngleDeg: 20.0,
            backlashMM: 0.20,
            style: item.gearStyle,
            helixAngleDeg: item.gearStyle == .spur ? 0.0 : (20.0 * helixSign),
            boreStyle: item.gearBoreMM >= 1.5 ? .round : .none,
            boreDiameterMM: item.gearBoreMM,
            lightenHoles: false
        )

        if abs(phaseDeg) > 1e-4 && item.plane != .top {
            // Apply in-plane tooth phase cleanly in local Z before orienting onto the side face!
            let inner = PartNode(
                name: item.resolvedTitle,
                color: sketch.color == .studioBlue ? .amber : sketch.color,
                transform: Transform3D(position: .zero, rotationDeg: SIMD3(0, 0, phaseDeg)),
                content: .gear(spec)
            )
            return PartNode(
                name: item.resolvedTitle,
                color: inner.color,
                transform: Transform3D(position: pos, rotationDeg: item.plane.localToWorldRotationDeg),
                content: .boolean(op: .union, children: [inner])
            )
        }

        var rot = item.plane.localToWorldRotationDeg
        if item.plane == .top { rot.z += phaseDeg }
        return PartNode(
            name: item.resolvedTitle,
            color: sketch.color == .studioBlue ? .amber : sketch.color,
            transform: Transform3D(position: pos, rotationDeg: rot),
            content: .gear(spec)
        )
    }

    private static func buildHoleSpec(
        item: SketchItem,
        sketch: SketchLayer,
        localBounds: BoundingBox3D,
        hostWorldToLocal: simd_double4x4,
        hostLocalBox: BoundingBox3D
    ) -> HoleSpec {
        let faceDepth = sketch.faceDepthAlongNormal(for: item.plane, localBounds: localBounds) + item.planeOffsetMM
        let worldEntry = item.plane.point3D(uv: item.geometry.center2D, depthAlongNormal: faceDepth) + sketch.offsetMM
        let localEntry = hostWorldToLocal.transformPoint(worldEntry)
        let localNormal = simd_normalize(hostWorldToLocal.transformDirection(item.plane.basis.normal))

        // Snap entry point onto the actual host bounding box surface along localNormal so blind depths are exact!
        var snappedEntry = localEntry
        if abs(localNormal.z) > 0.7 {
            snappedEntry.z = localNormal.z > 0 ? hostLocalBox.max.z : hostLocalBox.min.z
        } else if abs(localNormal.y) > 0.7 {
            snappedEntry.y = localNormal.y > 0 ? hostLocalBox.max.y : hostLocalBox.min.y
        } else if abs(localNormal.x) > 0.7 {
            snappedEntry.x = localNormal.x > 0 ? hostLocalBox.max.x : hostLocalBox.min.x
        }

        if item.kind == .screwHole {
            let dia = item.effectiveDiameterMM
            let shouldThread = (item.screwHoleStyle == .printedThread) && dia >= 3.8
            let cb = item.metricSize?.socketHeadCounterbore
            return HoleSpec(
                name: item.resolvedTitle,
                shape: .circle,
                diameter: dia,
                secondarySize: dia,
                isThrough: item.isThrough,
                depth: max(2.0, item.thicknessMM),
                counterboreEnabled: item.screwHoleStyle == .clearance && cb != nil,
                counterboreDiameter: cb?.diameterMM ?? (dia * 1.6),
                counterboreDepth: cb?.depthMM ?? 3.0,
                surfacePoint: snappedEntry,
                surfaceNormal: localNormal,
                isThreaded: shouldThread,
                threadPitch: max(0.8, item.threadPitchMM)
            )
        }

        // Regular `.hole` (circle, rectangle, slot, or polygon bounding box)
        let shape: HoleShape
        let primary: Double
        let secondary: Double
        switch item.geometry {
        case .circle(_, let d):
            shape = .circle
            primary = max(1.0, d)
            secondary = primary
        case .rectangle(_, let s, let cr):
            shape = cr >= min(s.x, s.y) * 0.35 ? .slot : .square
            primary = max(1.0, min(s.x, s.y))
            secondary = max(1.0, max(s.x, s.y))
        case .line(let a, let b):
            shape = .slot
            primary = max(2.0, item.thicknessMM * 0.4)
            secondary = max(primary + 1.0, hypot(b.x - a.x, b.y - a.y))
        case .polygon:
            let s = item.geometry.size2D
            shape = .square
            primary = max(1.5, s.x)
            secondary = max(1.5, s.y)
        }

        return HoleSpec(
            name: item.resolvedTitle,
            shape: shape,
            diameter: primary,
            secondarySize: secondary,
            isThrough: item.isThrough,
            depth: max(1.5, item.thicknessMM),
            surfacePoint: snappedEntry,
            surfaceNormal: localNormal
        )
    }

    private static func buildHingeAttachment(
        item: SketchItem,
        sketch: SketchLayer,
        localBounds: BoundingBox3D,
        hostWorldToLocal: simd_double4x4,
        side: HingeSide,
        groupID: UUID
    ) -> HingeAttachment? {
        let pA: SIMD2<Double>
        let pB: SIMD2<Double>
        switch item.geometry {
        case .line(let a, let b):
            pA = a; pB = b
        default:
            let b = item.geometry.bounds2D
            pA = SIMD2(b.min.x, (b.min.y + b.max.y) * 0.5)
            pB = SIMD2(b.max.x, (b.min.y + b.max.y) * 0.5)
        }
        let len = max(10.0, hypot(pB.x - pA.x, pB.y - pA.y))
        let midUV = (pA + pB) * 0.5
        let faceDepth = sketch.faceDepthAlongNormal(for: item.plane, localBounds: localBounds) + item.planeOffsetMM
        let worldCenter = item.plane.point3D(uv: midUV, depthAlongNormal: faceDepth) + sketch.offsetMM
        let worldStart = item.plane.point3D(uv: pA, depthAlongNormal: faceDepth) + sketch.offsetMM
        let worldEnd = item.plane.point3D(uv: pB, depthAlongNormal: faceDepth) + sketch.offsetMM
        let axisWorld = simd_length(worldEnd - worldStart) > 1e-5
            ? simd_normalize(worldEnd - worldStart)
            : item.plane.basis.u
        let upWorld = item.plane.basis.normal
        let inwardWorld = simd_normalize(simd_cross(upWorld, axisWorld))

        return HingeAttachment(
            groupID: groupID,
            name: item.resolvedTitle,
            side: side,
            placement: .sameSideSurface,
            mode: .printInPlace,
            axisCenter: hostWorldToLocal.transformPoint(worldCenter),
            axisDirection: hostWorldToLocal.transformDirection(axisWorld),
            inwardDirection: hostWorldToLocal.transformDirection(inwardWorld),
            upDirection: hostWorldToLocal.transformDirection(upWorld),
            length: len,
            barrelDiameter: max(4.5, item.hingeBarrelDiameterMM),
            knuckleCount: max(3, item.hingeKnuckles),
            clearance: max(0.2, item.hingeClearanceMM)
        )
    }

    private static func buildScrewPart(
        item: SketchItem,
        sketch: SketchLayer,
        localBounds: BoundingBox3D,
        linkedTarget: ScrewLinkTarget?,
        allDoc: SketchDocument,
        sketchBoundsMap: [UUID: BoundingBox3D]
    ) -> PartNode {
        let shaftDia = max(2.4, linkedTarget?.diameterMM ?? item.effectiveDiameterMM)
        let pitch = max(0.8, linkedTarget?.pitchMM ?? item.threadPitchMM)
        let shaftLen = max(6.0, item.screwLengthMM)
        let headHeight = max(2.5, min(7.0, shaftDia * 0.72))
        let headDia = max(shaftDia + 3.0, shaftDia * 1.65)

        let head = PartNode(
            name: "Bolt Head",
            color: .amber,
            transform: Transform3D(position: SIMD3(0, 0, headHeight * 0.5)),
            content: .primitive(PrimitiveSpec(kind: .hexPrism, width: headDia, depth: headDia, height: headHeight, diameter: headDia))
        )
        var shaft = PartNode(
            name: "Threaded Shaft",
            color: .amber,
            transform: Transform3D(position: SIMD3(0, 0, headHeight + shaftLen * 0.5 - 0.4)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, width: shaftDia, depth: shaftDia, height: shaftLen + 0.4, diameter: shaftDia, segments: 44))
        )
        if shaftDia >= 3.8 {
            shaft.thread = ThreadSpec.standard(pitch: pitch)
        }

        // Position bolt upright on bed beside the sketch (or aligned next to its linked hole so it prints cleanly with round threads!)
        var worldPos = item.plane.point3D(uv: item.geometry.center2D, depthAlongNormal: 0.0) + sketch.offsetMM
        if let link = linkedTarget,
           let targetSketch = allDoc.sketch(id: link.holeSketchID),
           let targetBounds = sketchBoundsMap[link.holeSketchID] {
            // Spawn upright cleanly beside the target part so threads print vertical & ready to test!
            let targetWorldMaxX = targetBounds.max.x + targetSketch.offsetMM.x
            let targetWorldY = targetSketch.worldPoint3D(for: link.holeItemID).y
            worldPos = SIMD3(targetWorldMaxX + headDia * 0.8 + 10.0, targetWorldY, 0.0)
        } else {
            worldPos.z = 0.0
        }

        return PartNode(
            name: item.resolvedTitle,
            color: .amber,
            transform: Transform3D(position: worldPos),
            content: .boolean(op: .union, children: [head, shaft])
        )
    }

    private static func groundOnBedIfBelow(part: PartNode, evaluator: GeometryEvaluator) -> PartNode {
        var out = part
        let eval = evaluator.evaluateTopLevel(part: out)
        if !eval.boundingBox.isEmpty && eval.boundingBox.min.z < -0.05 {
            out.transform.position.z -= eval.boundingBox.min.z
        }
        return out
    }
}
