import XCTest
import simd
@testable import Ezy3DCore

final class Ezy3DCoreTests: XCTestCase {
    func testAllStarterPrimitivesAreWatertightWithExactDimensions() {
        let evaluator = GeometryEvaluator()
        for kind in ShapeKind.allCases {
            let part = PartNode.makePrimitive(kind: kind)
            let evaluated = evaluator.evaluateTopLevel(part: part)
            XCTAssertTrue(evaluated.isWatertight, "\(kind.displayName) should be watertight")
            XCTAssertGreaterThan(evaluated.volumeMM3, 100.0, "\(kind.displayName) should have positive volume")
            XCTAssertFalse(evaluated.renderMesh.isEmpty, "\(kind.displayName) should produce a render mesh")
            // Every spawned primitive should rest cleanly on Z = 0
            XCTAssertEqual(evaluated.boundingBox.min.z, 0.0, accuracy: 0.05, "\(kind.displayName) should sit on bed Z=0")
        }
    }

    func testExactBoxDimensionsAndResize() {
        let evaluator = GeometryEvaluator()
        var doc = DesignDocument(parts: [
            PartNode.makePrimitive(kind: .box)
        ])
        let id = doc.parts[0].id
        DocumentOperations.resizePrimitive(nodeID: id, axis: 0, newValue: 60.0, in: &doc.parts)
        DocumentOperations.resizePrimitive(nodeID: id, axis: 1, newValue: 40.0, in: &doc.parts)
        DocumentOperations.resizePrimitive(nodeID: id, axis: 2, newValue: 10.0, in: &doc.parts)

        let eval = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(eval.isWatertight)
        XCTAssertEqual(eval.boundingBox.size.x, 60.0, accuracy: 0.01)
        XCTAssertEqual(eval.boundingBox.size.y, 40.0, accuracy: 0.01)
        XCTAssertEqual(eval.boundingBox.size.z, 10.0, accuracy: 0.01)
        XCTAssertEqual(eval.boundingBox.min.z, 0.0, accuracy: 0.01)
        XCTAssertEqual(eval.volumeMM3, 24_000.0, accuracy: 1.0)
    }

    func testEditableThroughHoleAndBlindHole() {
        let evaluator = GeometryEvaluator()
        var doc = DesignDocument(parts: [
            PartNode(
                name: "Plate",
                transform: Transform3D(position: SIMD3<Double>(0, 0, 5)),
                content: .primitive(PrimitiveSpec(kind: .box, width: 60, depth: 40, height: 10))
            )
        ])
        let plateID = doc.parts[0].id

        // 1. Punch a 10mm round through-hole at center of top face
        let hole = HoleSpec(
            name: "Center Hole",
            shape: .circle,
            diameter: 10.0,
            isThrough: true,
            surfacePoint: SIMD3<Double>(0, 0, 5),
            surfaceNormal: SIMD3<Double>(0, 0, 1)
        )
        DocumentOperations.addHole(hole, toPartID: plateID, in: &doc.parts)

        let eval1 = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(eval1.isWatertight)
        let expectedVol1 = 24_000.0 - (.pi * 25.0 * 10.0)
        XCTAssertEqual(eval1.volumeMM3, expectedVol1, accuracy: 25.0)
        XCTAssertEqual(eval1.holePreviews.count, 1)

        // 2. Edit the hole non-destructively to 16mm diameter!
        DocumentOperations.updateHole(holeID: hole.id, in: &doc.parts) { h in
            h.diameter = 16.0
        }
        let eval2 = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(eval2.isWatertight)
        let expectedVol2 = 24_000.0 - (.pi * 64.0 * 10.0)
        XCTAssertEqual(eval2.volumeMM3, expectedVol2, accuracy: 40.0)

        // 3. Switch to blind hole of depth 4mm + counterbore
        DocumentOperations.updateHole(holeID: hole.id, in: &doc.parts) { h in
            h.isThrough = false
            h.depth = 4.0
            h.diameter = 6.0
            h.counterboreEnabled = true
            h.counterboreDiameter = 12.0
            h.counterboreDepth = 2.0
        }
        let eval3 = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(eval3.isWatertight)
        // Volume removed = 2mm * pi * 6^2 + 2mm * pi * 3^2
        let removed3 = (.pi * 36.0 * 2.0) + (.pi * 9.0 * 2.0)
        XCTAssertEqual(eval3.volumeMM3, 24_000.0 - removed3, accuracy: 20.0)
    }

    func testHoleShapesSquareSlotHex() {
        let evaluator = GeometryEvaluator()
        for holeShape in HoleShape.allCases {
            let plate = PartNode(
                name: "Test",
                transform: Transform3D(position: SIMD3<Double>(0, 0, 5)),
                content: .primitive(PrimitiveSpec(kind: .box, width: 50, depth: 50, height: 10)),
                holes: [
                    HoleSpec(
                        name: holeShape.displayName,
                        shape: holeShape,
                        diameter: 8.0,
                        secondarySize: 16.0,
                        isThrough: true,
                        surfacePoint: SIMD3<Double>(0, 0, 5),
                        surfaceNormal: SIMD3<Double>(0, 0, 1)
                    )
                ]
            )
            let eval = evaluator.evaluateTopLevel(part: plate)
            XCTAssertTrue(eval.isWatertight, "Hole shape \(holeShape) must remain watertight")
            XCTAssertLessThan(eval.volumeMM3, 25_000.0, "Hole shape \(holeShape) must remove material")
        }
    }

    func testMergeAndUnmergePreservesWatertightnessAndChildren() {
        let evaluator = GeometryEvaluator()
        let boxA = PartNode(
            name: "Base",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 20, height: 10))
        )
        let boxB = PartNode(
            name: "Boss",
            transform: Transform3D(position: SIMD3<Double>(15, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 20, depth: 20, height: 20))
        )
        var doc = DesignDocument(parts: [boxA, boxB])
        let merged = DocumentOperations.mergeParts(ids: [boxA.id, boxB.id], in: &doc.parts)
        XCTAssertNotNil(merged)
        XCTAssertEqual(doc.parts.count, 1)

        let evalMerged = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(evalMerged.isWatertight)
        // Overlapping region: X in [5, 20] (15mm), Y in [-10, 10] (20mm), Z in [0, 10] (10mm) = 3000 mm^3
        // Total = 8000 + 8000 - 3000 = 13000 mm^3
        XCTAssertEqual(evalMerged.volumeMM3, 13_000.0, accuracy: 2.0)

        let unmerged = DocumentOperations.unmergePart(id: merged!.id, in: &doc.parts)
        XCTAssertEqual(unmerged.count, 2)
        XCTAssertEqual(doc.parts.count, 2)
    }

    func testSubtractAnyShapeIsNonDestructive() {
        let evaluator = GeometryEvaluator()
        let base = PartNode(
            name: "Block",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 40, height: 20))
        )
        let cutter = PartNode(
            name: "Cutter",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 20, depth: 20, height: 30))
        )
        var doc = DesignDocument(parts: [base, cutter])
        let subtracted = DocumentOperations.subtractParts(baseID: base.id, cutterIDs: [cutter.id], in: &doc.parts)
        XCTAssertNotNil(subtracted)

        let eval = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(eval.isWatertight)
        // 40*40*20 - 20*20*20 = 32000 - 8000 = 24000
        XCTAssertEqual(eval.volumeMM3, 24_000.0, accuracy: 2.0)
        XCTAssertEqual(eval.cutterPreviews.count, 1)
    }

    func testSTLand3MFExportProduceValidFiles() throws {
        let evaluator = GeometryEvaluator()
        let plate = PartNode(
            name: "Bracket 1",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 60, depth: 40, height: 10)),
            holes: [
                HoleSpec(
                    name: "Mount Hole",
                    shape: .circle,
                    diameter: 6.0,
                    isThrough: true,
                    surfacePoint: SIMD3<Double>(0, 0, 5),
                    surfaceNormal: SIMD3<Double>(0, 0, 1)
                )
            ]
        )
        let eval = evaluator.evaluateTopLevel(part: plate)

        // Binary STL check
        let stlData = try STLExporter.encodeBinary(parts: [eval])
        let stlInfo = STLExporter.inspectBinarySTL(stlData)
        XCTAssertNotNil(stlInfo)
        XCTAssertGreaterThan(stlInfo?.triangleCount ?? 0, 12)
        XCTAssertEqual(stlInfo?.boundingBox.size.x ?? 0, 60.0, accuracy: 0.05)
        XCTAssertEqual(stlInfo?.boundingBox.size.y ?? 0, 40.0, accuracy: 0.05)
        XCTAssertEqual(stlInfo?.boundingBox.size.z ?? 0, 10.0, accuracy: 0.05)

        // 3MF archive check (PK zip signature + decompresses cleanly with unzip -t)
        let threeMFData = try ThreeMFExporter.encode(parts: [eval])
        XCTAssertGreaterThan(threeMFData.count, 200)
        XCTAssertEqual(threeMFData[0], 0x50) // 'P'
        XCTAssertEqual(threeMFData[1], 0x4B) // 'K'

        let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("ezy3d-test-\(UUID().uuidString).3mf")
        try threeMFData.write(to: tmpURL)
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-t", tmpURL.path]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        try proc.run()
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0, "3MF archive must pass unzip -t integrity verification")
    }

    func testRaycastReturnsExactFacePointsAndNormals() {
        let evaluator = GeometryEvaluator()
        let box = PartNode(
            name: "Block",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 30, height: 10))
        )
        let eval = evaluator.evaluateTopLevel(part: box)

        // Ray straight down onto top face (Z = 10)
        let topHit = evaluator.raycast(
            origin: SIMD3<Double>(5, -3, 50),
            direction: SIMD3<Double>(0, 0, -1),
            parts: [eval]
        )
        XCTAssertNotNil(topHit)
        XCTAssertEqual(topHit?.worldPoint.z ?? 0, 10.0, accuracy: 0.01)
        XCTAssertEqual(topHit?.worldNormal.z ?? 0, 1.0, accuracy: 0.01)
        XCTAssertEqual(topHit?.distance ?? 0, 40.0, accuracy: 0.05)

        // Ray from +X onto right face (X = 20)
        let rightHit = evaluator.raycast(
            origin: SIMD3<Double>(100, 0, 5),
            direction: SIMD3<Double>(-1, 0, 0),
            parts: [eval]
        )
        XCTAssertNotNil(rightHit)
        XCTAssertEqual(rightHit?.worldPoint.x ?? 0, 20.0, accuracy: 0.01)
        XCTAssertEqual(rightHit?.worldNormal.x ?? 0, 1.0, accuracy: 0.01)
        XCTAssertEqual(rightHit?.distance ?? 0, 80.0, accuracy: 0.05)

        // Ray from -Y onto front face (Y = -15)
        let frontHit = evaluator.raycast(
            origin: SIMD3<Double>(0, -60, 5),
            direction: SIMD3<Double>(0, 1, 0),
            parts: [eval]
        )
        XCTAssertNotNil(frontHit)
        XCTAssertEqual(frontHit?.worldPoint.y ?? 0, -15.0, accuracy: 0.01)
        XCTAssertEqual(frontHit?.worldNormal.y ?? 0, -1.0, accuracy: 0.01)
        XCTAssertEqual(frontHit?.distance ?? 0, 45.0, accuracy: 0.05)
    }

    func testHoleEdgeGuidesComputeExactDistancesAndAdjustments() {
        let evaluator = GeometryEvaluator()
        // 60 x 40 x 10 mm plate sitting on Z = 0 -> local X in [-30, 30], Y in [-20, 20], Z in [-5, 5]
        var plate = PartNode(
            name: "Plate",
            transform: Transform3D(position: SIMD3<Double>(10, 5, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 60, depth: 40, height: 10)),
            holes: [
                HoleSpec(
                    name: "Corner Mount",
                    shape: .circle,
                    diameter: 6.0,
                    isThrough: true,
                    surfacePoint: SIMD3<Double>(-20, -12, 5), // 10mm from Left (-30), 8mm from Front (-20)
                    surfaceNormal: SIMD3<Double>(0, 0, 1)
                )
            ]
        )

        let eval = evaluator.evaluateTopLevel(part: plate)
        guard let guides = eval.holePreviews.first?.edgeGuides else {
            return XCTFail("Expected edge guides for hole")
        }

        XCTAssertEqual(guides.segment(for: .uMin)?.edgeLabel, "Left")
        XCTAssertEqual(guides.segment(for: .uMax)?.edgeLabel, "Right")
        XCTAssertEqual(guides.segment(for: .vMin)?.edgeLabel, "Front")
        XCTAssertEqual(guides.segment(for: .vMax)?.edgeLabel, "Back")

        // Center-to-edge distances
        XCTAssertEqual(guides.segment(for: .uMin)?.centerDistanceMM ?? -1, 10.0, accuracy: 0.01)
        XCTAssertEqual(guides.segment(for: .uMax)?.centerDistanceMM ?? -1, 50.0, accuracy: 0.01)
        XCTAssertEqual(guides.segment(for: .vMin)?.centerDistanceMM ?? -1, 8.0, accuracy: 0.01)
        XCTAssertEqual(guides.segment(for: .vMax)?.centerDistanceMM ?? -1, 32.0, accuracy: 0.01)

        // Rim-to-edge (wall thickness) for Ø 6mm hole (radius = 3mm)
        XCTAssertEqual(guides.segment(for: .uMin)?.rimDistanceMM ?? -1, 7.0, accuracy: 0.01)
        XCTAssertEqual(guides.segment(for: .vMin)?.rimDistanceMM ?? -1, 5.0, accuracy: 0.01)

        // Reposition to exactly 12.5mm from Right edge (center mode) -> local X = 30 - 12.5 = 17.5
        let adjustedRight = HoleEdgeGuideCalculator.adjustedSurfacePoint(
            for: plate.holes[0],
            guides: guides,
            slot: .uMax,
            targetDistanceMM: 12.5,
            referenceMode: .center
        )
        XCTAssertEqual(adjustedRight.x, 17.5, accuracy: 0.01)
        XCTAssertEqual(adjustedRight.y, -12.0, accuracy: 0.01)

        // Reposition to exactly 4.0mm wall thickness from Front edge (rim mode) -> center at -20 + 4 + 3 = -13.0
        let adjustedFrontWall = HoleEdgeGuideCalculator.adjustedSurfacePoint(
            for: plate.holes[0],
            guides: guides,
            slot: .vMin,
            targetDistanceMM: 4.0,
            referenceMode: .rim
        )
        XCTAssertEqual(adjustedFrontWall.y, -13.0, accuracy: 0.01)

        // Center on both axes -> (0, 0, 5)
        plate.holes[0].surfacePoint = HoleEdgeGuideCalculator.centeredSurfacePoint(
            for: plate.holes[0],
            guides: guides,
            centerU: true,
            centerV: true
        )
        XCTAssertEqual(plate.holes[0].surfacePoint.x, 0.0, accuracy: 0.01)
        XCTAssertEqual(plate.holes[0].surfacePoint.y, 0.0, accuracy: 0.01)
    }

    func testWorldRotationPreservesOrientationAndEulerDecomposition() {
        let initial = Transform3D(position: SIMD3<Double>(10, 0, 5), rotationDeg: .zero)
        let rotZ90 = simd_double4x4.rotation(axis: SIMD3<Double>(0, 0, 1), angleRad: .pi * 0.5)
        let rotated = initial.applyingWorldRotation(rotZ90, around: initial.position)
        XCTAssertEqual(rotated.rotationDeg.z, 90.0, accuracy: 0.05)
        XCTAssertEqual(rotated.position.x, 10.0, accuracy: 0.01)

        // Chain a second 90° rotation around X
        let rotX90 = simd_double4x4.rotation(axis: SIMD3<Double>(1, 0, 0), angleRad: .pi * 0.5)
        let chained = rotated.applyingWorldRotation(rotX90, around: rotated.position)
        let expectedMat = rotX90 * rotZ90
        let actualMat = chained.rotationMatrix
        let testVec = SIMD3<Double>(1, 2, 3)
        let expectedPt = expectedMat.transformPoint(testVec)
        let actualPt = actualMat.transformPoint(testVec)
        XCTAssertEqual(actualPt.x, expectedPt.x, accuracy: 0.01)
        XCTAssertEqual(actualPt.y, expectedPt.y, accuracy: 0.01)
        XCTAssertEqual(actualPt.z, expectedPt.z, accuracy: 0.01)
    }

    func testStickTwoApartObjectsFlushOnChosenSidesAndMerge() {
        let evaluator = GeometryEvaluator()
        // Box A: 40x20x10 at origin (X in [-20, 20], Y in [-10, 10], Z in [0, 10])
        let boxA = PartNode(
            name: "Plate",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 20, height: 10))
        )
        // Box B: 10x10x30 placed far away at (90, 40, 15)
        let boxB = PartNode(
            name: "Post",
            transform: Transform3D(position: SIMD3<Double>(90, 40, 15)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 10, depth: 10, height: 30))
        )
        var doc = DesignDocument(parts: [boxA, boxB])
        let evals = evaluator.evaluate(document: doc)
        let evalA = evals[0]
        let evalB = evals[1]

        // Stick the TOP face of B (+Z) flush onto the RIGHT face of A (+X)!
        // B (height 30 along Z) should rotate 90° so its 30mm length now extends along +X,
        // giving a fused solid of total X length ~ 40 + 30 = 70mm!
        let faceA = FacePick(partID: boxA.id, worldPoint: SIMD3<Double>(20, 3, 6), worldNormal: SIMD3<Double>(1, 0, 0))
        let faceB = FacePick(partID: boxB.id, worldPoint: SIMD3<Double>(92, 41, 30), worldNormal: SIMD3<Double>(0, 0, 1))

        let mergedID = StickOperations.stickParts(
            anchorFace: faceA,
            movingFace: faceB,
            evaluatedAnchor: evalA,
            evaluatedMoving: evalB,
            alignFaceCenters: true,
            autoMerge: true,
            in: &doc.parts
        )
        XCTAssertNotNil(mergedID)
        XCTAssertEqual(doc.parts.count, 1)

        let mergedEval = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(mergedEval.isWatertight, "Stuck & merged solid must be watertight")
        // Total X span = 40 + 30 - 0.02 = 69.98 mm!
        XCTAssertEqual(mergedEval.boundingBox.size.x, 69.98, accuracy: 0.1)
        // Expected volume = 40*20*10 + 10*10*30 - tiny weld overlap (~2 mm^3) = 11000 mm^3
        XCTAssertEqual(mergedEval.volumeMM3, 11_000.0, accuracy: 10.0)
    }

    func testCornerUniformResizeAndEdgeDirectionalResize() {
        let evaluator = GeometryEvaluator()
        let box = PartNode(
            name: "Block",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 20, height: 10))
        )
        var doc = DesignDocument(parts: [box])
        let eval = evaluator.evaluate(document: doc)[0]
        let handles = ResizeHandleBuilder.handles(for: eval)
        XCTAssertEqual(handles.count, 14) // 8 corners + 6 side/edge midpoints

        // 1. Corner uniform resize (1.5x): keeps exact proportions (60 x 30 x 15) and stays seated on Z = 0!
        guard let corner = handles.first(where: { $0.kind == .corner(signX: 1, signY: 1, signZ: 1) }) else {
            return XCTFail("Missing top-right-back corner handle")
        }
        DocumentOperations.applyCornerUniformResize(
            initialNode: box,
            handle: corner,
            scaleFactor: 1.5,
            in: &doc.parts
        )
        let evalCorner = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(evalCorner.isWatertight)
        XCTAssertEqual(evalCorner.boundingBox.size.x, 60.0, accuracy: 0.05)
        XCTAssertEqual(evalCorner.boundingBox.size.y, 30.0, accuracy: 0.05)
        XCTAssertEqual(evalCorner.boundingBox.size.z, 15.0, accuracy: 0.05)
        // Opposite corner (-20, -10, 0) stayed anchored in place!
        XCTAssertEqual(evalCorner.boundingBox.min.x, -20.0, accuracy: 0.05)
        XCTAssertEqual(evalCorner.boundingBox.min.y, -10.0, accuracy: 0.05)
        XCTAssertEqual(evalCorner.boundingBox.min.z, 0.0, accuracy: 0.05)

        // 2. Edge directional resize (+X right side stretched from 60 -> 85 mm): Left side stays anchored at -20, D & H unchanged!
        let handles2 = ResizeHandleBuilder.handles(for: evalCorner)
        guard let rightEdge = handles2.first(where: { $0.kind == .edge(axis: 0, sign: 1) }) else {
            return XCTFail("Missing +X right edge handle")
        }
        DocumentOperations.applyEdgeDirectionalResize(
            initialNode: doc.parts[0],
            handle: rightEdge,
            targetSpanMM: 85.0,
            in: &doc.parts
        )
        let evalEdge = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(evalEdge.isWatertight)
        XCTAssertEqual(evalEdge.boundingBox.size.x, 85.0, accuracy: 0.05)
        XCTAssertEqual(evalEdge.boundingBox.size.y, 30.0, accuracy: 0.05)
        XCTAssertEqual(evalEdge.boundingBox.size.z, 15.0, accuracy: 0.05)
        XCTAssertEqual(evalEdge.boundingBox.min.x, -20.0, accuracy: 0.05)
        XCTAssertEqual(evalEdge.boundingBox.max.x, 65.0, accuracy: 0.05)
    }

    func testFitObjectToHoleSizesAlignsAndClearsCleanly() {
        let evaluator = GeometryEvaluator()
        // 1. Plate (60x40x12) with a Ø 10mm side through-hole on the Right face (+X)
        let sideHole = HoleSpec(
            name: "Side Bore",
            shape: .circle,
            diameter: 10.0,
            isThrough: true,
            surfacePoint: SIMD3<Double>(30, 0, 0),
            surfaceNormal: SIMD3<Double>(1, 0, 0)
        )
        let plate = PartNode(
            name: "Block",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 60, depth: 40, height: 12)),
            holes: [sideHole]
        )
        // 2. Oversized Cylinder sitting far away on the bed
        let peg = PartNode(
            name: "Pin",
            transform: Transform3D(position: SIMD3<Double>(90, 40, 12)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, width: 32, depth: 32, height: 24, diameter: 32))
        )

        var doc = DesignDocument(parts: [plate, peg])
        let evals = evaluator.evaluate(document: doc)
        let evalPlate = evals[0]
        let evalPeg = evals[1]
        guard let holePreview = evalPlate.holePreviews.first else {
            return XCTFail("Missing hole preview")
        }

        // Fit peg into the side hole with Snug (-0.2mm) clearance, matching depth, and inserting into hole!
        let result = FitHoleOperations.fitPartToHole(
            movingPartID: peg.id,
            holePreview: holePreview,
            hostEvaluatedPart: evalPlate,
            movingEvaluatedPart: evalPeg,
            clearanceMM: 0.2,
            matchDepth: true,
            insertIntoHole: true,
            in: &doc.parts
        )
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.targetDiameterOrWidthMM ?? 0, 9.8, accuracy: 0.01)
        XCTAssertEqual(result?.targetHeightMM ?? 0, 60.0, accuracy: 0.05)

        let updatedEvals = evaluator.evaluate(document: doc)
        let fittedPeg = updatedEvals[1]
        XCTAssertTrue(fittedPeg.isWatertight)
        // Rotated horizontally along X (length 60mm) with Y/Z diameter 9.8mm, centered at (0, 0, 6)!
        XCTAssertEqual(fittedPeg.boundingBox.size.x, 60.0, accuracy: 0.1)
        XCTAssertEqual(fittedPeg.boundingBox.size.y, 9.8, accuracy: 0.1)
        XCTAssertEqual(fittedPeg.boundingBox.size.z, 9.8, accuracy: 0.1)
        XCTAssertEqual(fittedPeg.boundingBox.center.x, 0.0, accuracy: 0.1)
        XCTAssertEqual(fittedPeg.boundingBox.center.z, 6.0, accuracy: 0.1)
    }

    func testFitRoundedBoxIntoSlotHoleAndHexIntoRoundHole() {
        let evaluator = GeometryEvaluator()
        let slotHole = HoleSpec(
            name: "Slot",
            shape: .slot,
            diameter: 8.0,
            secondarySize: 20.0,
            isThrough: false,
            depth: 6.0,
            surfacePoint: SIMD3<Double>(0, 0, 5),
            surfaceNormal: SIMD3<Double>(0, 0, 1)
        )
        let plate = PartNode(
            name: "Plate",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 60, depth: 40, height: 10)),
            holes: [slotHole]
        )
        let key = PartNode.makePrimitive(kind: .roundedBox, positionXY: SIMD2<Double>(70, 0))
        var doc = DesignDocument(parts: [plate, key])
        let evals = evaluator.evaluate(document: doc)

        let res = FitHoleOperations.fitPartToHole(
            movingPartID: key.id,
            holePreview: evals[0].holePreviews[0],
            hostEvaluatedPart: evals[0],
            movingEvaluatedPart: evals[1],
            clearanceMM: 0.2,
            matchDepth: true,
            insertIntoHole: true,
            in: &doc.parts
        )
        XCTAssertNotNil(res)
        // Slot 20x8 with -0.2 clearance -> 19.8 x 7.8 x 6.0 blind depth!
        XCTAssertEqual(res?.targetDiameterOrWidthMM ?? 0, 19.8, accuracy: 0.02)
        XCTAssertEqual(res?.targetSecondaryMM ?? 0, 7.8, accuracy: 0.02)
        XCTAssertEqual(res?.targetHeightMM ?? 0, 6.0, accuracy: 0.02)
        let fitted = evaluator.evaluate(document: doc)[1]
        XCTAssertTrue(fitted.isWatertight)
        // Blind hole entry at Z=10, depth=6 -> fitted key top flush at Z=10, bottom at Z=4!
        XCTAssertEqual(fitted.boundingBox.max.z, 10.0, accuracy: 0.05)
        XCTAssertEqual(fitted.boundingBox.min.z, 4.0, accuracy: 0.05)
    }

    func testScrewifyObjectAndThreadedHoleAreWatertightAndMatchOnFit() {
        let evaluator = GeometryEvaluator()

        // 1. Screwify a Cylinder (Full height, Standard 2.5mm pitch)
        var bolt = PartNode(
            name: "Bolt",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 15)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, width: 20, depth: 20, height: 30, diameter: 20))
        )
        let smoothEval = evaluator.evaluateTopLevel(part: bolt)
        XCTAssertTrue(smoothEval.isWatertight)

        bolt.thread = ThreadSpec.standard(pitch: 2.5)
        let threadedEval = evaluator.evaluateTopLevel(part: bolt)
        XCTAssertTrue(threadedEval.isWatertight, "Screwified cylinder must be watertight")
        // Thread grooves carve material out, so threaded volume < smooth volume while keeping height & major diameter
        XCTAssertLessThan(threadedEval.volumeMM3, smoothEval.volumeMM3)
        XCTAssertGreaterThan(threadedEval.volumeMM3, smoothEval.volumeMM3 * 0.65)
        XCTAssertEqual(threadedEval.boundingBox.size.z, 30.0, accuracy: 0.1)
        XCTAssertEqual(threadedEval.boundingBox.size.x, 20.0, accuracy: 0.2)

        // 2. Partial coverage (Bottom 60% threaded — smooth top head)
        bolt.thread = ThreadSpec(pitch: 2.5, depth: 0.9, region: .bottom, coverageFraction: 0.6, leadInChamfer: true, leftHanded: false)
        let partialEval = evaluator.evaluateTopLevel(part: bolt)
        XCTAssertTrue(partialEval.isWatertight, "Partially screwified cylinder must be watertight")
        XCTAssertGreaterThan(partialEval.volumeMM3, threadedEval.volumeMM3)

        // 3. Screwify a Round Hole (internal threads) + Fit another cylinder into it (auto-matches threads!)
        let nutPlate = PartNode(
            name: "Nut Block",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 8)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 40, height: 16)),
            holes: [
                HoleSpec(
                    name: "Threaded Bore",
                    shape: .circle,
                    diameter: 16.0,
                    isThrough: true,
                    surfacePoint: SIMD3<Double>(0, 0, 8),
                    surfaceNormal: SIMD3<Double>(0, 0, 1),
                    isThreaded: true,
                    threadPitch: 3.0,
                    threadLeftHanded: false
                )
            ]
        )
        let rawPin = PartNode.makePrimitive(kind: .cylinder, positionXY: SIMD2<Double>(60, 0))
        var doc = DesignDocument(parts: [nutPlate, rawPin])
        let evals = evaluator.evaluate(document: doc)
        XCTAssertTrue(evals[0].isWatertight, "Box with internal threaded hole must be watertight")

        let fitRes = FitHoleOperations.fitPartToHole(
            movingPartID: rawPin.id,
            holePreview: evals[0].holePreviews[0],
            hostEvaluatedPart: evals[0],
            movingEvaluatedPart: evals[1],
            clearanceMM: 0.2,
            matchDepth: true,
            insertIntoHole: true,
            in: &doc.parts
        )
        XCTAssertNotNil(fitRes)
        // Auto-matched external Screwify threads with pitch 3.0!
        XCTAssertEqual(doc.parts[1].thread?.pitch, 3.0)
        let updatedEvals = evaluator.evaluate(document: doc)
        let nutEval = updatedEvals[0]
        let fittedPinEval = updatedEvals[1]
        XCTAssertTrue(fittedPinEval.isWatertight, "Auto-screwified fitted bolt must be watertight")

        // Verify tooth-for-tooth phase alignment & print clearance:
        // Bolt seated inside the threaded hole must have ZERO geometric collision (0.0 mm^3 overlap)!
        let overlap = nutEval.solid.intersecting(fittedPinEval.solid)
        XCTAssertEqual(overlap.volume, 0.0, accuracy: 0.5, "Screwified bolt must interlock cleanly inside Screwified hole with zero collision")
    }

    func testMetricHardwareScrewPresetsAreAccurateAndWatertight() {
        let evaluator = GeometryEvaluator()

        // 1. M3 Heat-Set Insert preset -> Ø 4.6mm blind depth 5.5mm
        var m3Insert = HoleSpec(surfacePoint: SIMD3<Double>(0, 0, 6), surfaceNormal: SIMD3<Double>(0, 0, 1))
        m3Insert.applyMetricScrewPreset(size: .m3, style: .heatSetInsert)
        XCTAssertEqual(m3Insert.diameter, 4.6, accuracy: 0.01)
        XCTAssertFalse(m3Insert.isThrough)
        XCTAssertEqual(m3Insert.depth, 5.5, accuracy: 0.01)
        XCTAssertFalse(m3Insert.isThreaded)

        // 2. M4 Clearance + DIN 912 Counterbore -> Ø 4.4mm through + Ø 7.5 x 4.2mm head pocket
        var m4Clear = HoleSpec(surfacePoint: SIMD3<Double>(-12, 0, 6), surfaceNormal: SIMD3<Double>(0, 0, 1))
        m4Clear.applyMetricScrewPreset(size: .m4, style: .clearance, withCounterbore: true)
        XCTAssertEqual(m4Clear.diameter, 4.4, accuracy: 0.01)
        XCTAssertTrue(m4Clear.isThrough)
        XCTAssertTrue(m4Clear.counterboreEnabled)
        XCTAssertEqual(m4Clear.counterboreDiameter, 7.5, accuracy: 0.01)
        XCTAssertEqual(m4Clear.counterboreDepth, 4.2, accuracy: 0.01)

        // 3. M8 Printed ISO Thread -> Ø 8.0mm, pitch 1.25mm, watertight cut
        var m8Thread = HoleSpec(surfacePoint: SIMD3<Double>(12, 0, 6), surfaceNormal: SIMD3<Double>(0, 0, 1))
        m8Thread.applyMetricScrewPreset(size: .m8, style: .printedThread)
        XCTAssertEqual(m8Thread.diameter, 8.0, accuracy: 0.01)
        XCTAssertTrue(m8Thread.isThreaded)
        XCTAssertEqual(m8Thread.threadPitch, 1.25, accuracy: 0.001)

        let plate = PartNode(
            name: "Hardware Test Plate",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 50, depth: 30, height: 12)),
            holes: [m3Insert, m4Clear, m8Thread]
        )
        let eval = evaluator.evaluateTopLevel(part: plate)
        XCTAssertTrue(eval.isWatertight, "Plate with M3 insert, M4 counterbore, and M8 ISO thread must be watertight")
        XCTAssertLessThan(eval.volumeMM3, 18_000.0)
    }

    func testHeadedBoltBuilderAndControlShaftStretchPreservePitchAndHead() {
        let evaluator = GeometryEvaluator()
        let plate = PartNode(
            name: "Plate",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 50, depth: 50, height: 12)),
            holes: [
                HoleSpec(
                    name: "M16 Bore",
                    shape: .circle,
                    diameter: 16.0,
                    isThrough: true,
                    surfacePoint: SIMD3<Double>(0, 0, 6),
                    surfaceNormal: SIMD3<Double>(0, 0, 1),
                    isThreaded: true,
                    threadPitch: 2.5
                )
            ]
        )
        let evalPlate = evaluator.evaluateTopLevel(part: plate)
        let holePreview = evalPlate.holePreviews[0]

        // 1. Build a Hex-headed bolt that is LONGER than the 12mm plate (shaft = 25mm, head = 6mm -> total 31mm)
        let options = BoltBuildOptions(
            headStyle: .hex,
            headDiameterMM: 24.0,
            headHeightMM: 6.0,
            shaftLengthMM: 25.0,
            clearanceMM: 0.2
        )
        let bolt = BoltBuilder.createMatchingPart(
            for: holePreview,
            hostEvaluatedPart: evalPlate,
            options: options,
            color: .warmClay,
            spawnXY: SIMD2<Double>(50, 0)
        )
        var doc = DesignDocument(parts: [bolt])
        let evalBolt = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(evalBolt.isWatertight, "Headed bolt must be a single watertight solid")
        XCTAssertEqual(evalBolt.boundingBox.min.z, 0.0, accuracy: 0.05, "Bolt head must sit flat on Z = 0")
        XCTAssertEqual(evalBolt.boundingBox.size.z, 31.0, accuracy: 0.15)

        // 2. Stretch the top edge dot with Control from 31mm -> 46mm!
        //    Head must stay 6mm on Z=0, shaft must stretch to 40mm, thread pitch must remain exact 2.5mm!
        let handles = ResizeHandleBuilder.handles(for: evalBolt)
        guard let topEdge = handles.first(where: { $0.kind == .edge(axis: 2, sign: 1) }) else {
            return XCTFail("Missing top +Z edge handle on bolt")
        }
        DocumentOperations.applyEdgeDirectionalResize(
            initialNode: bolt,
            handle: topEdge,
            targetSpanMM: 46.0,
            in: &doc.parts
        )
        let infoAfter = BoltBuilder.inspectHeadedBolt(doc.parts[0])
        XCTAssertEqual(infoAfter?.headHeight ?? 0, 6.0, accuracy: 0.01)
        XCTAssertEqual(infoAfter?.shaftLength ?? 0, 40.0, accuracy: 0.05)

        if case .boolean(.union, let kids) = doc.parts[0].content {
            XCTAssertEqual(kids[1].thread?.pitch, 2.5)
        } else {
            XCTFail("Expected union assembly")
        }

        let evalStretched = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(evalStretched.isWatertight, "Stretched headed bolt must remain watertight")
        XCTAssertEqual(evalStretched.boundingBox.min.z, 0.0, accuracy: 0.05)
        XCTAssertEqual(evalStretched.boundingBox.size.z, 46.0, accuracy: 0.15)
    }

    func testMultiObjectScrewifiedHoleKeepsContinuousPhaseAndZeroCollisionAcrossBothParts() {
        let evaluator = GeometryEvaluator()
        // Two SEPARATE stacked plates: Base (Z in [0, 12]) and Lid (Z in [12, 20])
        let basePlate = PartNode(
            name: "Base",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 50, depth: 50, height: 12))
        )
        let lidPlate = PartNode(
            name: "Lid",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 16)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 50, depth: 50, height: 8))
        )
        let sparePin = PartNode.makePrimitive(kind: .cylinder, positionXY: SIMD2<Double>(80, 0))
        var doc = DesignDocument(parts: [basePlate, lidPlate, sparePin])
        let initialEvals = evaluator.evaluate(document: doc)

        // Punch ONE Screwified hole straight across BOTH stacked plates!
        let template = HoleSpec(
            name: "Joint Bore",
            shape: .circle,
            diameter: 14.0,
            isThrough: true,
            isThreaded: true,
            threadPitch: 2.5
        )
        let punched = MultiObjectHoleOperations.punchHoleAcrossObjects(
            template: template,
            worldOrigin: SIMD3<Double>(6, -4, 20),
            worldNormal: SIMD3<Double>(0, 0, 1),
            primaryPartID: lidPlate.id,
            evaluatedParts: initialEvals,
            in: &doc.parts
        )
        XCTAssertNotNil(punched)
        XCTAssertEqual(punched?.piercedCount, 2, "Must pierce both stacked Base and Lid")
        XCTAssertEqual(doc.parts[0].holes.count, 1)
        XCTAssertEqual(doc.parts[1].holes.count, 1)
        XCTAssertNotNil(doc.parts[0].holes[0].linkGroupID)
        XCTAssertEqual(doc.parts[0].holes[0].linkGroupID, doc.parts[1].holes[0].linkGroupID)

        // Sync edit on one hole (14 -> 16 mm, pitch 2.5 -> 3.0 mm) updates BOTH objects automatically!
        DocumentOperations.updateHole(holeID: punched!.primaryHoleID, in: &doc.parts) { h in
            h.diameter = 16.0
            h.threadPitch = 3.0
        }
        MultiObjectHoleOperations.syncLinkedProperties(from: punched!.primaryHoleID, in: &doc.parts)
        XCTAssertEqual(doc.parts[0].holes[0].diameter, 16.0, accuracy: 0.01)
        XCTAssertEqual(doc.parts[0].holes[0].threadPitch, 3.0, accuracy: 0.01)

        // Fit ONE single Screwified bolt across BOTH Base and Lid (combined thickness = 12 + 8 = 20 mm!)
        let evalsWithHoles = evaluator.evaluate(document: doc)
        XCTAssertTrue(evalsWithHoles[0].isWatertight)
        XCTAssertTrue(evalsWithHoles[1].isWatertight)

        let lidHolePreview = evalsWithHoles[1].holePreviews[0]
        let fitRes = FitHoleOperations.fitPartToHole(
            movingPartID: sparePin.id,
            holePreview: lidHolePreview,
            hostEvaluatedPart: evalsWithHoles[1],
            movingEvaluatedPart: evalsWithHoles[2],
            allEvaluatedParts: evalsWithHoles,
            clearanceMM: 0.2,
            matchDepth: true,
            insertIntoHole: true,
            in: &doc.parts
        )
        XCTAssertNotNil(fitRes)
        XCTAssertEqual(fitRes?.targetHeightMM ?? 0, 20.0, accuracy: 0.1, "Bolt must span combined thickness of Base + Lid (20mm)")

        let finalEvals = evaluator.evaluate(document: doc)
        let finalBase = finalEvals[0]
        let finalLid = finalEvals[1]
        let finalBolt = finalEvals[2]
        XCTAssertTrue(finalBolt.isWatertight)

        // Continuous phase check: the SINGLE Screwified bolt has ZERO collision with BOTH Base AND Lid!
        XCTAssertEqual(finalBolt.solid.intersecting(finalBase.solid).volume, 0.0, accuracy: 0.5, "Bolt must clear every thread in Base")
        XCTAssertEqual(finalBolt.solid.intersecting(finalLid.solid).volume, 0.0, accuracy: 0.5, "Bolt must clear every thread in Lid")
    }

    func testPrintInPlaceHingeWatertightZeroCollisionAndSwing() {
        let evaluator = GeometryEvaluator()

        let partA = PartNode(
            name: "Plate A",
            color: .studioBlue,
            transform: Transform3D(position: SIMD3<Double>(-35, 0, 3)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 32, height: 6))
        )
        let partB = PartNode(
            name: "Plate B",
            color: .warmClay,
            transform: Transform3D(position: SIMD3<Double>(40, 22, 3)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 32, height: 6))
        )
        var doc = DesignDocument(parts: [partA, partB])
        let initialEvals = evaluator.evaluate(document: doc)

        // Pick +X side of Plate A and -X side of Plate B
        let faceA = FacePick(
            partID: partA.id,
            worldPoint: SIMD3<Double>(-15, 0, 3),
            worldNormal: SIMD3<Double>(1, 0, 0)
        )
        let faceB = FacePick(
            partID: partB.id,
            worldPoint: SIMD3<Double>(20, 22, 3),
            worldNormal: SIMD3<Double>(-1, 0, 0)
        )

        let res = HingeOperations.connectWithHinge(
            faceA: faceA,
            faceB: faceB,
            evaluatedA: initialEvals[0],
            evaluatedB: initialEvals[1],
            options: HingeBuildOptions(mode: .printInPlace, barrelDiameter: 8.0, knuckleCount: 5, clearance: 0.35),
            in: &doc.parts
        )
        XCTAssertNotNil(res)
        let groupID = res!.groupID

        let flatEvals = evaluator.evaluate(document: doc)
        let evalA = flatEvals[0]
        let evalB = flatEvals[1]
        XCTAssertTrue(evalA.isWatertight, "Leaf A + captive pin must be watertight")
        XCTAssertTrue(evalB.isWatertight, "Leaf B + conical bores must be watertight")
        XCTAssertEqual(evalA.boundingBox.min.z, 0.0, accuracy: 0.05, "Leaf A must sit flat on print bed Z = 0")
        XCTAssertEqual(evalB.boundingBox.min.z, 0.0, accuracy: 0.05, "Leaf B must sit flat on print bed Z = 0")
        XCTAssertEqual(evalA.solid.intersecting(evalB.solid).volume, 0.0, accuracy: 0.01, "Print-in-Place hinge must have ZERO collision between Leaf A and Leaf B")

        // Swing test: fold to 90° and confirm ZERO collision, then fold back flat to 0°!
        XCTAssertTrue(HingeOperations.setSwingAngle(groupID: groupID, newAngleDeg: 90.0, in: &doc.parts))
        let swungEvals = evaluator.evaluate(document: doc)
        XCTAssertTrue(swungEvals[0].isWatertight)
        XCTAssertTrue(swungEvals[1].isWatertight)
        XCTAssertEqual(swungEvals[0].solid.intersecting(swungEvals[1].solid).volume, 0.0, accuracy: 0.01, "Hinge must clear cleanly at 90° swing")
        XCTAssertGreaterThan(swungEvals[1].boundingBox.max.z, 35.0, "Plate B should fold upward when swung to 90°")

        XCTAssertTrue(HingeOperations.setSwingAngle(groupID: groupID, newAngleDeg: 0.0, in: &doc.parts))
        let returnedEvals = evaluator.evaluate(document: doc)
        XCTAssertEqual(returnedEvals[1].boundingBox.min.z, 0.0, accuracy: 0.05, "Returning to 0° must bring Leaf B back flat onto Z = 0")

        // Live parameter edit (increase barrel Ø to 10 mm and knuckles to 7) keeps both synced with ZERO collision!
        HingeOperations.updateLinkedHinge(groupID: groupID, in: &doc.parts) { h in
            h.barrelDiameter = 10.0
            h.knuckleCount = 7
        }
        let editedEvals = evaluator.evaluate(document: doc)
        XCTAssertTrue(editedEvals[0].isWatertight)
        XCTAssertTrue(editedEvals[1].isWatertight)
        XCTAssertEqual(editedEvals[0].solid.intersecting(editedEvals[1].solid).volume, 0.0, accuracy: 0.01, "Resized hinge must preserve zero clearance collision")
    }

    func testRemovablePinHingeAndMatchingPinFit() {
        let evaluator = GeometryEvaluator()

        let partA = PartNode(
            name: "Cover A",
            color: .sageGreen,
            transform: Transform3D(position: SIMD3<Double>(-30, 0, 4)),
            content: .primitive(PrimitiveSpec(kind: .roundedBox, width: 40, depth: 36, height: 8, cornerRadius: 5))
        )
        let partB = PartNode(
            name: "Cover B",
            color: .coral,
            transform: Transform3D(position: SIMD3<Double>(40, 0, 4)),
            content: .primitive(PrimitiveSpec(kind: .roundedBox, width: 40, depth: 36, height: 8, cornerRadius: 5))
        )
        var doc = DesignDocument(parts: [partA, partB])
        let initialEvals = evaluator.evaluate(document: doc)

        let faceA = FacePick(partID: partA.id, worldPoint: SIMD3<Double>(-10, 0, 4), worldNormal: SIMD3<Double>(1, 0, 0))
        let faceB = FacePick(partID: partB.id, worldPoint: SIMD3<Double>(20, 0, 4), worldNormal: SIMD3<Double>(-1, 0, 0))

        let res = HingeOperations.connectWithHinge(
            faceA: faceA,
            faceB: faceB,
            evaluatedA: initialEvals[0],
            evaluatedB: initialEvals[1],
            options: HingeBuildOptions(
                mode: .removablePin,
                barrelDiameter: 8.0,
                knuckleCount: 5,
                clearance: 0.35,
                pinDiameter: 3.0,
                spawnMatchingPin: true
            ),
            in: &doc.parts
        )
        XCTAssertNotNil(res)
        XCTAssertNotNil(res?.spawnedPinID)
        XCTAssertEqual(doc.parts.count, 3)

        let evals = evaluator.evaluate(document: doc)
        let evalA = evals[0]
        let evalB = evals[1]
        let evalPin = evals[2]
        XCTAssertTrue(evalA.isWatertight)
        XCTAssertTrue(evalB.isWatertight)
        XCTAssertTrue(evalPin.isWatertight)
        XCTAssertEqual(evalPin.boundingBox.min.z, 0.0, accuracy: 0.05, "Hinge pin must rest head-down on print bed Z = 0")
        XCTAssertEqual(evalA.solid.intersecting(evalB.solid).volume, 0.0, accuracy: 0.01, "Removable-pin knuckles must not overlap")

        // Verify the pin's shaft fits cleanly inside BOTH Leaf A and Leaf B's coaxial through-bores!
        let axis = evalA.hingeAxes[0]
        let testShaft = ManifoldSolid.cylinder(
            bottomDiameter: 3.0,
            topDiameter: 3.0,
            height: axis.spec.length,
            segments: 36
        ).transformed(by: simd_double4x4.translation(axis.worldCenter) * simd_double4x4.aligningPositiveZ(to: axis.worldAxisDir))
        XCTAssertEqual(testShaft.intersecting(evalA.solid).volume, 0.0, accuracy: 0.01, "Pin shaft must slide cleanly through Leaf A bore")
        XCTAssertEqual(testShaft.intersecting(evalB.solid).volume, 0.0, accuracy: 0.01, "Pin shaft must slide cleanly through Leaf B bore")
    }

    func testHingeSameSidePickStaysUprightOnBed() {
        let evaluator = GeometryEvaluator()

        // Both boxes sit flat on Z = 0; user clicks +X face on BOTH boxes (requires a 180° yaw around Z, NOT flipping upside-down!)
        let partA = PartNode(
            name: "Box A",
            transform: Transform3D(position: SIMD3<Double>(-30, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 24, height: 10))
        )
        let partB = PartNode(
            name: "Box B",
            transform: Transform3D(position: SIMD3<Double>(30, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 24, height: 10))
        )
        var doc = DesignDocument(parts: [partA, partB])
        let initialEvals = evaluator.evaluate(document: doc)

        let faceA = FacePick(partID: partA.id, worldPoint: SIMD3<Double>(-15, 0, 5), worldNormal: SIMD3<Double>(1, 0, 0))
        let faceB = FacePick(partID: partB.id, worldPoint: SIMD3<Double>(45, 0, 5), worldNormal: SIMD3<Double>(1, 0, 0))

        let res = HingeOperations.connectWithHinge(
            faceA: faceA,
            faceB: faceB,
            evaluatedA: initialEvals[0],
            evaluatedB: initialEvals[1],
            options: HingeBuildOptions(mode: .printInPlace),
            in: &doc.parts
        )
        XCTAssertNotNil(res)
        // Piece B should rotate purely around Z (±180°), with ~0° X/Y tilt
        XCTAssertEqual(abs(doc.parts[1].transform.rotationDeg.x), 0.0, accuracy: 0.5)
        XCTAssertEqual(abs(doc.parts[1].transform.rotationDeg.y), 0.0, accuracy: 0.5)

        let evals = evaluator.evaluate(document: doc)
        XCTAssertEqual(evals[0].boundingBox.min.z, 0.0, accuracy: 0.05)
        XCTAssertEqual(evals[1].boundingBox.min.z, 0.0, accuracy: 0.05)
        XCTAssertEqual(evals[0].solid.intersecting(evals[1].solid).volume, 0.0, accuracy: 0.01)
    }

    func testStraightLineCutSplitsMultipleObjectsWatertightAndLeavesUntouchedObjectsAlone() {
        let evaluator = GeometryEvaluator()

        // Two boxes lined up along Y (y = 0 and y = 40) that a vertical cut at X = 0 should BOTH slice,
        // plus a third box far along Y = 110 outside the drawn line segment that must NOT be touched!
        let box1 = PartNode(
            name: "Box 1",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 24, height: 12))
        )
        let box2 = PartNode(
            name: "Box 2",
            transform: Transform3D(position: SIMD3<Double>(0, 40, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 24, height: 12))
        )
        let boxFar = PartNode(
            name: "Far Box",
            transform: Transform3D(position: SIMD3<Double>(0, 110, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 24, height: 12))
        )
        var doc = DesignDocument(parts: [box1, box2, boxFar])
        let initialEvals = evaluator.evaluate(document: doc)
        let origVol1 = initialEvals[0].volumeMM3
        let origVol2 = initialEvals[1].volumeMM3

        // Pull a straight vertical line at X = 0 from Y = -20 to Y = +60 (crosses Box 1 & Box 2, stops well before Far Box!)
        let plane = CutPlaneSpec(
            worldStart: SIMD3<Double>(0, -20, 6),
            worldEnd: SIMD3<Double>(0, 60, 6),
            depthDirection: SIMD3<Double>(0, 0, -1)
        )
        let res = CutOperations.cutParts(
            plane: plane,
            mode: .splitBoth,
            separationGapMM: 2.0,
            evaluatedParts: initialEvals,
            in: &doc.parts
        )

        XCTAssertEqual(res.cutObjectCount, 2, "Line must cut Box 1 and Box 2 only")
        XCTAssertEqual(doc.parts.count, 5, "2 split boxes (4 halves) + 1 untouched Far Box = 5 parts")
        XCTAssertEqual(doc.parts.last?.id, boxFar.id, "Far Box outside finite line segment must stay untouched")

        let afterEvals = evaluator.evaluate(document: doc)
        for ev in afterEvals {
            XCTAssertTrue(ev.isWatertight, "\(ev.node.name) must be 100% watertight after cut")
            XCTAssertEqual(ev.boundingBox.min.z, 0.0, accuracy: 0.05, "Vertical cut halves must remain flat on Z = 0")
        }

        // Volume conservation: two halves equal original solid volume exactly!
        XCTAssertEqual(afterEvals[0].volumeMM3 + afterEvals[1].volumeMM3, origVol1, accuracy: 0.5)
        XCTAssertEqual(afterEvals[2].volumeMM3 + afterEvals[3].volumeMM3, origVol2, accuracy: 0.5)
        // Separation gap check: halves A and B have 0 overlap and exact 2 mm horizontal gap!
        XCTAssertEqual(afterEvals[0].solid.intersecting(afterEvals[1].solid).volume, 0.0, accuracy: 0.01)
        let gapX = max(afterEvals[0].boundingBox.min.x - afterEvals[1].boundingBox.max.x,
                       afterEvals[1].boundingBox.min.x - afterEvals[0].boundingBox.max.x)
        XCTAssertEqual(gapX, 2.0, accuracy: 0.05)

        // Bonus combo test: connect the freshly cut halves of Box 1 with a Print-in-Place Hinge!
        let leftHalf = afterEvals[0].boundingBox.center.x < afterEvals[1].boundingBox.center.x ? afterEvals[0] : afterEvals[1]
        let rightHalf = afterEvals[0].boundingBox.center.x < afterEvals[1].boundingBox.center.x ? afterEvals[1] : afterEvals[0]
        let hingeRes = HingeOperations.connectWithHinge(
            faceA: FacePick(partID: leftHalf.partID, worldPoint: SIMD3(leftHalf.boundingBox.max.x, 0, 6), worldNormal: SIMD3(1, 0, 0)),
            faceB: FacePick(partID: rightHalf.partID, worldPoint: SIMD3(rightHalf.boundingBox.min.x, 0, 6), worldNormal: SIMD3(-1, 0, 0)),
            evaluatedA: leftHalf,
            evaluatedB: rightHalf,
            options: HingeBuildOptions(mode: .printInPlace, barrelDiameter: 8.0, knuckleCount: 5, clearance: 0.35),
            in: &doc.parts
        )
        XCTAssertNotNil(hingeRes)
        let hingedEvals = evaluator.evaluate(document: doc)
        let evL = hingedEvals.first { $0.partID == leftHalf.partID }!
        let evR = hingedEvals.first { $0.partID == rightHalf.partID }!
        XCTAssertTrue(evL.isWatertight && evR.isWatertight)
        XCTAssertEqual(evL.solid.intersecting(evR.solid).volume, 0.0, accuracy: 0.01, "Hinge attached to cut faces must clear cleanly")
    }

    func testTrimSmallerCutAndHorizontalSeparationKeepLowerHalfOnBed() {
        let evaluator = GeometryEvaluator()
        let box = PartNode(
            name: "Block",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 30, height: 20))
        )
        var doc = DesignDocument(parts: [box])
        let initEvals = evaluator.evaluate(document: doc)

        // Horizontal slice at Z = 14 from Front view (keeps 14 mm lower + 6 mm upper in Split mode)
        let horizPlane = CutPlaneSpec(
            worldStart: SIMD3<Double>(-30, 0, 14),
            worldEnd: SIMD3<Double>(30, 0, 14),
            depthDirection: SIMD3<Double>(0, 1, 0)
        )
        var docSplit = doc
        let splitRes = CutOperations.cutParts(
            plane: horizPlane,
            mode: .splitBoth,
            separationGapMM: 4.0,
            evaluatedParts: initEvals,
            in: &docSplit.parts
        )
        XCTAssertEqual(splitRes.cutObjectCount, 1)
        let splitEvals = evaluator.evaluate(document: docSplit)
        let minZLower = min(splitEvals[0].boundingBox.min.z, splitEvals[1].boundingBox.min.z)
        let maxZLower = min(splitEvals[0].boundingBox.max.z, splitEvals[1].boundingBox.max.z)
        let minZUpper = max(splitEvals[0].boundingBox.min.z, splitEvals[1].boundingBox.min.z)
        XCTAssertEqual(minZLower, 0.0, accuracy: 0.05, "Lower half must stay flat on print bed Z = 0")
        XCTAssertEqual(minZUpper - maxZLower, 4.0, accuracy: 0.05, "Upper half must lift cleanly by 4 mm")

        // Now test Trim Smaller mode (discards the 6 mm top cap and keeps the 14 mm lower block!)
        let trimRes = CutOperations.cutParts(
            plane: horizPlane,
            mode: .trimSmaller,
            separationGapMM: 0.0,
            evaluatedParts: initEvals,
            in: &doc.parts
        )
        XCTAssertEqual(trimRes.cutObjectCount, 1)
        XCTAssertEqual(doc.parts.count, 1)
        let trimmedEval = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(trimmedEval.isWatertight)
        XCTAssertEqual(trimmedEval.boundingBox.size.z, 14.0, accuracy: 0.05)
    }

    func testSameSideExteriorHingeOnBoxAndLidStaysWhereClickedAndSwingsOpen() {
        let evaluator = GeometryEvaluator()

        // Box Base (60x30x20 at Z=0..20) with Lid (60x30x6 at Z=20..26) sitting directly on top
        let base = PartNode(
            name: "Box Base",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 60, depth: 30, height: 20))
        )
        let lid = PartNode(
            name: "Box Lid",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 23)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 60, depth: 30, height: 6))
        )
        var doc = DesignDocument(parts: [base, lid])
        let initEvals = evaluator.evaluate(document: doc)

        // Click on the SAME Front (-Y = -15) face of both Base and Lid, off-center at X = -15!
        let clickA = FacePick(partID: base.id, worldPoint: SIMD3<Double>(-15, -15, 17), worldNormal: SIMD3<Double>(0, -1, 0))
        let clickB = FacePick(partID: lid.id, worldPoint: SIMD3<Double>(-15, -15, 23), worldNormal: SIMD3<Double>(0, -1, 0))

        let res = HingeOperations.connectWithHinge(
            faceA: clickA,
            faceB: clickB,
            evaluatedA: initEvals[0],
            evaluatedB: initEvals[1],
            options: HingeBuildOptions(mode: .printInPlace, barrelDiameter: 8.0, lengthMM: 20.0, knuckleCount: 5, clearance: 0.35),
            in: &doc.parts
        )
        XCTAssertNotNil(res)
        XCTAssertEqual(res?.placement, .sameSideSurface)

        // NEITHER Base NOR Lid should move from where the user placed them!
        XCTAssertEqual(doc.parts[0].transform.position.x, 0.0, accuracy: 0.01)
        XCTAssertEqual(doc.parts[1].transform.position.x, 0.0, accuracy: 0.01)
        XCTAssertEqual(doc.parts[1].transform.position.z, 23.0, accuracy: 0.01)

        let hingedEvals = evaluator.evaluate(document: doc)
        let evBase = hingedEvals[0]
        let evLid = hingedEvals[1]
        XCTAssertTrue(evBase.isWatertight && evLid.isWatertight)

        // Hinge center must sit RIGHT at X = -15 mm (where clicked!), on the -Y Front exterior at the Z = 20 seam!
        let axis = evBase.hingeAxes[0]
        XCTAssertEqual(axis.worldCenter.x, -15.0, accuracy: 0.25, "Hinge must sit at the exact X where user clicked")
        XCTAssertLessThan(axis.worldCenter.y, -18.5, "Hinge barrel must sit cleanly outside the Front (-Y) face")
        XCTAssertEqual(axis.worldCenter.z, 20.0, accuracy: 0.2, "Hinge barrel must sit right on the Base/Lid seam Z = 20")

        // ZERO collision at 0° AND when swinging the Lid open 120°!
        XCTAssertEqual(evBase.solid.intersecting(evLid.solid).volume, 0.0, accuracy: 0.01)
        XCTAssertTrue(HingeOperations.setSwingAngle(groupID: res!.groupID, newAngleDeg: 120.0, in: &doc.parts))
        let openEvals = evaluator.evaluate(document: doc)
        XCTAssertEqual(openEvals[0].solid.intersecting(openEvals[1].solid).volume, 0.0, accuracy: 0.01, "Lid must swing open 120° cleanly with zero collision")

        // Close lid back to 0° and add a SECOND hinge on the right side (X = +15) of the same Front face!
        XCTAssertTrue(HingeOperations.setSwingAngle(groupID: res!.groupID, newAngleDeg: 0.0, in: &doc.parts))
        let closedEvals = evaluator.evaluate(document: doc)
        let clickA2 = FacePick(partID: base.id, worldPoint: SIMD3<Double>(15, -15, 17), worldNormal: SIMD3<Double>(0, -1, 0))
        let clickB2 = FacePick(partID: lid.id, worldPoint: SIMD3<Double>(15, -15, 23), worldNormal: SIMD3<Double>(0, -1, 0))
        let res2 = HingeOperations.connectWithHinge(
            faceA: clickA2,
            faceB: clickB2,
            evaluatedA: closedEvals[0],
            evaluatedB: closedEvals[1],
            options: HingeBuildOptions(mode: .printInPlace, barrelDiameter: 8.0, lengthMM: 20.0, knuckleCount: 5, clearance: 0.35),
            in: &doc.parts
        )
        XCTAssertNotNil(res2)
        let dualEvals = evaluator.evaluate(document: doc)
        XCTAssertEqual(dualEvals[0].hingeAxes.count, 2)
        XCTAssertEqual(dualEvals[0].hingeAxes[1].worldCenter.x, 15.0, accuracy: 0.25)
        XCTAssertEqual(dualEvals[0].solid.intersecting(dualEvals[1].solid).volume, 0.0, accuracy: 0.01)
    }

    func testSameSideTopFaceHingeOnTwoAdjacentPlatesBridgesGapCleanly() {
        let evaluator = GeometryEvaluator()

        // Two flat plates on Z = 0 separated by a 2 mm Cut gap (X = -21..-1 and X = +1..+21)
        let left = PartNode(
            name: "Left Plate",
            transform: Transform3D(position: SIMD3<Double>(-11, 0, 4)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 20, depth: 44, height: 8))
        )
        let right = PartNode(
            name: "Right Plate",
            transform: Transform3D(position: SIMD3<Double>(11, 0, 4)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 20, depth: 44, height: 8))
        )
        var doc = DesignDocument(parts: [left, right])
        let initEvals = evaluator.evaluate(document: doc)

        // Click on the TOP (+Z = 8) face of both plates near Y = +10!
        let clickL = FacePick(partID: left.id, worldPoint: SIMD3<Double>(-4, 10, 8), worldNormal: SIMD3<Double>(0, 0, 1))
        let clickR = FacePick(partID: right.id, worldPoint: SIMD3<Double>(4, 10, 8), worldNormal: SIMD3<Double>(0, 0, 1))

        let res = HingeOperations.connectWithHinge(
            faceA: clickL,
            faceB: clickR,
            evaluatedA: initEvals[0],
            evaluatedB: initEvals[1],
            options: HingeBuildOptions(mode: .printInPlace, barrelDiameter: 8.0, lengthMM: 18.0, knuckleCount: 5, clearance: 0.35),
            in: &doc.parts
        )
        XCTAssertNotNil(res)
        XCTAssertEqual(res?.placement, .sameSideSurface)

        let after = evaluator.evaluate(document: doc)
        XCTAssertTrue(after[0].isWatertight && after[1].isWatertight)
        XCTAssertEqual(after[0].boundingBox.min.z, 0.0, accuracy: 0.05)
        XCTAssertEqual(after[1].boundingBox.min.z, 0.0, accuracy: 0.05)
        XCTAssertEqual(after[0].hingeAxes[0].worldCenter.y, 10.0, accuracy: 0.25, "Hinge must sit right at Y = +10 where clicked")
        XCTAssertGreaterThan(after[0].hingeAxes[0].worldCenter.z, 11.5, "Barrel must sit cleanly above the Top (+Z = 8) face")
        XCTAssertEqual(after[0].solid.intersecting(after[1].solid).volume, 0.0, accuracy: 0.01)
    }

    func testDirectCursorPlaceHingeStrictlyObeysVerticalAndHorizontalOrientationAndStandaloneBedPlacement() {
        let evaluator = GeometryEvaluator()

        // Two tall side-by-side walls (Door & Frame: X = -21..-1 and X = +1..+21, Z = 0..60) with a 2 mm gap!
        let frame = PartNode(
            name: "Frame",
            transform: Transform3D(position: SIMD3<Double>(-11, 0, 30)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 20, depth: 12, height: 60))
        )
        let door = PartNode(
            name: "Door",
            transform: Transform3D(position: SIMD3<Double>(11, 0, 30)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 20, depth: 12, height: 60))
        )
        var doc = DesignDocument(parts: [frame, door])
        let initEvals = evaluator.evaluate(document: doc)
        let opts = HingeBuildOptions(mode: .printInPlace, barrelDiameter: 8.0, lengthMM: 18.0, knuckleCount: 5, clearance: 0.35)

        // 1. Hover Front (-Y = -6) face near the vertical seam at Z = 45 with VERTICAL orientation:
        //    MUST detect Frame <-> Door and place a VERTICAL (Z-axis) hinge right at Z = 45!
        let candVert = DirectHingePlacement.resolveHover(
            worldHitPoint: SIMD3<Double>(-2, -6, 45),
            worldHitNormal: SIMD3<Double>(0, -1, 0),
            isOnBed: false,
            orientation: .vertical,
            options: opts,
            snapStepMM: 1.0,
            freeMove: false,
            evaluatedParts: initEvals
        )
        XCTAssertTrue(candVert.canConnectTwoParts, "Vertical hinge must connect Frame and Door across the vertical seam")
        XCTAssertEqual(abs(candVert.attachmentA!.axisDirection.z), 1.0, accuracy: 0.01, "Vertical hinge axis MUST be strictly vertical along Z")
        XCTAssertEqual(candVert.worldCenter.z, 45.0, accuracy: 0.5, "Hinge must sit right at cursor Z = 45")

        // 2. Same cursor spot with HORIZONTAL orientation: MUST NOT silently flip to vertical —
        //    instead reports `wouldConnectIfRotated90 = true` so user is always in control!
        let candHoriz = DirectHingePlacement.resolveHover(
            worldHitPoint: SIMD3<Double>(-2, -6, 45),
            worldHitNormal: SIMD3<Double>(0, -1, 0),
            isOnBed: false,
            orientation: .horizontal,
            options: opts,
            snapStepMM: 1.0,
            freeMove: false,
            evaluatedParts: initEvals
        )
        XCTAssertFalse(candHoriz.canConnectTwoParts)
        XCTAssertTrue(candHoriz.wouldConnectIfRotated90, "Must hint that pressing R connects the 2 parts")

        // 3. Commit vertical hinge #1 at Z = 45 and vertical hinge #2 at Z = 15!
        let r1 = DirectHingePlacement.commitCandidate(candVert, options: opts, in: &doc.parts)
        XCTAssertNotNil(r1)
        let midEvals = evaluator.evaluate(document: doc)
        let candVert2 = DirectHingePlacement.resolveHover(
            worldHitPoint: SIMD3<Double>(2, -6, 15),
            worldHitNormal: SIMD3<Double>(0, -1, 0),
            isOnBed: false,
            orientation: .vertical,
            options: opts,
            snapStepMM: 1.0,
            freeMove: false,
            evaluatedParts: midEvals
        )
        let r2 = DirectHingePlacement.commitCandidate(candVert2, options: opts, in: &doc.parts)
        XCTAssertNotNil(r2)

        let afterTwo = evaluator.evaluate(document: doc)
        XCTAssertEqual(afterTwo[0].hingeAxes.count, 2)
        XCTAssertTrue(afterTwo[0].isWatertight && afterTwo[1].isWatertight)
        XCTAssertEqual(afterTwo[0].solid.intersecting(afterTwo[1].solid).volume, 0.0, accuracy: 0.01, "Dual vertical hinges must have ZERO collision")

        // 4. Standalone bed placement: hover empty bed at (50, 20, 0) and place a standalone 2-leaf hinge flat on Z = 0!
        let candBed = DirectHingePlacement.resolveHover(
            worldHitPoint: SIMD3<Double>(50, 20, 0),
            worldHitNormal: SIMD3<Double>(0, 0, 1),
            isOnBed: true,
            orientation: .vertical,
            options: opts,
            snapStepMM: 1.0,
            freeMove: false,
            evaluatedParts: afterTwo
        )
        XCTAssertTrue(candBed.isOnBed)
        let rBed = DirectHingePlacement.commitCandidate(candBed, options: opts, in: &doc.parts)
        XCTAssertNotNil(rBed)
        XCTAssertEqual(doc.parts.count, 4, "Standalone hinge must add Leaf A + Leaf B onto the bed")
        let finalEvals = evaluator.evaluate(document: doc)
        let leafA = finalEvals[2]
        let leafB = finalEvals[3]
        XCTAssertTrue(leafA.isWatertight && leafB.isWatertight)
        XCTAssertEqual(leafA.boundingBox.min.z, 0.0, accuracy: 0.05)
        XCTAssertEqual(leafB.boundingBox.min.z, 0.0, accuracy: 0.05)
        XCTAssertEqual(leafA.solid.intersecting(leafB.solid).volume, 0.0, accuracy: 0.01, "Standalone hinge leaves must have ZERO collision")
    }

    func testDovetailDropInSlidePhysicallyInterlocksClearsZeroCollisionAndSlidesCleanly() {
        let evaluator = GeometryEvaluator()

        // Two flush-touching boxes along X = 0 (Z = 0..12)
        let left = PartNode(
            name: "Left Part",
            transform: Transform3D(position: SIMD3<Double>(-20, 0, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 36, height: 12))
        )
        let right = PartNode(
            name: "Right Part",
            transform: Transform3D(position: SIMD3<Double>(20, 0, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 36, height: 12))
        )
        var doc = DesignDocument(parts: [left, right])
        let initEvals = evaluator.evaluate(document: doc)

        let opts = SlideBuildOptions(
            profile: .dovetail,
            axisMode: .dropIn,
            depthMM: 5.5,
            headWidthMM: 11.0,
            clearanceMM: 0.30,
            hasEndStop: false
        )

        // Hover Top (+Z = 12) face near the X = 0 seam at Y = +6
        let cand = DirectSlidePlacement.resolveHover(
            worldHitPoint: SIMD3<Double>(0.5, 6.0, 12.0),
            worldHitNormal: SIMD3<Double>(0, 0, 1),
            options: opts,
            snapStepMM: 1.0,
            freeMove: false,
            evaluatedParts: initEvals
        )
        XCTAssertTrue(cand.canConnectTwoParts)
        XCTAssertEqual(cand.worldOrigin.y, 6.0, accuracy: 0.5, "Drop-in dovetail must sit at cursor Y = 6")

        let res = DirectSlidePlacement.commitCandidate(cand, in: &doc.parts)
        XCTAssertNotNil(res)
        let groupID = res!.groupID

        let lockedEvals = evaluator.evaluate(document: doc)
        let evRail = lockedEvals.first { $0.partID == res!.railPartID }!
        let evGroove = lockedEvals.first { $0.partID == res!.groovePartID }!
        XCTAssertTrue(evRail.isWatertight && evGroove.isWatertight)
        XCTAssertEqual(evRail.boundingBox.min.z, 0.0, accuracy: 0.05)
        XCTAssertEqual(evGroove.boundingBox.min.z, 0.0, accuracy: 0.05)

        // 1. ZERO collision when interlocked at 0 mm!
        XCTAssertEqual(evRail.solid.intersecting(evGroove.solid).volume, 0.0, accuracy: 0.01, "Dovetail rail must sit inside groove with ZERO collision")

        // 2. Smooth slide along Z (+6 mm): still ZERO collision!
        XCTAssertTrue(SlideOperations.setTestSlideOffset(groupID: groupID, newOffsetMM: 6.0, in: &doc.parts))
        let slidEvals = evaluator.evaluate(document: doc)
        XCTAssertEqual(slidEvals[0].solid.intersecting(slidEvals[1].solid).volume, 0.0, accuracy: 0.01, "Sliding along Z must clear with ZERO collision")
        XCTAssertTrue(SlideOperations.setTestSlideOffset(groupID: groupID, newOffsetMM: 0.0, in: &doc.parts))

        // 3. PHYSICAL INTERLOCK PROOF: pulling Groove sideways +2.5 mm along +X MUST collide against the flared dovetail!
        let pulledGroove = evGroove.solid.transformed(by: .translation(SIMD3<Double>(2.5, 0, 0)))
        XCTAssertGreaterThan(evRail.solid.intersecting(pulledGroove).volume, 5.0, "Dovetail flare MUST physically block pulling apart sideways!")

        // 4. Swap Rail <-> Groove cleanly with zero collision!
        SlideOperations.swapRailAndGroove(groupID: groupID, in: &doc.parts)
        let swapped = evaluator.evaluate(document: doc)
        XCTAssertTrue(swapped[0].isWatertight && swapped[1].isWatertight)
        XCTAssertEqual(swapped[0].solid.intersecting(swapped[1].solid).volume, 0.0, accuracy: 0.01)
    }

    func testTSlotAlongSeamSlideWithEndStopAndCutGapClearsAndStopsCleanly() {
        let evaluator = GeometryEvaluator()

        // Two plates separated by a 2 mm Cut gap (X = -31..-1 and X = +1..+31, Y = -20..+20, Z = 0..14)
        let partA = PartNode(
            name: "Plate A",
            transform: Transform3D(position: SIMD3<Double>(-16, 0, 7)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 40, height: 14))
        )
        let partB = PartNode(
            name: "Plate B",
            transform: Transform3D(position: SIMD3<Double>(16, 0, 7)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 40, height: 14))
        )
        var doc = DesignDocument(parts: [partA, partB])
        let initEvals = evaluator.evaluate(document: doc)

        let opts = SlideBuildOptions(
            profile: .tSlot,
            axisMode: .alongSeam,
            depthMM: 5.5,
            headWidthMM: 8.0,
            lengthMM: nil,
            clearanceMM: 0.30,
            hasEndStop: true
        )

        let cand = DirectSlidePlacement.resolveHover(
            worldHitPoint: SIMD3<Double>(-1.5, 0, 14),
            worldHitNormal: SIMD3<Double>(0, 0, 1),
            options: opts,
            snapStepMM: 1.0,
            freeMove: false,
            evaluatedParts: initEvals
        )
        XCTAssertTrue(cand.canConnectTwoParts)
        let res = DirectSlidePlacement.commitCandidate(cand, in: &doc.parts)
        XCTAssertNotNil(res)
        let groupID = res!.groupID

        let evals = evaluator.evaluate(document: doc)
        let evRail = evals.first { $0.partID == res!.railPartID }!
        let evGroove = evals.first { $0.partID == res!.groovePartID }!
        XCTAssertTrue(evRail.isWatertight && evGroove.isWatertight)
        XCTAssertEqual(evRail.solid.intersecting(evGroove.solid).volume, 0.0, accuracy: 0.01, "T-Slot rail bridging 2mm gap must have ZERO collision")

        // Slide OUT (+15 mm along open end): ZERO collision!
        XCTAssertTrue(SlideOperations.setTestSlideOffset(groupID: groupID, newOffsetMM: 15.0, in: &doc.parts))
        let outEvals = evaluator.evaluate(document: doc)
        XCTAssertEqual(outEvals[0].solid.intersecting(outEvals[1].solid).volume, 0.0, accuracy: 0.01)

        // Physical interlock sideways (+2.0 mm along +X): MUST block!
        let pulledSide = evGroove.solid.transformed(by: .translation(SIMD3<Double>(2.0, 0, 0)))
        XCTAssertGreaterThan(evRail.solid.intersecting(pulledSide).volume, 5.0, "T-Slot head MUST block pulling sideways!")

        // Physical End-Stop check: pushing Rail -2.0 mm past the closed end-stop MUST hit Groove's solid stop wall!
        let slideDir = evRail.slideAxes[0].worldSlideDir
        let railPushedPastStop = evRail.solid.transformed(by: .translation(slideDir * -2.0))
        XCTAssertGreaterThan(railPushedPastStop.intersecting(evGroove.solid).volume, 2.0, "Closed End-Stop MUST physically stop rail from sliding through!")
    }

    func testOrientPartByClickingAnySideLaysFlatOnBedOrFacesUpOrFront() {
        let evaluator = GeometryEvaluator()

        // Tall thin box: W=50, D=20, H=10 (currently height Z=10)
        let box = PartNode(
            name: "Plate",
            transform: Transform3D(position: SIMD3<Double>(12, -8, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 50, depth: 20, height: 10))
        )
        var doc = DesignDocument(parts: [box])
        let ev0 = evaluator.evaluate(document: doc)[0]

        // 1. Click the +X right side (50 mm away -> height becomes 50 mm!) to lay it flat on Z = 0!
        let rightFace = FacePick(partID: box.id, worldPoint: SIMD3(37, -8, 5), worldNormal: SIMD3(1, 0, 0))
        XCTAssertTrue(OrientFaceOperations.orientPartByFace(face: rightFace, target: .downOnBed, evaluated: ev0, evaluator: evaluator, in: &doc.parts))
        let ev1 = evaluator.evaluate(document: doc)[0]
        XCTAssertTrue(ev1.isWatertight)
        XCTAssertEqual(ev1.boundingBox.min.z, 0.0, accuracy: 0.05, "Laid-down box must sit flat at Z = 0")
        XCTAssertEqual(ev1.boundingBox.size.z, 50.0, accuracy: 0.1, "Standing on +X side makes height 50 mm")
        XCTAssertEqual(ev1.boundingBox.center.x, 12.0, accuracy: 0.1, "Should keep XY position centered where it was")

        // 2. Click a sloped Wedge face to lay the diagonal face 100% flat on Z = 0!
        let wedge = PartNode(
            name: "Ramp",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .wedge, width: 40, depth: 30, height: 20))
        )
        var docW = DesignDocument(parts: [wedge])
        let evW0 = evaluator.evaluate(document: docW)[0]
        // Raycast straight down onto the sloped hypotenuse of the wedge
        let hit = evW0.solid.raycast(origin: SIMD3(0, 0, 50), direction: SIMD3(0, 0, -1))!
        XCTAssertGreaterThan(abs(hit.normal.x), 0.2, "Should hit the diagonal ramp face")
        let slopeFace = FacePick(partID: wedge.id, worldPoint: hit.point, worldNormal: hit.normal)
        XCTAssertTrue(OrientFaceOperations.orientPartByFace(face: slopeFace, target: .downOnBed, evaluated: evW0, evaluator: evaluator, in: &docW.parts))
        let evW1 = evaluator.evaluate(document: docW)[0]
        XCTAssertTrue(evW1.isWatertight)
        XCTAssertEqual(evW1.boundingBox.min.z, 0.0, accuracy: 0.05)
        // Height perpendicular to the hypotenuse of a 40x20 right triangle = (40*20)/sqrt(40^2+20^2) = 800/44.721 = 17.888 mm!
        XCTAssertEqual(evW1.boundingBox.size.z, 17.888, accuracy: 0.15, "Sloped hypotenuse face must sit dead flat on Z = 0")
    }

    func testHorizontalMultiObjectHolesAcrossRotatedBoxesCutHalvesCylindersTubesAndThroughAllExtension() {
        let evaluator = GeometryEvaluator()

        // 1. Horizontal multi-object Screwified hole across TWO boxes where Box B was stood upright / rotated 90 deg (Spacebar Orient-by-Side!)
        let boxA = PartNode(
            name: "LeftBlock",
            transform: Transform3D(position: SIMD3<Double>(-25, 0, 15)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 30, height: 30))
        )
        let boxB = PartNode(
            name: "RightRotatedBlock",
            transform: Transform3D(position: SIMD3<Double>(25, 0, 15), rotationDeg: SIMD3<Double>(0, 90, 0)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 30, height: 30))
        )
        let boltCyl = PartNode.makePrimitive(kind: .cylinder, positionXY: SIMD2<Double>(0, 90))
        var docRot = DesignDocument(parts: [boxA, boxB, boltCyl])
        let evRot0 = evaluator.evaluate(document: docRot)

        let threadTemplate = HoleSpec(
            name: "Horizontal Thread",
            shape: .circle,
            diameter: 12.0,
            isThrough: true,
            isThreaded: true,
            threadPitch: 2.0
        )
        let rotRes = MultiObjectHoleOperations.punchHoleAcrossObjects(
            template: threadTemplate,
            worldOrigin: SIMD3<Double>(-40, 0, 15),
            worldNormal: SIMD3<Double>(-1, 0, 0),
            primaryPartID: boxA.id,
            evaluatedParts: evRot0,
            in: &docRot.parts
        )
        XCTAssertEqual(rotRes?.piercedCount, 2, "Horizontal hole must pierce both X-aligned blocks")
        XCTAssertEqual(docRot.parts[0].holes.count, 1)
        XCTAssertEqual(docRot.parts[1].holes.count, 1)
        XCTAssertNotNil(docRot.parts[0].holes[0].linkGroupID)
        XCTAssertEqual(docRot.parts[0].holes[0].linkGroupID, docRot.parts[1].holes[0].linkGroupID)

        let evRot1 = evaluator.evaluate(document: docRot)
        XCTAssertTrue(evRot1[0].isWatertight)
        XCTAssertTrue(evRot1[1].isWatertight)
        XCTAssertLessThan(evRot1[0].volumeMM3, evRot0[0].volumeMM3 - 1000.0)
        XCTAssertLessThan(evRot1[1].volumeMM3, evRot0[1].volumeMM3 - 1000.0)

        // Fit ONE horizontal Screwified bolt through BOTH (starting from the ROTATED block's hole!) -> 0.0 mm^3 collision on BOTH!
        let fitFromRotated = FitHoleOperations.fitPartToHole(
            movingPartID: boltCyl.id,
            holePreview: evRot1[1].holePreviews[0],
            hostEvaluatedPart: evRot1[1],
            movingEvaluatedPart: evRot1[2],
            allEvaluatedParts: evRot1,
            clearanceMM: 0.2,
            matchDepth: true,
            insertIntoHole: true,
            in: &docRot.parts
        )
        XCTAssertNotNil(fitFromRotated)
        XCTAssertEqual(fitFromRotated?.targetHeightMM ?? 0, 80.0, accuracy: 0.2, "Horizontal bolt must span full 80 mm across both blocks + gap")
        let evRot2 = evaluator.evaluate(document: docRot)
        XCTAssertTrue(evRot2[2].isWatertight)
        XCTAssertEqual(evRot2[2].solid.intersecting(evRot2[0].solid).volume, 0.0, accuracy: 0.5, "Horizontal bolt must clear every thread in LeftBlock")
        XCTAssertEqual(evRot2[2].solid.intersecting(evRot2[1].solid).volume, 0.0, accuracy: 0.5, "Horizontal bolt must clear every thread in 90-deg rotated RightBlock")

        // 2. Existing horizontal through-hole -> clicking "Through All" (`extendExistingHoleAcrossAllObjects`) MUST pierce & link both objects!
        let yA = PartNode(
            name: "FrontPlate",
            transform: Transform3D(position: SIMD3<Double>(0, -25, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 20, height: 20))
        )
        let yB = PartNode(
            name: "BackPlate",
            transform: Transform3D(position: SIMD3<Double>(0, 25, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 20, height: 20))
        )
        var docExt = DesignDocument(parts: [yA, yB])
        let singleHole = HoleSpec(
            name: "Front Bore",
            shape: .slot,
            diameter: 6.0,
            secondarySize: 12.0,
            isThrough: true,
            surfacePoint: SIMD3<Double>(0, -10, 0),
            surfaceNormal: SIMD3<Double>(0, -1, 0)
        )
        DocumentOperations.addHole(singleHole, toPartID: yA.id, in: &docExt.parts)
        let evExt0 = evaluator.evaluate(document: docExt)
        let extendedCount = MultiObjectHoleOperations.extendExistingHoleAcrossAllObjects(
            holeID: singleHole.id,
            evaluatedParts: evExt0,
            in: &docExt.parts
        )
        XCTAssertEqual(extendedCount, 2, "Through All on an existing horizontal through-hole must include the source part and pierce BackPlate")
        XCTAssertEqual(docExt.parts[0].holes.count, 1)
        XCTAssertEqual(docExt.parts[1].holes.count, 1)
        XCTAssertNotNil(docExt.parts[0].holes[0].linkGroupID)
        XCTAssertEqual(docExt.parts[0].holes[0].linkGroupID, docExt.parts[1].holes[0].linkGroupID)
        let evExt1 = evaluator.evaluate(document: docExt)
        XCTAssertTrue(evExt1[0].isWatertight)
        XCTAssertTrue(evExt1[1].isWatertight)
        XCTAssertLessThan(evExt1[1].volumeMM3, evExt0[1].volumeMM3 - 400.0, "BackPlate must have the extended horizontal slot cut completely through it")

        // 3. Curved horizontal side faces (two Cylinders lined up along X, hovered off-center on Cylinder 1's curved wall!)
        let cylA = PartNode(
            name: "CylLeft",
            transform: Transform3D(position: SIMD3<Double>(-28, 0, 12)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 24, diameter: 32))
        )
        let cylB = PartNode(
            name: "CylRight",
            transform: Transform3D(position: SIMD3<Double>(28, 0, 12)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 24, diameter: 32))
        )
        let evCyl = evaluator.evaluate(document: DesignDocument(parts: [cylA, cylB]))
        // Simulate hovering slightly off-center (y = 6 mm on R = 16 mm -> ~22 deg tilted radial normal)
        let rawCylHit = evaluator.raycast(
            origin: SIMD3<Double>(-100, 6.0, 12.0),
            direction: SIMD3<Double>(1, 0, 0),
            parts: evCyl
        )!
        XCTAssertGreaterThan(abs(rawCylHit.worldNormal.y), 0.25, "Raw cylinder side hit should be radially tilted")
        let resolvedCyl = MultiObjectHoleOperations.resolveSnappedWorldAxisAndPoint(
            rawWorldPoint: rawCylHit.worldPoint,
            rawWorldNormal: rawCylHit.worldNormal,
            snappedWorldPoint: rawCylHit.worldPoint,
            snappedToCenter: false,
            targetPart: evCyl[0],
            evaluatedParts: evCyl,
            holeDiameter: 6.0,
            throughAllObjects: true,
            freeMove: false
        )
        XCTAssertEqual(resolvedCyl.worldNormal.x, -1.0, accuracy: 1e-6, "Curved horizontal cylinder wall must snap cleanly to horizontal -X axis")
        XCTAssertEqual(resolvedCyl.span?.hits.count, 2, "Snapped horizontal hole must pierce BOTH horizontally lined-up cylinders")

        // 4. Two Hex Prisms lined up along X (their side walls are angled at ±30°!) -> horizontal aim assist pierces both!
        let hexA = PartNode(
            name: "HexLeft",
            transform: Transform3D(position: SIMD3<Double>(-28, 0, 8)),
            content: .primitive(PrimitiveSpec(kind: .hexPrism, height: 16, diameter: 28))
        )
        let hexB = PartNode(
            name: "HexRight",
            transform: Transform3D(position: SIMD3<Double>(28, 0, 8)),
            content: .primitive(PrimitiveSpec(kind: .hexPrism, height: 16, diameter: 28))
        )
        let evHex = evaluator.evaluate(document: DesignDocument(parts: [hexA, hexB]))
        let rawHexHit = evaluator.raycast(
            origin: SIMD3<Double>(-100, 4.0, 8.0),
            direction: SIMD3<Double>(1, 0, 0),
            parts: evHex
        )!
        let resolvedHex = MultiObjectHoleOperations.resolveSnappedWorldAxisAndPoint(
            rawWorldPoint: rawHexHit.worldPoint,
            rawWorldNormal: rawHexHit.worldNormal,
            snappedWorldPoint: rawHexHit.worldPoint,
            snappedToCenter: false,
            targetPart: evHex[0],
            evaluatedParts: evHex,
            holeDiameter: 6.0,
            throughAllObjects: true,
            freeMove: false
        )
        XCTAssertEqual(resolvedHex.worldNormal.x, -1.0, accuracy: 1e-6, "Hex prism side with All Objects must align cleanly along horizontal -X")
        XCTAssertEqual(resolvedHex.span?.hits.count, 2, "Must pierce both horizontally lined-up hex prisms")

        // 5. Cut halves (.slice) lined up horizontally -> punch, sync edit, count, and delete cleanly!
        var docCut = DesignDocument(parts: [
            PartNode(name: "Bar", transform: Transform3D(position: SIMD3<Double>(0, 0, 10)), content: .primitive(PrimitiveSpec(kind: .box, width: 60, depth: 30, height: 20)))
        ])
        let evCut0 = evaluator.evaluate(document: docCut)
        let cutPlane = CutPlaneSpec(worldStart: SIMD3(0, -50, 10), worldEnd: SIMD3(0, 50, 10), depthDirection: SIMD3(0, 0, -1))
        let _ = CutOperations.cutParts(plane: cutPlane, mode: .splitBoth, separationGapMM: 4.0, evaluatedParts: evCut0, in: &docCut.parts)
        let evCut1 = evaluator.evaluate(document: docCut)
        let cutHoleRes = MultiObjectHoleOperations.punchHoleAcrossObjects(
            template: HoleSpec(diameter: 8.0, isThrough: true),
            worldOrigin: SIMD3<Double>(-32, 0, 10),
            worldNormal: SIMD3<Double>(-1, 0, 0),
            primaryPartID: docCut.parts[0].id,
            evaluatedParts: evCut1,
            in: &docCut.parts
        )
        XCTAssertEqual(cutHoleRes?.piercedCount, 2, "Horizontal hole must pierce both Cut halves cleanly")
        XCTAssertEqual(MultiObjectHoleOperations.linkedHoleCount(for: cutHoleRes!.primaryHoleID, in: docCut.parts), 2)
        MultiObjectHoleOperations.removeHoleGroup(holeID: cutHoleRes!.primaryHoleID, deleteAllLinked: true, in: &docCut.parts)
        XCTAssertEqual(docCut.parts[0].holes.count, 0)
        XCTAssertEqual(docCut.parts[1].holes.count, 0)
    }

    func testBoltAndMatchingLockingNutsAreWatertightFlatOnBedAndEngageCleanlyWithZeroCollision() {
        let evaluator = GeometryEvaluator()

        // 1. Plate with a smooth clearance through-hole (12 mm thick, Ø 10 mm) -> Bolt + Nut auto-threads both!
        let plate = PartNode(
            name: "Bracket",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 40, height: 12)),
            holes: [
                HoleSpec(
                    name: "Mount Hole",
                    shape: .circle,
                    diameter: 10.0,
                    isThrough: true,
                    surfacePoint: SIMD3<Double>(0, 0, 6),
                    surfaceNormal: SIMD3<Double>(0, 0, 1),
                    isThreaded: false
                )
            ]
        )
        let evalPlate = evaluator.evaluateTopLevel(part: plate)
        let holePreview = evalPlate.holePreviews[0]

        var opts = BoltBuildOptions.defaults(for: holePreview, hostEvaluatedPart: evalPlate, clearanceMM: 0.2)
        opts.includeNut = true
        opts.headStyle = .hex
        opts.nutStyle = .hex
        opts.shaftLengthMM += opts.recommendedNutExtensionMM
        XCTAssertGreaterThan(opts.shaftLengthMM, 12.0 + opts.nutHeightMM, "Extended shaft must clear host + full nut height")

        let bolt = BoltBuilder.createMatchingPart(
            for: holePreview,
            hostEvaluatedPart: evalPlate,
            options: opts,
            color: .studioBlue,
            spawnXY: SIMD2<Double>(0, 0)
        )
        let evalBolt = evaluator.evaluateTopLevel(part: bolt)
        XCTAssertTrue(evalBolt.isWatertight)
        XCTAssertEqual(evalBolt.boundingBox.min.z, 0.0, accuracy: 0.05, "Bolt must sit head-down flat on Z = 0")

        // Verify BoltBuilder.inspectBoltThread detects the headed bolt's shaft & pitch
        let detected = BoltBuilder.inspectBoltThread(bolt)
        XCTAssertNotNil(detected)
        XCTAssertEqual(detected?.shaftDiameterMM ?? 0, 9.8, accuracy: 0.05)
        XCTAssertEqual(detected?.pitchMM ?? 0, opts.customThreadPitchMM, accuracy: 0.01)

        // 2. Test ALL 4 Nut styles (Hex, Flange, Wing, Round): watertight, flat on Z = 0, exact height & genuine interlocking threads!
        let boltHeadH = opts.headHeightMM
        let pitch = opts.customThreadPitchMM
        // Exact Z center of the bolt's threaded shaft in world space
        let boltInfo = BoltBuilder.inspectHeadedBolt(bolt)!
        let shaftWorldMidZ = boltHeadH + boltInfo.shaftLength * 0.5 - 0.125 // weldOverlap/2

        for style in NutStyle.allCases {
            var styleOpts = opts
            styleOpts.nutStyle = style
            var nut = BoltBuilder.createMatchingNut(
                for: holePreview,
                options: styleOpts,
                color: .coral,
                spawnXY: SIMD2<Double>(40, 0)
            )
            let evalNutBed = evaluator.evaluateTopLevel(part: nut)
            XCTAssertTrue(evalNutBed.isWatertight, "\(style.displayName) nut must be 100% watertight")
            XCTAssertEqual(evalNutBed.boundingBox.min.z, 0.0, accuracy: 0.05, "\(style.displayName) nut must print flat on Z = 0")
            XCTAssertEqual(evalNutBed.boundingBox.size.z, opts.nutHeightMM, accuracy: 0.08, "\(style.displayName) nut height must match")

            // Screw the nut onto the bolt's threaded shaft centered at `shaftWorldMidZ` (in-phase -> 0.0 mm^3 collision!)
            nut.transform.position = SIMD3<Double>(0, 0, shaftWorldMidZ)
            let evalNutOnBolt = evaluator.evaluateTopLevel(part: nut)
            let alignedCollision = evalBolt.solid.intersecting(evalNutOnBolt.solid).volume
            XCTAssertEqual(alignedCollision, 0.0, accuracy: 0.5, "\(style.displayName) nut must thread onto bolt with zero collision")

            // Shift nut axially by half a pitch -> crests MUST physically interlock with bolt crests (proving real threads!)
            nut.transform.position = SIMD3<Double>(0, 0, shaftWorldMidZ + pitch * 0.5)
            let evalNutHalfPitch = evaluator.evaluateTopLevel(part: nut)
            let interlockVol = evalBolt.solid.intersecting(evalNutHalfPitch.solid).volume
            XCTAssertGreaterThan(interlockVol, 10.0, "\(style.displayName) nut threads must physically interlock and resist axial pull-off")
        }

        // 3. Standalone Screwified cylinder -> inspectBoltThread + createMatchingNut works cleanly too!
        let threadedRod = PartNode(
            name: "Rod",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 15)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 30, diameter: 14)),
            thread: ThreadSpec.standard(pitch: 2.5, leftHanded: true)
        )
        let rodThread = BoltBuilder.inspectBoltThread(threadedRod)
        XCTAssertEqual(rodThread?.shaftDiameterMM ?? 0, 14.0, accuracy: 0.01)
        XCTAssertEqual(rodThread?.pitchMM ?? 0, 2.5, accuracy: 0.01)
        XCTAssertEqual(rodThread?.leftHanded, true)

        let rodNut = BoltBuilder.createMatchingNut(
            boltMajorDiameterMM: rodThread!.shaftDiameterMM,
            pitchMM: rodThread!.pitchMM,
            leftHanded: rodThread!.leftHanded,
            clearanceMM: 0.2,
            style: .flange,
            color: .coral,
            spawnXY: SIMD2<Double>(0, 0)
        )
        var alignedRodNut = rodNut
        alignedRodNut.transform.position = SIMD3<Double>(0, 0, 15)
        let evalRod = evaluator.evaluateTopLevel(part: threadedRod)
        let evalRodNut = evaluator.evaluateTopLevel(part: alignedRodNut)
        XCTAssertTrue(evalRodNut.isWatertight)
        XCTAssertEqual(evalRod.solid.intersecting(evalRodNut.solid).volume, 0.0, accuracy: 0.5, "Left-handed flange nut must clear left-handed threaded rod")
    }

    func testAlignDistributeAndMirrorInPlaceAndCopyPreserveWatertightnessAndAsymmetry() {
        let evaluator = GeometryEvaluator()

        // 1. Align & Distribute 3 unequal boxes
        let p1 = PartNode(name: "P1", transform: Transform3D(position: SIMD3(-40, 10, 5)), content: .primitive(PrimitiveSpec(kind: .box, width: 20, depth: 20, height: 10)))
        let p2 = PartNode(name: "P2", transform: Transform3D(position: SIMD3(-5, -25, 10)), content: .primitive(PrimitiveSpec(kind: .box, width: 10, depth: 30, height: 20)))
        let p3 = PartNode(name: "P3", transform: Transform3D(position: SIMD3(50, 35, 15)), content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 10, height: 30)))
        var doc = DesignDocument(parts: [p1, p2, p3])
        let ids: Set<UUID> = [p1.id, p2.id, p3.id]

        let ev0 = evaluator.evaluate(document: doc)
        AlignMirrorOperations.alignParts(partIDs: ids, axis: .y, mode: .center, evaluatedParts: ev0, in: &doc.parts)
        let ev1 = evaluator.evaluate(document: doc)
        XCTAssertEqual(ev1[0].boundingBox.center.y, ev1[1].boundingBox.center.y, accuracy: 0.05)
        XCTAssertEqual(ev1[1].boundingBox.center.y, ev1[2].boundingBox.center.y, accuracy: 0.05)

        AlignMirrorOperations.distributeParts(partIDs: ids, axis: .x, evaluatedParts: ev1, in: &doc.parts)
        let ev2 = evaluator.evaluate(document: doc)
        let gap12 = ev2[1].boundingBox.min.x - ev2[0].boundingBox.max.x
        let gap23 = ev2[2].boundingBox.min.x - ev2[1].boundingBox.max.x
        XCTAssertEqual(gap12, gap23, accuracy: 0.05, "Distribute X must make gaps strictly equal")

        AlignMirrorOperations.alignParts(partIDs: ids, axis: .z, mode: .max, evaluatedParts: ev2, in: &doc.parts)
        let ev3 = evaluator.evaluate(document: doc)
        XCTAssertEqual(ev3[0].boundingBox.max.z, 30.0, accuracy: 0.05)
        XCTAssertEqual(ev3[1].boundingBox.max.z, 30.0, accuracy: 0.05)
        XCTAssertEqual(ev3[2].boundingBox.max.z, 30.0, accuracy: 0.05)

        // 2. Mirror an asymmetric Wedge (high side on -X, low tip on +X): Mirror Copy + Flip in Place + Double-Mirror Unwrap!
        let wedge = PartNode(
            name: "BracketWedge",
            transform: Transform3D(position: SIMD3(0, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .wedge, width: 40, depth: 20, height: 20))
        )
        var docM = DesignDocument(parts: [wedge])
        let evW0 = evaluator.evaluate(document: docM)[0]
        let origHitLeftZ = evW0.solid.raycast(origin: SIMD3(-15, 0, 50), direction: SIMD3(0, 0, -1))!.point.z
        let origHitRightZ = evW0.solid.raycast(origin: SIMD3(15, 0, 50), direction: SIMD3(0, 0, -1))!.point.z
        XCTAssertGreaterThan(origHitLeftZ, origHitRightZ + 10.0, "Original wedge is tall on -X, short on +X")

        // Mirror Copy across X -> twin sits 6 mm beside original on +X with flipped slope (short on left, tall on right!)
        let twin = AlignMirrorOperations.mirrorCopyPart(
            partID: wedge.id,
            axis: .x,
            gapMM: 6.0,
            evaluated: evW0,
            evaluator: evaluator,
            in: &docM.parts
        )
        XCTAssertNotNil(twin)
        XCTAssertEqual(docM.parts.count, 2)
        let evM1 = evaluator.evaluate(document: docM)
        let evTwin = evM1[1]
        XCTAssertTrue(evTwin.isWatertight, "Mirrored twin must be 100% watertight")
        XCTAssertEqual(evTwin.volumeMM3, evW0.volumeMM3, accuracy: 1.0, "Mirrored twin must preserve exact volume")
        XCTAssertEqual(evTwin.boundingBox.min.z, 0.0, accuracy: 0.05, "Mirrored twin must sit flat on Z = 0")
        XCTAssertEqual(evTwin.boundingBox.min.x - evW0.boundingBox.max.x, 6.0, accuracy: 0.1, "Mirrored twin must sit 6 mm beside original")

        let twinMidX = evTwin.boundingBox.center.x
        let twinLeftZ = evTwin.solid.raycast(origin: SIMD3(twinMidX - 15, 0, 50), direction: SIMD3(0, 0, -1))!.point.z
        let twinRightZ = evTwin.solid.raycast(origin: SIMD3(twinMidX + 15, 0, 50), direction: SIMD3(0, 0, -1))!.point.z
        XCTAssertGreaterThan(twinRightZ, twinLeftZ + 10.0, "Mirrored twin must be tall on +X, short on -X")

        // Flip original in place, then flip again -> cleanly unwraps back to original primitive!
        XCTAssertTrue(AlignMirrorOperations.mirrorPartInPlace(partID: wedge.id, axis: .x, evaluated: evW0, evaluator: evaluator, in: &docM.parts))
        let evFlipped = evaluator.evaluate(document: docM)[0]
        XCTAssertTrue(evFlipped.isWatertight)
        XCTAssertEqual(evFlipped.boundingBox.min.z, 0.0, accuracy: 0.05)
        let flipLeftZ = evFlipped.solid.raycast(origin: SIMD3(-15, 0, 50), direction: SIMD3(0, 0, -1))!.point.z
        let flipRightZ = evFlipped.solid.raycast(origin: SIMD3(15, 0, 50), direction: SIMD3(0, 0, -1))!.point.z
        XCTAssertGreaterThan(flipRightZ, flipLeftZ + 10.0, "In-place mirror must flip slope around X")

        XCTAssertTrue(AlignMirrorOperations.mirrorPartInPlace(partID: wedge.id, axis: .x, evaluated: evFlipped, evaluator: evaluator, in: &docM.parts))
        if case .primitive = docM.parts[0].content {
            // Cleanly unwrapped!
        } else {
            XCTFail("Double-mirroring on the same axis should cleanly unwrap back to the base primitive")
        }
    }

    func test3DTextStandaloneAndFaceEmbossEngraveCutThroughAreWatertight() {
        let evaluator = GeometryEvaluator()

        // 1. Standalone 3D text WITH backing plaque (includes inner counter holes: e, 8, 0, D)
        let plaqueNode = PartNode.makeStandaloneText(
            spec: Text3DSpec(text: "ezy3D 80", fontStyle: .boldSans, sizeMM: 14.0, heightMM: 3.5, hasBackingPlate: true, backingThicknessMM: 2.0, backingPaddingMM: 3.0)
        )
        let evPlaque = evaluator.evaluateTopLevel(part: plaqueNode)
        XCTAssertTrue(evPlaque.isWatertight, "Standalone 3D text plaque must be watertight")
        XCTAssertEqual(evPlaque.boundingBox.min.z, 0.0, accuracy: 0.05, "Text plaque must rest flat on Z = 0")
        XCTAssertEqual(evPlaque.boundingBox.size.z, 5.5, accuracy: 0.15, "Total height must equal plate (2.0) + letters (3.5)")
        XCTAssertGreaterThan(evPlaque.volumeMM3, 500.0)

        // 2. Standalone 3D text WITHOUT backing plaque (rounded font)
        let lettersOnly = PartNode.makeStandaloneText(
            spec: Text3DSpec(text: "A8", fontStyle: .rounded, sizeMM: 16.0, heightMM: 4.0, hasBackingPlate: false)
        )
        let evLetters = evaluator.evaluateTopLevel(part: lettersOnly)
        XCTAssertTrue(evLetters.isWatertight, "Floating 3D letters with inner holes (A, 8) must be watertight")
        XCTAssertEqual(evLetters.boundingBox.size.z, 4.0, accuracy: 0.1)

        // 3. Face stamping on a Box: Raised (Emboss), Engraved (Recessed), Cut-Through, and Vertical Side Face!
        let baseBox = PartNode(
            name: "Plate",
            transform: Transform3D(position: SIMD3(0, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 60, depth: 30, height: 10))
        )
        let evBase = evaluator.evaluateTopLevel(part: baseBox)

        var embossBox = baseBox
        embossBox.texts = [TextAttachment(text: "PRO", fontStyle: .boldSans, mode: .emboss, sizeMM: 12, depthMM: 2.0, surfacePoint: SIMD3(0, 0, 5), surfaceNormal: SIMD3(0, 0, 1))]
        let evEmboss = evaluator.evaluateTopLevel(part: embossBox)
        XCTAssertTrue(evEmboss.isWatertight)
        XCTAssertGreaterThan(evEmboss.volumeMM3, evBase.volumeMM3 + 40.0, "Embossed text must add raised solid volume")
        XCTAssertEqual(evEmboss.boundingBox.max.z, 12.0, accuracy: 0.1, "Embossed 2 mm text must rise to Z = 12 mm")

        var engraveBox = baseBox
        engraveBox.texts = [TextAttachment(text: "PRO", fontStyle: .mono, mode: .engrave, sizeMM: 12, depthMM: 2.0, surfacePoint: SIMD3(0, 0, 5), surfaceNormal: SIMD3(0, 0, 1))]
        let evEngrave = evaluator.evaluateTopLevel(part: engraveBox)
        XCTAssertTrue(evEngrave.isWatertight)
        XCTAssertLessThan(evEngrave.volumeMM3, evBase.volumeMM3 - 40.0, "Engraved text must carve recessed volume")
        XCTAssertEqual(evEngrave.boundingBox.max.z, 10.0, accuracy: 0.05)

        var cutBox = baseBox
        cutBox.texts = [TextAttachment(text: "PRO", fontStyle: .boldSans, mode: .cutThrough, sizeMM: 12, depthMM: 2.0, surfacePoint: SIMD3(0, 0, 5), surfaceNormal: SIMD3(0, 0, 1))]
        let evCut = evaluator.evaluateTopLevel(part: cutBox)
        XCTAssertTrue(evCut.isWatertight)
        XCTAssertLessThan(evCut.volumeMM3, evEngrave.volumeMM3 - 200.0, "Cut-through text must remove much more volume than shallow engraving")

        // Vertical front wall stamp (-Y face)
        var sideBox = baseBox
        sideBox.texts = [TextAttachment(text: "HI", fontStyle: .serif, mode: .emboss, sizeMM: 6, depthMM: 1.5, surfacePoint: SIMD3(0, -15, 0), surfaceNormal: SIMD3(0, -1, 0))]
        let evSide = evaluator.evaluateTopLevel(part: sideBox)
        XCTAssertTrue(evSide.isWatertight)
        XCTAssertEqual(evSide.boundingBox.min.y, -16.5, accuracy: 0.15, "Front-face embossed text must protrude 1.5 mm along -Y")
    }

    func testHoneycombPlasticSaverCutsWeightPreservesOuterBorderAndProtectsExistingHoles() {
        let evaluator = GeometryEvaluator()

        // 1. Starter Honeycomb Plate (60 × 44 × 6 mm rounded box)
        let starterPlate = PartNode.makeHoneycombPlate()
        let solidPlate = PartNode(
            name: "SolidRef",
            transform: starterPlate.transform,
            content: starterPlate.content
        )
        let evHCPlate = evaluator.evaluateTopLevel(part: starterPlate)
        let evSolidPlate = evaluator.evaluateTopLevel(part: solidPlate)
        XCTAssertTrue(evHCPlate.isWatertight, "Honeycomb Plate must be 100% watertight")
        XCTAssertEqual(evHCPlate.boundingBox.min.z, 0.0, accuracy: 0.05)
        let starterSavedPct = ((evSolidPlate.volumeMM3 - evHCPlate.volumeMM3) / evSolidPlate.volumeMM3) * 100.0
        XCTAssertGreaterThan(starterSavedPct, 25.0, "Honeycomb Plate must save > 25% plastic (actual: \(starterSavedPct)%)")

        // 2. Box with an existing central screw hole + Honeycomb through-cut:
        //    Must save substantial plastic while keeping BOTH outer border AND protective ring around the hole 100% solid!
        let boxWithHole = PartNode(
            name: "Bracket",
            transform: Transform3D(position: SIMD3(0, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 64, depth: 48, height: 10)),
            holes: [
                HoleSpec(name: "Center Bolt", shape: .circle, diameter: 8.0, isThrough: true, surfacePoint: SIMD3(0, 0, 5), surfaceNormal: SIMD3(0, 0, 1))
            ]
        )
        let evBefore = evaluator.evaluateTopLevel(part: boxWithHole)

        let hcAtt = HoneycombAttachment(
            name: "Plastic Saver",
            surfacePoint: SIMD3(0, 0, 5),
            surfaceNormal: SIMD3(0, 0, 1),
            cellSizeMM: 8.0,
            wallThicknessMM: 1.8,
            outerBorderMM: 3.5,
            isThrough: true,
            rotationDeg: 0.0
        )

        // Verify live hover preview matches real savings!
        let hoverPreview = HoneycombBuilder.buildHoverPreview(attachment: hcAtt, hostPart: evBefore)
        XCTAssertFalse(hoverPreview.mesh.vertices.isEmpty)
        XCTAssertGreaterThan(hoverPreview.estimatedSavingsPercent, 25.0)

        var honeycombedBox = boxWithHole
        honeycombedBox.honeycombs = [hcAtt]
        let evAfter = evaluator.evaluateTopLevel(part: honeycombedBox)
        XCTAssertTrue(evAfter.isWatertight)
        let realSavedPct = ((evBefore.volumeMM3 - evAfter.volumeMM3) / evBefore.volumeMM3) * 100.0
        XCTAssertGreaterThan(realSavedPct, 25.0, "Honeycomb must save > 25% plastic on a 64×48 bracket")
        XCTAssertLessThan(realSavedPct, 75.0, "Must keep solid outer border & honeycomb web walls")

        // Verify outer perimeter border (1.5 mm inside each edge) is 100% SOLID!
        for pt in [SIMD3<Double>(-30.5, 0, 30), SIMD3<Double>(30.5, 0, 30), SIMD3<Double>(0, -22.5, 30), SIMD3<Double>(0, 22.5, 30)] {
            let hit = evAfter.solid.raycast(origin: pt, direction: SIMD3(0, 0, -1))
            XCTAssertNotNil(hit, "Outer border at \(pt) must remain solid")
            XCTAssertEqual(hit?.point.z ?? 0, 10.0, accuracy: 0.05)
        }
        // Verify protective boss ring around the Ø8 mm center hole (radius 4 + 1.5 = 5.5 mm) is 100% SOLID!
        for pt in [SIMD3<Double>(5.5, 0, 30), SIMD3<Double>(-5.5, 0, 30), SIMD3<Double>(0, 5.5, 30), SIMD3<Double>(0, -5.5, 30)] {
            let hit = evAfter.solid.raycast(origin: pt, direction: SIMD3(0, 0, -1))
            XCTAssertNotNil(hit, "Protective ring around existing screw hole at \(pt) must remain solid")
            XCTAssertEqual(hit?.point.z ?? 0, 10.0, accuracy: 0.05)
        }

        // 3. Circular Cylinder + Recessed Honeycomb pocket (bottom must remain solid!)
        var cyl = PartNode(
            name: "Disc",
            transform: Transform3D(position: SIMD3(0, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 10, diameter: 56))
        )
        let evCylBefore = evaluator.evaluateTopLevel(part: cyl)
        cyl.honeycombs = [
            HoneycombAttachment(
                surfacePoint: SIMD3(0, 0, 5),
                surfaceNormal: SIMD3(0, 0, 1),
                cellSizeMM: 8.0,
                wallThicknessMM: 1.8,
                outerBorderMM: 4.0,
                isThrough: false,
                depthMM: 4.0,
                rotationDeg: 30.0
            )
        ]
        let evCylAfter = evaluator.evaluateTopLevel(part: cyl)
        XCTAssertTrue(evCylAfter.isWatertight, "Recessed honeycomb on circular cylinder must be watertight")
        XCTAssertLessThan(evCylAfter.volumeMM3, evCylBefore.volumeMM3 - 1500.0, "Recessed honeycomb must remove material")
        // Ray straight up from underneath at (0, 0) must still hit solid bottom at Z = 0!
        let botHit = evCylAfter.solid.raycast(origin: SIMD3(0, 0, -20), direction: SIMD3(0, 0, 1))
        XCTAssertNotNil(botHit, "Recessed honeycomb must preserve solid floor at Z = 0")
        XCTAssertEqual(botHit?.point.z ?? -1, 0.0, accuracy: 0.05)
    }

    // MARK: - ezy3D v1.0 Pillar Tests (Project IO, STL Import, Shell/Bevel, Overhang Printability)

    func testProjectFileSaveAndLoadRoundTripPreservesAllEditableFeatures() throws {
        let evaluator = GeometryEvaluator()

        var enclosure = PartNode(
            name: "Sensor Box",
            color: .studioBlue,
            transform: Transform3D(position: SIMD3(0, 0, 12)),
            content: .primitive(PrimitiveSpec(kind: .roundedBox, width: 50, depth: 36, height: 24, cornerRadius: 4.0)),
            holes: [
                HoleSpec(
                    name: "Cable Port",
                    shape: .circle,
                    diameter: 8.0,
                    isThrough: true,
                    surfacePoint: SIMD3(0, -18, 0),
                    surfaceNormal: SIMD3(0, -1, 0),
                    isThreaded: true
                )
            ],
            texts: [
                TextAttachment(
                    text: "v1.0",
                    fontStyle: .boldSans,
                    mode: .emboss,
                    sizeMM: 8.0,
                    depthMM: 1.2,
                    surfacePoint: SIMD3(0, 18, 0),
                    surfaceNormal: SIMD3(0, 1, 0)
                )
            ],
            shell: ShellSpec(wallThicknessMM: 2.4, floorThicknessMM: 2.4, openFace: .top),
            bevel: EdgeBevelSpec(sizeMM: 1.2, applyTop: false, applyBottom: true)
        )
        enclosure.honeycombs = [
            HoneycombAttachment(
                name: "Vent",
                surfacePoint: SIMD3(0, 0, -12),
                surfaceNormal: SIMD3(0, 0, -1),
                cellSizeMM: 7.0,
                wallThicknessMM: 1.8,
                outerBorderMM: 4.0,
                isThrough: false,
                depthMM: 1.0
            )
        ]

        let doc = DesignDocument(name: "Sensor Project", parts: [enclosure])
        let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("ezy3d-roundtrip-\(UUID().uuidString).ezy3d")
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        // In-memory JSON envelope round-trip preserves exact document including name
        let rawBytes = try ProjectFileIO.encode(document: doc)
        let decodedDirect = try ProjectFileIO.decode(from: rawBytes)
        XCTAssertEqual(decodedDirect, doc, "JSON envelope round-trip must preserve every field losslessly")

        // Disk save/load round-trip syncs document name to the file's basename and preserves all geometry & modifiers
        try ProjectFileIO.save(document: doc, to: tmpURL)
        let loaded = try ProjectFileIO.load(from: tmpURL)

        XCTAssertEqual(loaded.name, tmpURL.deletingPathExtension().lastPathComponent)
        XCTAssertEqual(loaded.printBed, doc.printBed)
        XCTAssertEqual(loaded.parts, doc.parts, "Reloaded .ezy3d project must preserve every editable feature losslessly")
        XCTAssertEqual(loaded.parts[0].shell, enclosure.shell)
        XCTAssertEqual(loaded.parts[0].bevel, enclosure.bevel)
        XCTAssertEqual(loaded.parts[0].holes.count, 1)
        XCTAssertEqual(loaded.parts[0].texts.count, 1)
        XCTAssertEqual(loaded.parts[0].honeycombs.count, 1)

        let evOrig = evaluator.evaluate(document: doc)
        let evLoad = evaluator.evaluate(document: loaded)
        XCTAssertTrue(evOrig[0].isWatertight)
        XCTAssertTrue(evLoad[0].isWatertight)
        XCTAssertEqual(evOrig[0].volumeMM3, evLoad[0].volumeMM3, accuracy: 0.01)
    }

    func testBinaryAndASCIISTLImportWeldsCentersGroundsAndSupportsRemixOperations() throws {
        let evaluator = GeometryEvaluator()

        // 1. Export a watertight 30x20x12 box to Binary STL and re-import via STLImporter
        let srcBox = PartNode(
            name: "SourceBlock",
            transform: Transform3D(position: SIMD3(42, -19, 25)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 20, height: 12))
        )
        let evSrc = evaluator.evaluateTopLevel(part: srcBox)
        let binURL = FileManager.default.temporaryDirectory.appendingPathComponent("ezy3d-test-\(UUID().uuidString).stl")
        defer { try? FileManager.default.removeItem(at: binURL) }
        try STLExporter.writeBinary(parts: [evSrc], to: binURL)

        let binImport = try STLImporter.importFile(at: binURL, color: .coral)
        XCTAssertTrue(binImport.isWatertight, "Imported binary STL must weld vertices cleanly into a watertight solid")
        XCTAssertEqual(binImport.boundingBoxSize.x, 30.0, accuracy: 0.05)
        XCTAssertEqual(binImport.boundingBoxSize.y, 20.0, accuracy: 0.05)
        XCTAssertEqual(binImport.boundingBoxSize.z, 12.0, accuracy: 0.05)

        let evBin = evaluator.evaluateTopLevel(part: binImport.part)
        XCTAssertTrue(evBin.isWatertight)
        XCTAssertEqual(evBin.boundingBox.min.z, 0.0, accuracy: 0.05, "Imported STL must sit grounded at Z = 0")
        XCTAssertEqual(evBin.boundingBox.center.x, 0.0, accuracy: 0.05)
        XCTAssertEqual(evBin.boundingBox.center.y, 0.0, accuracy: 0.05)
        XCTAssertEqual(evBin.volumeMM3, 7200.0, accuracy: 1.0)

        // 2. Hand-built ASCII STL box shifted far off-origin (20 x 20 x 10 at X=[50,70], Y=[-30,-10], Z=[15,25])
        func tri(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ c: (Double, Double, Double)) -> String {
            """
              facet normal 0 0 0
                outer loop
                  vertex \(a.0) \(a.1) \(a.2)
                  vertex \(b.0) \(b.1) \(b.2)
                  vertex \(c.0) \(c.1) \(c.2)
                endloop
              endfacet
            """
        }
        let x0 = 50.0, x1 = 70.0, y0 = -30.0, y1 = -10.0, z0 = 15.0, z1 = 25.0
        let asciiSTL = """
        solid TestCube
        \(tri((x0, y0, z0), (x0, y1, z0), (x1, y1, z0)))
        \(tri((x0, y0, z0), (x1, y1, z0), (x1, y0, z0)))
        \(tri((x0, y0, z1), (x1, y0, z1), (x1, y1, z1)))
        \(tri((x0, y0, z1), (x1, y1, z1), (x0, y1, z1)))
        \(tri((x0, y0, z0), (x1, y0, z0), (x1, y0, z1)))
        \(tri((x0, y0, z0), (x1, y0, z1), (x0, y0, z1)))
        \(tri((x0, y1, z0), (x0, y1, z1), (x1, y1, z1)))
        \(tri((x0, y1, z0), (x1, y1, z1), (x1, y1, z0)))
        \(tri((x0, y0, z0), (x0, y0, z1), (x0, y1, z1)))
        \(tri((x0, y0, z0), (x0, y1, z1), (x0, y1, z0)))
        \(tri((x1, y0, z0), (x1, y1, z0), (x1, y1, z1)))
        \(tri((x1, y0, z0), (x1, y1, z1), (x1, y0, z1)))
        endsolid TestCube
        """
        let asciiImport = try STLImporter.importData(Data(asciiSTL.utf8), fileName: "TestCube.stl", color: .sageGreen)
        XCTAssertTrue(asciiImport.isWatertight, "Imported ASCII STL must be watertight")
        let evAscii = evaluator.evaluateTopLevel(part: asciiImport.part)
        XCTAssertEqual(evAscii.boundingBox.min.z, 0.0, accuracy: 0.05)
        XCTAssertEqual(evAscii.volumeMM3, 4000.0, accuracy: 1.0)

        // 3. Remix the imported binary STL: punch an editable Ø6 through-hole + hollow shell -> stays 100% watertight!
        var remixed = binImport.part
        remixed.shell = ShellSpec(wallThicknessMM: 2.0, floorThicknessMM: 2.0, openFace: .top)
        remixed.holes = [
            HoleSpec(
                name: "Remix Hole",
                shape: .circle,
                diameter: 6.0,
                isThrough: true,
                surfacePoint: SIMD3(0, -10, 0),
                surfaceNormal: SIMD3(0, -1, 0)
            )
        ]
        let evRemixed = evaluator.evaluateTopLevel(part: remixed)
        XCTAssertTrue(evRemixed.isWatertight, "Remixed imported STL with shell + hole must be 100% watertight")
        XCTAssertLessThan(evRemixed.volumeMM3, evBin.volumeMM3 * 0.55, "Hollowed + drilled STL must remove interior volume")
    }

    func testHollowShellEdgeBevelAndPrintabilityOverhangAnalysis() {
        let evaluator = GeometryEvaluator()

        // 1. Hollow / Shell Box (40 x 30 x 24 mm, 2.4 mm walls & floor, Open Top)
        var box = PartNode(
            name: "Enclosure",
            transform: Transform3D(position: SIMD3(0, 0, 12)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 30, height: 24)),
            shell: ShellSpec(wallThicknessMM: 2.4, floorThicknessMM: 2.4, openFace: .top)
        )
        let evShelledBox = evaluator.evaluateTopLevel(part: box)
        XCTAssertTrue(evShelledBox.isWatertight, "Shelled box must be 100% watertight")
        // Exact analytical volume = 40*30*24 - (40-4.8)*(30-4.8)*(24-2.4) = 28800 - 35.2*25.2*21.6 = 9639.936 mm³
        XCTAssertEqual(evShelledBox.volumeMM3, 9639.9, accuracy: 120.0, "Shelled box volume must match exact wall/floor thickness")

        // Ray straight down center (0,0) must pass through open top and hit solid floor at Z = 2.4 mm!
        let floorHit = evShelledBox.solid.raycast(origin: SIMD3(0, 0, 50), direction: SIMD3(0, 0, -1))
        XCTAssertNotNil(floorHit)
        XCTAssertEqual(floorHit?.point.z ?? -1, 2.4, accuracy: 0.08, "Open-top shell must have exact 2.4 mm floor")

        // Ray straight down outer wall at X = 19 mm must hit top rim at Z = 24 mm!
        let rimHit = evShelledBox.solid.raycast(origin: SIMD3(19, 0, 50), direction: SIMD3(0, 0, -1))
        XCTAssertNotNil(rimHit)
        XCTAssertEqual(rimHit?.point.z ?? -1, 24.0, accuracy: 0.08, "Outer 2.4 mm rim wall must reach full 24 mm height")

        // Open Front + Closed Hollow + Shelled Cylinder must all be watertight!
        box.shell = ShellSpec(wallThicknessMM: 2.0, floorThicknessMM: 2.0, openFace: .front)
        XCTAssertTrue(evaluator.evaluateTopLevel(part: box).isWatertight)
        box.shell = ShellSpec(wallThicknessMM: 2.0, floorThicknessMM: 2.0, openFace: .closed)
        let evClosed = evaluator.evaluateTopLevel(part: box)
        XCTAssertTrue(evClosed.isWatertight)
        XCTAssertLessThan(evClosed.volumeMM3, 28800.0 * 0.5)

        let cup = PartNode(
            name: "Cup",
            transform: Transform3D(position: SIMD3(0, 0, 14)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 28, diameter: 36)),
            shell: ShellSpec(wallThicknessMM: 2.4, floorThicknessMM: 2.4, openFace: .top)
        )
        let evCup = evaluator.evaluateTopLevel(part: cup)
        XCTAssertTrue(evCup.isWatertight, "Shelled cylinder cup must be 100% watertight")
        let cupFloorHit = evCup.solid.raycast(origin: SIMD3(0, 0, 50), direction: SIMD3(0, 0, -1))
        XCTAssertEqual(cupFloorHit?.point.z ?? -1, 2.4, accuracy: 0.08)

        // 2. 45° Edge Chamfer / Bevel (Convex Box + Cylinder + Concave L-Bracket)
        let plainBox = PartNode(
            name: "BevelBox",
            transform: Transform3D(position: SIMD3(0, 0, 8)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 30, height: 16))
        )
        var beveledBox = plainBox
        beveledBox.bevel = EdgeBevelSpec(sizeMM: 2.0, applyTop: true, applyBottom: true)
        let evPlain = evaluator.evaluateTopLevel(part: plainBox)
        let evBeveled = evaluator.evaluateTopLevel(part: beveledBox)
        XCTAssertTrue(evBeveled.isWatertight, "45° beveled box must be 100% watertight")
        XCTAssertLessThan(evBeveled.volumeMM3, evPlain.volumeMM3 - 200.0, "Top & bottom 2 mm chamfers must trim edge volume")
        XCTAssertEqual(evBeveled.boundingBox.size.z, 16.0, accuracy: 0.05, "Bevel must preserve exact overall height")

        // Concave L-bracket beveled cleanly (tests stepped concave fallback path!)
        let armA = PartNode(
            name: "ArmA",
            transform: Transform3D(position: SIMD3(0, 0, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 12, height: 12))
        )
        let armB = PartNode(
            name: "ArmB",
            transform: Transform3D(position: SIMD3(-14, 14, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 12, depth: 24, height: 12))
        )
        let lBracket = PartNode(
            name: "LBracket",
            content: .boolean(op: .union, children: [armA, armB]),
            bevel: EdgeBevelSpec(sizeMM: 1.5, applyTop: true, applyBottom: true)
        )
        let evL = evaluator.evaluateTopLevel(part: lBracket)
        XCTAssertTrue(evL.isWatertight, "Concave L-bracket with 45° bevel must stay 100% watertight")

        // 3. Live Overhang & Printability Analyzer
        let bed = DesignDocument().printBed
        let flatReport = PrintabilityAnalyzer.analyze(parts: [evPlain], bed: bed, overhangThresholdDeg: 45.0)
        XCTAssertFalse(flatReport.needsSupports, "Flat box on Z=0 bed must be 100% support-free")
        XCTAssertEqual(flatReport.overhangPercent, 0.0, accuracy: 0.01)
        XCTAssertEqual(flatReport.floatingPartCount, 0)
        XCTAssertTrue(flatReport.fitsOnBed)
        XCTAssertGreaterThan(flatReport.estimatedPLAGrams, 1.0)

        // Floating box raised to Z = 15 mm has huge 90° downward overhang face -> must flag supports + floating!
        let floatingBox = PartNode(
            name: "Floating",
            transform: Transform3D(position: SIMD3(0, 0, 23)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 30, height: 16))
        )
        let evFloat = evaluator.evaluateTopLevel(part: floatingBox)
        let floatReport = PrintabilityAnalyzer.analyze(parts: [evFloat], bed: bed, overhangThresholdDeg: 45.0)
        XCTAssertTrue(floatReport.needsSupports, "Floating box bottom face must trigger overhang warning")
        XCTAssertGreaterThan(floatReport.overhangPercent, 10.0)
        XCTAssertEqual(floatReport.floatingPartCount, 1)

        // Upside-down Cone (slope ~53° overhang from vertical) triggers supports at 45°, safe at 60°!
        let upsideDownCone = PartNode(
            name: "InvertedCone",
            transform: Transform3D(position: SIMD3(0, 0, 10), rotationDeg: SIMD3(180, 0, 0)),
            content: .primitive(PrimitiveSpec(kind: .cone, height: 20, diameter: 54))
        )
        let evInvCone = evaluator.evaluateTopLevel(part: upsideDownCone)
        let report45 = PrintabilityAnalyzer.analyze(parts: [evInvCone], bed: bed, overhangThresholdDeg: 45.0)
        let report65 = PrintabilityAnalyzer.analyze(parts: [evInvCone], bed: bed, overhangThresholdDeg: 65.0)
        XCTAssertTrue(report45.needsSupports, "Inverted wide cone must exceed 45° overhang limit")
        XCTAssertGreaterThan(report45.overhangPercent, report65.overhangPercent, "Higher threshold must reduce flagged overhang %")
    }

    func testControlHoleResizeHandlesResizeCircleSquareSlotHexAndBlindDepthAccurately() {
        let evaluator = GeometryEvaluator()

        // 1. Round Blind Hole on top face (Ø 8 mm, Depth 6 mm) -> 4 diameter dots + 1 blind depth dot!
        let roundHole = HoleSpec(
            name: "Round Blind",
            shape: .circle,
            diameter: 8.0,
            isThrough: false,
            depth: 6.0,
            counterboreEnabled: true,
            counterboreDiameter: 11.0,
            surfacePoint: SIMD3(0, 0, 10),
            surfaceNormal: SIMD3(0, 0, 1)
        )
        let block = PartNode(
            name: "TestBlock",
            transform: Transform3D(position: SIMD3(0, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 40, height: 20)),
            holes: [roundHole]
        )
        let evRound = evaluator.evaluateTopLevel(part: block)
        let roundHandles = HoleResizeHandleBuilder.handles(for: evRound.holePreviews[0])
        XCTAssertEqual(roundHandles.filter { $0.kind == .diameter }.count, 4)
        XCTAssertEqual(roundHandles.filter { $0.kind == .depth }.count, 1)

        let diaHandle = roundHandles.first { $0.kind == .diameter }!
        XCTAssertEqual(diaHandle.initialRadiusMM, 4.0, accuracy: 1e-4)
        // Drag outward by +2.0 mm -> Ø grows symmetrically from 8.0 mm to 12.0 mm (and counterbore expands safely!)
        let resizedRound = HoleResizeHandleBuilder.resizedHole(from: roundHole, handle: diaHandle, deltaMM: 2.0, snapStepMM: 0.5)
        XCTAssertEqual(resizedRound.hole.diameter, 12.0, accuracy: 1e-4)
        XCTAssertGreaterThan(resizedRound.hole.counterboreDiameter, 12.5)

        // Drag blind depth handle inward by +3.0 mm -> depth grows from 6.0 mm to 9.0 mm
        let depthHandle = roundHandles.first { $0.kind == .depth }!
        XCTAssertEqual(depthHandle.worldPosition.z, 14.0, accuracy: 0.05, "Blind depth dot must sit at Z = 20 - 6 = 14 mm")
        XCTAssertEqual(depthHandle.worldDragAxis.z, -1.0, accuracy: 1e-4)
        let resizedDepth = HoleResizeHandleBuilder.resizedHole(from: roundHole, handle: depthHandle, deltaMM: 3.0, snapStepMM: 0.5)
        XCTAssertEqual(resizedDepth.hole.depth, 9.0, accuracy: 1e-4)

        // 2. Square Through-Hole (Width 8 mm, Length 12 mm) -> 2 width + 2 length + 4 uniform corner dots (no depth dot)
        let sqHole = HoleSpec(
            name: "Square",
            shape: .square,
            diameter: 8.0,
            secondarySize: 12.0,
            isThrough: true,
            surfacePoint: SIMD3(0, 0, 10),
            surfaceNormal: SIMD3(0, 0, 1)
        )
        let sqBlock = PartNode(
            name: "SqBlock",
            transform: Transform3D(position: SIMD3(0, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 40, height: 20)),
            holes: [sqHole]
        )
        let sqHandles = HoleResizeHandleBuilder.handles(for: evaluator.evaluateTopLevel(part: sqBlock).holePreviews[0])
        XCTAssertEqual(sqHandles.count, 8, "Square through-hole must expose 4 edge + 4 corner resize dots")
        let sqWidthH = sqHandles.first { $0.kind == .width }!
        let sqLenH = sqHandles.first { $0.kind == .length }!
        let sqCornerH = sqHandles.first { $0.kind == .uniformScale }!
        XCTAssertEqual(HoleResizeHandleBuilder.resizedHole(from: sqHole, handle: sqWidthH, deltaMM: 1.5, snapStepMM: 0.5).hole.diameter, 11.0, accuracy: 1e-4)
        XCTAssertEqual(HoleResizeHandleBuilder.resizedHole(from: sqHole, handle: sqLenH, deltaMM: 2.0, snapStepMM: 0.5).hole.secondarySize, 16.0, accuracy: 1e-4)
        let sqScaled = HoleResizeHandleBuilder.resizedHole(from: sqHole, handle: sqCornerH, deltaMM: sqCornerH.initialRadiusMM * 0.5, snapStepMM: 0.5).hole
        XCTAssertEqual(sqScaled.diameter, 12.0, accuracy: 1e-4)
        XCTAssertEqual(sqScaled.secondarySize, 18.0, accuracy: 1e-4)

        // 3. Rotated Slot Hole on horizontal side face (-X) -> Length dot along rotated slot axis, Width dot perpendicular!
        let slotHole = HoleSpec(
            name: "Side Slot",
            shape: .slot,
            diameter: 6.0,
            secondarySize: 16.0,
            isThrough: true,
            surfacePoint: SIMD3(-20, 0, 0),
            surfaceNormal: SIMD3(-1, 0, 0),
            rotationDeg: 90.0
        )
        let slotBlock = PartNode(
            name: "SlotBlock",
            transform: Transform3D(position: SIMD3(0, 0, 15)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 40, height: 30)),
            holes: [slotHole]
        )
        let slotHandles = HoleResizeHandleBuilder.handles(for: evaluator.evaluateTopLevel(part: slotBlock).holePreviews[0])
        XCTAssertEqual(slotHandles.count, 4)
        let slotLenH = slotHandles.first { $0.kind == .length }!
        let slotWidH = slotHandles.first { $0.kind == .width }!
        XCTAssertEqual(slotLenH.initialRadiusMM, 8.0, accuracy: 1e-4)
        XCTAssertEqual(slotWidH.initialRadiusMM, 3.0, accuracy: 1e-4)
        XCTAssertEqual(slotLenH.worldPosition.x, -20.0, accuracy: 0.05, "Side-face slot handles must sit flush on the X = -20 side wall")
        XCTAssertEqual(HoleResizeHandleBuilder.resizedHole(from: slotHole, handle: slotLenH, deltaMM: 2.0, snapStepMM: 0.5).hole.secondarySize, 20.0, accuracy: 1e-4)
        XCTAssertEqual(HoleResizeHandleBuilder.resizedHole(from: slotHole, handle: slotWidH, deltaMM: 1.0, snapStepMM: 0.5).hole.diameter, 8.0, accuracy: 1e-4)

        // 4. Hex Hole -> dragging corner handle scales across-flats cleanly by ratio without cursor drift!
        let hexHole = HoleSpec(
            name: "Hex Nut Trap",
            shape: .hex,
            diameter: 10.0,
            isThrough: true,
            surfacePoint: SIMD3(0, 0, 10),
            surfaceNormal: SIMD3(0, 0, 1)
        )
        let hexBlock = PartNode(
            name: "HexBlock",
            transform: Transform3D(position: SIMD3(0, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 40, height: 20)),
            holes: [hexHole]
        )
        let hexHandles = HoleResizeHandleBuilder.handles(for: evaluator.evaluateTopLevel(part: hexBlock).holePreviews[0])
        XCTAssertEqual(hexHandles.count, 4)
        let hexCornerH = hexHandles.first { $0.id.hasSuffix("hex_px") }!
        XCTAssertEqual(hexCornerH.initialRadiusMM, 10.0 / sqrt(3.0), accuracy: 1e-4)
        let hexDoubled = HoleResizeHandleBuilder.resizedHole(from: hexHole, handle: hexCornerH, deltaMM: hexCornerH.initialRadiusMM, snapStepMM: 0.5).hole
        XCTAssertEqual(hexDoubled.diameter, 20.0, accuracy: 1e-4)
    }

    // MARK: - ezy3D v1.0.1 Feature Tests (Matching Lid, Patterns, SVG Import, Measure, Maker Presets & Auto-Pack)

    func testMatchingLidForShelledBoxAndCylinderIsWatertightFlatOnBedAndFitsWithZeroCollision() {
        let evaluator = GeometryEvaluator()

        // 1. Shelled Rounded Box enclosure (48 x 36 x 24 mm, 2.4 mm walls, Open Top)
        let box = PartNode(
            name: "Case",
            transform: Transform3D(position: SIMD3(0, 0, 12)),
            content: .primitive(PrimitiveSpec(kind: .roundedBox, width: 48, depth: 36, height: 24, cornerRadius: 4.0)),
            shell: ShellSpec(wallThicknessMM: 2.4, floorThicknessMM: 2.4, openFace: .top)
        )
        let evBox = evaluator.evaluateTopLevel(part: box)
        XCTAssertTrue(evBox.isWatertight)

        let lidOpt = ShellBevelOperations.createMatchingLid(
            for: evBox,
            lidThicknessMM: 2.4,
            lipDepthMM: 3.5,
            clearanceMM: 0.25
        )
        XCTAssertNotNil(lidOpt, "Must generate a matching lid for an open-top shelled box")
        let lid = lidOpt!
        let evLid = evaluator.evaluateTopLevel(part: lid)
        XCTAssertTrue(evLid.isWatertight, "Matching lid must be 100% watertight")
        XCTAssertEqual(evLid.boundingBox.min.z, 0.0, accuracy: 0.05, "Lid must print upside-down flat on Z = 0")
        XCTAssertEqual(evLid.boundingBox.size.x, 48.0, accuracy: 0.12)
        XCTAssertEqual(evLid.boundingBox.size.y, 36.0, accuracy: 0.12)
        XCTAssertEqual(evLid.boundingBox.size.z, 5.9, accuracy: 0.12, "Total height = 2.4 mm cap + 3.5 mm inner lip")

        // Flip the lid 180° around X and seat it flush onto the box top rim (Z = 24 mm) -> ZERO collision with enclosure walls!
        var seatedLid = lid
        // Lid local center has cap at [-2.95, -0.55] and lip at [-0.55, +2.95].
        // Flipping 180° puts cap top at +2.95, cap bottom (resting on Z = 24.05) at +0.55, and lip extending down to -2.95 (Z = 20.55) inside the cavity!
        seatedLid.transform = Transform3D(
            position: SIMD3(0, 0, 24.0 + 0.05 + (evLid.boundingBox.size.z * 0.5 - 2.4)),
            rotationDeg: SIMD3(180, 0, 0)
        )
        let evSeated = evaluator.evaluateTopLevel(part: seatedLid)
        let overlapVol = evSeated.solid.intersecting(evBox.solid).volume
        XCTAssertEqual(overlapVol, 0.0, accuracy: 0.05, "Flipped matching lid lip must fit inside hollow enclosure with 0.0 mm³ collision!")

        // 2. Shelled Cylinder canister (Ø 40 x 28 mm) -> matching circular lid must be watertight & zero collision!
        let jar = PartNode(
            name: "Jar",
            transform: Transform3D(position: SIMD3(0, 0, 14)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 28, diameter: 40)),
            shell: ShellSpec(wallThicknessMM: 2.4, floorThicknessMM: 2.4, openFace: .top)
        )
        let evJar = evaluator.evaluateTopLevel(part: jar)
        let jarLid = ShellBevelOperations.createMatchingLid(for: evJar, lidThicknessMM: 2.4, lipDepthMM: 3.5, clearanceMM: 0.25)
        XCTAssertNotNil(jarLid)
        let evJarLid = evaluator.evaluateTopLevel(part: jarLid!)
        XCTAssertTrue(evJarLid.isWatertight)
        XCTAssertEqual(evJarLid.boundingBox.min.z, 0.0, accuracy: 0.05)
        XCTAssertEqual(evJarLid.boundingBox.size.x, 40.0, accuracy: 0.15)
    }

    func testLinearAndCircularPatternsForShapesAndHolesPreserveWatertightnessAndExactPositions() {
        let evaluator = GeometryEvaluator()

        // 1. Linear 2x3 Part Pattern
        let peg = PartNode(
            name: "Peg",
            transform: Transform3D(position: SIMD3(0, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 10, diameter: 8))
        )
        var gridParts = [peg]
        let gridCreated = PatternOperations.createLinearPartPattern(
            partID: peg.id, countX: 3, countY: 2, spacingXMM: 15.0, spacingYMM: 12.0, in: &gridParts
        )
        XCTAssertEqual(gridCreated.count, 5)
        XCTAssertEqual(gridParts.count, 6)
        XCTAssertEqual(gridParts.last!.transform.position.x, 30.0, accuracy: 1e-4)
        XCTAssertEqual(gridParts.last!.transform.position.y, 12.0, accuracy: 1e-4)

        // 2. Circular 6-Part Ring Pattern
        let clip = PartNode(
            name: "Clip",
            transform: Transform3D(position: SIMD3(20, 0, 4)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 6, depth: 4, height: 8))
        )
        var ringParts = [clip]
        let ringCreated = PatternOperations.createCircularPartPattern(
            partID: clip.id, count: 6, radiusMM: 20.0, rotateCopies: true, in: &ringParts
        )
        XCTAssertEqual(ringCreated.count, 5)
        XCTAssertEqual(ringParts.count, 6)
        // Copy index 3 (180 deg) must sit at (-20, 0)
        XCTAssertEqual(ringParts[3].transform.position.x, -20.0, accuracy: 0.05)
        XCTAssertEqual(ringParts[3].transform.position.y, 0.0, accuracy: 0.05)

        // 3. Circular 6-Hole Bolt Circle on a Cylinder Flange (Ø 48 mm, R = 16 mm PCD)
        let mountHole = HoleSpec(
            name: "Bolt",
            shape: .circle,
            diameter: 4.2,
            isThrough: true,
            surfacePoint: SIMD3(0, 0, 4),
            surfaceNormal: SIMD3(0, 0, 1)
        )
        let flange = PartNode(
            name: "Flange",
            transform: Transform3D(position: SIMD3(0, 0, 4)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 8, diameter: 48)),
            holes: [mountHole]
        )
        var flangeParts = [flange]
        let circleHoles = PatternOperations.createCircularHolePattern(
            holeID: mountHole.id, count: 6, radiusMM: 16.0, in: &flangeParts
        )
        XCTAssertEqual(circleHoles.count, 5)
        XCTAssertEqual(flangeParts[0].holes.count, 6)
        let evFlange = evaluator.evaluateTopLevel(part: flangeParts[0])
        XCTAssertTrue(evFlange.isWatertight, "6-hole circular bolt circle flange must be 100% watertight")
        // Verify all 6 holes sit at exact radius 16.0 mm from center
        for h in flangeParts[0].holes {
            XCTAssertEqual(hypot(h.surfacePoint.x, h.surfacePoint.y), 16.0, accuracy: 0.01)
        }

        // 4. Linear 2x2 Hole Grid on a Plate
        let cornerHole = HoleSpec(
            name: "Mount",
            shape: .circle,
            diameter: 3.2,
            isThrough: true,
            surfacePoint: SIMD3(0, 0, 3),
            surfaceNormal: SIMD3(0, 0, 1)
        )
        var plateParts = [
            PartNode(
                name: "Plate",
                transform: Transform3D(position: SIMD3(0, 0, 3)),
                content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 40, height: 6)),
                holes: [cornerHole]
            )
        ]
        let gridHoles = PatternOperations.createLinearHolePattern(
            holeID: cornerHole.id, countU: 2, countV: 2, spacingUMM: 24.0, spacingVMM: 20.0, in: &plateParts
        )
        XCTAssertEqual(gridHoles.count, 3)
        XCTAssertEqual(plateParts[0].holes.count, 4)
        XCTAssertTrue(evaluator.evaluateTopLevel(part: plateParts[0]).isWatertight)
    }

    func testSVGImportExtrudesPathsAndCutoutsWithBackingPlateWatertightAndRoundTrips() throws {
        let evaluator = GeometryEvaluator()

        // SVG with a rounded outer square path + centered circular cutout (tests EvenOdd hole preservation!)
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
          <g transform="translate(10, 10)">
            <path d="M 0 0 L 80 0 L 80 80 L 0 80 Z" />
            <circle cx="40" cy="40" r="18" />
          </g>
        </svg>
        """
        let imported = try SVGImporter.importData(
            Data(svg.utf8),
            fileName: "BadgeLogo.svg",
            targetSizeMM: 40.0,
            heightMM: 4.0,
            color: .studioBlue
        )
        XCTAssertEqual(imported.contourCount, 2)
        let evLogo = evaluator.evaluateTopLevel(part: imported.part)
        XCTAssertTrue(evLogo.isWatertight, "Extruded SVG logo with inner hole must be 100% watertight")
        XCTAssertEqual(evLogo.boundingBox.min.z, 0.0, accuracy: 0.05)
        XCTAssertEqual(evLogo.boundingBox.size.x, 40.0, accuracy: 0.1)
        XCTAssertEqual(evLogo.boundingBox.size.z, 4.0, accuracy: 0.05)

        // Ray straight down center (0, 0) must pass cleanly through the Even-Odd inner circle cutout!
        XCTAssertNil(
            evLogo.solid.raycast(origin: SIMD3(0, 0, 20), direction: SIMD3(0, 0, -1)),
            "Even-Odd SVG cutout center must be open"
        )
        // Ray on outer border (16, 0) must hit solid logo at Z = 4.0 mm!
        let rimHit = evLogo.solid.raycast(origin: SIMD3(16, 0, 20), direction: SIMD3(0, 0, -1))
        XCTAssertNotNil(rimHit)
        XCTAssertEqual(rimHit?.point.z ?? 0, 4.0, accuracy: 0.05)

        // Enable Keychain Backing Plate -> solid floor appears at center and round-trips through .ezy3d JSON!
        var withPlate = imported.part
        if case .svg3D(var spec) = withPlate.content {
            spec.hasBackingPlate = true
            spec.backingThicknessMM = 2.0
            withPlate.content = .svg3D(spec)
            withPlate.transform.position.z = spec.totalHeightMM * 0.5
        }
        let evPlate = evaluator.evaluateTopLevel(part: withPlate)
        XCTAssertTrue(evPlate.isWatertight)
        let centerPlateHit = evPlate.solid.raycast(origin: SIMD3(0, 0, 20), direction: SIMD3(0, 0, -1))
        XCTAssertNotNil(centerPlateHit, "Backing plate must provide solid floor beneath SVG cutout")
        XCTAssertEqual(centerPlateHit?.point.z ?? 0, 2.0, accuracy: 0.15)

        let doc = DesignDocument(name: "SVG Test", parts: [withPlate])
        let decoded = try ProjectFileIO.decode(from: try ProjectFileIO.encode(document: doc))
        XCTAssertEqual(decoded, doc)
    }

    func testMeasureCaliperSnapsToHoleCentersAndFaceCentersAndComputesExactDeltas() {
        let evaluator = GeometryEvaluator()
        let blockA = PartNode(
            name: "BlockA",
            transform: Transform3D(position: SIMD3(-20, -10, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 20, depth: 20, height: 10)),
            holes: [
                HoleSpec(name: "H1", shape: .circle, diameter: 6.0, isThrough: true, surfacePoint: SIMD3(0, 0, 5), surfaceNormal: SIMD3(0, 0, 1))
            ]
        )
        let blockB = PartNode(
            name: "BlockB",
            transform: Transform3D(position: SIMD3(20, 10, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 20, depth: 20, height: 10)),
            holes: [
                HoleSpec(name: "H2", shape: .circle, diameter: 6.0, isThrough: true, surfacePoint: SIMD3(0, 0, 5), surfaceNormal: SIMD3(0, 0, 1))
            ]
        )
        let evals = evaluator.evaluate(document: DesignDocument(parts: [blockA, blockB]))

        // Ray slightly offset by 1.2 mm from Hole 1 & Hole 2 centers -> must snap accurately to exact hole centers!
        let a1 = MeasureOperations.pickAnchor(
            rayOrigin: SIMD3(-19.0, -9.5, 50),
            rayDirection: SIMD3(0, 0, -1),
            evaluatedParts: evals
        )
        let a2 = MeasureOperations.pickAnchor(
            rayOrigin: SIMD3(20.8, 10.6, 50),
            rayDirection: SIMD3(0, 0, -1),
            evaluatedParts: evals
        )
        XCTAssertEqual(a1?.snapKind, .holeCenter)
        XCTAssertEqual(a2?.snapKind, .holeCenter)

        let reading = MeasureReading(start: a1!, end: a2!)
        XCTAssertEqual(reading.dxMM, 40.0, accuracy: 0.01)
        XCTAssertEqual(reading.dyMM, 20.0, accuracy: 0.01)
        XCTAssertEqual(reading.dzMM, 0.0, accuracy: 0.01)
        XCTAssertEqual(reading.directDistanceMM, hypot(40.0, 20.0), accuracy: 0.01)
    }

    func testMakerCutoutPresetsAndBedAutoPackGroundAndSeparateAllPartsWithoutOverlap() {
        let evaluator = GeometryEvaluator()

        // 1. Every Maker Cutout Preset (Magnets, Heat-Set Inserts, USB-C, microSD, Keychain, Zip-Tie) produces a valid watertight cut!
        for preset in MakerCutoutPreset.all {
            var hole = HoleSpec(surfacePoint: SIMD3(0, 0, 6), surfaceNormal: SIMD3(0, 0, 1))
            preset.apply(to: &hole)
            let plate = PartNode(
                name: "TestPlate",
                transform: Transform3D(position: SIMD3(0, 0, 6)),
                content: .primitive(PrimitiveSpec(kind: .box, width: 32, depth: 24, height: 12)),
                holes: [hole]
            )
            let ev = evaluator.evaluateTopLevel(part: plate)
            XCTAssertTrue(ev.isWatertight, "Maker cutout preset '\(preset.name)' must evaluate watertight")
            XCTAssertLessThan(ev.volumeMM3, 32.0 * 24.0 * 12.0 - 10.0, "Preset '\(preset.name)' must remove material")
        }

        // 2. BedAutoPacker grounds 5 overlapping floating parts onto Z = 0 with >= 6 mm gap and zero XY overlap!
        var parts: [PartNode] = [
            PartNode(name: "P1", transform: Transform3D(position: SIMD3(0, 0, 25)), content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 30, height: 16))),
            PartNode(name: "P2", transform: Transform3D(position: SIMD3(2, 3, 18)), content: .primitive(PrimitiveSpec(kind: .cylinder, height: 22, diameter: 28))),
            PartNode(name: "P3", transform: Transform3D(position: SIMD3(-4, 1, 30)), content: .primitive(PrimitiveSpec(kind: .box, width: 35, depth: 20, height: 12))),
            PartNode(name: "P4", transform: Transform3D(position: SIMD3(0, 0, 40)), content: .primitive(PrimitiveSpec(kind: .hexPrism, height: 10, diameter: 24))),
            PartNode(name: "P5", transform: Transform3D(position: SIMD3(5, -5, 14)), content: .primitive(PrimitiveSpec(kind: .roundedBox, width: 30, depth: 30, height: 14)))
        ]
        let a1MiniBed = PrintBedPreset.all[0].spec // 180 x 180 mm
        let beforeEvals = evaluator.evaluate(document: DesignDocument(printBed: a1MiniBed, parts: parts))
        let packRes = BedAutoPacker.packFlatOnBed(parts: &parts, evaluatedParts: beforeEvals, bed: a1MiniBed, gapMM: 6.0)
        XCTAssertEqual(packRes.packedCount, 5)
        XCTAssertTrue(packRes.fitsOnBed, "All 5 packed parts must fit inside the 180×180 mm A1 mini bed")

        let afterEvals = evaluator.evaluate(document: DesignDocument(printBed: a1MiniBed, parts: parts))
        for p in afterEvals {
            XCTAssertEqual(p.boundingBox.min.z, 0.0, accuracy: 0.05, "\(p.node.name) must sit flat on Z = 0 after Auto-Pack")
        }
        // Check pairwise zero XY overlap!
        for i in 0..<afterEvals.count {
            for j in (i + 1)..<afterEvals.count {
                let a = afterEvals[i].boundingBox
                let b = afterEvals[j].boundingBox
                let separatedX = (a.max.x + 5.5 <= b.min.x) || (b.max.x + 5.5 <= a.min.x)
                let separatedY = (a.max.y + 5.5 <= b.min.y) || (b.max.y + 5.5 <= a.min.y)
                XCTAssertTrue(separatedX || separatedY, "Auto-packed parts \(a) and \(b) must have >= 6 mm clearance")
            }
        }
    }

    func testAICADParserSerializerAndMultiStepModificationEngineProduceWatertightModels() throws {
        let evaluator = GeometryEvaluator()

        // 1. Parse a realistic LLM response wrapped in markdown fences with surrounding text
        let rawLLMReply = """
        Here is your custom Raspberry Pi style sensor enclosure:
        ```json
        {
          "message": "Built a 70×45×26 mm sensor enclosure with 2.4 mm walls, bottom chamfer, USB-C cutout, embossed label, and a matching lid.",
          "actions": [
            { "type": "add_primitive", "kind": "roundedBox", "name": "Sensor Case", "color": "studioBlue", "width": 70, "depth": 45, "height": 26, "cornerRadius": 4 },
            { "type": "set_bevel", "target": "Sensor Case", "sizeMM": 1.2, "applyTop": false, "applyBottom": true },
            { "type": "set_shell", "target": "Sensor Case", "wallThicknessMM": 2.4, "floorThicknessMM": 2.4, "openFace": "top" },
            { "type": "add_hole", "target": "Sensor Case", "face": "front", "preset": "port_usbc", "offsetU": 0, "offsetV": -2 },
            { "type": "add_text", "target": "Sensor Case", "face": "back", "text": "AI", "mode": "emboss", "sizeMM": 9, "depthMM": 1.2 },
            { "type": "make_matching_lid", "target": "Sensor Case", "lidThicknessMM": 2.4, "lipDepthMM": 3.5, "clearanceMM": 0.25 },
            { "type": "auto_pack", "gapMM": 8 }
          ]
        }
        ```
        Hope this helps!
        """

        let parsed = try AICADResponseParser.parse(rawText: rawLLMReply)
        XCTAssertEqual(parsed.actions.count, 7)
        XCTAssertTrue(parsed.message.contains("70×45×26"))

        var doc = DesignDocument(name: "AI Enclosure Test", parts: [])
        let report = AICADExecutor.execute(
            actions: parsed.actions,
            in: &doc,
            selectedPartIDs: [],
            selectedHoleID: nil,
            evaluator: evaluator
        )
        XCTAssertTrue(report.didModifyDocument)
        XCTAssertTrue(report.warnings.isEmpty, "Zero warnings expected; got: \(report.warnings)")
        XCTAssertEqual(report.appliedSummaries.count, 7)
        XCTAssertEqual(doc.parts.count, 2, "Must have Sensor Case + Sensor Case Lid")

        let ev1 = evaluator.evaluate(document: doc)
        XCTAssertEqual(ev1.count, 2)
        for p in ev1 {
            XCTAssertTrue(p.isWatertight, "AI-generated part '\(p.node.name)' must be 100% watertight")
            XCTAssertEqual(p.boundingBox.min.z, 0.0, accuracy: 0.05, "AI-generated part '\(p.node.name)' must sit flat on Z = 0")
        }

        // Verify live scene JSON snapshot serializes the newly created parts accurately for follow-up AI turns!
        let printReport = PrintabilityAnalyzer.analyze(parts: ev1, bed: doc.printBed)
        let sceneJSON = AICADPromptBuilder.serializeScene(
            document: doc,
            evaluatedParts: ev1,
            selectedPartIDs: [doc.parts[0].id],
            selectedHoleID: doc.parts[0].holes.first?.id,
            printability: printReport
        )
        XCTAssertTrue(sceneJSON.contains("Sensor Case"))
        XCTAssertTrue(sceneJSON.contains("Sensor Case Lid"))
        XCTAssertTrue(sceneJSON.contains("USB-C Port"))

        // 2. Follow-up AI turn modifying the existing model ("make Sensor Case 10 mm wider, add 4-hole M3 grid on bottom, and set Bambu A1 mini bed")
        let followUp = try AICADResponseParser.parse(rawText: """
        {
          "message": "Widened Sensor Case to 80 mm and added 4 M3 mounting holes.",
          "actions": [
            { "type": "modify_part", "target": "Sensor Case", "width": 80 },
            { "type": "add_hole", "target": "Sensor Case", "name": "Mount", "face": "bottom", "preset": "m3", "screwStyle": "clearance" },
            { "type": "pattern_hole", "target": "Mount", "partTarget": "Sensor Case", "kind": "linear", "countU": 2, "countV": 2, "spacingUMM": 50, "spacingVMM": 24 },
            { "type": "set_print_bed", "preset": "a1mini" }
          ]
        }
        """)
        let report2 = AICADExecutor.execute(
            actions: followUp.actions,
            in: &doc,
            selectedPartIDs: [doc.parts[0].id],
            selectedHoleID: nil,
            evaluator: evaluator
        )
        XCTAssertTrue(report2.warnings.isEmpty, "Zero warnings expected; got: \(report2.warnings)")
        XCTAssertEqual(doc.printBed.width, 180.0, accuracy: 0.1)
        XCTAssertEqual(doc.parts[0].holes.count, 5, "1 USB-C port + 4 patterned M3 holes")
        let ev2 = evaluator.evaluate(document: doc)
        XCTAssertTrue(ev2[0].isWatertight)
        XCTAssertEqual(ev2[0].boundingBox.size.x, 80.0, accuracy: 0.2)
    }

    @MainActor
    func testMCPProtocolInitializeListToolsExecuteCADActionsExportAndResources() throws {
        @MainActor
        final class TestMCPHost: MCPCADHost {
            var document = DesignDocument(name: "MCP Test", parts: [])
            let evaluator = GeometryEvaluator()
            var undoStack: [DesignDocument] = []
            var activityCount = 0

            func mcpGetSceneJSON() -> String {
                let evals = evaluator.evaluate(document: document)
                let rep = PrintabilityAnalyzer.analyze(parts: evals, bed: document.printBed)
                return AICADPromptBuilder.serializeScene(
                    document: document,
                    evaluatedParts: evals,
                    selectedPartIDs: [],
                    selectedHoleID: nil,
                    printability: rep
                )
            }

            func mcpGetPrintabilityJSON(overhangThresholdDeg: Double?) -> String {
                let evals = evaluator.evaluate(document: document)
                let rep = PrintabilityAnalyzer.analyze(parts: evals, bed: document.printBed, overhangThresholdDeg: overhangThresholdDeg ?? 45.0)
                return "{\"overhangPercent\":\(rep.overhangPercent),\"allWatertight\":\(rep.allWatertight)}"
            }
            func mcpRunTestModeloJSON(samples: Int, explodeFactor: Double, openInteractiveMode: Bool) -> String { "{}" }

            func mcpApplyCADActions(_ actions: [AICADAction], summaryTitle: String?) -> AICADExecutionReport {
                undoStack.append(document)
                return AICADExecutor.execute(actions: actions, in: &document, selectedPartIDs: [], selectedHoleID: nil, evaluator: evaluator)
            }

            func mcpExportModel(format: String, path: String, selectedOnly: Bool) throws -> String {
                let evals = evaluator.evaluate(document: document)
                let url = URL(fileURLWithPath: path)
                if format == "stl" {
                    try STLExporter.writeBinary(parts: evals, to: url)
                } else {
                    try ThreeMFExporter.write(parts: evals, to: url)
                }
                return "Exported \(evals.count) part(s)"
            }

            func mcpSaveProject(path: String) throws -> String {
                try ProjectFileIO.save(document: document, to: URL(fileURLWithPath: path))
                return "Saved"
            }

            func mcpOpenProject(path: String) throws -> String {
                document = try ProjectFileIO.load(from: URL(fileURLWithPath: path))
                return "Opened"
            }

            func mcpImportFile(path: String) throws -> String { "Imported" }
            func mcpUndo() -> Bool {
                guard let prev = undoStack.popLast() else { return false }
                document = prev
                return true
            }
            func mcpRedo() -> Bool { false }
            func mcpClearScene() -> String { document.parts.removeAll(); return "Cleared" }
            func mcpSetCameraPreset(_ presetName: String) -> String { "Camera \(presetName)" }
            func mcpRecordActivity(method: String, summary: String, isError: Bool) { activityCount += 1 }
        }

        let host = TestMCPHost()

        func callMCP(_ dict: [String: Any]) throws -> (status: Int, json: [String: Any]?) {
            let body = try JSONSerialization.data(withJSONObject: dict)
            let res = MCPProtocolRouter.handleJSONRPC(body: body, host: host)
            let parsed = res.responseData.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            return (res.statusCode, parsed)
        }

        // 1. Initialize handshake
        let initRes = try callMCP([
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": ["protocolVersion": "2025-03-26", "clientInfo": ["name": "antigravity", "version": "1.0"]]
        ])
        XCTAssertEqual(initRes.status, 200)
        let initResult = initRes.json?["result"] as? [String: Any]
        XCTAssertEqual(initResult?["protocolVersion"] as? String, "2025-03-26")
        XCTAssertEqual((initResult?["serverInfo"] as? [String: Any])?["name"] as? String, "ezy3d")

        // 2. Notification returns HTTP 202 Accepted with no body
        let notifRes = try callMCP(["jsonrpc": "2.0", "method": "notifications/initialized"])
        XCTAssertEqual(notifRes.status, 202)
        XCTAssertNil(notifRes.json)

        // 3. tools/list returns all 24 CAD tools (including screenshot + v1.9.0 Sketch Me get_sketch!)
        let listRes = try callMCP(["jsonrpc": "2.0", "id": 2, "method": "tools/list"])
        let tools = (listRes.json?["result"] as? [String: Any])?["tools"] as? [[String: Any]]
        XCTAssertEqual(tools?.count, 24)

        // 4. tools/call -> add_shape + hollow_and_lid(makeLid: true) + add_hole(USB-C)
        let addRes = try callMCP([
            "jsonrpc": "2.0", "id": 3, "method": "tools/call",
            "params": ["name": "add_shape", "arguments": ["kind": "roundedBox", "name": "Hub", "width": 60, "depth": 40, "height": 24, "cornerRadius": 4]]
        ])
        XCTAssertEqual((addRes.json?["result"] as? [String: Any])?["isError"] as? Bool, false)
        XCTAssertEqual(host.document.parts.count, 1)

        let lidRes = try callMCP([
            "jsonrpc": "2.0", "id": 4, "method": "tools/call",
            "params": ["name": "hollow_and_lid", "arguments": ["target": "Hub", "wallThicknessMM": 2.4, "openFace": "top", "makeLid": true, "clearanceMM": 0.25]]
        ])
        XCTAssertEqual((lidRes.json?["result"] as? [String: Any])?["isError"] as? Bool, false)
        XCTAssertEqual(host.document.parts.count, 2, "hollow_and_lid(makeLid: true) must add matching lid")

        // 5. Export watertight 3MF via MCP tool
        let out3MF = FileManager.default.temporaryDirectory.appendingPathComponent("mcp-test-\(UUID().uuidString).3mf").path
        defer { try? FileManager.default.removeItem(atPath: out3MF) }
        let expRes = try callMCP([
            "jsonrpc": "2.0", "id": 5, "method": "tools/call",
            "params": ["name": "export_model", "arguments": ["path": out3MF, "format": "3mf"]]
        ])
        XCTAssertEqual((expRes.json?["result"] as? [String: Any])?["isError"] as? Bool, false)
        XCTAssertTrue(FileManager.default.fileExists(atPath: out3MF))

        // 6. resources/read returns live scene JSON
        let resRead = try callMCP([
            "jsonrpc": "2.0", "id": 6, "method": "resources/read",
            "params": ["uri": "ezy3d://scene"]
        ])
        let contents = (resRead.json?["result"] as? [String: Any])?["contents"] as? [[String: Any]]
        let sceneText = contents?.first?["text"] as? String ?? ""
        XCTAssertTrue(sceneText.contains("Hub"))
        XCTAssertTrue(sceneText.contains("Hub Lid"))

        // 7. Undo reverts the hollow_and_lid edit cleanly
        _ = try callMCP(["jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": ["name": "undo", "arguments": [:]]])
        XCTAssertEqual(host.document.parts.count, 1)
    }

    func testInvoluteSpurHelicalHerringboneGearsAndMeshingMateInterlockWithZeroCollision() throws {
        let evaluator = GeometryEvaluator()

        // 1. Spur Gear (20T, M2.0, thickness 8 mm, Round 5.2 mm bore + Lighten Spokes) + 12T Meshing Mate
        let spurSpec = GearSpec(
            teeth: 20,
            moduleMM: 2.0,
            thicknessMM: 8.0,
            pressureAngleDeg: 20.0,
            backlashMM: 0.15,
            style: .spur,
            boreStyle: .round,
            boreDiameterMM: 5.2,
            lightenHoles: true
        )
        let spurA = PartNode.makeGear(spec: spurSpec, name: "Spur20", color: .amber)
        let evSpurA = evaluator.evaluateTopLevel(part: spurA)
        XCTAssertTrue(evSpurA.isWatertight, "Spur gear must be 100% watertight")
        XCTAssertEqual(evSpurA.boundingBox.min.z, 0.0, accuracy: 0.05, "Gear must rest flat on Z = 0")
        XCTAssertEqual(evSpurA.boundingBox.max.z, 8.0, accuracy: 0.05)
        XCTAssertEqual(evSpurA.boundingBox.size.x, 44.0, accuracy: 0.6, "Outer diameter should be M*(N+2) = 44 mm")

        // Center bore raycast passes straight through empty center!
        let centerRayHit = evSpurA.solid.raycast(origin: SIMD3(0, 0, 20), direction: SIMD3(0, 0, -1))
        XCTAssertNil(centerRayHit, "5.2 mm center bore must pass straight through the gear")

        // Auto-generated 12T Meshing Mate
        guard let spurB = GearBuilder.createMeshingMate(for: evSpurA, mateTeeth: 12, radialClearanceMM: 0.15, color: .studioBlue) else {
            XCTFail("Expected meshing mate gear")
            return
        }
        let evSpurB = evaluator.evaluateTopLevel(part: spurB)
        XCTAssertTrue(evSpurB.isWatertight, "Meshing mate spur gear must be 100% watertight")
        XCTAssertEqual(evSpurB.boundingBox.min.z, 0.0, accuracy: 0.05)

        // Verify exact center-to-center distance = 0.5 * 2.0 * (20 + 12) + 0.15 = 32.15 mm
        let centerDist = simd_distance(spurA.transform.position, spurB.transform.position)
        XCTAssertEqual(centerDist, 32.15, accuracy: 0.02)

        // Teeth MUST physically interleave in X bounding boxes (outer radii sum = 22 + 14 = 36 > 32.15),
        // YET 3D solid intersection volume must be 0.0 mm³ (zero tooth collision)!
        XCTAssertGreaterThan(evSpurA.boundingBox.max.x, evSpurB.boundingBox.min.x + 2.5, "Gear teeth must physically engage in the meshing zone")
        let spurCollision = evSpurA.solid.intersecting(evSpurB.solid).volume
        XCTAssertEqual(spurCollision, 0.0, accuracy: 0.05, "Meshing Spur gears must have 0.0 mm³ collision volume")

        // 2. Helical Gear (18T, 22° helix, D-Shaft bore) + 15T Odd-Tooth Meshing Mate (opposite helix -22°)
        let helicalSpec = GearSpec(
            teeth: 18,
            moduleMM: 2.0,
            thicknessMM: 10.0,
            backlashMM: 0.18,
            style: .helical,
            helixAngleDeg: 22.0,
            boreStyle: .dShaft,
            boreDiameterMM: 6.0,
            lightenHoles: false
        )
        let helA = PartNode.makeGear(spec: helicalSpec, name: "Helical18")
        let evHelA = evaluator.evaluateTopLevel(part: helA)
        XCTAssertTrue(evHelA.isWatertight, "Helical gear must be 100% watertight")
        guard let helB = GearBuilder.createMeshingMate(for: evHelA, mateTeeth: 15, radialClearanceMM: 0.20, color: .sageGreen) else {
            XCTFail("Expected helical mate gear")
            return
        }
        if case .gear(let specHelB) = helB.content {
            XCTAssertEqual(specHelB.helixAngleDeg, -22.0, accuracy: 0.01, "Helical mate must automatically invert helix angle")
        }
        let evHelB = evaluator.evaluateTopLevel(part: helB)
        XCTAssertTrue(evHelB.isWatertight, "Helical mate must be 100% watertight")
        let helCollision = evHelA.solid.intersecting(evHelB.solid).volume
        XCTAssertEqual(helCollision, 0.0, accuracy: 0.05, "Meshing Helical gears (even+odd teeth) must have 0.0 mm³ collision volume")

        // 3. Herringbone Gear (16T, 24° double-helical, Hex bore) + 16T Meshing Mate
        let herringSpec = GearSpec(
            teeth: 16,
            moduleMM: 2.0,
            thicknessMM: 12.0,
            backlashMM: 0.20,
            style: .herringbone,
            helixAngleDeg: 24.0,
            boreStyle: .hex,
            boreDiameterMM: 6.0,
            lightenHoles: false
        )
        let herA = PartNode.makeGear(spec: herringSpec, name: "Herringbone16")
        let evHerA = evaluator.evaluateTopLevel(part: herA)
        XCTAssertTrue(evHerA.isWatertight, "Herringbone gear must be 100% watertight")
        guard let herB = GearBuilder.createMeshingMate(for: evHerA, mateTeeth: 16, radialClearanceMM: 0.20, color: .coral) else {
            XCTFail("Expected herringbone mate gear")
            return
        }
        let evHerB = evaluator.evaluateTopLevel(part: herB)
        XCTAssertTrue(evHerB.isWatertight, "Herringbone mate must be 100% watertight")
        let herCollision = evHerA.solid.intersecting(evHerB.solid).volume
        XCTAssertEqual(herCollision, 0.0, accuracy: 0.05, "Meshing Herringbone gears must have 0.0 mm³ collision volume")

        // 4. .ezy3d JSON round-trip preserves GearSpec losslessly
        let doc = DesignDocument(name: "Gearbox", parts: [spurA, spurB])
        let data = try ProjectFileIO.encode(document: doc)
        let decoded = try ProjectFileIO.decode(from: data)
        XCTAssertEqual(decoded, doc)
    }

    func testMorphoGlobalDeformationsClaySculptStrokesAndShellCompositionRemainWatertight() throws {
        let evaluator = GeometryEvaluator()

        // 1. Base cylinder (Ø 36 × 48 mm)
        let baseCyl = PartNode(
            name: "Vase",
            color: .lavender,
            transform: Transform3D(position: SIMD3(0, 0, 24)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 48, diameter: 36))
        )
        let evBase = evaluator.evaluateTopLevel(part: baseCyl)
        XCTAssertTrue(evBase.isWatertight)

        // 2. Apply Morpho Twisted Vase (Twist + Taper + Bulge + Flutes) + Push Out & Push In clay sculpt strokes
        var morphed = baseCyl
        var morphSpec = MorphoPreset.twistedVase.spec
        morphSpec.sculptStrokes = [
            MorphoSculptStroke(localCenter: SIMD3(20, 0, 4), localDirection: SIMD3(1, 0, 0), radiusMM: 12, strengthMM: 4.5),
            MorphoSculptStroke(localCenter: SIMD3(-20, 0, -2), localDirection: SIMD3(-1, 0, 0), radiusMM: 12, strengthMM: -3.5)
        ]
        morphed.morpho = morphSpec
        let evMorphed = evaluator.evaluateTopLevel(part: morphed)
        XCTAssertTrue(evMorphed.isWatertight, "Morphed + clay-sculpted shape must be 100% watertight")
        XCTAssertEqual(evMorphed.boundingBox.min.z, 0.0, accuracy: 0.1, "Non-bent Morpho must preserve flat print-bed bottom at Z = 0")
        XCTAssertGreaterThan(evMorphed.boundingBox.size.x, evBase.boundingBox.size.x + 8.0, "Taper + Bulge + Push Out stroke must noticeably widen shape")

        // 3. Compose Morpho + Hollow Shell + Bottom Drain Hole -> 100% watertight 3D-printable planter!
        morphed.shell = ShellSpec(wallThicknessMM: 2.4, floorThicknessMM: 2.4, openFace: .top)
        morphed.holes = [
            HoleSpec(
                name: "Drain",
                shape: .circle,
                diameter: 6.0,
                isThrough: true,
                surfacePoint: SIMD3(0, 0, -24),
                surfaceNormal: SIMD3(0, 0, -1)
            )
        ]
        let evPlanter = evaluator.evaluateTopLevel(part: morphed)
        XCTAssertTrue(evPlanter.isWatertight, "Morphed + Shelled + Drilled vase must stay 100% watertight")
        XCTAssertLessThan(evPlanter.volumeMM3, evMorphed.volumeMM3 * 0.55, "Hollowing the morphed vase must carve out interior cavity")

        // 4. Curved Arch Bend + Horizontal Ripples + Spiral Wave all remain watertight!
        var arch = PartNode(
            name: "Arch",
            transform: Transform3D(position: SIMD3(0, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 60, depth: 16, height: 10)),
            morpho: MorphoPreset.curvedArch.spec
        )
        let evArch = evaluator.evaluateTopLevel(part: arch)
        XCTAssertTrue(evArch.isWatertight, "Curved Arch bend must stay 100% watertight")
        XCTAssertGreaterThan(evArch.boundingBox.size.z, 16.0, "95° arch bend must noticeably curve upward in Z")

        arch.morpho = MorphoPreset.spiralShell.spec
        XCTAssertTrue(evaluator.evaluateTopLevel(part: arch).isWatertight)
        arch.morpho = MorphoPreset.rippleForm.spec
        XCTAssertTrue(evaluator.evaluateTopLevel(part: arch).isWatertight)

        // 5. .ezy3d JSON round-trip preserves MorphoSpec + sculptStrokes losslessly!
        let doc = DesignDocument(name: "Morpho Studio", parts: [morphed])
        let encoded = try ProjectFileIO.encode(document: doc)
        let decoded = try ProjectFileIO.decode(from: encoded)
        XCTAssertEqual(decoded, doc, "JSON round-trip must preserve MorphoSpec & sculpt strokes losslessly")
    }

    @MainActor
    func testMCPAndAIGearAndMorphoToolsExecuteEndToEnd() throws {
        @MainActor
        final class V110MCPHost: MCPCADHost {
            var document = DesignDocument(name: "v1.1.0 Test", parts: [])
            let evaluator = GeometryEvaluator()
            func mcpGetSceneJSON() -> String {
                let evals = evaluator.evaluate(document: document)
                let rep = PrintabilityAnalyzer.analyze(parts: evals, bed: document.printBed)
                return AICADPromptBuilder.serializeScene(document: document, evaluatedParts: evals, selectedPartIDs: [], selectedHoleID: nil, printability: rep)
            }
            func mcpGetPrintabilityJSON(overhangThresholdDeg: Double?) -> String { "{}" }
            func mcpRunTestModeloJSON(samples: Int, explodeFactor: Double, openInteractiveMode: Bool) -> String {
                let evals = evaluator.evaluate(document: document)
                let mechs = TestModeloEngine.detectMechanisms(in: evals)
                let sweep = TestModeloEngine.sweepFullMotion(mechanisms: mechs, evaluatedParts: evals, sampleCount: samples, explodeFactor: explodeFactor)
                return "{\"mechanismCount\":\(mechs.count),\"isCleanAcrossFullMotion\":\(sweep.isCleanAcrossFullMotion),\"peakCollisionVolumeMM3\":\(sweep.peakCollisionVolumeMM3)}"
            }
            func mcpApplyCADActions(_ actions: [AICADAction], summaryTitle: String?) -> AICADExecutionReport {
                AICADExecutor.execute(actions: actions, in: &document, selectedPartIDs: [], selectedHoleID: nil, evaluator: evaluator)
            }
            func mcpExportModel(format: String, path: String, selectedOnly: Bool) throws -> String { "OK" }
            func mcpSaveProject(path: String) throws -> String { "OK" }
            func mcpOpenProject(path: String) throws -> String { "OK" }
            func mcpImportFile(path: String) throws -> String { "OK" }
            func mcpUndo() -> Bool { false }
            func mcpRedo() -> Bool { false }
            func mcpClearScene() -> String { document.parts.removeAll(); return "Cleared" }
            func mcpSetCameraPreset(_ presetName: String) -> String { "OK" }
            func mcpRenderScreenshot(view: String, width: Int, height: Int, showOverhangs: Bool?, savePath: String?) throws -> MCPRenderResult {
                MCPRenderResult(
                    pngData: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
                    width: width,
                    height: height,
                    view: view,
                    savedPath: savePath,
                    partCount: document.parts.count
                )
            }
            func mcpRecordActivity(method: String, summary: String, isError: Bool) {}
        }

        let host = V110MCPHost()
        func callMCP(_ dict: [String: Any]) throws -> [String: Any]? {
            let data = try JSONSerialization.data(withJSONObject: dict)
            let res = MCPProtocolRouter.handleJSONRPC(body: data, host: host)
            return res.responseData.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }

        // 1. Server version reports 2.1.1
        let initResp = try callMCP(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2025-03-26"]])
        let serverInfo = ((initResp?["result"] as? [String: Any])?["serverInfo"] as? [String: Any])
        XCTAssertEqual(serverInfo?["version"] as? String, "2.1.1")

        // 2. MCP add_gear(makeMate: true) creates 2 watertight meshing herringbone gears!
        let gearResp = try callMCP([
            "jsonrpc": "2.0", "id": 2, "method": "tools/call",
            "params": [
                "name": "add_gear",
                "arguments": [
                    "name": "DriveGear",
                    "teeth": 20,
                    "moduleMM": 2.0,
                    "thicknessMM": 10.0,
                    "style": "herringbone",
                    "boreStyle": "dShaft",
                    "boreDiameterMM": 5.2,
                    "makeMate": true,
                    "mateTeeth": 12
                ]
            ]
        ])
        XCTAssertEqual((gearResp?["result"] as? [String: Any])?["isError"] as? Bool, false)
        XCTAssertEqual(host.document.parts.count, 2)

        // 3. Add a cylinder and morph it via MCP morpho_shape!
        _ = try callMCP([
            "jsonrpc": "2.0", "id": 3, "method": "tools/call",
            "params": ["name": "add_shape", "arguments": ["kind": "cylinder", "name": "ArtVase", "diameter": 40, "height": 56, "position": [0, 65]]]
        ])
        let morphResp = try callMCP([
            "jsonrpc": "2.0", "id": 4, "method": "tools/call",
            "params": [
                "name": "morpho_shape",
                "arguments": ["target": "ArtVase", "preset": "twistedVase", "twistDeg": 120]
            ]
        ])
        XCTAssertEqual((morphResp?["result"] as? [String: Any])?["isError"] as? Bool, false)

        // 4. Verify live scene JSON includes both gear metadata and morpho metadata, and every solid is watertight!
        let sceneJSON = host.mcpGetSceneJSON()
        XCTAssertTrue(sceneJSON.contains("\"kind\":\"gear\""))
        XCTAssertTrue(sceneJSON.contains("\"morpho\""))
        let evals = host.evaluator.evaluate(document: host.document)
        XCTAssertEqual(evals.count, 3)
        for ev in evals {
            XCTAssertTrue(ev.isWatertight, "\(ev.node.name) must be 100% watertight")
        }

        // 5. Verify fixed add_hole preset: "m4" now resolves cleanly to M4 clearance (Ø 4.4 mm), NOT hsi_m4 (Ø 5.6 mm)!
        var doc = DesignDocument(name: "PresetFix", parts: [PartNode.makePrimitive(kind: .box, name: "Plate")])
        let rep = AICADExecutor.execute(
            actions: [AICADAction(type: "add_hole", params: ["target": .string("Plate"), "face": .string("top"), "preset": .string("m4"), "screwStyle": .string("clearance")])],
            in: &doc,
            selectedPartIDs: [doc.parts[0].id],
            selectedHoleID: nil
        )
        XCTAssertTrue(rep.warnings.isEmpty)
        XCTAssertEqual(doc.parts[0].holes.first?.diameter ?? 0, 4.4, accuracy: 0.05, "m4 clearance preset must resolve to M4 screw Ø 4.4 mm")

        // 6. Verify MCP test_modelo tool detects the herringbone gear train and confirms 0.0 mm³ collision across full sweep!
        let testResp = try callMCP([
            "jsonrpc": "2.0", "id": 5, "method": "tools/call",
            "params": ["name": "test_modelo", "arguments": ["samples": 7]]
        ])
        XCTAssertEqual((testResp?["result"] as? [String: Any])?["isError"] as? Bool, false)
        let testContents = ((testResp?["result"] as? [String: Any])?["content"] as? [[String: Any]])
        let testText = testContents?.first?["text"] as? String ?? ""
        XCTAssertTrue(testText.contains("\"mechanismCount\":1"), "Expected 1 meshing gear train; got: \(testText)")
        XCTAssertTrue(testText.contains("\"isCleanAcrossFullMotion\":true"), "Expected 0 collision across motion; got: \(testText)")
    }

    func testTestModeloDetectsGearTrainHingeSlideScrewAndMeasuresExactCollisionsAndExplode() {
        let evaluator = GeometryEvaluator()

        // 1. 3-Gear Synchronized Herringbone Train (20T ↔ 12T ↔ 16T) -> auto-detected with alternating signed ratios AND 0.0 mm³ collision across 9 full-rotation poses!
        let g1 = PartNode.makeGear(
            spec: GearSpec(teeth: 20, moduleMM: 2.0, thicknessMM: 10.0, backlashMM: 0.20, style: .herringbone, helixAngleDeg: 22.0, boreStyle: .round, boreDiameterMM: 5.2),
            name: "Driver20T"
        )
        let evG1 = evaluator.evaluateTopLevel(part: g1)
        guard let g2 = GearBuilder.createMeshingMate(for: evG1, mateTeeth: 12, radialClearanceMM: 0.20, color: .studioBlue) else {
            XCTFail("Expected 12T mate gear")
            return
        }
        let evG2 = evaluator.evaluateTopLevel(part: g2)
        // Add a 3rd gear (16T) meshing on the +X side of g2 (aligned along world +X with exact phase!)
        guard var g3 = GearBuilder.createMeshingMate(for: evG2, mateTeeth: 16, radialClearanceMM: 0.20, color: .sageGreen) else {
            XCTFail("Expected 16T third gear")
            return
        }
        // Align g3 cleanly along world +X from g2: center distance = 0.5*2*(12+16)+0.20 = 28.20 mm;
        // g2 is rotated by +180/12 = +15°, so at angle 0° (+X) g2 has a valley (15° off tooth #0)!
        // Wait: g2 has 12 teeth (30° pitch), rotated +15° means +X (0°) is a VALLEY on g2, so g3's -X side (180°) needs a TOOTH!
        // Since 16 is even, local 180° on g3 IS already a tooth at rotationDeg.z = 0!
        g3.transform.position = g2.transform.position + SIMD3(GearBuilder.meshingCenterDistanceMM(teethA: 12, teethB: 16, moduleMM: 2.0, radialClearanceMM: 0.20), 0, 0)
        g3.transform.rotationDeg.z = 0.0
        let evG3 = evaluator.evaluateTopLevel(part: g3)

        let gearMechs = TestModeloEngine.detectMechanisms(in: [evG1, evG2, evG3])
        XCTAssertEqual(gearMechs.count, 1, "3 meshing gears should form 1 connected Gear Train")
        XCTAssertEqual(gearMechs[0].kind, .gearTrain)
        XCTAssertEqual(gearMechs[0].gearMembers.count, 3)
        let r1 = gearMechs[0].gearMembers.first { $0.partID == g1.id }?.speedRatio ?? 0
        let r2 = gearMechs[0].gearMembers.first { $0.partID == g2.id }?.speedRatio ?? 0
        let r3 = gearMechs[0].gearMembers.first { $0.partID == g3.id }?.speedRatio ?? 0
        XCTAssertEqual(r1, 1.0, accuracy: 0.001)
        XCTAssertEqual(r2, -20.0 / 12.0, accuracy: 0.001, "12T mate must spin opposite at -20/12× speed")
        XCTAssertEqual(r3, +20.0 / 16.0, accuracy: 0.001, "16T third gear must spin same direction as driver at +20/16× speed")

        let gearSweep = TestModeloEngine.sweepFullMotion(mechanisms: gearMechs, evaluatedParts: [evG1, evG2, evG3], sampleCount: 9)
        XCTAssertTrue(gearSweep.isCleanAcrossFullMotion, "3-gear Herringbone train must have 0.0 mm³ collision across full 360° rotation! Got \(gearSweep.peakCollisionVolumeMM3)")

        // 2. Print-in-Place Hinge detection & 0°..135° full swing collision sweep!
        var leafA = PartNode(name: "LeafA", transform: Transform3D(position: SIMD3(-20, 0, 4)), content: .primitive(PrimitiveSpec(kind: .box, width: 32, depth: 36, height: 8)))
        var leafB = PartNode(name: "LeafB", transform: Transform3D(position: SIMD3(20, 0, 4)), content: .primitive(PrimitiveSpec(kind: .box, width: 32, depth: 36, height: 8)))
        var hingeParts = [leafA, leafB]
        let evLeafA = evaluator.evaluateTopLevel(part: leafA)
        let evLeafB = evaluator.evaluateTopLevel(part: leafB)
        let faceA = FacePick(partID: leafA.id, worldPoint: SIMD3(-4, 0, 4), worldNormal: SIMD3(1, 0, 0))
        let faceB = FacePick(partID: leafB.id, worldPoint: SIMD3(4, 0, 4), worldNormal: SIMD3(-1, 0, 0))
        _ = HingeOperations.connectWithHinge(
            faceA: faceA,
            faceB: faceB,
            evaluatedA: evLeafA,
            evaluatedB: evLeafB,
            options: HingeBuildOptions(mode: .printInPlace, barrelDiameter: 8.0, knuckleCount: 5, clearance: 0.35),
            in: &hingeParts
        )
        leafA = hingeParts[0]; leafB = hingeParts[1]
        let evHinge = [evaluator.evaluateTopLevel(part: leafA), evaluator.evaluateTopLevel(part: leafB)]
        let hingeMechs = TestModeloEngine.detectMechanisms(in: evHinge)
        XCTAssertEqual(hingeMechs.count, 1)
        XCTAssertEqual(hingeMechs[0].kind, .hinge)
        let hingeSweep = TestModeloEngine.sweepFullMotion(mechanisms: hingeMechs, evaluatedParts: evHinge, sampleCount: 6)
        XCTAssertTrue(hingeSweep.isCleanAcrossFullMotion, "Print-in-place hinge must swing 0°..135° with 0.0 mm³ collision! Got \(hingeSweep.peakCollisionVolumeMM3)")

        // 3. Interlocking Dovetail Slide detection & 0..travel full slide collision sweep!
        let partS1 = PartNode(name: "SlideA", transform: Transform3D(position: SIMD3(-15, 0, 12)), content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 30, height: 24)))
        let partS2 = PartNode(name: "SlideB", transform: Transform3D(position: SIMD3(15, 0, 12)), content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 30, height: 24)))
        var slideParts = [partS1, partS2]
        let evSInit = slideParts.map { evaluator.evaluateTopLevel(part: $0) }
        let slideOpts = SlideBuildOptions(profile: .dovetail, axisMode: .dropIn, depthMM: 5.0, headWidthMM: 10.0, clearanceMM: 0.30, hasEndStop: false)
        let cand = DirectSlidePlacement.resolveHover(
            worldHitPoint: SIMD3(0.5, 0.0, 24.0),
            worldHitNormal: SIMD3(0, 0, 1),
            options: slideOpts,
            snapStepMM: 1.0,
            freeMove: false,
            evaluatedParts: evSInit
        )
        XCTAssertTrue(cand.canConnectTwoParts)
        _ = DirectSlidePlacement.commitCandidate(cand, in: &slideParts)
        let evSlide = slideParts.map { evaluator.evaluateTopLevel(part: $0) }
        let slideMechs = TestModeloEngine.detectMechanisms(in: evSlide)
        XCTAssertEqual(slideMechs.count, 1)
        XCTAssertEqual(slideMechs[0].kind, .slide)
        let slideSweep = TestModeloEngine.sweepFullMotion(mechanisms: slideMechs, evaluatedParts: evSlide, sampleCount: 6)
        XCTAssertTrue(slideSweep.isCleanAcrossFullMotion, "Dovetail slide must glide smoothly with 0.0 mm³ collision! Got \(slideSweep.peakCollisionVolumeMM3)")

        // 4. Exact 3D Collision Volume & Exploded View Verification!
        // Two 10×10×10 boxes overlapping by 5 mm along X -> exact intersection box = 5 × 10 × 10 = 500.0 mm³!
        let boxA = PartNode(name: "OverlapA", transform: Transform3D(position: SIMD3(0, 0, 5)), content: .primitive(PrimitiveSpec(kind: .box, width: 10, depth: 10, height: 10)))
        let boxB = PartNode(name: "OverlapB", transform: Transform3D(position: SIMD3(5, 0, 5)), content: .primitive(PrimitiveSpec(kind: .box, width: 10, depth: 10, height: 10)))
        let evOverlap = [evaluator.evaluateTopLevel(part: boxA), evaluator.evaluateTopLevel(part: boxB)]
        let colRep = TestModeloEngine.analyzeCollisions(evaluatedParts: evOverlap, transforms: [:])
        XCTAssertTrue(colRep.hasCollisions)
        XCTAssertEqual(colRep.collisions.count, 1)
        XCTAssertEqual(colRep.totalCollisionVolumeMM3, 500.0, accuracy: 0.5, "Exact 5×10×10 overlap must measure 500.0 mm³")
        XCTAssertFalse(colRep.collisions[0].renderMesh.isEmpty, "Must extract red 3D intersection mesh for viewport glow")

        // Exploding by 100% pulls them apart cleanly so collision drops to 0.0 mm³!
        let expXforms = TestModeloEngine.computeWorldTransforms(mechanisms: [], evaluatedParts: evOverlap, masterPhase: 0, explodeFactor: 1.0)
        let expColRep = TestModeloEngine.analyzeCollisions(evaluatedParts: evOverlap, transforms: expXforms)
        XCTAssertTrue(expColRep.totalCollisionVolumeMM3 < colRep.totalCollisionVolumeMM3, "Explode view must separate overlapping parts")
    }

    func testSweetTeethAllProfilesRaisedRecessedZipTieGearRackAndJSONRoundTripAreWatertight() throws {
        let evaluator = GeometryEvaluator()

        // 1. Test ALL 4 Sweet Teeth profiles (Ratchet, Gear Rack, Grip, Square) in BOTH Raised & Cut-In modes on a 50x20x12 mm bar!
        let baseBar = PartNode(
            name: "ClampJaw",
            transform: Transform3D(position: SIMD3(0, 0, 6)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 50, depth: 20, height: 12))
        )
        let evBase = evaluator.evaluateTopLevel(part: baseBar)

        for profile in SweetTeethProfile.allCases {
            var raisedPart = baseBar
            raisedPart.sweetTeeth = [
                SweetTeethAttachment(
                    profile: profile,
                    mode: .raised,
                    pitchMM: profile.defaultPitchMM,
                    toothHeightMM: profile.defaultHeightMM,
                    lengthMM: 42.0,
                    stripWidthMM: 16.0,
                    rotationDeg: 0.0,
                    flipDirection: false,
                    surfacePoint: SIMD3(0, 0, 6),
                    surfaceNormal: SIMD3(0, 0, 1)
                )
            ]
            let evRaised = evaluator.evaluateTopLevel(part: raisedPart)
            XCTAssertTrue(evRaised.isWatertight, "Raised \(profile.displayName) Sweet Teeth must be 100% watertight")
            XCTAssertGreaterThan(evRaised.volumeMM3, evBase.volumeMM3 + 40.0, "Raised \(profile.displayName) must add solid tooth volume")
            XCTAssertEqual(evRaised.boundingBox.max.z, 12.0 + profile.defaultHeightMM, accuracy: 0.15)

            var cutPart = baseBar
            cutPart.sweetTeeth = [
                SweetTeethAttachment(
                    profile: profile,
                    mode: .recessed,
                    pitchMM: profile.defaultPitchMM,
                    toothHeightMM: min(3.5, profile.defaultHeightMM),
                    lengthMM: 42.0,
                    stripWidthMM: 16.0,
                    rotationDeg: 0.0,
                    flipDirection: true,
                    surfacePoint: SIMD3(0, 0, 6),
                    surfaceNormal: SIMD3(0, 0, 1)
                )
            ]
            let evCut = evaluator.evaluateTopLevel(part: cutPart)
            XCTAssertTrue(evCut.isWatertight, "Cut-In \(profile.displayName) Sweet Teeth must be 100% watertight")
            XCTAssertLessThan(evCut.volumeMM3, evBase.volumeMM3 - 20.0, "Cut-In \(profile.displayName) must carve tooth grooves")
        }

        // 2. 1-Click 3D-Printable Zip-Tie Strap template -> 100% watertight & flat on Z = 0!
        let zipTie = PartNode.makeZipTie(lengthMM: 110, widthMM: 8, thicknessMM: 1.6)
        let evZip = evaluator.evaluateTopLevel(part: zipTie)
        XCTAssertTrue(evZip.isWatertight, "Zip-Tie Strap template must be 100% watertight")
        XCTAssertEqual(evZip.boundingBox.min.z, 0.0, accuracy: 0.05, "Zip-Tie Strap must lie flat on Z = 0")
        XCTAssertGreaterThan(evZip.boundingBox.size.x, 110.0)

        // 3. 1-Click Linear Gear Rack (M2.0, 12T) -> 100% watertight, flat on Z = 0, exact pitch!
        let rack = PartNode.makeGearRack(moduleMM: 2.0, teethCount: 12, barDepthMM: 9.0, thicknessMM: 8.0)
        let evRack = evaluator.evaluateTopLevel(part: rack)
        XCTAssertTrue(evRack.isWatertight, "Linear Gear Rack must be 100% watertight")
        XCTAssertEqual(evRack.boundingBox.min.z, 0.0, accuracy: 0.05, "Gear Rack must sit flat on Z = 0")
        XCTAssertEqual(evRack.boundingBox.max.z, 8.0, accuracy: 0.05)
        XCTAssertEqual(evRack.boundingBox.size.y, 9.0 + 4.5, accuracy: 0.15, "Rack depth = 9 mm bar + 4.5 mm M2.0 teeth")

        // 4. AI CAD Engine executes add_sweet_teeth + add_zip_tie + add_gear_rack cleanly & .ezy3d JSON round-trips losslessly!
        var doc = DesignDocument(name: "SweetTeethDoc", parts: [baseBar])
        let aiRep = AICADExecutor.execute(
            actions: [
                AICADAction(type: "add_sweet_teeth", params: ["target": .string("ClampJaw"), "face": .string("top"), "profile": .string("ratchet"), "mode": .string("raised")]),
                AICADAction(type: "add_zip_tie", params: ["name": .string("Cable Tie"), "position": .array([.number(0), .number(30)])]),
                AICADAction(type: "add_gear_rack", params: ["name": .string("Rack M2"), "moduleMM": .number(2.0), "teethCount": .number(10), "position": .array([.number(0), .number(-30)])])
            ],
            in: &doc,
            selectedPartIDs: [baseBar.id],
            selectedHoleID: nil,
            evaluator: evaluator
        )
        XCTAssertTrue(aiRep.warnings.isEmpty, "Unexpected AI warnings: \(aiRep.warnings)")
        XCTAssertEqual(doc.parts.count, 3)
        XCTAssertEqual(doc.parts[0].sweetTeeth.count, 1)

        let raw = try ProjectFileIO.encode(document: doc)
        let decoded = try ProjectFileIO.decode(from: raw)
        XCTAssertEqual(decoded, doc, ".ezy3d JSON round-trip must preserve SweetTeethAttachment losslessly")
    }

    func testTestModeloInteractiveRackPullTabCoaxialGearsLiveRaycastAndZeroCollision() {
        let evaluator = GeometryEvaluator()
        let pitch = Double.pi * 2.0
        let rackLen = 12.0 * pitch
        // Tooth #8 peak at X = 0 (inside 10T Pinion's -Y valley): tooth i center = (i - 5.5) * pitch -> i=8 => +2.5 * pitch
        let rackX = -2.5 * pitch
        let rackNode = PartNode(
            name: "PullTab",
            transform: Transform3D(position: SIMD3(rackX, -16.25, 14.5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: rackLen, depth: 7.0, height: 8.0)),
            sweetTeeth: [
                SweetTeethAttachment(
                    profile: .gearRack,
                    mode: .raised,
                    pitchMM: pitch,
                    toothHeightMM: 4.5,
                    lengthMM: rackLen,
                    stripWidthMM: 8.0,
                    surfacePoint: SIMD3(0, 3.5, 0),
                    surfaceNormal: SIMD3(0, 1, 0)
                )
            ]
        )
        let pinion10 = PartNode.makeGear(
            spec: GearSpec(teeth: 10, moduleMM: 2.0, thicknessMM: 8.0, backlashMM: 0.22, style: .spur, boreDiameterMM: 6.4),
            name: "Pinion10",
            positionXY: SIMD2(0, 0)
        )
        var pinion10Moved = pinion10
        pinion10Moved.transform.position = SIMD3(0, 0, 14.5)

        var stepGear20 = PartNode.makeGear(
            spec: GearSpec(teeth: 20, moduleMM: 2.0, thicknessMM: 8.0, backlashMM: 0.20, style: .spur, boreDiameterMM: 6.4),
            name: "StepGear20",
            positionXY: SIMD2(0, 0)
        )
        stepGear20.transform.position = SIMD3(0, 0, 23.0)

        var outPinion10 = PartNode.makeGear(
            spec: GearSpec(teeth: 10, moduleMM: 2.0, thicknessMM: 8.0, backlashMM: 0.20, style: .spur, boreDiameterMM: 6.4),
            name: "OutPinion10",
            positionXY: SIMD2(30.25, 0)
        )
        outPinion10.transform.position = SIMD3(30.25, 0, 23.0)
        outPinion10.transform.rotationDeg.z = 18.0

        let fan = PartNode(
            name: "Flying Fan",
            transform: Transform3D(position: SIMD3(30.25, 0, 32.0)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 8.0, diameter: 44.0))
        )
        let chassis = PartNode(
            name: "BaseChassis",
            transform: Transform3D(position: SIMD3(10, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 90, depth: 50, height: 10))
        )

        let evals = [chassis, rackNode, pinion10Moved, stepGear20, outPinion10, fan].map { evaluator.evaluateTopLevel(part: $0) }
        let mechs = TestModeloEngine.detectMechanisms(in: evals)
        XCTAssertEqual(mechs.count, 1, "Rack + Coaxial Step-Up Gears + Flying Fan must couple into 1 unified launcher mechanism")
        XCTAssertEqual(mechs[0].gearMembers.count, 3)
        XCTAssertEqual(mechs[0].rackMembers.count, 1)
        XCTAssertEqual(mechs[0].riderMembers.count, 1)
        XCTAssertGreaterThan(mechs[0].riderMembers[0].launchLiftMM, 20.0)

        // Verify interactive handles: PullTab -> linear, StepGear20 -> rotary, Chassis -> nil (orbits camera!)
        let pullHandle = TestModeloEngine.interactiveHandle(forPartID: rackNode.id, in: mechs)
        XCTAssertNotNil(pullHandle)
        if case .linear(_, let mmPerPhase) = pullHandle?.dragKind {
            XCTAssertGreaterThan(abs(mmPerPhase), 20.0)
        } else {
            XCTFail("Expected linear pull handle on PullTab")
        }
        XCTAssertNotNil(TestModeloEngine.interactiveHandle(forPartID: stepGear20.id, in: mechs))
        XCTAssertNil(TestModeloEngine.interactiveHandle(forPartID: chassis.id, in: mechs), "Stationary chassis must return nil so dragging orbits camera")

        // Verify 0.0 mm³ collision across full interactive pull!
        let sweep = TestModeloEngine.sweepFullMotion(mechanisms: mechs, evaluatedParts: evals, sampleCount: 7)
        XCTAssertTrue(sweep.isCleanAcrossFullMotion, "Pulling rack through gears must stay 0.0 mm³ collision! Got \(sweep.peakCollisionVolumeMM3)")

        // Verify live raycast finds PullTab at its PULLED position (phase = 1.0)!
        let pulledXforms = TestModeloEngine.computeWorldTransforms(mechanisms: mechs, evaluatedParts: evals, masterPhase: 1.0)
        let pullShiftX = pulledXforms[rackNode.id]?.columns.3.x ?? 0.0
        XCTAssertGreaterThan(pullShiftX, 20.0, "PullTab must translate along +X when pulled")
        let liveHit = TestModeloEngine.raycastLiveParts(
            rayOrigin: SIMD3(rackX + pullShiftX, -16.25, 40.0),
            rayDirection: SIMD3(0, 0, -1),
            evaluatedParts: evals,
            transforms: pulledXforms
        )
        XCTAssertEqual(liveHit?.partID, rackNode.id, "Live raycast must hit PullTab at its transformed pulled position")
    }

    // MARK: - ezy3D v1.4.0 Assemblo Smart Magnetic Assembly Tests

    func testAssembloSmartMatesMagicAssembleAndAutoClearAchieveZeroCollision() {
        let evaluator = GeometryEvaluator()

        // 1. Face-to-Face Snap Mate between two separated boxes (one rotated 90°)
        let baseBox = PartNode(
            name: "Base",
            transform: Transform3D(position: SIMD3(0, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 30, height: 20))
        )
        var capBox = PartNode(
            name: "Cap",
            transform: Transform3D(position: SIMD3(60, 0, 10), rotationDeg: SIMD3(90, 0, 0)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 20, height: 10))
        )
        let evBase = evaluator.evaluateTopLevel(part: baseBox)
        let evCap = evaluator.evaluateTopLevel(part: capBox)
        let capAnchor = AssembloEngine.extractAnchors(for: evCap).first { $0.kind == .face && $0.worldNormal.y < -0.9 }!
        let baseTop = AssembloEngine.extractAnchors(for: evBase).first { $0.kind == .face && $0.worldNormal.z > 0.9 }!
        let faceSnap = AssembloEngine.computeSmartMate(
            movingPart: evCap,
            anchorA: capAnchor,
            targetPart: evBase,
            anchorB: baseTop,
            clearanceMM: 0.20
        )
        XCTAssertEqual(faceSnap.mateKind, .faceToFace)
        capBox.transform = faceSnap.proposedTransform
        let evCapSnapped = evaluator.evaluateTopLevel(part: capBox)
        XCTAssertEqual(evCapSnapped.boundingBox.min.z, 20.20, accuracy: 0.05, "Snapped cap must rest 0.20 mm cleanly atop base Z = 20")
        XCTAssertEqual(evCapSnapped.solid.intersecting(evBase.solid).volume, 0.0, accuracy: 0.02)

        // 2. Magic Auto-Assemble: two separated same-module gears + separated matching hex shaft -> snaps ALL to 0.0 mm³!
        let g1 = PartNode(
            name: "Drive16T",
            transform: Transform3D(position: SIMD3(0, 0, 4)),
            content: .gear(GearSpec(teeth: 16, moduleMM: 2.0, thicknessMM: 8.0, backlashMM: 0.18, boreStyle: .hex, boreDiameterMM: 7.0))
        )
        var g2 = PartNode(
            name: "Pinion10T",
            transform: Transform3D(position: SIMD3(80, 0, 4)),
            content: .gear(GearSpec(teeth: 10, moduleMM: 2.0, thicknessMM: 8.0, backlashMM: 0.18, boreStyle: .round, boreDiameterMM: 5.0))
        )
        var hexShaft = PartNode(
            name: "HexShaft",
            transform: Transform3D(position: SIMD3(-50, 0, 5)),
            content: .primitive(PrimitiveSpec(kind: .hexPrism, height: 10.0, diameter: 6.5))
        )
        let scattered = [g1, g2, hexShaft].map { evaluator.evaluateTopLevel(part: $0) }
        let magic = AssembloEngine.discoverMagicAssemblies(in: scattered, clearanceMM: 0.22)
        XCTAssertEqual(magic.count, 2, "Magic Assemble must discover both Gear Mesh (10T↔16T) and Hex Shaft→Hex Bore insert")
        for s in magic {
            if s.movingPartID == g2.id { g2.transform = s.proposedTransform }
            if s.movingPartID == hexShaft.id { hexShaft.transform = s.proposedTransform }
        }
        let assembled = [g1, g2, hexShaft].map { evaluator.evaluateTopLevel(part: $0) }
        let colRep = TestModeloEngine.analyzeCollisions(evaluatedParts: assembled, transforms: [:], phase: 0.0)
        XCTAssertFalse(colRep.hasCollisions, "Magic-assembled gears + hex shaft must have 0.00 mm³ collision! Got \(colRep.totalCollisionVolumeMM3)")
        let centerDist = simd_length(g2.transform.position - g1.transform.position)
        XCTAssertEqual(centerDist, 26.22, accuracy: 0.1, "16T+10T M2.0 center distance must be 26.0 + 0.22 mm")
        XCTAssertEqual(hexShaft.transform.position.x, g1.transform.position.x, accuracy: 0.05)
        XCTAssertEqual(hexShaft.transform.position.y, g1.transform.position.y, accuracy: 0.05)

        // 3. Auto-Clear Collision Solver backs overlapping parts cleanly to 0.00 mm³
        var overlapped = capBox
        overlapped.transform.position.z = 17.0 // 3.0 mm buried inside baseBox!
        let evOverlapped = evaluator.evaluateTopLevel(part: overlapped)
        XCTAssertGreaterThan(evOverlapped.solid.intersecting(evBase.solid).volume, 50.0)
        let cleared = AssembloEngine.autoClearCollision(
            movingPart: evOverlapped,
            proposedTransform: overlapped.transform,
            against: evBase,
            alongAxis: SIMD3(0, 0, 1),
            safetyMarginMM: 0.20
        )
        XCTAssertEqual(cleared.finalVolumeMM3, 0.0, accuracy: 0.02, "Auto-Clear must back out overlapping parts to 0.00 mm³")
        XCTAssertGreaterThan(cleared.backedOutMM, 2.5)
    }

    func testAssembloSeamConnectorsAndPrintBedLayoutPersistenceAreWatertight() throws {
        let evaluator = GeometryEvaluator()

        // 1. Two touching enclosure halves -> Twin Alignment Pins + Sockets AND Magnet Pockets!
        let leftHalf = PartNode(
            name: "LeftHalf",
            transform: Transform3D(position: SIMD3(-15, 0, 12)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 36, height: 24))
        )
        let rightHalf = PartNode(
            name: "RightHalf",
            transform: Transform3D(position: SIMD3(15.2, 0, 12)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 36, height: 24))
        )
        var pinParts = [leftHalf, rightHalf]
        let evalBefore = pinParts.map { evaluator.evaluateTopLevel(part: $0) }
        let hit = FacePick(partID: leftHalf.id, worldPoint: SIMD3(0.1, 0, 12), worldNormal: SIMD3(1, 0, 0))
        let pinPreview = AssembloEngine.detectSeamConnectorPreview(
            hit: hit,
            parts: evalBefore,
            spec: AssembloConnectorSpec(kind: .alignmentPins, diameterMM: 4.0, lengthMM: 5.0, clearanceMM: 0.25)
        )
        XCTAssertNotNil(pinPreview)
        XCTAssertEqual(pinPreview?.points.count, 2, "Wide seam must place 2 anti-twist alignment pins")
        AssembloEngine.applyConnector(preview: pinPreview!, parts: &pinParts, evaluatedParts: evalBefore)

        let evalAfterPins = pinParts.map { evaluator.evaluateTopLevel(part: $0) }
        XCTAssertTrue(evalAfterPins[0].isWatertight && evalAfterPins[1].isWatertight, "Both pinned halves must remain 100% watertight")
        XCTAssertGreaterThan(evalAfterPins[0].solid.volume, evalBefore[0].solid.volume, "Part A must gain protruding dowel pin volume")
        XCTAssertLessThan(evalAfterPins[1].solid.volume, evalBefore[1].solid.volume, "Part B must have matching recessed sockets")
        let pinOverlap = evalAfterPins[0].solid.intersecting(evalAfterPins[1].solid).volume
        XCTAssertEqual(pinOverlap, 0.0, accuracy: 0.02, "Alignment pins must nest inside Part B's clearance sockets with 0.00 mm³ collision!")

        // 2. Magnet Pockets across a top/bottom seam
        var magParts = [leftHalf, rightHalf]
        let magPrev = AssembloEngine.detectSeamConnectorPreview(
            hit: hit,
            parts: evalBefore,
            spec: AssembloConnectorSpec(kind: .magnetPockets, diameterMM: 6.0, lengthMM: 2.2, clearanceMM: 0.2)
        )!
        AssembloEngine.applyConnector(preview: magPrev, parts: &magParts, evaluatedParts: evalBefore)
        let evalAfterMags = magParts.map { evaluator.evaluateTopLevel(part: $0) }
        XCTAssertTrue(evalAfterMags[0].isWatertight && evalAfterMags[1].isWatertight)
        XCTAssertLessThan(evalAfterMags[0].solid.volume, evalBefore[0].solid.volume)
        XCTAssertLessThan(evalAfterMags[1].solid.volume, evalBefore[1].solid.volume)

        // 3. Assembled ↔ Print Bed Layout persistence & round-trip via AICADEngine + Codable
        var doc = DesignDocument(name: "AssemblyDemo", parts: [leftHalf, rightHalf])
        doc.parts[1].transform.position = SIMD3(0, 0, 36.2) // Stacked on top!
        let origPos = doc.parts[1].transform.position

        let toBed = AICADExecutor.execute(
            actions: [AICADAction(type: "assemblo_layout", params: ["mode": .string("printBed")])],
            in: &doc,
            selectedPartIDs: [],
            selectedHoleID: nil,
            evaluator: evaluator
        )
        XCTAssertTrue(toBed.didModifyDocument)
        XCTAssertTrue(doc.isPrintLayoutActive)
        XCTAssertEqual(doc.assembledPoseSnapshots.count, 2)
        let evBed = evaluator.evaluate(document: doc)
        XCTAssertEqual(evBed[1].boundingBox.min.z, 0.0, accuracy: 0.05, "Print Bed layout must lay stacked part flat on Z = 0")

        // Verify JSON persistence of assembledPoseSnapshots!
        let encoded = try JSONEncoder().encode(doc)
        var decoded = try JSONDecoder().decode(DesignDocument.self, from: encoded)
        XCTAssertTrue(decoded.isPrintLayoutActive)
        XCTAssertEqual(decoded.assembledPoseSnapshots.count, 2)

        // Restore back to Assembled 3D view!
        let back = AICADExecutor.execute(
            actions: [AICADAction(type: "assemblo_layout", params: ["mode": .string("assembled")])],
            in: &decoded,
            selectedPartIDs: [],
            selectedHoleID: nil,
            evaluator: evaluator
        )
        XCTAssertTrue(back.didModifyDocument)
        XCTAssertFalse(decoded.isPrintLayoutActive)
        XCTAssertEqual(decoded.parts[1].transform.position.z, origPos.z, accuracy: 1e-4, "Restoring Assembled view must snap every part back to its exact 3D pose!")
    }

    // MARK: - ezy3D v1.5.0 Print Prep (Exact Footprint Brim, Mouse Ears, Breakaway Pillar/Tree Supports & Export)

    func testPrintPrepBrimMouseEarsBreakawaySupportsAndExportProduceWatertightSlicerFiles() throws {
        let evaluator = GeometryEvaluator()

        // Build an L-shaped overhang bridge (base on Z=0 + horizontal ceiling overhang at Z=20..26!)
        let pillar = PartNode(
            name: "BasePost",
            transform: Transform3D(position: SIMD3(-15, 0, 13)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 16, depth: 24, height: 26))
        )
        let roof = PartNode(
            name: "OverhangRoof",
            transform: Transform3D(position: SIMD3(5, 0, 23)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 32, depth: 24, height: 6))
        )
        let bracket = PartNode(
            name: "ClampBracket",
            content: .boolean(op: .union, children: [pillar, roof]),
            holes: [
                HoleSpec(
                    name: "BottomHole",
                    shape: .circle,
                    diameter: 6.0,
                    isThrough: true,
                    surfacePoint: SIMD3(-15, 0, 0),
                    surfaceNormal: SIMD3(0, 0, -1)
                )
            ]
        )
        let evBracket = evaluator.evaluateTopLevel(part: bracket)
        XCTAssertTrue(evBracket.isWatertight)

        // 1. Exact Footprint Outer Brim (8 mm wide, 0.24 mm thick, outer-only keeps bottom hole clear!)
        let brimSpec = PrintPrepSpec(
            brim: PrintBrimSpec(isEnabled: true, style: .outerBrim, widthMM: 8.0, thicknessMM: 0.24, peelGapMM: 0.0, includeInnerHoles: false),
            supports: PrintSupportSpec(isEnabled: false)
        )
        let evalBrim = PrintPrepEngine.evaluate(spec: brimSpec, parts: [evBracket])
        XCTAssertTrue(evalBrim.hasBrim)
        XCTAssertTrue(evalBrim.brimSolid.isValid, "Brim solid must be 100% watertight")
        XCTAssertEqual(evalBrim.brimSolid.boundingBox.min.z, 0.0, accuracy: 0.01, "Brim must rest dead flat on Z = 0")
        XCTAssertEqual(evalBrim.brimSolid.boundingBox.max.z, 0.24, accuracy: 0.01)
        // BasePost X spans [-23, -7] -> 8 mm brim must span [-31, +1] (width 32 mm)
        XCTAssertEqual(evalBrim.brimSolid.boundingBox.size.x, 32.0, accuracy: 0.25)
        XCTAssertEqual(evalBrim.brimSolid.boundingBox.size.y, 40.0, accuracy: 0.25)

        // 2. Corner Mouse Ears on the 4 sharp corners of BasePost -> watertight & zero interior overlap!
        let earsSpec = PrintPrepSpec(
            brim: PrintBrimSpec(isEnabled: true, style: .mouseEars, thicknessMM: 0.24, peelGapMM: 0.12, earDiameterMM: 14.0),
            supports: PrintSupportSpec(isEnabled: false)
        )
        let evalEars = PrintPrepEngine.evaluate(spec: earsSpec, parts: [evBracket])
        XCTAssertTrue(evalEars.hasBrim)
        XCTAssertTrue(evalEars.brimSolid.isValid)
        XCTAssertEqual(evalEars.brimSolid.intersecting(evBracket.solid).volume, 0.0, accuracy: 0.02, "Mouse ears with peel gap must have 0.0 mm³ overlap inside model")

        // 3. Auto Breakaway Supports (Pillars AND Tree) under OverhangRoof -> 0.00 mm³ collision (exact 0.20 mm snap-off gap!)
        for style in PrintSupportStyle.allCases {
            let supSpec = PrintPrepSpec(
                brim: PrintBrimSpec(isEnabled: true, style: .outerBrim, widthMM: 6.0, thicknessMM: 0.24),
                supports: PrintSupportSpec(isEnabled: true, style: style, placement: .everywhere, overhangAngleDeg: 50.0, density: .normal, zGapMM: 0.20)
            )
            let evalSup = PrintPrepEngine.evaluate(spec: supSpec, parts: [evBracket])
            XCTAssertTrue(evalSup.hasSupports, "\(style.displayName) supports must detect OverhangRoof")
            XCTAssertGreaterThan(evalSup.supportContactCount, 0)
            XCTAssertTrue(evalSup.supportSolid.isValid, "\(style.displayName) support solid must be watertight")
            XCTAssertEqual(evalSup.supportSolid.boundingBox.min.z, 0.0, accuracy: 0.02, "Bed supports must ground cleanly on Z = 0")
            XCTAssertLessThanOrEqual(evalSup.supportSolid.boundingBox.max.z, 19.85, "Breakaway support tips must stop 0.20 mm below overhang Z = 20.0")
            let overlap = evalSup.supportSolid.intersecting(evBracket.solid).volume
            XCTAssertEqual(overlap, 0.0, accuracy: 0.02, "\(style.displayName) breakaway supports must NEVER fuse into the model (got \(overlap) mm³)!")
        }

        // 4. Baked .3MF & .STL Export + DesignDocument JSON Persistence
        let fullPrep = PrintPrepSpec(
            brim: PrintBrimSpec(isEnabled: true, style: .outerBrim, widthMM: 8.0, thicknessMM: 0.24),
            supports: PrintSupportSpec(isEnabled: true, style: .tree, placement: .everywhere, overhangAngleDeg: 50.0, zGapMM: 0.20)
        )
        let exportParts = PrintPrepEngine.exportParts(from: [evBracket], spec: fullPrep)
        XCTAssertEqual(exportParts.count, 3, "Export must include Model + Print Brim + Tree Supports")
        let stlData = try STLExporter.encodeBinary(parts: exportParts)
        let threeMFData = try ThreeMFExporter.encode(parts: exportParts)
        XCTAssertGreaterThan(stlData.count, 1000)
        XCTAssertGreaterThan(threeMFData.count, 500)

        let doc = DesignDocument(name: "PrepTest", parts: [bracket], printPrep: fullPrep)
        let enc = try JSONEncoder().encode(doc)
        let dec = try JSONDecoder().decode(DesignDocument.self, from: enc)
        XCTAssertEqual(dec.printPrep, fullPrep)

        // 5. Per-Object Brim & Supports Selection: Part A gets ONLY Supports, Part B gets ONLY Brim, Part C gets NEITHER!
        let partB = PartNode(
            name: "TallScrew",
            transform: Transform3D(position: SIMD3(60, 0, 15)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 30, diameter: 14))
        )
        let partC = PartNode(
            name: "FlatPad",
            transform: Transform3D(position: SIMD3(100, 0, 4)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 8, diameter: 26))
        )
        let evB = evaluator.evaluateTopLevel(part: partB)
        let evC = evaluator.evaluateTopLevel(part: partC)
        var selective = PrintPrepSpec()
        let allIDs = [bracket.id, partB.id, partC.id]
        selective.setBrim(enabled: true, for: [partB.id], allPartIDs: allIDs)
        selective.setSupports(enabled: true, for: [bracket.id], allPartIDs: allIDs)
        XCTAssertFalse(selective.brimApplies(to: bracket.id))
        XCTAssertTrue(selective.brimApplies(to: partB.id))
        XCTAssertFalse(selective.brimApplies(to: partC.id))
        XCTAssertTrue(selective.supportsApply(to: bracket.id))
        XCTAssertFalse(selective.supportsApply(to: partB.id))
        XCTAssertFalse(selective.supportsApply(to: partC.id))

        let evalSel = PrintPrepEngine.evaluate(spec: selective, parts: [evBracket, evB, evC])
        XCTAssertEqual(evalSel.brimPartCount, 1, "Only TallScrew must receive a brim")
        XCTAssertEqual(evalSel.brimSolid.boundingBox.center.x, 60.0, accuracy: 0.3, "Brim must sit strictly around TallScrew (X = 60)")
        XCTAssertTrue(evalSel.hasSupports, "ClampBracket must receive supports")
        XCTAssertLessThan(evalSel.supportSolid.boundingBox.max.x, 30.0, "Supports must only be generated under ClampBracket, never TallScrew or FlatPad")
    }

    // MARK: - ezy3D v1.6.0 AI Smart Supports Tests (6-Orientation Optimization, Bridge-Skip & Surgical Pins)

    func testSmartSupportsFindsZeroSupportOrientationSkipsShortBridgesAndCutsSupportCount() throws {
        let evaluator = GeometryEvaluator()

        // 1. Upside-down T-bracket (massive overhang upright, ZERO overhangs when flipped or laid on its side!)
        let stem = PartNode(
            name: "Stem",
            transform: Transform3D(position: SIMD3(0, 0, 12)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 12, depth: 18, height: 24))
        )
        let wideTop = PartNode(
            name: "WideTop",
            transform: Transform3D(position: SIMD3(0, 0, 27)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 64, depth: 36, height: 6))
        )
        let tBracket = PartNode(
            name: "TBracket",
            content: .boolean(op: .union, children: [stem, wideTop])
        )

        // 2. Threaded bolt (must stay upright even if sideways had fewer overhangs!) + narrow base -> needs Brim!
        var bolt = PartNode(
            name: "VerticalBolt",
            transform: Transform3D(position: SIMD3(65, 0, 18)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 36, diameter: 14))
        )
        bolt.thread = ThreadSpec(pitch: 2.0, depth: 0.7)

        var doc = DesignDocument(name: "SmartTest", parts: [tBracket, bolt])
        let evals = evaluator.evaluate(document: doc)

        let plan = SmartSupportAnalyzer.analyzeScene(parts: evals, currentSpec: doc.printPrep)
        XCTAssertEqual(plan.parts.count, 2)
        XCTAssertGreaterThan(plan.currentSupportCount, plan.optimizedSupportCount, "Smart surgical pins must drastically cut dense grid support count!")
        XCTAssertTrue(plan.anyReorientationRecommended, "TBracket must recommend flipping or laying flat to eliminate overhangs")

        let tRec = plan.parts.first { $0.partName == "TBracket" }!
        XCTAssertTrue(tRec.reorientSavesSupports)
        XCTAssertEqual(tRec.recommendedFaceToBed, "top", "Flipping TBracket onto its wide top face eliminates all overhangs!")

        let boltRec = plan.parts.first { $0.partName == "VerticalBolt" }!
        XCTAssertTrue(boltRec.hasVerticalThreads)
        XCTAssertFalse(boltRec.reorientSavesSupports, "Threaded bolt must stay upright so threads print round!")
        XCTAssertTrue(boltRec.recommendedBrim, "Tall narrow vertical bolt must automatically recommend a Brim!")

        // Verify AI JSON merge preserves overrides cleanly
        let mockAIJSON = """
        {
          "headline": "Flip TBracket + Brim Bolt",
          "summary": "Flipping TBracket eliminates all supports completely.",
          "supportStyle": "tree",
          "brimStyle": "outerBrim",
          "slicerTip": "Print 4 walls on the bolt.",
          "parts": [
            { "partName": "TBracket", "recommendedFaceToBed": "top", "recommendedBrim": false, "reason": "Flip wide top onto bed for 0 supports" },
            { "partName": "VerticalBolt", "recommendedFaceToBed": "bottom", "recommendedBrim": true, "reason": "Keep threads vertical with 8mm brim" }
          ]
        }
        """
        let merged = SmartSupportAnalyzer.mergingAIAdvice(jsonText: mockAIJSON, into: plan)
        XCTAssertEqual(merged.headline, "Flip TBracket + Brim Bolt")

        // Apply with re-orientation -> TBracket flips cleanly onto Z = 0 with 0.0% overhangs and 0 supports!
        let applyMsg = SmartSupportAnalyzer.applyPlan(merged, to: &doc, evaluator: evaluator, applyReorientations: true)
        XCTAssertTrue(applyMsg.contains("TBracket"))
        let afterEvals = evaluator.evaluate(document: doc)
        let afterT = afterEvals.first { $0.node.name == "TBracket" }!
        XCTAssertEqual(afterT.boundingBox.min.z, 0.0, accuracy: 0.05, "Re-oriented part must sit flush on Z = 0")
        let afterReport = PrintabilityAnalyzer.analyze(parts: [afterT], bed: doc.printBed, overhangThresholdDeg: 50.0)
        XCTAssertFalse(afterReport.needsSupports, "Flipped TBracket must now print 100% support-free!")
        XCTAssertEqual(doc.printPrep.supports.manualPins.count, 0, "Flipped TBracket + vertical bolt need ZERO support pins!")
        XCTAssertTrue(doc.printPrep.brimApplies(to: bolt.id), "VerticalBolt must receive selective Brim")
        XCTAssertFalse(doc.printPrep.brimApplies(to: tBracket.id), "Wide flipped TBracket needs no Brim")
    }

    func testPrintBedLibraryRemembersLastBedAndManagesCustomBeds() throws {
        let suiteName = "ezy3d.test.bedlib.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Default fallback before any selection
        XCTAssertEqual(PrintBedLibrary.lastSelectedBed(defaults: defaults), .standard220)
        XCTAssertTrue(PrintBedLibrary.customBeds(defaults: defaults).isEmpty)

        // Save and recall last chosen bed
        let k2Pro = PrintBedSpec(name: "K2 Pro · 300 × 300 mm", width: 300, depth: 300, height: 300)
        PrintBedLibrary.saveLastSelectedBed(k2Pro, defaults: defaults)
        XCTAssertEqual(PrintBedLibrary.lastSelectedBed(defaults: defaults), k2Pro)

        // Add custom beds (verifying formatting & clamping)
        let custom1 = PrintBedLibrary.addCustomBed(name: "Neptune 4 Max", width: 420, depth: 420, height: 480, defaults: defaults)
        XCTAssertTrue(custom1.isCustom)
        XCTAssertEqual(custom1.name, "Neptune 4 Max")
        XCTAssertEqual(custom1.subtitle, "420 × 420 × 480 mm")
        XCTAssertEqual(custom1.spec.width, 420)
        XCTAssertEqual(custom1.spec.depth, 420)
        XCTAssertEqual(custom1.spec.height, 480)

        let custom2 = PrintBedLibrary.addCustomBed(name: "  ", width: 30, depth: 1200, height: 200, defaults: defaults)
        XCTAssertEqual(custom2.spec.width, 50, "Width must clamp to >= 50 mm")
        XCTAssertEqual(custom2.spec.depth, 1000, "Depth must clamp to <= 1000 mm")
        XCTAssertEqual(PrintBedLibrary.customBeds(defaults: defaults).count, 2)
        XCTAssertEqual(PrintBedLibrary.allBeds(defaults: defaults).count, PrintBedPreset.all.count + 2)

        // Delete a custom bed
        PrintBedLibrary.deleteCustomBed(id: custom2.id, defaults: defaults)
        XCTAssertEqual(PrintBedLibrary.customBeds(defaults: defaults).count, 1)
        XCTAssertEqual(PrintBedLibrary.customBeds(defaults: defaults).first?.id, custom1.id)

        // Verify AI/MCP set_print_bed resolves "k2pro" cleanly
        var doc = DesignDocument()
        let rep = AICADExecutor.execute(
            actions: [AICADAction(type: "set_print_bed", params: ["preset": .string("k2pro")])],
            in: &doc,
            selectedPartIDs: [],
            selectedHoleID: nil,
            evaluator: GeometryEvaluator()
        )
        XCTAssertTrue(rep.didModifyDocument)
        XCTAssertEqual(doc.printBed.width, 300.0, accuracy: 0.1)
        XCTAssertEqual(doc.printBed.depth, 300.0, accuracy: 0.1)
        XCTAssertEqual(doc.printBed.height, 300.0, accuracy: 0.1)
    }

    func testMultiBedLayoutPrintabilityAutoPackAndDocumentRoundTrip() throws {
        let bed = PrintBedSpec(name: "K2 Pro · 300 × 300 mm", width: 300, depth: 300, height: 300)
        // Plate centers: row 0 -> X = 0, 345, 690; row 1 -> Y = 345
        XCTAssertEqual(bed.plateCenterXY(index: 0), SIMD2<Double>(0, 0))
        XCTAssertEqual(bed.plateCenterXY(index: 1), SIMD2<Double>(345, 0))
        XCTAssertEqual(bed.plateCenterXY(index: 2), SIMD2<Double>(690, 0))
        XCTAssertEqual(bed.plateCenterXY(index: 3), SIMD2<Double>(0, 345))

        // 3 huge 270×260 parts cannot fit on 1 bed, but pack cleanly onto 3 side-by-side beds!
        let p1 = PartNode(name: "Cabinet", transform: Transform3D(position: SIMD3(0, 0, 20)), content: .primitive(PrimitiveSpec(kind: .box, width: 270, depth: 260, height: 40)))
        let p2 = PartNode(name: "Drawer", transform: Transform3D(position: SIMD3(0, 0, 20)), content: .primitive(PrimitiveSpec(kind: .box, width: 265, depth: 255, height: 40)))
        let p3 = PartNode(name: "Divider", transform: Transform3D(position: SIMD3(0, 0, 20)), content: .primitive(PrimitiveSpec(kind: .box, width: 250, depth: 250, height: 40)))

        var doc = DesignDocument(name: "MultiBedTest", printBed: bed, bedCount: 3, parts: [p1, p2, p3])
        let evaluator = GeometryEvaluator()
        let evalsBefore = evaluator.evaluate(document: doc)

        let packed = BedAutoPacker.packFlatOnBed(parts: &doc.parts, evaluatedParts: evalsBefore, bed: bed, bedCount: 3, gapMM: 6.0)
        XCTAssertEqual(packed.packedCount, 3)
        XCTAssertTrue(packed.fitsOnBed, "3 large parts must fit cleanly across 3 side-by-side 300 mm beds")

        let evalsAfter = evaluator.evaluate(document: doc)
        let repMulti = PrintabilityAnalyzer.analyze(parts: evalsAfter, bed: bed, bedCount: 3)
        XCTAssertTrue(repMulti.fitsOnBed, "PrintabilityAnalyzer must recognize parts on Bed 1, Bed 2, and Bed 3")

        let repSingle = PrintabilityAnalyzer.analyze(parts: evalsAfter, bed: bed, bedCount: 1)
        XCTAssertFalse(repSingle.fitsOnBed, "Parts placed on Beds 2 & 3 must not report fitsOnBed when bedCount == 1")

        // Verify each part landed on a distinct plate (0, 1, 2)
        let assignedPlates = Set(evalsAfter.compactMap { bed.fitsAnyPlate(box: $0.boundingBox, bedCount: 3) })
        XCTAssertEqual(assignedPlates, Set([0, 1, 2]))

        // Verify Codable persistence of bedCount + MCP set_print_bed(bedCount:)
        let data = try JSONEncoder().encode(doc)
        let decoded = try JSONDecoder().decode(DesignDocument.self, from: data)
        XCTAssertEqual(decoded.bedCount, 3)

        let mcpRep = AICADExecutor.execute(
            actions: [AICADAction(type: "set_print_bed", params: ["bedCount": .number(4)])],
            in: &doc,
            selectedPartIDs: [],
            selectedHoleID: nil,
            evaluator: evaluator
        )
        XCTAssertTrue(mcpRep.didModifyDocument)
        XCTAssertEqual(doc.bedCount, 4)
    }

    func testSurfaceMountedSupportsHaveWideBreakawayFeetAndCrossBracedScaffoldSkippingHoles() throws {
        // 1. Single tall surface-mounted pillar (37 mm tall on a Z = 38 mm plastic shelf)
        let tallSurf = PrintPrepEngine.buildTaperedPillar(
            basePoint: SIMD3<Double>(0, 0, 38.0),
            topPoint: SIMD3<Double>(0, 0, 75.3),
            shaftDia: 3.6,
            tipDia: 1.25,
            zGapMM: 0.20
        )
        XCTAssertTrue(tallSurf.isValid)
        // Must start at Z = 38.16 (tight peel gap) and stop at Z = 75.10 (easy-snap top gap)
        XCTAssertEqual(tallSurf.boundingBox.min.z, 38.16, accuracy: 0.05)
        XCTAssertEqual(tallSurf.boundingBox.max.z, 75.10, accuracy: 0.05)
        // Wide flat breakaway foot pad (>= 6.2 mm wide instead of a fragile 1.25 mm pinpoint!)
        XCTAssertGreaterThanOrEqual(tallSurf.boundingBox.size.x, 6.2, "Surface-mounted support must have a wide flat breakaway foot pad!")
        XCTAssertGreaterThanOrEqual(tallSurf.boundingBox.size.y, 6.2)

        // 2. Four surface pillars straddling an open Ø 18 mm hole on a flat Z = 38 mm ledge
        let evaluator = GeometryEvaluator()
        let shelf = PartNode(
            name: "ClampArm",
            transform: Transform3D(position: SIMD3<Double>(0, 0, 32)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 54, depth: 44, height: 12)),
            holes: [HoleSpec(name: "M18Hole", shape: .circle, diameter: 18.0, isThrough: true, surfacePoint: SIMD3(0, 0, 6), surfaceNormal: SIMD3(0, 0, 1))]
        )
        let evShelf = evaluator.evaluateTopLevel(part: shelf)

        var prepSpec = PrintPrepSpec()
        prepSpec.supports.isEnabled = false
        prepSpec.supports.style = .tree
        prepSpec.supports.manualPins = [
            ManualSupportPin(worldTopPoint: SIMD3(-13.0, -11.5, 75.3), baseZ: 38.0, pillarDiameterMM: 3.6),
            ManualSupportPin(worldTopPoint: SIMD3(-13.0,  11.5, 75.3), baseZ: 38.0, pillarDiameterMM: 3.6),
            ManualSupportPin(worldTopPoint: SIMD3( 11.5, -11.5, 75.3), baseZ: 38.0, pillarDiameterMM: 3.6),
            ManualSupportPin(worldTopPoint: SIMD3( 11.5,  11.5, 75.3), baseZ: 38.0, pillarDiameterMM: 3.6)
        ]

        let evaluated = PrintPrepEngine.evaluate(spec: prepSpec, parts: [evShelf])
        XCTAssertTrue(evaluated.hasSupports)
        XCTAssertTrue(evaluated.supportSolid.isValid)
        // Cross-braced scaffold volume must exceed 4 standalone pillars (proving tie-bars & 49° X-braces built!)
        XCTAssertGreaterThan(evaluated.supportSolid.volume, tallSurf.volume * 4.0 + 180.0, "Tall surface pillars must be reinforced with base tie-bars & diagonal X-braces!")
        // Must NEVER collide with the open Ø 18 mm center hole!
        let holeCheckCyl = ManifoldSolid.cylinder(bottomDiameter: 16.0, topDiameter: 16.0, height: 60.0, segments: 24)
            .transformed(by: .translation(SIMD3(0, 0, 50)))
        let overlap = evaluated.supportSolid.intersecting(holeCheckCyl)
        XCTAssertLessThan(overlap.volume, 0.01, "Surface support braces must route cleanly around the open center hole with 0.00 mm³ intrusion!")
    }

    func testMergedSubNodeInspectionRaycastTextDiscoveryAndExtraction() throws {
        let evaluator = GeometryEvaluator()

        let baseBox = PartNode(
            name: "CupBase",
            transform: Transform3D(position: SIMD3(-20, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 30, height: 20)),
            texts: [
                TextAttachment(
                    text: "CUP",
                    fontStyle: .boldSans,
                    mode: .emboss,
                    sizeMM: 8.0,
                    depthMM: 1.5,
                    surfacePoint: SIMD3(0, 0, 10),
                    surfaceNormal: SIMD3(0, 0, 1)
                )
            ]
        )
        let sideArm = PartNode(
            name: "ClampArm",
            transform: Transform3D(position: SIMD3(20, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 30, depth: 20, height: 14)),
            holes: [
                HoleSpec(name: "ScrewHole", shape: .circle, diameter: 8.0, isThrough: true, surfacePoint: SIMD3(0, 0, 7), surfaceNormal: SIMD3(0, 0, 1))
            ]
        )
        let mergedText = PartNode.makeStandaloneText(
            spec: Text3DSpec(text: "VIP", fontStyle: .boldSans, sizeMM: 10.0, heightMM: 4.0, hasBackingPlate: false),
            color: .amber,
            positionXY: SIMD2(-20, -18)
        )

        var parts = [baseBox, sideArm, mergedText]
        let merged = DocumentOperations.mergeParts(ids: [baseBox.id, sideArm.id, mergedText.id], in: &parts)!
        XCTAssertEqual(parts.count, 1)

        // 1. Recursive sub-part listing discovers all 3 merged children
        let subs = DocumentOperations.collectSubNodes(in: merged)
        XCTAssertEqual(subs.count, 3)
        XCTAssertTrue(subs.contains { $0.id == baseBox.id && $0.textStampCount == 1 })
        XCTAssertTrue(subs.contains { $0.id == sideArm.id && $0.holeCount == 1 })
        XCTAssertTrue(subs.contains { $0.id == mergedText.id && $0.isStandaloneText })

        // 2. Editable text discovery finds BOTH the stamped text AND the merged standalone 3D text!
        let texts = DocumentOperations.collectEditableTexts(in: merged)
        XCTAssertEqual(texts.count, 2)
        XCTAssertTrue(texts.contains { $0.displayText == "CUP" })
        XCTAssertTrue(texts.contains { $0.displayText == "VIP" })

        // 3. Exact sub-node raycast identifies which merged child is directly under the cursor!
        let hitArm = evaluator.findClickedSubNodeID(
            in: merged,
            rayOrigin: SIMD3(28, 0, 80),
            rayDirection: SIMD3(0, 0, -1)
        )
        XCTAssertEqual(hitArm, sideArm.id, "Raycast over ClampArm must identify ClampArm inside the merged union")

        let hitBase = evaluator.findClickedSubNodeID(
            in: merged,
            rayOrigin: SIMD3(-20, 0, 80),
            rayDirection: SIMD3(0, 0, -1)
        )
        XCTAssertEqual(hitBase, baseBox.id, "Raycast over CupBase must identify CupBase inside the merged union")

        // 4. Editing text inside a merged sub-part non-destructively preserves watertightness!
        let stampID = baseBox.texts[0].id
        DocumentOperations.updateNode(id: baseBox.id, in: &parts) { node in
            if let idx = node.texts.firstIndex(where: { $0.id == stampID }) {
                node.texts[idx].text = "USAMA"
            }
        }
        let updatedTexts = DocumentOperations.collectEditableTexts(in: parts[0])
        XCTAssertTrue(updatedTexts.contains { $0.displayText == "USAMA" })
        let evMerged = evaluator.evaluateTopLevel(part: parts[0])
        XCTAssertTrue(evMerged.isWatertight && !evMerged.solid.isEmpty)

        // 5. Extracting a copy of a merged child preserves its exact world coordinates!
        let extracted = DocumentOperations.extractSubNodeCopy(nodeID: sideArm.id, in: parts[0])
        XCTAssertNotNil(extracted)
        XCTAssertNotEqual(extracted!.id, sideArm.id)
        XCTAssertEqual(extracted!.transform.position.x, 20.0, accuracy: 0.1)
        XCTAssertEqual(extracted!.transform.position.z, 10.0, accuracy: 0.1)
    }

    func testCommandDoubleTapDetectorAndQuickToolRingPlacement() throws {
        var det = CommandDoubleTapDetector()

        // 1. Clean double-tap ⌘ ⌘ triggers on second release
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: true, otherModifiersPressed: false, timestamp: 1.00))
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: false, otherModifiersPressed: false, timestamp: 1.08))
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: true, otherModifiersPressed: false, timestamp: 1.22))
        XCTAssertTrue(det.handleFlagsChanged(commandPressed: false, otherModifiersPressed: false, timestamp: 1.30))

        // 2. Third tap right after must NOT re-trigger immediately (requires a fresh pair)
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: true, otherModifiersPressed: false, timestamp: 1.40))
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: false, otherModifiersPressed: false, timestamp: 1.46))

        // 3. Slow tap (> 0.38s gap) must NOT trigger
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: true, otherModifiersPressed: false, timestamp: 2.10))
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: false, otherModifiersPressed: false, timestamp: 2.18))

        // 4. Shortcut like ⌘Z (keyDown during hold) invalidates the tap cleanly
        det.reset()
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: true, otherModifiersPressed: false, timestamp: 5.00))
        det.handleNonModifierInput()
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: false, otherModifiersPressed: false, timestamp: 5.10))
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: true, otherModifiersPressed: false, timestamp: 5.20))
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: false, otherModifiersPressed: false, timestamp: 5.26))

        // 5. Modifier chord (⌘+Shift) must NOT trigger
        det.reset()
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: true, otherModifiersPressed: true, timestamp: 6.00))
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: false, otherModifiersPressed: false, timestamp: 6.08))
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: true, otherModifiersPressed: false, timestamp: 6.20))
        XCTAssertFalse(det.handleFlagsChanged(commandPressed: false, otherModifiersPressed: false, timestamp: 6.26))

        // 6. Placement math: inside viewport -> at pointer; edge -> clamped; outside -> viewport center!
        let vp = CGSize(width: 1000, height: 700)
        let atPointer = QuickToolRingLayout.resolvedCenter(pointer: CGPoint(x: 480, y: 310), isPointerInsideViewport: true, viewportSize: vp, outerRadius: 196)
        XCTAssertEqual(atPointer.x, 480, accuracy: 0.1)
        XCTAssertEqual(atPointer.y, 310, accuracy: 0.1)

        let clampedCorner = QuickToolRingLayout.resolvedCenter(pointer: CGPoint(x: 15, y: 20), isPointerInsideViewport: true, viewportSize: vp, outerRadius: 196)
        XCTAssertEqual(clampedCorner.x, 196, accuracy: 0.1)
        XCTAssertEqual(clampedCorner.y, 196, accuracy: 0.1)

        let outsideFallback = QuickToolRingLayout.resolvedCenter(pointer: CGPoint(x: 480, y: 310), isPointerInsideViewport: false, viewportSize: vp, outerRadius: 196)
        XCTAssertEqual(outsideFallback.x, 500, accuracy: 0.1)
        XCTAssertEqual(outsideFallback.y, 350, accuracy: 0.1)

        let topItem = QuickToolRingLayout.itemOffset(index: 0, count: 17, radius: 158)
        XCTAssertEqual(topItem.x, 0, accuracy: 0.1)
        XCTAssertEqual(topItem.y, -158, accuracy: 0.1)
    }

    func testUnifiedMergedCollectorsSurfaceAllChildPartsAndAttachments() throws {
        let partA = PartNode(
            name: "Jaw",
            transform: Transform3D(position: SIMD3(0, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 40, depth: 30, height: 12)),
            holes: [HoleSpec(name: "MountHole", shape: .circle, diameter: 6, isThrough: true, surfacePoint: SIMD3(0, 0, 6), surfaceNormal: SIMD3(0, 0, 1))],
            texts: [TextAttachment(text: "HELLO", surfacePoint: SIMD3(0, 0, 6), surfaceNormal: SIMD3(0, 0, 1))],
            honeycombs: [HoneycombAttachment(surfaceNormal: SIMD3(1, 0, 0))],
            sweetTeeth: [SweetTeethAttachment(name: "Grip", profile: .grip, surfacePoint: SIMD3(0, 0, -6), surfaceNormal: SIMD3(0, 0, -1))]
        )
        let partB = PartNode(
            name: "Shaft",
            transform: Transform3D(position: SIMD3(0, 0, 26)),
            content: .primitive(PrimitiveSpec(kind: .cylinder, height: 20, diameter: 14)),
            thread: ThreadSpec(pitch: 2.0, depth: 0.7)
        )
        let cutter = PartNode(
            name: "Notch",
            transform: Transform3D(position: SIMD3(15, 0, 10)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 8, depth: 8, height: 12))
        )

        var parts = [partA, partB]
        let unioned = DocumentOperations.mergeParts(ids: [partA.id, partB.id], in: &parts)!
        parts.append(cutter)
        let finalMerged = DocumentOperations.subtractParts(baseID: unioned.id, cutterIDs: [cutter.id], in: &parts)!

        let leaves = DocumentOperations.collectMergedLeafParts(in: finalMerged)
        XCTAssertEqual(leaves.count, 3)
        XCTAssertFalse(leaves.first { $0.node.id == partA.id }!.isCutter)
        XCTAssertEqual(leaves.first { $0.node.id == partB.id }!.node.thread?.pitch, 2.0)
        XCTAssertTrue(leaves.first { $0.node.id == cutter.id }!.isCutter)

        XCTAssertEqual(DocumentOperations.collectSweetTeeth(in: finalMerged).count, 1)
        XCTAssertEqual(DocumentOperations.collectSweetTeeth(in: finalMerged).first?.ownerName, "Jaw")
        XCTAssertEqual(DocumentOperations.collectHoneycombs(in: finalMerged).count, 1)
        XCTAssertEqual(DocumentOperations.collectTextStamps(in: finalMerged).count, 1)
        XCTAssertEqual(DocumentOperations.collectTextStamps(in: finalMerged).first?.item.text, "HELLO")
        XCTAssertEqual(DocumentOperations.collectHoles(in: finalMerged).count, 1)
    }

    func testMacOSArabicAndEnglishFontsExtrudeWatertight() throws {
        let catalog = SystemFontCatalog.shared
        XCTAssertGreaterThan(catalog.allFonts.count, 30, "Should discover installed macOS system fonts")
        XCTAssertGreaterThan(catalog.arabicFonts.count, 5, "Should discover Arabic-capable macOS fonts")
        XCTAssertTrue(SystemFontCatalog.containsArabic("أهلاً وسهلاً"))
        XCTAssertFalse(SystemFontCatalog.containsArabic("Hello World"))

        let evaluator = GeometryEvaluator()
        // Verify Arabic connected cursive glyphs extrude watertight across multiple built-in Arabic fonts
        let arabicSamples = ["Geeza Pro", "Damascus", "Baghdad", "Diwan Thuluth"]
        for fontName in arabicSamples where catalog.allFonts.contains(where: { $0.familyName == fontName }) {
            let spec = Text3DSpec(
                text: "هدية خاصة",
                fontStyle: .boldSans,
                customFontName: fontName,
                sizeMM: 12.0,
                heightMM: 2.5,
                hasBackingPlate: false
            )
            let node = PartNode.makeStandaloneText(spec: spec)
            let ev = evaluator.evaluateTopLevel(part: node)
            XCTAssertFalse(ev.solid.isEmpty, "Arabic text with \(fontName) should produce a solid")
            XCTAssertTrue(ev.isWatertight, "Arabic text with \(fontName) should be watertight")
            XCTAssertGreaterThan(ev.volumeMM3, 20.0, "Arabic text with \(fontName) should have non-trivial volume")
            // Verify cap-height normalization prevents Baghdad/KufiStandardGK from exploding in size
            XCTAssertLessThan(ev.boundingBox.size.y, 26.0, "Normalized height for \(fontName) should stay reasonable")
        }

        // Verify embossed Arabic text stamp on a card base stays watertight
        var card = PartNode(
            name: "Gift Card",
            transform: Transform3D(position: SIMD3(0, 0, 1.5)),
            content: .primitive(PrimitiveSpec(kind: .box, width: 90, depth: 56, height: 3))
        )
        card.texts = [
            TextAttachment(
                text: "مع خالص الحب",
                fontStyle: .serif,
                customFontName: "Geeza Pro",
                mode: .emboss,
                sizeMM: 10.0,
                depthMM: 1.4,
                surfacePoint: SIMD3(0, 0, 1.5),
                surfaceNormal: SIMD3(0, 0, 1)
            )
        ]
        let evCard = evaluator.evaluateTopLevel(part: card)
        XCTAssertTrue(evCard.isWatertight)
        XCTAssertGreaterThan(evCard.boundingBox.size.z, 4.0)

        // Verify English custom macOS script/display font & Codable round-trip
        let engSpec = Text3DSpec(
            text: "Gift Card",
            fontStyle: .serif,
            customFontName: "Snell Roundhand",
            sizeMM: 12.0,
            heightMM: 2.0,
            hasBackingPlate: false
        )
        let evEng = evaluator.evaluateTopLevel(part: PartNode.makeStandaloneText(spec: engSpec))
        XCTAssertFalse(evEng.solid.isEmpty)
        XCTAssertTrue(evEng.isWatertight)

        let data = try JSONEncoder().encode(engSpec)
        let decoded = try JSONDecoder().decode(Text3DSpec.self, from: data)
        XCTAssertEqual(decoded.customFontName, "Snell Roundhand")
    }

    @MainActor
    func testMCPScreenshotToolReturnsPNGImageContentAndMetadata() throws {
        final class MockRenderHost: MCPCADHost {
            func mcpGetSceneJSON() -> String { "{}" }
            func mcpGetPrintabilityJSON(overhangThresholdDeg: Double?) -> String { "{}" }
            func mcpRunTestModeloJSON(samples: Int, explodeFactor: Double, openInteractiveMode: Bool) -> String { "{}" }
            func mcpApplyCADActions(_ actions: [AICADAction], summaryTitle: String?) -> AICADExecutionReport {
                AICADExecutionReport(appliedSummaries: [], warnings: [], selectedPartIDs: [], didModifyDocument: false)
            }
            func mcpExportModel(format: String, path: String, selectedOnly: Bool) throws -> String { "" }
            func mcpSaveProject(path: String) throws -> String { "" }
            func mcpOpenProject(path: String) throws -> String { "" }
            func mcpImportFile(path: String) throws -> String { "" }
            func mcpUndo() -> Bool { false }
            func mcpRedo() -> Bool { false }
            func mcpClearScene() -> String { "" }
            func mcpSetCameraPreset(_ presetName: String) -> String { "" }
            func mcpRecordActivity(method: String, summary: String, isError: Bool) {}
            func mcpRenderScreenshot(view: String, width: Int, height: Int, showOverhangs: Bool?, savePath: String?) throws -> MCPRenderResult {
                XCTAssertEqual(view, "iso_back")
                XCTAssertEqual(width, 640)
                XCTAssertEqual(height, 420)
                XCTAssertEqual(showOverhangs, true)
                return MCPRenderResult(
                    pngData: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
                    width: width,
                    height: height,
                    view: view,
                    savedPath: savePath,
                    partCount: 3
                )
            }
        }

        let host = MockRenderHost()
        let listReq = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": "tools/list"])
        let listRes = MCPProtocolRouter.handleJSONRPC(body: listReq, host: host)
        let listJSON = try JSONSerialization.jsonObject(with: listRes.responseData!) as! [String: Any]
        let tools = ((listJSON["result"] as! [String: Any])["tools"] as! [[String: Any]])
        XCTAssertTrue(tools.contains(where: { ($0["name"] as? String) == "screenshot" }))

        let callReq = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0",
            "id": 2,
            "method": "tools/call",
            "params": [
                "name": "screenshot",
                "arguments": ["view": "iso_back", "width": 640, "height": 420, "showOverhangs": true]
            ]
        ])
        let callRes = MCPProtocolRouter.handleJSONRPC(body: callReq, host: host)
        let callJSON = try JSONSerialization.jsonObject(with: callRes.responseData!) as! [String: Any]
        let result = callJSON["result"] as! [String: Any]
        XCTAssertEqual(result["isError"] as? Bool, false)
        let content = result["content"] as! [[String: Any]]
        XCTAssertEqual(content.count, 2)
        XCTAssertEqual(content[0]["type"] as? String, "image")
        XCTAssertEqual(content[0]["mimeType"] as? String, "image/png")
        let decodedPNG = Data(base64Encoded: content[0]["data"] as! String)
        XCTAssertEqual(decodedPNG?.prefix(4), Data([0x89, 0x50, 0x4E, 0x47]))
        XCTAssertTrue((content[1]["text"] as? String)?.contains("\"view\":\"iso_back\"") == true)
    }

    func testSketchMeAutoSnap25DCarvingScrewFitAndGearMeshingBuildWatertightParts() throws {
        // 1. Freehand Auto-Snap recognizes a rough hand-drawn circle
        var circleStroke: [SIMD2<Double>] = []
        for i in 0..<24 {
            let a = (Double(i) / 24.0) * .pi * 2.0
            let jitter = (i % 2 == 0) ? 0.35 : -0.35
            circleStroke.append(SIMD2(cos(a) * (15.0 + jitter), sin(a) * (15.0 - jitter)))
        }
        let snappedCircle = SketchAutoSnap.classify(points: circleStroke, preferClosed: true, enableShapeSnap: true)
        if case .circle(_, let dia) = snappedCircle {
            XCTAssertEqual(dia, 30.0, accuracy: 1.5, "Rough 30 mm circle stroke must snap to clean circle")
        } else {
            XCTFail("Expected circle snap, got \(snappedCircle)")
        }

        // 2. Multi-Sketch 2.5D Assembly:
        //    - Sketch 1 ("Base Block"): 60x40x16 Top solid + Right-side 2.5D Carve Silhouette + M6 Screw Hole!
        //    - Sketch 2 ("Hardware"): M6 Screw connected via .screwFit arrow + 2 Meshing 20T/16T Herringbone Gears!
        let holeItem = SketchItem(
            plane: .top,
            kind: .screwHole,
            label: "Clamp Hole",
            geometry: .circle(center: SIMD2(12, 0), diameter: 6.4),
            thicknessMM: 16.0,
            isThrough: true,
            metricSize: .m6,
            screwHoleStyle: .printedThread,
            threadPitchMM: 1.0
        )
        let baseSolid = SketchItem(
            plane: .top,
            kind: .solid,
            label: "Base",
            geometry: .rectangle(center: .zero, size: SIMD2(60, 40), cornerRadius: 4),
            thicknessMM: 16.0,
            solidMode: .add
        )
        let rightCarve = SketchItem(
            plane: .right,
            kind: .solid,
            label: "Side Arch",
            geometry: .rectangle(center: SIMD2(0, 8), size: SIMD2(36, 16), cornerRadius: 3),
            thicknessMM: 70.0,
            solidMode: .carve
        )
        let sketchBase = SketchLayer(
            name: "Base Block",
            color: .studioBlue,
            items: [baseSolid, rightCarve, holeItem]
        )

        let screwItem = SketchItem(
            plane: .top,
            kind: .screw,
            label: "Fitting Bolt",
            geometry: .circle(center: SIMD2(45, 0), diameter: 4.0), // starts mismatched M4 -> arrow auto-fits to M6!
            metricSize: .m4,
            threadPitchMM: 0.7,
            screwLengthMM: 18.0
        )
        let gearA = SketchItem(
            plane: .top,
            kind: .gear,
            label: "Drive 20T",
            geometry: .circle(center: SIMD2(0, 50), diameter: 30.0),
            thicknessMM: 8.0,
            gearTeeth: 20,
            gearModuleMM: 1.5,
            gearStyle: .herringbone,
            gearBoreMM: 5.0
        )
        let gearB = SketchItem(
            plane: .top,
            kind: .gear,
            label: "Mate 16T",
            geometry: .circle(center: SIMD2(35, 50), diameter: 24.0), // rough drag position -> arrow auto-snaps exact CD!
            thicknessMM: 8.0,
            gearTeeth: 16,
            gearModuleMM: 1.5,
            gearStyle: .herringbone,
            gearBoreMM: 5.0
        )
        let sketchGear = SketchLayer(
            name: "Gears & Bolt",
            color: .amber,
            items: [screwItem, gearA, gearB]
        )

        let connScrew = SketchConnection(
            kind: .screwFit,
            fromSketchID: sketchGear.id,
            fromItemID: screwItem.id,
            toSketchID: sketchBase.id,
            toItemID: holeItem.id,
            viewPlane: .top,
            label: "Bolt fits base hole"
        )
        let connGears = SketchConnection(
            kind: .gearMesh,
            fromSketchID: sketchGear.id,
            fromItemID: gearA.id,
            toSketchID: sketchGear.id,
            toItemID: gearB.id,
            viewPlane: .top,
            label: "Meshing drive pair"
        )

        let sketchDoc = SketchDocument(
            sketches: [sketchBase, sketchGear],
            connections: [connScrew, connGears],
            globalPrompt: "Test multi-sketch assembly"
        )

        let evaluator = GeometryEvaluator()
        let report = SketchMeBuilder.build(document: sketchDoc, evaluator: evaluator)
        XCTAssertGreaterThanOrEqual(report.generatedParts.count, 4, "Should generate carved base, auto-fitted bolt, and 2 meshing gears")
        XCTAssertEqual(report.appliedConnections.count, 2, "Both screwFit and gearMesh arrows must execute")
        XCTAssertTrue(report.appliedConnections[0].contains("6.0 mm"), "Screw arrow must auto-resize M4 bolt to match M6 screw hole")

        // Every generated 3D part must evaluate watertight and rest at Z >= 0!
        var evaluated: [EvaluatedPart] = []
        for part in report.generatedParts {
            let ev = evaluator.evaluateTopLevel(part: part)
            XCTAssertTrue(ev.isWatertight, "Sketch Me part '\(part.name)' must be 100% watertight")
            XCTAssertGreaterThanOrEqual(ev.boundingBox.min.z, -0.1, "Part '\(part.name)' must sit cleanly on/above bed")
            evaluated.append(ev)
        }

        // Verify the two arrow-meshed herringbone gears have 0.0 mm³ tooth interference!
        let gears = evaluated.filter { $0.node.name.contains("20T") || $0.node.name.contains("16T") }
        XCTAssertEqual(gears.count, 2)
        let gearCollision = gears[0].solid.intersecting(gears[1].solid).volume
        XCTAssertEqual(gearCollision, 0.0, accuracy: 0.05, "Arrow-connected gears must mesh with 0.0 mm³ collision")

        // Verify .ezy3d project round-trip preserves full multi-sketch workspace losslessly!
        let doc = DesignDocument(name: "SketchMeRoundtrip", parts: report.generatedParts, sketchStudio: sketchDoc)
        let encoded = try ProjectFileIO.encode(document: doc)
        let decoded = try ProjectFileIO.decode(from: encoded)
        XCTAssertEqual(decoded.sketchStudio.sketches.count, 2)
        XCTAssertEqual(decoded.sketchStudio.connections.count, 2)
        XCTAssertEqual(decoded.sketchStudio.globalPrompt, "Test multi-sketch assembly")
    }

    @MainActor
    func testSketchMeReferenceImageCalibrationHeadlessRenderAndMCPGetSketch() throws {
        // 1. Create a tiny valid PNG reference image in memory & import via SketchImageCodec
        let dummyOverview = SketchMeRenderer.renderAssemblyOverviewPNG(document: SketchDocument(), width: 320, height: 240)
        guard let samplePNG = dummyOverview else {
            XCTFail("Expected headless overview PNG")
            return
        }
        guard var refImg = SketchImageCodec.makeReferenceImage(
            from: samplePNG,
            fileName: "phone_photo.png",
            targetWidthMM: 80.0
        ) else {
            XCTFail("Expected SketchImageCodec to decode PNG cleanly")
            return
        }
        XCTAssertEqual(refImg.widthMM, 80.0, accuracy: 0.1)
        XCTAssertEqual(refImg.heightMM, 60.0, accuracy: 0.5)

        // 2. Test 1-line real-world scale calibration (drawn 40 mm -> real 80 mm doubles calibrated image dimensions!)
        refImg.calibrateScale(drawnDistanceMM: 40.0, realWorldLengthMM: 80.0)
        XCTAssertEqual(refImg.widthMM, 160.0, accuracy: 0.1)
        XCTAssertEqual(refImg.heightMM, 120.0, accuracy: 0.5)

        // 3. Build a 2-sketch document with traced reference photo + arrow connection
        var s1 = SketchLayer(
            name: "Phone Body",
            color: .studioBlue,
            items: [SketchItem(plane: .front, kind: .solid, label: "Cradle", geometry: .rectangle(center: SIMD2(0, 40), size: SIMD2(80, 120), cornerRadius: 6), thicknessMM: 10)]
        )
        s1.setReferenceImage(refImg, for: .front)
        let s2 = SketchLayer(
            name: "Base Stand",
            color: .slate,
            items: [SketchItem(plane: .top, kind: .solid, label: "Foot", geometry: .rectangle(center: .zero, size: SIMD2(90, 80), cornerRadius: 4), thicknessMM: 8)]
        )
        let link = SketchConnection(kind: .hingeJoin, fromSketchID: s1.id, toSketchID: s2.id, label: "Tilting hinge")
        let sketchDoc = SketchDocument(sketches: [s1, s2], connections: [link], globalPrompt: "Trace phone photo", savedForMCPAt: Date())

        // 4. Verify MCP `get_sketch` returns rendered PNG sheets (overview + active views with photo!) + exact mm JSON blueprint
        final class MockSketchHost: MCPCADHost {
            let sketchDoc: SketchDocument
            init(_ doc: SketchDocument) { self.sketchDoc = doc }
            func mcpGetSceneJSON() -> String { "{}" }
            func mcpGetPrintabilityJSON(overhangThresholdDeg: Double?) -> String { "{}" }
            func mcpRunTestModeloJSON(samples: Int, explodeFactor: Double, openInteractiveMode: Bool) -> String { "{}" }
            func mcpApplyCADActions(_ actions: [AICADAction], summaryTitle: String?) -> AICADExecutionReport {
                AICADExecutionReport(appliedSummaries: [], warnings: [], selectedPartIDs: [], didModifyDocument: false)
            }
            func mcpExportModel(format: String, path: String, selectedOnly: Bool) throws -> String { "" }
            func mcpSaveProject(path: String) throws -> String { "" }
            func mcpOpenProject(path: String) throws -> String { "" }
            func mcpImportFile(path: String) throws -> String { "" }
            func mcpUndo() -> Bool { false }
            func mcpRedo() -> Bool { false }
            func mcpClearScene() -> String { "" }
            func mcpSetCameraPreset(_ presetName: String) -> String { "" }
            func mcpRecordActivity(method: String, summary: String, isError: Bool) {}
            func mcpGetSketchPackage(sketchName: String?, view: String, includeImages: Bool, width: Int, height: Int) -> SketchExportPackage {
                SketchMeRenderer.buildExportPackage(document: sketchDoc, sketchNameFilter: sketchName, viewMode: view, includeImages: includeImages, width: width, height: height)
            }
        }

        let host = MockSketchHost(sketchDoc)
        let reqData = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0",
            "id": 99,
            "method": "tools/call",
            "params": ["name": "get_sketch", "arguments": ["view": "all", "includeImages": true, "width": 640, "height": 420]]
        ])
        let res = MCPProtocolRouter.handleJSONRPC(body: reqData, host: host)
        let json = try JSONSerialization.jsonObject(with: res.responseData!) as! [String: Any]
        let result = json["result"] as! [String: Any]
        XCTAssertEqual(result["isError"] as? Bool, false)
        let content = result["content"] as! [[String: Any]]
        let imageBlocks = content.filter { ($0["type"] as? String) == "image" }
        let textBlock = content.last?["text"] as? String ?? ""

        // Expect 1 Assembly 3D Angled Overview + 2 active orthographic view sheets (Front w/ photo + Top)
        XCTAssertEqual(imageBlocks.count, 3, "Expected overview + Front (with photo) + Top rendered PNGs")
        for imgBlock in imageBlocks {
            XCTAssertEqual(imgBlock["mimeType"] as? String, "image/png")
            let bytes = Data(base64Encoded: imgBlock["data"] as! String)
            XCTAssertEqual(bytes?.prefix(4), Data([0x89, 0x50, 0x4E, 0x47]), "Every rendered sketch sheet must be a valid PNG")
        }
        XCTAssertTrue(textBlock.contains("phone_photo.png"), "Blueprint JSON must describe attached reference photo")
        XCTAssertTrue(textBlock.contains("Tilting hinge"), "Blueprint JSON must include cross-sketch arrow label")
        XCTAssertTrue(textBlock.contains("Phone Body"), "Blueprint JSON must include every sketch layer")
    }

    func testSketchMeUndoRedoStackRestoresShapesConnectionsAndPhotos() throws {
        var stack = UndoStack<SketchDocument>()
        var doc = SketchDocument()
        XCTAssertFalse(stack.canUndo)
        XCTAssertFalse(stack.canRedo)

        // Step 1: Draw a box on Top
        stack.record(doc)
        let box = SketchItem(plane: .top, kind: .solid, label: "Plate", geometry: .rectangle(center: .zero, size: SIMD2(50, 40), cornerRadius: 4))
        doc.sketches[0].items.append(box)
        XCTAssertTrue(stack.canUndo)
        XCTAssertEqual(doc.sketches[0].items.count, 1)

        // Step 2: Add a second sketch + connection arrow
        stack.record(doc)
        let s2 = SketchLayer(name: "Sketch 2", color: .amber)
        doc.sketches.append(s2)
        doc.connections.append(SketchConnection(kind: .hingeJoin, fromSketchID: doc.sketches[0].id, toSketchID: s2.id, label: "Fold"))
        XCTAssertEqual(doc.sketches.count, 2)
        XCTAssertEqual(doc.connections.count, 1)

        // ⌘Z undoes Step 2 cleanly
        guard let afterUndo1 = stack.undo(current: doc) else { XCTFail("Expected undo step"); return }
        doc = afterUndo1
        XCTAssertEqual(doc.sketches.count, 1)
        XCTAssertEqual(doc.connections.count, 0)
        XCTAssertEqual(doc.sketches[0].items.count, 1)
        XCTAssertTrue(stack.canRedo)

        // Second ⌘Z undoes Step 1 cleanly
        guard let afterUndo2 = stack.undo(current: doc) else { XCTFail("Expected second undo step"); return }
        doc = afterUndo2
        XCTAssertEqual(doc.sketches[0].items.count, 0)
        XCTAssertFalse(stack.canUndo)

        // ⇧⌘Z redoes Step 1 & Step 2 cleanly
        doc = try XCTUnwrap(stack.redo(current: doc))
        XCTAssertEqual(doc.sketches[0].items.count, 1)
        doc = try XCTUnwrap(stack.redo(current: doc))
        XCTAssertEqual(doc.sketches.count, 2)
        XCTAssertEqual(doc.connections.count, 1)
        XCTAssertFalse(stack.canRedo)
    }

    func testSketchMeDeleteSketchAndAngled3DRayPlaneDrawingRoundTrip() throws {
        // 1. Multi-sketch deletion cleans up linked connections and resets cleanly on the last remaining sketch (100% ⌘Z undoable)
        var stack = UndoStack<SketchDocument>()
        let box = SketchItem(plane: .top, kind: .solid, label: "Base", geometry: .rectangle(center: SIMD2(0, 0), size: SIMD2(60, 40), cornerRadius: 4), thicknessMM: 18)
        let s1 = SketchLayer(name: "Base", color: .studioBlue, offsetMM: SIMD3(10, -5, 0), items: [box])
        let s2 = SketchLayer(name: "Arm", color: .amber, offsetMM: SIMD3(55, 0, 12))
        let s3 = SketchLayer(name: "Cap", color: .sageGreen, offsetMM: SIMD3(0, 30, 20))
        let c12 = SketchConnection(kind: .hingeJoin, fromSketchID: s1.id, toSketchID: s2.id, label: "Arm Hinge")
        let c13 = SketchConnection(kind: .screwFit, fromSketchID: s1.id, toSketchID: s3.id, label: "Cap Screw")

        var doc = SketchDocument(sketches: [s1, s2, s3], connections: [c12, c13])

        // Delete middle sketch s2 -> removes s2 + c12, keeps s1, s3, c13
        stack.record(doc)
        let del2 = doc.deleteSketch(id: s2.id)
        XCTAssertFalse(del2.wasReset)
        XCTAssertEqual(doc.sketches.map(\.id), [s1.id, s3.id])
        XCTAssertEqual(doc.connections.map(\.id), [c13.id])
        XCTAssertEqual(del2.nextActiveID, s3.id)

        // Delete s3 -> leaves only s1 and 0 connections
        stack.record(doc)
        let del3 = doc.deleteSketch(id: s3.id)
        XCTAssertFalse(del3.wasReset)
        XCTAssertEqual(doc.sketches.map(\.id), [s1.id])
        XCTAssertTrue(doc.connections.isEmpty)
        XCTAssertEqual(del3.nextActiveID, s1.id)

        // Delete last remaining sketch s1 -> cleanly resets to an empty Sketch 1
        stack.record(doc)
        let delLast = doc.deleteSketch(id: s1.id)
        XCTAssertTrue(delLast.wasReset)
        XCTAssertEqual(doc.sketches.count, 1)
        XCTAssertEqual(doc.sketches[0].name, "Sketch 1")
        XCTAssertTrue(doc.sketches[0].items.isEmpty)
        XCTAssertEqual(delLast.nextActiveID, doc.sketches[0].id)

        // ⌘Z restores s1 and its box cleanly!
        doc = try XCTUnwrap(stack.undo(current: doc))
        XCTAssertEqual(doc.sketches.count, 1)
        XCTAssertEqual(doc.sketches[0].id, s1.id)
        XCTAssertEqual(doc.sketches[0].items.count, 1)

        // 2. Exact orthographic 3D Angled ray-plane unprojection across ALL 6 faces (< 1e-4 mm accuracy!)
        let angledDoc = SketchDocument(sketches: [s1, s2])
        let cam = SketchAngledCamera.fit(
            document: angledDoc,
            azimuth: 0.62,
            elevation: 0.46,
            explodeMM: 12.0,
            width: 960.0,
            height: 640.0
        )
        let localBounds = s1.estimatedLocalBounds3D()
        let worldOff = SketchAngledCamera.explodedOffset(for: s1, index: 0, visibleSketches: angledDoc.sketches, explodeMM: 12.0)
        let testUVs: [SIMD2<Double>] = [SIMD2(0, 0), SIMD2(-17.5, 24.25), SIMD2(31.4, -12.8)]

        for plane in SketchViewPlane.allCases {
            let depth = s1.faceDepthAlongNormal(for: plane, localBounds: localBounds)
            for uv in testUVs {
                let p3 = plane.point3D(uv: uv, depthAlongNormal: depth) + worldOff
                let screenPt = cam.toScreen(p3)
                guard let recovered = cam.rayIntersectPlane(
                    screenPt: screenPt,
                    plane: plane,
                    depthAlongNormal: depth,
                    sketchWorldOffset: worldOff
                ) else {
                    XCTFail("Expected valid ray-plane hit on \(plane.rawValue) face from angled isometric camera")
                    return
                }
                XCTAssertEqual(recovered.x, uv.x, accuracy: 1e-4, "U mismatch on \(plane.rawValue)")
                XCTAssertEqual(recovered.y, uv.y, accuracy: 1e-4, "V mismatch on \(plane.rawValue)")
            }
        }

        // 3. Edge-on safety guard: viewing Front plane (normal = 0,-1,0) from pure side (azimuth = π/2, elevation = 0 -> camForward = (-1,0,0)) returns nil
        let edgeCam = SketchAngledCamera(azimuth: .pi / 2.0, elevation: 0.0, mid2: .zero, scale: 4.0, viewportWidth: 800, viewportHeight: 600)
        XCTAssertNil(edgeCam.rayIntersectPlane(screenPt: SIMD2(400, 300), plane: .front, depthAlongNormal: 20, sketchWorldOffset: .zero))
        // Meanwhile Right plane (normal = 1,0,0) IS directly facing edgeCam (|dot| == 1.0) and hits cleanly!
        XCTAssertNotNil(edgeCam.rayIntersectPlane(screenPt: SIMD2(400, 300), plane: .right, depthAlongNormal: 30, sketchWorldOffset: .zero))
    }

    func testSketchMeFree2DMultiSideStrokesNotesRenderPackageAndProjectRoundTrip() throws {
        var doc = SketchDocument(studioMode: .free2D)
        doc.free2D.overallIdea = "Desk cable organizer box — AI decide height"
        doc.free2D.sizePolicy = .mixNotesAndAI

        // Draw freely on Top, Front, and Right sides
        let topRect = Free2DStroke(kind: .rectangle, points: [SIMD2(0.2, 0.2), SIMD2(0.8, 0.8)], color: .skyBlue, lineWidth: 4.0)
        let topPen = Free2DStroke(kind: .freehand, points: [SIMD2(0.3, 0.3), SIMD2(0.5, 0.4), SIMD2(0.7, 0.3)], color: .inkWhite, lineWidth: 3.0)
        let topDim = Free2DNote(position: SIMD2(0.5, 0.14), text: "120 mm wide", isDimension: true)
        let topNote = Free2DNote(position: SIMD2(0.5, 0.5), text: "Hollow + lid", isDimension: false)

        doc.free2D.mutateSheet(for: .top) {
            $0.strokes = [topRect, topPen]
            $0.notes = [topDim, topNote]
        }
        doc.free2D.mutateSheet(for: .front) {
            $0.strokes = [
                Free2DStroke(kind: .rectangle, points: [SIMD2(0.2, 0.3), SIMD2(0.8, 0.8)], color: .skyBlue, lineWidth: 4.0),
                Free2DStroke(kind: .circle, points: [SIMD2(0.42, 0.52), SIMD2(0.58, 0.68)], color: .coralRed, lineWidth: 3.5)
            ]
            $0.notes = [Free2DNote(position: SIMD2(0.5, 0.6), text: "USB-C slot", isDimension: false)]
        }
        doc.free2D.mutateSheet(for: .right) {
            $0.strokes = [Free2DStroke(kind: .arrow, points: [SIMD2(0.25, 0.5), SIMD2(0.65, 0.5)], color: .violet, lineWidth: 3.5, label: "Vents")]
            $0.notes = [Free2DNote(position: SIMD2(0.68, 0.5), text: "Honeycomb here", isDimension: false)]
        }

        XCTAssertEqual(doc.free2D.drawnSides, [.top, .front, .right])
        XCTAssertEqual(doc.free2D.totalStrokeCount, 5)
        XCTAssertEqual(doc.free2D.totalNoteCount, 4)
        XCTAssertTrue(doc.hasAnyContent)

        // Verify stroke eraser hit-testing accurately hits edges and misses far points
        XCTAssertTrue(topRect.hitTest(normalizedPoint: SIMD2(0.5, 0.2), tolerance: 0.025))
        XCTAssertFalse(topRect.hitTest(normalizedPoint: SIMD2(0.5, 0.5), tolerance: 0.025))
        XCTAssertTrue(topPen.hitTest(normalizedPoint: SIMD2(0.5, 0.4), tolerance: 0.025))

        // Verify headless 2D export package renders 1 storyboard overview + 3 drawn side PNGs + exact JSON!
        let pkg = SketchMeRenderer.buildExportPackage(document: doc, viewMode: "all", includeImages: true, width: 640, height: 420)
        XCTAssertEqual(pkg.sheets.count, 4, "Expected 1 All-Sides Storyboard + 3 drawn sides (Top, Front, Right)")
        for sheet in pkg.sheets {
            XCTAssertEqual(sheet.pngData.prefix(4), Data([0x89, 0x50, 0x4E, 0x47]), "Every 2D sheet must be a valid PNG")
        }
        XCTAssertTrue(pkg.blueprintJSON.contains("\"format\" : \"ezy3d-sketch-me-2d-free-v1\""))
        XCTAssertTrue(pkg.blueprintJSON.contains("\"mode\" : \"2d_free_sketch\""))
        XCTAssertTrue(pkg.blueprintJSON.contains("120 mm wide"))
        XCTAssertTrue(pkg.blueprintJSON.contains("Honeycomb here"))
        XCTAssertTrue(pkg.blueprintJSON.contains("Desk cable organizer box"))

        // Verify Undo/Redo + .ezy3d JSON round-trip preserves 2D mode, sides, strokes, and notes losslessly
        var undo = UndoStack<SketchDocument>()
        undo.record(doc)
        doc.free2D.clearSide(.right)
        XCTAssertEqual(doc.free2D.drawnSides, [.top, .front])
        doc = try XCTUnwrap(undo.undo(current: doc))
        XCTAssertEqual(doc.free2D.drawnSides, [.top, .front, .right])

        var design = DesignDocument(name: "Free2DProject", parts: [])
        design.sketchStudio = doc
        let encoded = try ProjectFileIO.encode(document: design)
        let decoded = try ProjectFileIO.decode(from: encoded)
        XCTAssertEqual(decoded.sketchStudio.studioMode, .free2D)
        XCTAssertEqual(decoded.sketchStudio.free2D.drawnSides, [.top, .front, .right])
        XCTAssertEqual(decoded.sketchStudio.free2D.totalNoteCount, 4)
        XCTAssertEqual(decoded.sketchStudio.free2D.sizePolicy, .mixNotesAndAI)

        // Verify semantic color legend is emitted in 2D blueprint JSON!
        XCTAssertTrue(pkg.blueprintJSON.contains("\"colorLegend\""))
        XCTAssertTrue(pkg.blueprintJSON.contains("Threaded or screw hole"))

        // Verify TRUE PARTIAL BRUSH ERASER:
        // 1) Erasing the middle of a horizontal line splits it into 2 surviving fragments right on the brush boundary!
        let line = Free2DStroke(kind: .line, points: [SIMD2(0.1, 0.5), SIMD2(0.9, 0.5)], color: .skyBlue, lineWidth: 4.0)
        let splitLine = line.erasingCircle(center: SIMD2(0.5, 0.5), radius: 0.05, aspectRatio: 1.0)
        XCTAssertEqual(splitLine.count, 2, "Erasing middle of a line must split it into 2 fragments, NOT delete the whole line!")
        XCTAssertEqual(splitLine[0].points.first!.x, 0.1, accuracy: 1e-4)
        XCTAssertEqual(splitLine[0].points.last!.x, 0.45, accuracy: 1e-3)
        XCTAssertEqual(splitLine[1].points.first!.x, 0.55, accuracy: 1e-3)
        XCTAssertEqual(splitLine[1].points.last!.x, 0.9, accuracy: 1e-4)

        // 2) Erasing one spot on the bottom edge of a Box leaves the rest of the Box intact as an open U-shape!
        let box = Free2DStroke(kind: .rectangle, points: [SIMD2(0.2, 0.2), SIMD2(0.8, 0.8)], color: .orangeScrewHole, lineWidth: 4.0)
        let carvedBox = box.erasingCircle(center: SIMD2(0.5, 0.8), radius: 0.06, aspectRatio: 1.0)
        XCTAssertFalse(carvedBox.isEmpty, "Erasing one edge of a Box must preserve the remaining walls!")
        XCTAssertTrue(carvedBox.allSatisfy { $0.color == .orangeScrewHole })

        // 3) Erasing far away from a stroke returns the exact untouched primitive verbatim!
        let untouched = box.erasingCircle(center: SIMD2(0.5, 0.5), radius: 0.04, aspectRatio: 1.0)
        XCTAssertEqual(untouched.count, 1)
        XCTAssertEqual(untouched[0].id, box.id)
        XCTAssertEqual(untouched[0].kind, .rectangle)
    }
}
