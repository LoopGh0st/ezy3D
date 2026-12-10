import AppKit
import Ezy3DCore
import MetalKit
import SwiftUI
import simd

struct ViewportContainerView: NSViewRepresentable {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> InteractiveMTKView {
        let mtkView = InteractiveMTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        mtkView.viewModel = viewModel
        mtkView.registerForDraggedTypes([.fileURL])
        if let renderer = MetalViewportRenderer(metalView: mtkView) {
            mtkView.renderer = renderer
            viewModel.offscreenRenderHandler = { [weak renderer] width, height, overrideCam, overrideSnap in
                renderer?.renderOffscreenPNG(
                    width: width,
                    height: height,
                    overrideCamera: overrideCam,
                    snapshotOverride: overrideSnap
                )
            }
            renderer.onCameraOrViewportChanged = { [weak mtkView] in
                guard let mtkView else { return }
                Task { @MainActor in
                    mtkView.viewModel?.viewportSize = mtkView.bounds.size
                }
            }
        }
        return mtkView
    }

    func updateNSView(_ mtkView: InteractiveMTKView, context: Context) {
        mtkView.viewModel = viewModel
        guard let renderer = mtkView.renderer else { return }
        viewModel.isDarkModeAppearance = (colorScheme == .dark)
        renderer.camera = viewModel.camera
        renderer.snapshot = RenderSceneSnapshot(
            evaluatedParts: viewModel.evaluatedParts,
            selectedPartIDs: viewModel.selectedPartIDs,
            selectedHoleID: viewModel.selectedHoleID,
            hoveredPartID: viewModel.hoveredPartID,
            hoveredHoleID: viewModel.hoveredHoleID,
            activeHoverHoleMesh: viewModel.toolMode == .hole ? viewModel.hoverHoleCandidate?.previewMesh : nil,
            activeHoverTextMesh: viewModel.toolMode == .text ? viewModel.hoverTextCandidate?.previewMesh : nil,
            activeHoverTextMode: viewModel.toolMode == .text ? viewModel.hoverTextCandidate?.localAttachment.mode : nil,
            activeHoverHoneycombMesh: viewModel.toolMode == .honeycomb ? viewModel.hoverHoneycombCandidate?.previewMesh : nil,
            activeHoverSweetTeethMesh: viewModel.toolMode == .sweetTeeth ? viewModel.hoverSweetTeethCandidate?.previewMesh : nil,
            activeHoverSweetTeethMode: viewModel.toolMode == .sweetTeeth ? viewModel.hoverSweetTeethCandidate?.localAttachment.mode : nil,
            activeHoleEdgeGuides: viewModel.activeHoleEdgeGuides,
            rotationGizmo: viewModel.rotationGizmoState,
            orientHoveredFace: viewModel.orientHoveredFace,
            stickAnchorFace: viewModel.stickAnchorFace,
            stickHoveredFace: viewModel.stickHoveredFace,
            hingeAnchorFace: viewModel.hingeAnchorFace,
            hingeHoveredFace: viewModel.hingeHoveredFace,
            hingeLivePreview: viewModel.hingeLivePreview,
            hoverHingeCandidate: viewModel.hoverHingeCandidate,
            activeHingeAxes: viewModel.activeSelectedHingeAxes,
            hoverSlideCandidate: viewModel.hoverSlideCandidate,
            activeSlideAxes: viewModel.activeSelectedSlideAxes,
            activeCutPlane: viewModel.activeCutDrag?.plane,
            cutTargetedPartIDs: viewModel.activeCutDrag?.targetedPartIDs ?? [],
            isFitHoleMode: viewModel.toolMode == .fitHole,
            fitTargetHoleID: viewModel.fitTargetHoleID,
            fitHoveredPartID: viewModel.fitHoveredPartID,
            bedSize: SIMD2<Double>(viewModel.document.printBed.width, viewModel.document.printBed.depth),
            bedCount: viewModel.document.bedCount,
            activeBedIndex: viewModel.activeBedIndex,
            isDarkMode: colorScheme == .dark,
            showOverhangHeatmap: viewModel.showOverhangHeatmap,
            overhangAngleDeg: viewModel.overhangThresholdDeg,
            sectionPlaneEnabled: viewModel.showSectionView,
            sectionAxis: viewModel.sectionAxis,
            sectionOffsetMM: viewModel.sectionOffsetMM,
            sectionFlipped: viewModel.sectionFlipped,
            measureStart: viewModel.measureStart,
            measureEnd: viewModel.measureEnd,
            measureHovered: viewModel.toolMode == .measure ? viewModel.measureHovered : nil,
            morphoBrushPick: viewModel.toolMode == .morpho ? viewModel.morphoHoveredPick : nil,
            morphoBrushRadiusMM: viewModel.morphoBrushRadiusMM,
            morphoBrushMode: viewModel.morphoBrushMode,
            isTestModeloMode: viewModel.toolMode == .testModelo,
            testPartTransforms: viewModel.toolMode == .testModelo ? viewModel.testPartTransforms : [:],
            testMechanisms: viewModel.toolMode == .testModelo ? viewModel.testMechanisms : [],
            testCollisionMeshes: viewModel.toolMode == .testModelo ? viewModel.testCollisionReport.collisions.map(\.renderMesh) : [],
            testCollidingPartIDs: viewModel.toolMode == .testModelo ? viewModel.testCollisionReport.collidingPartIDs : [],
            isAssembloMode: viewModel.toolMode == .assemblo,
            assembloPickedAnchor: viewModel.toolMode == .assemblo ? viewModel.assembloPickedAnchor : nil,
            assembloHoveredAnchor: viewModel.toolMode == .assemblo ? viewModel.assembloHoveredAnchor : nil,
            assembloSnapPreview: viewModel.toolMode == .assemblo ? viewModel.assembloSnapPreview : nil,
            assembloConnectorPreview: viewModel.toolMode == .assemblo ? viewModel.assembloConnectorPreview : nil,
            assembloCollisionMeshes: viewModel.toolMode == .assemblo ? viewModel.assembloCollisionReport.collisions.map(\.renderMesh) : [],
            printPrepBrimMesh: (!viewModel.evaluatedPrintPrep.brimRenderMesh.isEmpty && viewModel.toolMode != .testModelo) ? viewModel.evaluatedPrintPrep.brimRenderMesh : nil,
            printPrepSupportMesh: (!viewModel.evaluatedPrintPrep.supportRenderMesh.isEmpty && viewModel.toolMode != .testModelo) ? viewModel.evaluatedPrintPrep.supportRenderMesh : nil,
            isPrintPrepMode: viewModel.toolMode == .printPrep,
            hoveredSupportAnchor: viewModel.toolMode == .printPrep
                ? viewModel.evaluatedPrintPrep.supportAnchors.first(where: { $0.id == viewModel.hoveredSupportAnchorID })
                : nil,
            hoveredManualSupportTop: viewModel.toolMode == .printPrep ? viewModel.hoveredManualSupportPreview?.top : nil,
            hoveredManualSupportBaseZ: viewModel.toolMode == .printPrep ? (viewModel.hoveredManualSupportPreview?.baseZ ?? 0.0) : 0.0
        )
        if mtkView.bounds.size != viewModel.viewportSize && mtkView.bounds.width > 1 {
            DispatchQueue.main.async {
                viewModel.viewportSize = mtkView.bounds.size
            }
        }
        mtkView.needsDisplay = true
        mtkView.setNeedsDisplay(mtkView.bounds)
    }
}

final class InteractiveMTKView: MTKView {
    weak var viewModel: StudioViewModel?
    var renderer: MetalViewportRenderer?

    private enum DragMode {
        case none
        case orbit(lastPoint: CGPoint)
        case pan(lastPoint: CGPoint)
        case movePart(partID: UUID, planeZ: Double, startHitXY: SIMD2<Double>, initialPos: SIMD3<Double>, recordedUndo: Bool)
        case moveHole(partID: UUID, holeID: UUID, worldPlanePoint: SIMD3<Double>, worldPlaneNormal: SIMD3<Double>, startHitWorld: SIMD3<Double>, initialLocalPoint: SIMD3<Double>, recordedUndo: Bool)
        case rotatePart(partID: UUID, axis: RotationAxis, pivot: SIMD3<Double>, startAngleRad: Double, initialTransform: Transform3D, recordedUndo: Bool)
        case resizeHandle(handle: ResizeHandle, initialNode: PartNode, startT: Double, recordedUndo: Bool)
        case resizeHoleHandle(handle: HoleResizeHandle, initialHole: HoleSpec, startT: Double, recordedUndo: Bool)
        case cutLine(startPoint: CGPoint)
        case morphoSculpt(partID: UUID, lastWorldPoint: SIMD3<Double>, invertMode: Bool)
        case dragTestMechanism(
            handle: TestInteractiveHandle,
            anchorWorld: SIMD3<Double>,
            startPhase: Double,
            startT: Double,
            prevAngleRad: Double,
            accumAngleRad: Double,
            lastPhase: Double,
            lastTime: TimeInterval,
            smoothedVel: Double
        )
    }

    private var dragMode: DragMode = .none
    private var trackingArea: NSTrackingArea?
    private var rightMouseDownPoint: CGPoint?
    private var rightMouseDidDrag: Bool = false
    private var rightMouseControlHandled: Bool = false

    override var acceptsFirstResponder: Bool { true }

    /// Prevent macOS from opening a context menu when using Control + Left Click on resize dots.
    override func menu(for event: NSEvent) -> NSMenu? {
        nil
    }

    override func flagsChanged(with event: NSEvent) {
        MainActor.assumeIsolated {
            guard let vm = viewModel else { return }
            let ctrl = event.modifierFlags.contains(.control)
            if vm.isControlPressed != ctrl {
                vm.isControlPressed = ctrl
                if !ctrl && vm.activeResizeHandleID == nil {
                    vm.hoveredResizeHandleID = nil
                }
            }
        }
        super.flagsChanged(with: event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func layout() {
        super.layout()
        if let vm = viewModel, bounds.width > 1, bounds.height > 1 {
            Task { @MainActor in
                vm.viewportSize = self.bounds.size
            }
        }
        needsDisplay = true
        setNeedsDisplay(bounds)
    }

    private func topLeftPoint(from event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x, y: bounds.height - p.y)
    }

    // MARK: - Mouse Hover

    override func mouseEntered(with event: NSEvent) {
        let pt = topLeftPoint(from: event)
        MainActor.assumeIsolated {
            viewModel?.lastViewportMousePoint = pt
            viewModel?.isPointerInsideViewport = true
        }
    }

    override func mouseMoved(with event: NSEvent) {
        MainActor.assumeIsolated {
            guard let vm = viewModel else { return }
            let pt = topLeftPoint(from: event)
            vm.lastViewportMousePoint = pt
            vm.isPointerInsideViewport = true
            let ray = vm.camera.ray(at: pt, viewportSize: bounds.size)
            let freeMove = event.modifierFlags.contains(.option)

            // Sync Control state cleanly during hover
            let ctrl = event.modifierFlags.contains(.control)
            if vm.isControlPressed != ctrl {
                vm.isControlPressed = ctrl
            }

            // When Control resize dots are visible (selected hole OR selected shape), isolate hover strictly to the active resize dots
            // so neither the hole nor the object highlights or interferes with the other!
            if vm.showHoleResizeHandles {
                if let hitHoleHandle = hitTestHoleResizeHandle(at: pt, vm: vm) {
                    vm.hoveredResizeHandleID = hitHoleHandle.id
                    vm.hoveredHoleID = hitHoleHandle.holeID
                    vm.hoveredPartID = nil
                } else {
                    vm.hoveredResizeHandleID = nil
                    vm.hoveredHoleID = nil
                    vm.hoveredPartID = nil
                }
                return
            } else if vm.showResizeHandles {
                if let hitHandle = hitTestResizeHandle(at: pt, vm: vm) {
                    vm.hoveredResizeHandleID = hitHandle.id
                    vm.hoveredPartID = hitHandle.partID
                    vm.hoveredHoleID = nil
                } else {
                    vm.hoveredResizeHandleID = nil
                    vm.hoveredHoleID = nil
                }
                return
            } else if vm.hoveredResizeHandleID != nil {
                vm.hoveredResizeHandleID = nil
            }

            if vm.toolMode == .hole {
                vm.updateHoleHover(ray: ray, freeMove: freeMove)
            } else if vm.toolMode == .testModelo {
                if vm.updateTestModeloHover(ray: ray) {
                    NSCursor.openHand.set()
                } else {
                    NSCursor.arrow.set()
                }
            } else if vm.toolMode == .assemblo {
                vm.updateAssembloHover(ray: ray)
            } else if vm.toolMode == .printPrep {
                vm.updatePrintPrepHover(ray: ray)
            } else if vm.toolMode == .morpho {
                vm.updateMorphoHover(ray: ray)
            } else if vm.toolMode == .measure {
                vm.updateMeasureHover(ray: ray, freeSnap: freeMove)
            } else if vm.toolMode == .text {
                vm.updateTextHover(ray: ray, freeMove: freeMove)
            } else if vm.toolMode == .honeycomb {
                vm.updateHoneycombHover(ray: ray)
            } else if vm.toolMode == .sweetTeeth {
                vm.updateSweetTeethHover(ray: ray, freeMove: freeMove)
            } else if vm.toolMode == .orientFace {
                vm.updateOrientFaceHover(ray: ray)
            } else if vm.toolMode == .stick {
                vm.updateStickHover(ray: ray)
            } else if vm.toolMode == .hinge {
                let d: CGFloat = 6.0
                let alts = [
                    vm.camera.ray(at: CGPoint(x: pt.x - d, y: pt.y), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x + d, y: pt.y), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x, y: pt.y - d), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x, y: pt.y + d), viewportSize: bounds.size)
                ]
                vm.updateHingeHover(ray: ray, freeMove: freeMove, altRays: alts)
            } else if vm.toolMode == .slide {
                let d: CGFloat = 6.0
                let alts = [
                    vm.camera.ray(at: CGPoint(x: pt.x - d, y: pt.y), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x + d, y: pt.y), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x, y: pt.y - d), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x, y: pt.y + d), viewportSize: bounds.size)
                ]
                vm.updateSlideHover(ray: ray, freeMove: freeMove, altRays: alts)
            } else if vm.toolMode == .cut {
                vm.hoveredPartID = vm.raycastScene(ray: ray)?.topLevelPartID
                vm.hoveredHoleID = nil
            } else if vm.toolMode == .fitHole {
                if vm.fitTargetHoleID == nil {
                    // Step 1: hover any hole across the entire scene
                    if let holeHit = vm.raycastHoles(ray: ray) {
                        vm.hoveredHoleID = holeHit.holeID
                        vm.hoveredPartID = holeHit.partID
                    } else {
                        vm.hoveredHoleID = nil
                        vm.hoveredPartID = nil
                    }
                    vm.fitHoveredPartID = nil
                } else {
                    // Step 2: hover any candidate object (other than the hole's host)
                    vm.hoveredHoleID = nil
                    let hostID = vm.fitTargetHolePreview?.hostPart.partID
                    if let hit = vm.raycastScene(ray: ray), hit.topLevelPartID != hostID {
                        vm.fitHoveredPartID = hit.topLevelPartID
                        vm.hoveredPartID = hit.topLevelPartID
                    } else {
                        vm.fitHoveredPartID = nil
                        vm.hoveredPartID = nil
                    }
                }
            } else if vm.toolMode == .rotate {
                if let gizmo = vm.rotationGizmoState,
                   let ringHit = hitTestRotationRing(ray: ray, gizmo: gizmo) {
                    vm.hoveredRotationAxis = ringHit.axis
                    vm.hoveredPartID = nil
                } else {
                    vm.hoveredRotationAxis = nil
                    vm.hoveredPartID = vm.raycastScene(ray: ray)?.topLevelPartID
                }
            } else {
                if let holeHit = vm.raycastHoles(ray: ray),
                   vm.selectedPartIDs.contains(holeHit.partID) {
                    vm.hoveredHoleID = holeHit.holeID
                    vm.hoveredPartID = holeHit.partID
                } else if let hit = vm.raycastScene(ray: ray) {
                    vm.hoveredHoleID = nil
                    vm.hoveredPartID = hit.topLevelPartID
                } else {
                    vm.hoveredHoleID = nil
                    vm.hoveredPartID = nil
                }
            }
        }
    }

    override func mouseExited(with event: NSEvent) {
        MainActor.assumeIsolated {
            guard let vm = viewModel else { return }
            vm.isPointerInsideViewport = false
            vm.hoveredPartID = nil
            vm.hoveredHoleID = nil
            if vm.toolMode == .hole {
                vm.hoverHoleCandidate = nil
            } else if vm.toolMode == .testModelo {
                vm.testHoveredHandleHint = nil
                NSCursor.arrow.set()
            } else if vm.toolMode == .morpho {
                vm.morphoHoveredPick = nil
            } else if vm.toolMode == .measure {
                vm.measureHovered = nil
            } else if vm.toolMode == .text {
                vm.hoverTextCandidate = nil
            } else if vm.toolMode == .honeycomb {
                vm.hoverHoneycombCandidate = nil
            } else if vm.toolMode == .sweetTeeth {
                vm.hoverSweetTeethCandidate = nil
            } else if vm.toolMode == .orientFace {
                vm.orientHoveredFace = nil
            } else if vm.toolMode == .stick {
                vm.stickHoveredFace = nil
            } else if vm.toolMode == .hinge {
                vm.hingeHoveredFace = nil
                vm.hoverHingeCandidate = nil
            } else if vm.toolMode == .slide {
                vm.hoverSlideCandidate = nil
            } else if vm.toolMode == .fitHole {
                vm.fitHoveredPartID = nil
            } else if vm.toolMode == .rotate {
                vm.hoveredRotationAxis = nil
            }
        }
    }

    // MARK: - Left Mouse (Select, Place Hole, Drag Part/Hole, or Orbit Empty Space)

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        MainActor.assumeIsolated {
            guard let vm = viewModel else { return }
            let pt = topLeftPoint(from: event)
            vm.notifyNonModifierInputForCommandTap()
            vm.lastViewportMousePoint = pt
            vm.isPointerInsideViewport = true
            let ray = vm.camera.ray(at: pt, viewportSize: bounds.size)
            let mods = event.modifierFlags

            // Hold-Control Resize Dots: keep Control-clicks strictly dedicated to the active resize target (hole OR object)
            // so missing a dot by a couple pixels never accidentally switches selection between hole and object!
            if vm.showHoleResizeHandles {
                if startHoleResizeDragIfHit(at: pt, ray: ray, vm: vm) {
                    return
                }
                if mods.contains(.control) {
                    self.dragMode = .orbit(lastPoint: pt)
                    return
                }
            }
            if vm.showResizeHandles {
                if startResizeDragIfHit(at: pt, ray: ray, vm: vm) {
                    return
                }
                if mods.contains(.control) {
                    self.dragMode = .orbit(lastPoint: pt)
                    return
                }
            }

            if mods.contains(.option) && vm.toolMode != .hole && vm.toolMode != .text && vm.toolMode != .honeycomb && vm.toolMode != .sweetTeeth && vm.toolMode != .stick && vm.toolMode != .hinge && vm.toolMode != .slide && vm.toolMode != .cut && vm.toolMode != .orientFace && vm.toolMode != .measure && vm.toolMode != .morpho {
                dragMode = mods.contains(.shift) ? .pan(lastPoint: pt) : .orbit(lastPoint: pt)
                return
            }

            // Test-Modelo Interactive Mode: grab & drag Ripcord Pull-Tabs, Gears, Hinges, Slides & Screws directly in 3D!
            // Clicking stationary frames or empty space smoothly orbits the camera!
            if vm.toolMode == .testModelo {
                if !mods.contains(.option),
                   let hit = vm.raycastTestModelo(ray: ray),
                   let handle = vm.interactiveTestHandle(for: hit.partID) {
                    let startPhase = vm.currentPhase(forMechanismID: handle.mechanismID)
                    var startT = 0.0
                    var startAngle = 0.0

                    switch handle.dragKind {
                    case .linear(let axis, _):
                        startT = ResizeHandleBuilder.closestParameterOnLine(
                            lineOrigin: hit.worldPoint,
                            lineDir: axis,
                            rayOrigin: ray.origin,
                            rayDir: ray.direction
                        ) ?? 0.0
                    case .rotary(let pivot, let axis, _, _):
                        if let planePt = ray.intersectPlane(planeOrigin: pivot, planeNormal: axis) {
                            let rel = planePt - pivot
                            let ref: SIMD3<Double> = abs(axis.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0)
                            let u = simd_normalize(simd_cross(ref, axis))
                            let v = simd_cross(axis, u)
                            startAngle = atan2(simd_dot(rel, v), simd_dot(rel, u))
                        }
                    }

                    vm.beginInteractiveTestDrag(handle: handle)
                    NSCursor.closedHand.set()
                    self.dragMode = .dragTestMechanism(
                        handle: handle,
                        anchorWorld: hit.worldPoint,
                        startPhase: startPhase,
                        startT: startT,
                        prevAngleRad: startAngle,
                        accumAngleRad: 0.0,
                        lastPhase: startPhase,
                        lastTime: CACurrentMediaTime(),
                        smoothedVel: 0.0
                    )
                    return
                }
                if let hit = vm.raycastTestModelo(ray: ray) {
                    vm.selectOnly(partID: hit.partID)
                }
                self.dragMode = mods.contains(.shift) ? .pan(lastPoint: pt) : .orbit(lastPoint: pt)
                return
            }

            // Print Prep Mode: click support pillar to remove, click underside overhang to add pin, or click object to select it for per-part Brim/Supports!
            if vm.toolMode == .printPrep {
                vm.updatePrintPrepHover(ray: ray)
                if vm.hoveredSupportAnchorID != nil || vm.hoveredManualSupportPreview != nil || vm.hoveredPartID != nil {
                    vm.commitPrintPrepClick(ray: ray, shiftSelect: mods.contains(.shift))
                    return
                }
                self.dragMode = mods.contains(.shift) ? .pan(lastPoint: pt) : .orbit(lastPoint: pt)
                return
            }

            // Assemblo Smart Magnetic Assembly Mode: 2-click Smart Snap OR click seam for Alignment Pins / Magnets!
            if vm.toolMode == .assemblo {
                vm.updateAssembloHover(ray: ray)
                if vm.assembloSnapPreview != nil || vm.assembloHoveredAnchor != nil || vm.assembloConnectorPreview != nil {
                    vm.commitAssembloClick(ray: ray)
                    return
                }
                self.dragMode = mods.contains(.shift) ? .pan(lastPoint: pt) : .orbit(lastPoint: pt)
                return
            }

            // Morpho Interactive 3D Clay Sculpt Brush: click or drag across any surface to Push Out / Push In!
            if vm.toolMode == .morpho {
                let invert = mods.contains(.option)
                if let res = vm.commitMorphoBrushStroke(ray: ray, invertMode: invert, recordHistory: true) {
                    self.dragMode = .morphoSculpt(partID: res.partID, lastWorldPoint: res.worldPoint, invertMode: invert)
                    return
                }
                self.dragMode = .orbit(lastPoint: pt)
                return
            }

            // Measure Caliper Mode: click two points (snaps to hole centers & face centers!)
            if vm.toolMode == .measure {
                vm.updateMeasureHover(ray: ray, freeSnap: mods.contains(.option))
                if vm.measureHovered != nil {
                    vm.commitMeasureClick(ray: ray, freeSnap: mods.contains(.option))
                    return
                }
                self.dragMode = .orbit(lastPoint: pt)
                return
            }

            // Spacebar Orient-by-Side Mode: click any side of an object to lay it flat on bed (or Up/Front)!
            if vm.toolMode == .orientFace {
                vm.updateOrientFaceHover(ray: ray)
                if vm.orientHoveredFace != nil {
                    vm.commitOrientFaceClick(ray: ray, keepMode: mods.contains(.shift))
                    return
                }
                self.dragMode = .orbit(lastPoint: pt)
                return
            }

            // Cut / Slice Mode: press & pull a straight line across one or more objects!
            if vm.toolMode == .cut {
                self.dragMode = .cutLine(startPoint: pt)
                vm.updateCutDrag(
                    screenStart: pt,
                    rawScreenEnd: pt,
                    viewportSize: bounds.size,
                    freeAngle: mods.contains(.option),
                    shiftSnap15: mods.contains(.shift)
                )
                return
            }

            // Fit-the-Hole Mode: Step 1 click a hole -> Step 2 click an object to fit inside it!
            if vm.toolMode == .fitHole {
                if vm.fitTargetHoleID == nil {
                    if let holeHit = vm.raycastHoles(ray: ray) {
                        vm.pickFitTargetHole(holeID: holeHit.holeID)
                        return
                    }
                    self.dragMode = .orbit(lastPoint: pt)
                    return
                } else {
                    if let hit = vm.raycastScene(ray: ray) {
                        vm.commitFitObjectToHole(partID: hit.topLevelPartID)
                        return
                    }
                    self.dragMode = .orbit(lastPoint: pt)
                    return
                }
            }

            // Stick & Merge Mode: click Face 1 on Object A, then Face 2 on Object B!
            if vm.toolMode == .stick {
                vm.updateStickHover(ray: ray)
                if vm.stickHoveredFace != nil {
                    vm.commitStickClick(ray: ray)
                    return
                }
                self.dragMode = .orbit(lastPoint: pt)
                return
            }

            // Direct Place-Hinge Mode: hover to position & orient (R flips Vertical/Horizontal), click to place!
            if vm.toolMode == .hinge {
                let d: CGFloat = 6.0
                let alts = [
                    vm.camera.ray(at: CGPoint(x: pt.x - d, y: pt.y), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x + d, y: pt.y), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x, y: pt.y - d), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x, y: pt.y + d), viewportSize: bounds.size)
                ]
                vm.updateHingeHover(ray: ray, freeMove: mods.contains(.option), altRays: alts)
                if vm.hoverHingeCandidate != nil {
                    vm.commitHingeClick(keepHingeMode: mods.contains(.shift))
                    return
                }
                self.dragMode = .orbit(lastPoint: pt)
                return
            }

            // Interlocking Slide Mode: hover a seam (R flips Drop-In/Along Seam, X swaps Rail/Groove) & click!
            if vm.toolMode == .slide {
                let d: CGFloat = 6.0
                let alts = [
                    vm.camera.ray(at: CGPoint(x: pt.x - d, y: pt.y), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x + d, y: pt.y), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x, y: pt.y - d), viewportSize: bounds.size),
                    vm.camera.ray(at: CGPoint(x: pt.x, y: pt.y + d), viewportSize: bounds.size)
                ]
                vm.updateSlideHover(ray: ray, freeMove: mods.contains(.option), altRays: alts)
                if vm.hoverSlideCandidate != nil {
                    vm.commitSlideClick(keepSlideMode: mods.contains(.shift))
                    return
                }
                self.dragMode = .orbit(lastPoint: pt)
                return
            }

            // Rotate Mode: drag any of the 3 colored X/Y/Z rings around the selected object!
            if vm.toolMode == .rotate {
                if let gizmo = vm.rotationGizmoState,
                   let ringHit = hitTestRotationRing(ray: ray, gizmo: gizmo),
                   let part = vm.document.parts.first(where: { $0.id == gizmo.partID }) {
                    vm.selectedRotationAxis = ringHit.axis
                    vm.activeRotationDragAxis = ringHit.axis
                    vm.activeRotationStartAngleRad = ringHit.angleRad
                    vm.activeRotationDeltaDeg = 0.0
                    self.dragMode = .rotatePart(
                        partID: gizmo.partID,
                        axis: ringHit.axis,
                        pivot: gizmo.center,
                        startAngleRad: ringHit.angleRad,
                        initialTransform: part.transform,
                        recordedUndo: false
                    )
                    return
                }
                // Clicking another part in Rotate mode switches selection to it cleanly
                if let hit = vm.raycastScene(ray: ray) {
                    vm.selectOnly(partID: hit.topLevelPartID)
                    return
                }
                self.dragMode = .orbit(lastPoint: pt)
                return
            }

            // Hole Tool Mode: click stamps the editable hole onto the hovered face!
            if vm.toolMode == .hole {
                vm.updateHoleHover(ray: ray, freeMove: mods.contains(.option))
                if vm.hoverHoleCandidate != nil {
                    vm.commitHoveredHole(keepHoleMode: mods.contains(.shift))
                    return
                }
                self.dragMode = .orbit(lastPoint: pt)
                return
            }

            // 3D Text Stamp Mode: click stamps Raised / Engraved / Cut-Through text onto the hovered face!
            if vm.toolMode == .text {
                vm.updateTextHover(ray: ray, freeMove: mods.contains(.option))
                if vm.hoverTextCandidate != nil {
                    vm.commitHoveredText(keepTextMode: mods.contains(.shift))
                    return
                }
                self.dragMode = .orbit(lastPoint: pt)
                return
            }

            // Honeycomb Plastic-Saver Mode: click punches a honeycomb cutout grid through the hovered face!
            if vm.toolMode == .honeycomb {
                vm.updateHoneycombHover(ray: ray)
                if vm.hoverHoneycombCandidate != nil {
                    vm.commitHoveredHoneycomb(keepMode: mods.contains(.shift))
                    return
                }
                self.dragMode = .orbit(lastPoint: pt)
                return
            }

            // Sweet Teeth Mode: click stamps Raised or Cut-In Ratchet / Gear Rack / Grip / Square teeth onto hovered face!
            if vm.toolMode == .sweetTeeth {
                vm.updateSweetTeethHover(ray: ray, freeMove: mods.contains(.option))
                if vm.hoverSweetTeethCandidate != nil {
                    vm.commitHoveredSweetTeeth(keepMode: mods.contains(.shift))
                    return
                }
                self.dragMode = .orbit(lastPoint: pt)
                return
            }

            // Select Mode: check if clicking directly on an editable hole of the selected part
            if let holeHit = vm.raycastHoles(ray: ray),
               vm.selectedPartIDs.contains(holeHit.partID),
               let info = DocumentOperations.findHole(holeID: holeHit.holeID, in: vm.document.parts),
               let evalPart = vm.evaluatedParts.first(where: { $0.partID == holeHit.partID }) {
                vm.selectHole(holeID: holeHit.holeID)
                let mat = evalPart.node.transform.matrix
                let worldOrigin = mat.transformPoint(info.hole.surfacePoint)
                let worldNormal = mat.transformDirection(info.hole.surfaceNormal)
                if let startHit = ray.intersectPlane(planeOrigin: worldOrigin, planeNormal: worldNormal) {
                    self.dragMode = .moveHole(
                        partID: holeHit.partID,
                        holeID: holeHit.holeID,
                        worldPlanePoint: worldOrigin,
                        worldPlaneNormal: worldNormal,
                        startHitWorld: startHit,
                        initialLocalPoint: info.hole.surfacePoint,
                        recordedUndo: false
                    )
                }
                return
            }

            // Check solid parts
            if let hit = vm.raycastScene(ray: ray),
               let part = vm.document.parts.first(where: { $0.id == hit.topLevelPartID }) {
                if mods.contains(.shift) {
                    vm.toggleSelection(partID: part.id)
                    self.dragMode = .none
                } else {
                    if !vm.selectedPartIDs.contains(part.id) || vm.selectedHoleID != nil || vm.selectedSubNodeID != nil {
                        vm.selectOnly(partID: part.id)
                    }
                    let planeZ = hit.worldPoint.z
                    if let planeHit = ray.intersectPlane(
                        planeOrigin: SIMD3<Double>(0, 0, planeZ),
                        planeNormal: SIMD3<Double>(0, 0, 1)
                    ) {
                        self.dragMode = .movePart(
                            partID: part.id,
                            planeZ: planeZ,
                            startHitXY: SIMD2<Double>(planeHit.x, planeHit.y),
                            initialPos: part.transform.position,
                            recordedUndo: false
                        )
                    }
                }
                return
            }

            if !mods.contains(.shift) {
                vm.clearSelection()
            }
            self.dragMode = .orbit(lastPoint: pt)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        MainActor.assumeIsolated {
            guard let vm = viewModel else { return }
            let pt = topLeftPoint(from: event)
            let freeMove = event.modifierFlags.contains(.option)

            switch dragMode {
            case .none:
                break

            case .orbit(let last):
                let dx = Double(pt.x - last.x)
                let dy = Double(pt.y - last.y)
                dragMode = .orbit(lastPoint: pt)
                vm.camera.orbit(deltaX: dx, deltaY: dy)

            case .pan(let last):
                let dx = Double(pt.x - last.x)
                let dy = Double(pt.y - last.y)
                dragMode = .pan(lastPoint: pt)
                vm.camera.pan(deltaX: dx, deltaY: dy, viewportHeight: Double(self.bounds.height))

            case .movePart(let partID, let planeZ, let startHitXY, let initialPos, let recordedUndo):
                let ray = vm.camera.ray(at: pt, viewportSize: bounds.size)
                guard let curHit = ray.intersectPlane(
                    planeOrigin: SIMD3<Double>(0, 0, planeZ),
                    planeNormal: SIMD3<Double>(0, 0, 1)
                ) else { return }

                let deltaX = curHit.x - startHitXY.x
                let deltaY = curHit.y - startHitXY.y
                guard hypot(deltaX, deltaY) > 0.25 || recordedUndo else { return }

                if !recordedUndo {
                    vm.beginContinuousEdit()
                    dragMode = .movePart(
                        partID: partID,
                        planeZ: planeZ,
                        startHitXY: startHitXY,
                        initialPos: initialPos,
                        recordedUndo: true
                    )
                }

                let step = freeMove ? 0.1 : vm.snapStepMM
                let nx = vm.snap(initialPos.x + deltaX, step)
                let ny = vm.snap(initialPos.y + deltaY, step)
                vm.updateNodeTransform(nodeID: partID, recordHistory: false) { t in
                    t.position.x = nx
                    t.position.y = ny
                }

            case .moveHole(let partID, let holeID, let worldPlanePoint, let worldPlaneNormal, let startHitWorld, let initialLocalPoint, let recordedUndo):
                let ray = vm.camera.ray(at: pt, viewportSize: bounds.size)
                guard let curHitWorld = ray.intersectPlane(
                    planeOrigin: worldPlanePoint,
                    planeNormal: worldPlaneNormal
                ) else { return }

                let worldDelta = curHitWorld - startHitWorld
                guard simd_length(worldDelta) > 0.25 || recordedUndo else { return }

                guard let part = vm.document.parts.first(where: { $0.id == partID }) else { return }
                if !recordedUndo {
                    vm.beginContinuousEdit()
                    dragMode = .moveHole(
                        partID: partID,
                        holeID: holeID,
                        worldPlanePoint: worldPlanePoint,
                        worldPlaneNormal: worldPlaneNormal,
                        startHitWorld: startHitWorld,
                        initialLocalPoint: initialLocalPoint,
                        recordedUndo: true
                    )
                }

                let inv = part.transform.inverseMatrix
                let localStart = inv.transformPoint(startHitWorld)
                let localCur = inv.transformPoint(curHitWorld)
                let localDelta = localCur - localStart
                let step = freeMove ? 0.1 : vm.snapStepMM

                vm.updateHole(holeID: holeID, recordHistory: false) { hole in
                    let candidate = initialLocalPoint + localDelta
                    let n = hole.surfaceNormal
                    if abs(n.z) > 0.92 {
                        let cx = (!freeMove && hypot(candidate.x, candidate.y) < 2.0) ? 0.0 : vm.snap(candidate.x, step)
                        let cy = (!freeMove && hypot(candidate.x, candidate.y) < 2.0) ? 0.0 : vm.snap(candidate.y, step)
                        hole.surfacePoint = SIMD3<Double>(cx, cy, initialLocalPoint.z)
                    } else if abs(n.x) > 0.92 {
                        hole.surfacePoint = SIMD3<Double>(initialLocalPoint.x, vm.snap(candidate.y, step), vm.snap(candidate.z, step))
                    } else if abs(n.y) > 0.92 {
                        hole.surfacePoint = SIMD3<Double>(vm.snap(candidate.x, step), initialLocalPoint.y, vm.snap(candidate.z, step))
                    } else {
                        hole.surfacePoint = candidate
                    }
                }

            case .rotatePart(let partID, let axis, let pivot, let startAngleRad, let initialTransform, let recordedUndo):
                let ray = vm.camera.ray(at: pt, viewportSize: bounds.size)
                guard let planePt = ray.intersectPlane(planeOrigin: pivot, planeNormal: axis.unitVector) else { return }
                let rel = planePt - pivot
                guard simd_length(rel) > 1e-4 else { return }
                let basis = axis.tangentBasis
                let curAngle = atan2(simd_dot(rel, basis.v), simd_dot(rel, basis.u))

                var deltaRad = curAngle - startAngleRad
                while deltaRad > .pi { deltaRad -= 2.0 * .pi }
                while deltaRad < -.pi { deltaRad += 2.0 * .pi }

                let rawDeg = deltaRad * 180.0 / .pi
                let snapDeg: Double = freeMove ? 1.0 : 15.0
                let snappedDeg = (rawDeg / snapDeg).rounded() * snapDeg
                guard abs(snappedDeg) >= 0.5 || recordedUndo else { return }

                if !recordedUndo {
                    vm.beginContinuousEdit()
                    dragMode = .rotatePart(
                        partID: partID,
                        axis: axis,
                        pivot: pivot,
                        startAngleRad: startAngleRad,
                        initialTransform: initialTransform,
                        recordedUndo: true
                    )
                }

                vm.activeRotationDeltaDeg = snappedDeg
                let rotMat = simd_double4x4.rotation(axis: axis.unitVector, angleRad: snappedDeg * .pi / 180.0)
                let newTransform = initialTransform.applyingWorldRotation(rotMat, around: pivot)
                vm.updateNodeTransform(nodeID: partID, recordHistory: false) { t in
                    t = newTransform
                }

            case .resizeHandle(let handle, let initialNode, let startT, let recordedUndo):
                let ray = vm.camera.ray(at: pt, viewportSize: bounds.size)
                guard let curT = ResizeHandleBuilder.closestParameterOnLine(
                    lineOrigin: handle.worldPosition,
                    lineDir: handle.worldDragAxis,
                    rayOrigin: ray.origin,
                    rayDir: ray.direction
                ) else { return }

                let deltaMM = curT - startT
                guard abs(deltaMM) > 0.15 || recordedUndo else { return }

                if !recordedUndo {
                    vm.beginContinuousEdit()
                    dragMode = .resizeHandle(
                        handle: handle,
                        initialNode: initialNode,
                        startT: startT,
                        recordedUndo: true
                    )
                }

                let step = freeMove ? 0.1 : vm.snapStepMM
                switch handle.kind {
                case .corner:
                    let rawSpan = max(2.0, handle.initialSpanMM + deltaMM)
                    let rawFactor = rawSpan / max(0.5, handle.initialSpanMM)
                    // Gently snap corner scaling to clean 2% increments unless Option is held
                    let factor = freeMove ? rawFactor : max(0.08, (rawFactor * 50.0).rounded() / 50.0)
                    vm.applyCornerResize(initialNode: initialNode, handle: handle, scaleFactor: factor)

                case .edge:
                    let targetSpan = max(1.0, vm.snap(handle.initialSpanMM + deltaMM, step))
                    vm.applyEdgeResize(initialNode: initialNode, handle: handle, targetSpanMM: targetSpan)
                }

            case .resizeHoleHandle(let handle, let initialHole, let startT, let recordedUndo):
                let ray = vm.camera.ray(at: pt, viewportSize: bounds.size)
                guard let curT = ResizeHandleBuilder.closestParameterOnLine(
                    lineOrigin: handle.worldPosition,
                    lineDir: handle.worldDragAxis,
                    rayOrigin: ray.origin,
                    rayDir: ray.direction
                ) else { return }

                let deltaMM = curT - startT
                guard abs(deltaMM) > 0.08 || recordedUndo else { return }

                if !recordedUndo {
                    vm.beginContinuousEdit()
                    dragMode = .resizeHoleHandle(
                        handle: handle,
                        initialHole: initialHole,
                        startT: startT,
                        recordedUndo: true
                    )
                }

                vm.applyHoleResize(
                    initialHole: initialHole,
                    handle: handle,
                    deltaMM: deltaMM,
                    freeMove: freeMove
                )

            case .cutLine(let startPt):
                vm.updateCutDrag(
                    screenStart: startPt,
                    rawScreenEnd: pt,
                    viewportSize: bounds.size,
                    freeAngle: freeMove,
                    shiftSnap15: event.modifierFlags.contains(.shift)
                )

            case .morphoSculpt(let partID, let lastWorldPt, let invertMode):
                let ray = vm.camera.ray(at: pt, viewportSize: bounds.size)
                vm.updateMorphoHover(ray: ray)
                if let pick = vm.morphoHoveredPick, pick.partID == partID {
                    let spacing = max(2.5, vm.morphoBrushRadiusMM * 0.48)
                    if simd_distance(pick.worldPoint, lastWorldPt) >= spacing {
                        if let res = vm.commitMorphoBrushStroke(
                            ray: ray,
                            invertMode: invertMode,
                            recordHistory: false,
                            targetPartIDFilter: partID
                        ) {
                            self.dragMode = .morphoSculpt(partID: partID, lastWorldPoint: res.worldPoint, invertMode: invertMode)
                        }
                    }
                }

            case .dragTestMechanism(let handle, let anchorWorld, let startPhase, let startT, let prevAngle, let accumAngle, let lastPhase, let lastTime, let smoothedVel):
                let ray = vm.camera.ray(at: pt, viewportSize: bounds.size)
                let now = CACurrentMediaTime()
                let dt = max(0.004, now - lastTime)
                var nextPhase = lastPhase
                var nextPrevAngle = prevAngle
                var nextAccumAngle = accumAngle

                switch handle.dragKind {
                case .linear(let axis, let mmPerPhase):
                    if let curT = ResizeHandleBuilder.closestParameterOnLine(
                        lineOrigin: anchorWorld,
                        lineDir: axis,
                        rayOrigin: ray.origin,
                        rayDir: ray.direction
                    ) {
                        let deltaMM = curT - startT
                        nextPhase = startPhase + (deltaMM / mmPerPhase)
                    }

                case .rotary(let pivot, let axis, let degPerPhase, _):
                    if let planePt = ray.intersectPlane(planeOrigin: pivot, planeNormal: axis) {
                        let rel = planePt - pivot
                        if simd_length(rel) > 1e-3 {
                            let ref: SIMD3<Double> = abs(axis.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0)
                            let u = simd_normalize(simd_cross(ref, axis))
                            let v = simd_cross(axis, u)
                            let curAngle = atan2(simd_dot(rel, v), simd_dot(rel, u))
                            var dA = curAngle - prevAngle
                            while dA > .pi { dA -= 2.0 * .pi }
                            while dA < -.pi { dA += 2.0 * .pi }
                            nextPrevAngle = curAngle
                            nextAccumAngle = accumAngle + dA
                            let deltaDeg = nextAccumAngle * 180.0 / .pi
                            nextPhase = startPhase + (deltaDeg / degPerPhase)
                        }
                    }
                }

                let clampedForVel: Double
                if case .rotary(_, _, _, let wrap) = handle.dragKind, wrap {
                    clampedForVel = nextPhase
                } else {
                    clampedForVel = max(0.0, min(1.0, nextPhase))
                }
                let instVel = (clampedForVel - lastPhase) / dt
                let newVel = smoothedVel * 0.55 + instVel * 0.45

                vm.applyInteractiveTestDrag(handle: handle, newPhase: nextPhase, velocityPhasePerSec: newVel)
                self.dragMode = .dragTestMechanism(
                    handle: handle,
                    anchorWorld: anchorWorld,
                    startPhase: startPhase,
                    startT: startT,
                    prevAngleRad: nextPrevAngle,
                    accumAngleRad: nextAccumAngle,
                    lastPhase: clampedForVel,
                    lastTime: now,
                    smoothedVel: newVel
                )
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        MainActor.assumeIsolated {
            if case .rotatePart(let partID, let axis, _, _, _, let recordedUndo) = dragMode,
               let vm = viewModel {
                vm.activeRotationDragAxis = nil
                vm.activeRotationDeltaDeg = 0.0
                if recordedUndo && vm.autoDropToBedOnRotate && axis != .z {
                    if let eval = vm.evaluatedParts.first(where: { $0.partID == partID }) {
                        DocumentOperations.dropToBed(partID: partID, evaluated: eval, in: &vm.document.parts)
                        vm.recomputeGeometry()
                    }
                }
            } else if case .resizeHandle = dragMode, let vm = viewModel {
                vm.activeResizeHandleID = nil
                vm.activeResizeReadout = nil
                if !event.modifierFlags.contains(.control) {
                    vm.isControlPressed = false
                    vm.hoveredResizeHandleID = nil
                }
            } else if case .resizeHoleHandle = dragMode, let vm = viewModel {
                vm.activeResizeHandleID = nil
                vm.activeResizeReadout = nil
                if !event.modifierFlags.contains(.control) {
                    vm.isControlPressed = false
                    vm.hoveredResizeHandleID = nil
                }
            } else if case .cutLine = dragMode, let vm = viewModel {
                vm.commitActiveCut(keepCutMode: event.modifierFlags.contains(.shift))
            } else if case .dragTestMechanism(let handle, _, _, _, _, _, _, _, let smoothedVel) = dragMode, let vm = viewModel {
                vm.endInteractiveTestDrag(handle: handle, releaseVelocityPhasePerSec: smoothedVel)
                NSCursor.openHand.set()
            }
            dragMode = .none
        }
    }

    @MainActor
    private func hitTestHoleResizeHandle(at screenPt: CGPoint, vm: StudioViewModel) -> HoleResizeHandle? {
        let handles = vm.activeHoleResizeHandles
        guard !handles.isEmpty else { return nil }
        let hitRadius: CGFloat = 16.0

        var best: (handle: HoleResizeHandle, screenDist: CGFloat)?
        for h in handles {
            guard let p = vm.camera.project(h.worldPosition, viewportSize: bounds.size) else { continue }
            let dScreen = hypot(p.x - screenPt.x, p.y - screenPt.y)
            guard dScreen <= hitRadius else { continue }
            if best == nil || dScreen < best!.screenDist {
                best = (h, dScreen)
            }
        }
        return best?.handle
    }

    @MainActor
    private func startHoleResizeDragIfHit(at pt: CGPoint, ray: Ray3D, vm: StudioViewModel) -> Bool {
        guard let handle = hitTestHoleResizeHandle(at: pt, vm: vm),
              let initialHole = DocumentOperations.findHole(holeID: handle.holeID, in: vm.document.parts)?.hole,
              let startT = ResizeHandleBuilder.closestParameterOnLine(
                  lineOrigin: handle.worldPosition,
                  lineDir: handle.worldDragAxis,
                  rayOrigin: ray.origin,
                  rayDir: ray.direction
              ) else {
            return false
        }
        vm.activeResizeHandleID = handle.id
        vm.hoveredResizeHandleID = handle.id
        self.dragMode = .resizeHoleHandle(
            handle: handle,
            initialHole: initialHole,
            startT: startT,
            recordedUndo: false
        )
        return true
    }

    @MainActor
    private func hitTestResizeHandle(at screenPt: CGPoint, vm: StudioViewModel) -> ResizeHandle? {
        let handles = vm.activeResizeHandles
        guard !handles.isEmpty else { return nil }
        let eye = vm.camera.eyePosition
        let hitRadius: CGFloat = 15.0

        var best: (handle: ResizeHandle, screenDist: CGFloat, camDist: Double)?
        for h in handles {
            guard let p = vm.camera.project(h.worldPosition, viewportSize: bounds.size) else { continue }
            let dScreen = hypot(p.x - screenPt.x, p.y - screenPt.y)
            guard dScreen <= hitRadius else { continue }
            let dCam = simd_length(h.worldPosition - eye)
            // Prefer closer to camera when two handles overlap in screen space
            if best == nil || dCam < best!.camDist - 4.0 || (abs(dCam - best!.camDist) <= 4.0 && dScreen < best!.screenDist) {
                best = (h, dScreen, dCam)
            }
        }
        return best?.handle
    }

    @MainActor
    private func startResizeDragIfHit(at pt: CGPoint, ray: Ray3D, vm: StudioViewModel) -> Bool {
        guard let handle = hitTestResizeHandle(at: pt, vm: vm),
              let initialNode = vm.document.parts.first(where: { $0.id == handle.partID }),
              let startT = ResizeHandleBuilder.closestParameterOnLine(
                  lineOrigin: handle.worldPosition,
                  lineDir: handle.worldDragAxis,
                  rayOrigin: ray.origin,
                  rayDir: ray.direction
              ) else {
            return false
        }
        vm.activeResizeHandleID = handle.id
        vm.hoveredResizeHandleID = handle.id
        self.dragMode = .resizeHandle(
            handle: handle,
            initialNode: initialNode,
            startT: startT,
            recordedUndo: false
        )
        return true
    }

    /// Hit-tests the 3 rotation gizmo rings and returns the closest hit ring + angle on its plane.
    private func hitTestRotationRing(
        ray: Ray3D,
        gizmo: RotationGizmoState
    ) -> (axis: RotationAxis, angleRad: Double)? {
        let tolerance = max(5.0, gizmo.radius * 0.16)
        var best: (axis: RotationAxis, angleRad: Double, rayDist: Double)?

        for axis in RotationAxis.allCases {
            guard let hitPt = ray.intersectPlane(planeOrigin: gizmo.center, planeNormal: axis.unitVector) else {
                continue
            }
            let rel = hitPt - gizmo.center
            let distFromRing = abs(simd_length(rel) - gizmo.radius)
            guard distFromRing <= tolerance else { continue }

            let rayDist = simd_length(hitPt - ray.origin)
            let basis = axis.tangentBasis
            let angle = atan2(simd_dot(rel, basis.v), simd_dot(rel, basis.u))
            if best == nil || rayDist < best!.rayDist {
                best = (axis, angle, rayDist)
            }
        }
        if let b = best {
            return (b.axis, b.angleRad)
        }
        return nil
    }

    // MARK: - Right & Middle Mouse (Control+Click Resize Dots, Right-Drag Orbit / Pan, or Right-Click Context Menu!)

    override func rightMouseDown(with event: NSEvent) {
        let pt = topLeftPoint(from: event)
        MainActor.assumeIsolated {
            viewModel?.notifyNonModifierInputForCommandTap()
            viewModel?.lastViewportMousePoint = pt
            viewModel?.isPointerInsideViewport = true
        }
        rightMouseDownPoint = pt
        rightMouseDidDrag = false
        rightMouseControlHandled = false

        // macOS maps Control+Left-Click to rightMouseDown; intercept it cleanly for resize dots!
        if event.modifierFlags.contains(.control) {
            var handled = false
            MainActor.assumeIsolated {
                if let vm = viewModel {
                    let ray = vm.camera.ray(at: pt, viewportSize: bounds.size)
                    if vm.showHoleResizeHandles {
                        handled = startHoleResizeDragIfHit(at: pt, ray: ray, vm: vm)
                    } else if vm.showResizeHandles {
                        handled = startResizeDragIfHit(at: pt, ray: ray, vm: vm)
                    }
                }
            }
            if handled {
                rightMouseControlHandled = true
                return
            }
        }
        dragMode = event.modifierFlags.contains(.shift) ? .pan(lastPoint: pt) : .orbit(lastPoint: pt)
    }

    override func rightMouseDragged(with event: NSEvent) {
        if let down = rightMouseDownPoint {
            let pt = topLeftPoint(from: event)
            if hypot(pt.x - down.x, pt.y - down.y) > 4.0 {
                rightMouseDidDrag = true
            }
        }
        mouseDragged(with: event)
    }

    override func rightMouseUp(with event: NSEvent) {
        let shouldShowContextMenu = !rightMouseDidDrag && !rightMouseControlHandled && !event.modifierFlags.contains(.shift)
        rightMouseDownPoint = nil
        rightMouseDidDrag = false
        rightMouseControlHandled = false
        mouseUp(with: event)

        guard shouldShowContextMenu else { return }
        let pt = topLeftPoint(from: event)
        MainActor.assumeIsolated {
            guard let vm = viewModel else { return }
            let menu = buildContextMenu(at: pt, vm: vm)
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }

    @MainActor
    private func buildContextMenu(at pt: CGPoint, vm: StudioViewModel) -> NSMenu {
        let menu = NSMenu(title: "ezy3D")
        menu.autoenablesItems = false
        let ray = vm.camera.ray(at: pt, viewportSize: bounds.size)

        if let hit = vm.raycastTopLevel(ray: ray),
           let topNode = vm.document.parts.first(where: { $0.id == hit.topLevelPartID }) {
            // Auto-select the clicked object if not already part of the current selection
            if !vm.selectedPartIDs.contains(topNode.id) {
                vm.selectOnly(partID: topNode.id)
            }

            let subNodes = DocumentOperations.collectSubNodes(in: topNode)
            let editableTexts = DocumentOperations.collectEditableTexts(in: topNode)
            let holes = DocumentOperations.collectHoles(in: topNode)
            let clickedSubID = subNodes.isEmpty ? nil : vm.findClickedSubNode(in: topNode.id, ray: ray)

            // Header
            let headerTitle = subNodes.isEmpty
                ? topNode.name
                : "\(topNode.name) · Merged (\(subNodes.count) parts)"
            let header = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            menu.addItem(.separator())

            // Direct hit shortcut for the exact merged sub-part under the cursor!
            if let subID = clickedSubID,
               let subEntry = subNodes.first(where: { $0.id == subID }) {
                menu.addItem(makeMenuItem(
                    title: "Edit \"\(subEntry.name)\" Separately (Clicked)",
                    symbol: "cube.transparent"
                ) {
                    vm.selectSubNodeForEditing(topLevelPartID: topNode.id, subNodeID: subEntry.id)
                })
                if let subText = editableTexts.first(where: {
                    switch $0 {
                    case .standalone(_, let nid, _, _): return nid == subID
                    case .stamp(_, let oid, _, _): return oid == subID
                    }
                }) {
                    menu.addItem(makeMenuItem(
                        title: "Edit Text \"\(subText.displayText)\"…",
                        symbol: "textformat"
                    ) {
                        vm.openQuickEditText(subText)
                    })
                }
                menu.addItem(.separator())
            }

            // 1. Live 3D Text Editing (finds every text stamp & merged 3D text inside this object!)
            if !editableTexts.isEmpty {
                if editableTexts.count == 1, let onlyText = editableTexts.first {
                    let ownerSuffix = onlyText.ownerName == topNode.name ? "" : " (\(onlyText.ownerName))"
                    menu.addItem(makeMenuItem(
                        title: "Edit Text \"\(onlyText.displayText)\"\(ownerSuffix)…",
                        symbol: "textformat"
                    ) {
                        vm.openQuickEditText(onlyText)
                    })
                } else {
                    let textParent = NSMenuItem(title: "Edit 3D Text (\(editableTexts.count))", action: nil, keyEquivalent: "")
                    textParent.image = NSImage(systemSymbolName: "textformat", accessibilityDescription: nil)
                    let textSub = NSMenu()
                    textSub.autoenablesItems = false
                    for entry in editableTexts {
                        let suffix = entry.ownerName == topNode.name ? "" : " · \(entry.ownerName)"
                        textSub.addItem(makeMenuItem(
                            title: "\"\(entry.displayText)\"\(suffix)…",
                            symbol: "pencil"
                        ) {
                            vm.openQuickEditText(entry)
                        })
                    }
                    textParent.submenu = textSub
                    menu.addItem(textParent)
                }
            }

            menu.addItem(makeMenuItem(
                title: "Add 3D Text Here…",
                symbol: "text.badge.plus"
            ) {
                vm.stampAndQuickEditText(
                    on: topNode.id,
                    worldPoint: hit.worldPoint,
                    worldNormal: hit.worldNormal
                )
            })

            // 2. Modify Merged Parts Separately (full non-destructive tree!)
            if !subNodes.isEmpty {
                menu.addItem(.separator())

                if vm.selectedSubNodeID != nil {
                    menu.addItem(makeMenuItem(
                        title: "Back to Whole \"\(topNode.name)\"",
                        symbol: "arrow.uturn.up"
                    ) {
                        vm.returnToWholeMergedObject()
                    })
                }

                let mergedParent = NSMenuItem(title: "Modify Merged Parts Separately", action: nil, keyEquivalent: "")
                mergedParent.image = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: nil)
                let mergedSub = NSMenu()
                mergedSub.autoenablesItems = false

                for sub in subNodes {
                    let indent = sub.depth > 1 ? String(repeating: "  ", count: sub.depth - 1) + "↳ " : ""
                    let title = "\(indent)\(sub.name)  (\(sub.summaryBadge))"
                    let subMenuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                    let isSelectedSub = vm.selectedSubNodeID == sub.id
                    subMenuItem.state = isSelectedSub ? .on : .off
                    subMenuItem.image = NSImage(
                        systemSymbolName: sub.isStandaloneText ? "textformat" : (sub.isCutter ? "minus.circle" : "cube"),
                        accessibilityDescription: nil
                    )

                    let actionsSub = NSMenu()
                    actionsSub.autoenablesItems = false

                    actionsSub.addItem(makeMenuItem(
                        title: "Edit Size, Position & Modifiers in Inspector",
                        symbol: "slider.horizontal.3"
                    ) {
                        vm.selectSubNodeForEditing(topLevelPartID: topNode.id, subNodeID: sub.id)
                    })

                    let subTexts = editableTexts.filter {
                        switch $0 {
                        case .standalone(_, let nid, _, _): return nid == sub.id
                        case .stamp(_, let oid, _, _): return oid == sub.id
                        }
                    }
                    for st in subTexts {
                        actionsSub.addItem(makeMenuItem(
                            title: "Edit Text \"\(st.displayText)\"…",
                            symbol: "textformat"
                        ) {
                            vm.openQuickEditText(st)
                        })
                    }

                    actionsSub.addItem(makeMenuItem(
                        title: "Extract Independent Copy to Bed",
                        symbol: "square.on.square.dashed"
                    ) {
                        vm.extractSubNodeCopyToBed(topLevelPartID: topNode.id, subNodeID: sub.id)
                    })

                    actionsSub.addItem(.separator())
                    actionsSub.addItem(makeMenuItem(
                        title: "Delete \"\(sub.name)\" From Merge",
                        symbol: "trash"
                    ) {
                        vm.deleteSubNode(topLevelPartID: topNode.id, subNodeID: sub.id)
                    })

                    subMenuItem.submenu = actionsSub
                    mergedSub.addItem(subMenuItem)
                }

                if topNode.isBoolean {
                    mergedSub.addItem(.separator())
                    mergedSub.addItem(makeMenuItem(
                        title: "Unmerge Into Separate Objects",
                        symbol: "square.on.square"
                    ) {
                        vm.selectOnly(partID: topNode.id)
                        vm.unmergeSelected()
                    })
                }

                mergedParent.submenu = mergedSub
                menu.addItem(mergedParent)
            }

            // 3. Edit Holes inside this object or its merged children
            if !holes.isEmpty {
                let holesParent = NSMenuItem(title: "Edit Holes (\(holes.count))", action: nil, keyEquivalent: "")
                holesParent.image = NSImage(systemSymbolName: "circle.dashed", accessibilityDescription: nil)
                let holesSub = NSMenu()
                holesSub.autoenablesItems = false
                for h in holes {
                    let ownerTag = h.ownerName == topNode.name ? "" : " · \(h.ownerName)"
                    holesSub.addItem(makeMenuItem(
                        title: "\(h.hole.name) (\(h.hole.measurementLabel))\(ownerTag)",
                        symbol: "circle.dashed"
                    ) {
                        vm.selectHoleForEditing(topLevelPartID: topNode.id, holeID: h.hole.id)
                    })
                }
                holesParent.submenu = holesSub
                menu.addItem(holesParent)
            }

            menu.addItem(.separator())

            // 4. Quick Part Actions
            let colorParent = NSMenuItem(title: "Change Color", action: nil, keyEquivalent: "")
            colorParent.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)
            let colorSub = NSMenu()
            colorSub.autoenablesItems = false
            for c in PartColor.allCases {
                let item = makeMenuItem(title: c.displayName, symbol: "circle.fill") {
                    vm.updateNodeMetadata(nodeID: topNode.id, color: c)
                }
                item.state = (topNode.color == c) ? .on : .off
                colorSub.addItem(item)
            }
            colorParent.submenu = colorSub
            menu.addItem(colorParent)

            menu.addItem(makeMenuItem(
                title: "Lay Clicked Side Flat on Bed",
                symbol: "arrow.down.to.line"
            ) {
                vm.orientPartFaceFlatOnBed(
                    partID: topNode.id,
                    worldPoint: hit.worldPoint,
                    worldNormal: hit.worldNormal
                )
            })

            menu.addItem(makeMenuItem(
                title: "Drop to Bed (Z = 0)",
                symbol: "align.vertical.bottom"
            ) {
                vm.selectOnly(partID: topNode.id)
                vm.dropSelectedToBed()
            })

            // Print Prep Per-Object Toggles
            let prepParent = NSMenuItem(title: "Print Prep (This Part)", action: nil, keyEquivalent: "")
            prepParent.image = NSImage(systemSymbolName: "printer", accessibilityDescription: nil)
            let prepSub = NSMenu()
            prepSub.autoenablesItems = false
            let brimItem = makeMenuItem(title: "Brim / Mouse Ears", symbol: "circle.circle") {
                vm.togglePrintBrim(for: topNode.id)
            }
            brimItem.state = vm.document.printPrep.brimApplies(to: topNode.id) ? .on : .off
            prepSub.addItem(brimItem)
            let supItem = makeMenuItem(title: "Auto Supports", symbol: "triangle.bottomhalf.filled") {
                vm.togglePrintSupports(for: topNode.id)
            }
            supItem.state = vm.document.printPrep.supportsApply(to: topNode.id) ? .on : .off
            prepSub.addItem(supItem)
            prepParent.submenu = prepSub
            menu.addItem(prepParent)

            menu.addItem(.separator())

            menu.addItem(makeMenuItem(title: "Duplicate", symbol: "plus.square.on.square") {
                vm.selectOnly(partID: topNode.id)
                vm.duplicateSelected()
            })
            menu.addItem(makeMenuItem(title: "Delete \"\(topNode.name)\"", symbol: "trash") {
                vm.selectOnly(partID: topNode.id)
                vm.deleteSelection()
            })
        } else {
            // Empty print bed right-click menu
            let header = NSMenuItem(title: "Print Bed · \(vm.document.printBed.name)", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            menu.addItem(.separator())

            let addParent = NSMenuItem(title: "Add Shape", action: nil, keyEquivalent: "")
            addParent.image = NSImage(systemSymbolName: "plus.circle", accessibilityDescription: nil)
            let addSub = NSMenu()
            addSub.autoenablesItems = false
            for kind in [ShapeKind.box, .roundedBox, .cylinder, .sphere, .cone] {
                addSub.addItem(makeMenuItem(title: kind.displayName, symbol: "cube") {
                    vm.spawnShape(kind)
                })
            }
            addSub.addItem(.separator())
            addSub.addItem(makeMenuItem(title: "3D Text", symbol: "textformat") {
                vm.spawnStandaloneText()
            })
            addParent.submenu = addSub
            menu.addItem(addParent)

            if !vm.evaluatedParts.isEmpty {
                menu.addItem(makeMenuItem(title: "Auto-Pack Parts Flat on Bed", symbol: "square.grid.2x2") {
                    vm.autoPackPartsOnBed()
                })
            }
            menu.addItem(.separator())
            menu.addItem(makeMenuItem(title: "Add Another Bed Beside", symbol: "plus.rectangle.on.rectangle") {
                vm.addBed()
            })
            menu.addItem(makeMenuItem(title: "Frame All Beds", symbol: "rectangle.3.group") {
                vm.frameAllBeds()
            })
        }

        return menu
    }

    private func makeMenuItem(
        title: String,
        symbol: String? = nil,
        handler: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let item = ClosureMenuItem(title: title, handler: handler)
        if let sym = symbol {
            item.image = NSImage(systemSymbolName: sym, accessibilityDescription: nil)
        }
        return item
    }

    override func otherMouseDown(with event: NSEvent) {
        dragMode = .pan(lastPoint: topLeftPoint(from: event))
    }

    override func otherMouseDragged(with event: NSEvent) {
        mouseDragged(with: event)
    }

    override func otherMouseUp(with event: NSEvent) {
        dragMode = .none
    }

    // MARK: - Trackpad & Scroll Wheel (Orbit, Pan, Pinch Zoom)

    override func scrollWheel(with event: NSEvent) {
        MainActor.assumeIsolated {
            guard let vm = viewModel else { return }
            if event.hasPreciseScrollingDeltas {
                if event.modifierFlags.contains(.shift) {
                    vm.camera.pan(
                        deltaX: Double(event.scrollingDeltaX),
                        deltaY: Double(event.scrollingDeltaY),
                        viewportHeight: Double(self.bounds.height)
                    )
                } else {
                    vm.camera.orbit(
                        deltaX: Double(event.scrollingDeltaX) * 0.9,
                        deltaY: Double(event.scrollingDeltaY) * 0.9
                    )
                }
            } else {
                let factor = event.scrollingDeltaY > 0 ? 0.91 : 1.10
                vm.camera.zoom(factor: factor)
            }
        }
    }

    override func magnify(with event: NSEvent) {
        MainActor.assumeIsolated {
            guard let vm = viewModel else { return }
            let factor = 1.0 - Double(event.magnification)
            vm.camera.zoom(factor: max(0.5, min(1.8, factor)))
        }
    }

    // MARK: - Keyboard Shortcuts in Viewport

    override func keyDown(with event: NSEvent) {
        guard let vm = viewModel else {
            super.keyDown(with: event)
            return
        }
        let keyCode = event.keyCode
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        Task { @MainActor in
            if keyCode == 53 { // Escape
                if vm.toolMode == .assemblo && vm.assembloPickedAnchor != nil {
                    vm.cancelAssembloStep()
                } else if vm.toolMode != .select {
                    vm.exitToSelectMode()
                } else {
                    vm.clearSelection()
                }
                return
            }
            if keyCode == 51 || keyCode == 117 { // Backspace / Delete
                vm.deleteSelection()
                return
            }
            if chars == "h" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleHoleTool()
                return
            }
            if chars == "t" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleTextTool()
                return
            }
            if chars == "y" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleHoneycombTool()
                return
            }
            if chars == "r" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                if vm.toolMode == .hinge {
                    vm.toggleHingeOrientation()
                    return
                }
                if vm.toolMode == .slide {
                    vm.toggleSlideAxisMode()
                    return
                }
                if vm.toolMode == .text {
                    vm.rotateTextDraft(by: 15.0)
                    return
                }
                if vm.toolMode == .honeycomb {
                    vm.toggleHoneycombOrientation()
                    return
                }
                if vm.toolMode == .sweetTeeth {
                    vm.rotateSweetTeethDraft(by: 90.0)
                    return
                }
                if vm.toolMode == .assemblo {
                    let step = event.modifierFlags.contains(.shift) ? 15.0 : 90.0
                    vm.spinAssembloMate(by: step)
                    return
                }
                vm.toggleRotateTool()
                return
            }
            if chars == "a" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleAssembloMode()
                return
            }
            if chars == "p" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.togglePrintPrepMode()
                return
            }
            if chars == "f" && event.modifierFlags.intersection([.command, .control]).isEmpty && vm.toolMode == .assemblo {
                vm.flipAssembloMate()
                return
            }
            if chars == "x" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                if vm.toolMode == .slide {
                    vm.toggleSlideSwapSides()
                } else if vm.toolMode == .morpho {
                    vm.morphoBrushMode = vm.morphoBrushMode.toggled
                } else if vm.toolMode == .sweetTeeth {
                    vm.flipSweetTeethDraftDirection()
                } else {
                    vm.toggleSectionView()
                }
                return
            }
            if chars == "k" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleSweetTeethTool()
                return
            }
            if chars == "w" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleMorphoTool()
                return
            }
            if chars == "v" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleTestModelo()
                return
            }
            if chars == "[" {
                if vm.toolMode == .morpho {
                    vm.morphoBrushRadiusMM = max(4.0, vm.morphoBrushRadiusMM - 2.0)
                    return
                }
                if vm.toolMode == .assemblo {
                    vm.nudgeAssembloClearance(by: -0.1)
                    return
                }
            }
            if chars == "]" {
                if vm.toolMode == .morpho {
                    vm.morphoBrushRadiusMM = min(45.0, vm.morphoBrushRadiusMM + 2.0)
                    return
                }
                if vm.toolMode == .assemblo {
                    vm.nudgeAssembloClearance(by: 0.1)
                    return
                }
            }
            if chars == "d" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleMeasureTool()
                return
            }
            if chars == "m" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleStickMode()
                return
            }
            if chars == "g" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleHingeMode()
                return
            }
            if chars == "c" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleCutMode()
                return
            }
            if chars == "s" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleSlideMode()
                return
            }
            if chars == "f" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.frameCameraOnSelection()
                return
            }
            if chars == "p" && event.modifierFlags.intersection([.command, .control]).isEmpty {
                vm.toggleOverhangHeatmap()
                return
            }
        }
    }

    // MARK: - Drag & Drop (.stl and .ezy3d directly onto the 3D Print Bed)

    private func extractSupportedFileURLs(from sender: NSDraggingInfo) -> [URL] {
        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] else {
            return []
        }
        return urls.filter {
            let ext = $0.pathExtension.lowercased()
            return ext == "stl" || ext == "svg" || ext == ProjectFileIO.fileExtension
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        extractSupportedFileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = extractSupportedFileURLs(from: sender)
        guard !urls.isEmpty, let vm = viewModel else { return false }
        Task { @MainActor in
            vm.handleDroppedFiles(urls)
        }
        return true
    }
}

private final class ClosureMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(title: String, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(invokeAction), keyEquivalent: "")
        self.target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func invokeAction() {
        MainActor.assumeIsolated {
            handler()
        }
    }
}
