import AppKit
import Combine
import Ezy3DCore
import Foundation
import simd
import UniformTypeIdentifiers

public enum ToolMode: String, Equatable {
    case select
    case rotate
    case orientFace
    case hole
    case stick
    case fitHole
    case hinge
    case slide
    case cut
    case text
    case honeycomb
    case measure
    case morpho
    case sweetTeeth
    case assemblo
    case testModelo
    case printPrep
}

public struct ActiveCutDrag: Equatable {
    public var screenStart: CGPoint
    public var screenEnd: CGPoint
    public var snappedAngleDeg: Double
    public var isAngleSnapped: Bool
    public var plane: CutPlaneSpec?
    public var targetedPartIDs: Set<UUID>
}

public enum RotationAxis: Int, CaseIterable, Identifiable, Sendable {
    case x = 0
    case y = 1
    case z = 2

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .x: return "X"
        case .y: return "Y"
        case .z: return "Z"
        }
    }

    public var unitVector: SIMD3<Double> {
        switch self {
        case .x: return SIMD3<Double>(1, 0, 0)
        case .y: return SIMD3<Double>(0, 1, 0)
        case .z: return SIMD3<Double>(0, 0, 1)
        }
    }

    public var tangentBasis: (u: SIMD3<Double>, v: SIMD3<Double>) {
        switch self {
        case .x: return (SIMD3<Double>(0, 1, 0), SIMD3<Double>(0, 0, 1))
        case .y: return (SIMD3<Double>(0, 0, 1), SIMD3<Double>(1, 0, 0))
        case .z: return (SIMD3<Double>(1, 0, 0), SIMD3<Double>(0, 1, 0))
        }
    }
}

public struct RotationGizmoState: Equatable {
    public var partID: UUID
    public var center: SIMD3<Double>
    public var radius: Double
    public var hoveredAxis: RotationAxis?
    public var activeAxis: RotationAxis?
    public var activeStartAngleRad: Double = 0
    public var activeDeltaDeg: Double = 0
}

public struct HoverHoleCandidate {
    public var targetPartID: UUID
    public var localSpec: HoleSpec
    public var worldEntryPoint: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
    public var snappedToCenter: Bool
    public var piercedObjectCount: Int = 1
    public var previewMesh: RenderMesh
    public var edgeGuides: HoleEdgeGuides?
}

public struct HoverTextCandidate {
    public var targetPartID: UUID
    public var localAttachment: TextAttachment
    public var worldPoint: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
    public var snappedToCenter: Bool
    public var previewMesh: RenderMesh
}

public struct HoverHoneycombCandidate {
    public var targetPartID: UUID
    public var localAttachment: HoneycombAttachment
    public var worldPoint: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
    public var previewMesh: RenderMesh
    public var estimatedSavingsPercent: Double
}

public struct HoverSweetTeethCandidate {
    public var targetPartID: UUID
    public var localAttachment: SweetTeethAttachment
    public var worldPoint: SIMD3<Double>
    public var worldNormal: SIMD3<Double>
    public var snappedToCenter: Bool
    public var previewMesh: RenderMesh
}

public struct ToastMessage: Equatable, Identifiable {
    public let id = UUID()
    public var text: String
    public var isError: Bool = false
}

@MainActor
public final class StudioViewModel: ObservableObject {
    @Published public var document: DesignDocument
    @Published public private(set) var evaluatedParts: [EvaluatedPart] = []

    @Published public var selectedPartIDs: Set<UUID> = []
    @Published public var selectedSubNodeID: UUID? = nil
    @Published public var selectedHoleID: UUID? = nil

    @Published public var hoveredPartID: UUID? = nil
    @Published public var hoveredHoleID: UUID? = nil

    @Published public var toolMode: ToolMode = .select
    @Published public var holeDraft: HoleSpec = HoleSpec(
        name: "Hole",
        shape: .circle,
        diameter: 6.0,
        secondarySize: 14.0,
        isThrough: true,
        depth: 6.0,
        counterboreEnabled: false,
        counterboreDiameter: 10.0,
        counterboreDepth: 3.0
    )
    @Published public var hoverHoleCandidate: HoverHoleCandidate? = nil
    @Published public var holeEdgeReferenceMode: HoleEdgeReferenceMode = .center
    @Published public var holeThroughAllObjects: Bool = false

    // Rotate tool state
    @Published public var selectedRotationAxis: RotationAxis = .z
    @Published public var hoveredRotationAxis: RotationAxis? = nil
    @Published public var activeRotationDragAxis: RotationAxis? = nil
    @Published public var activeRotationStartAngleRad: Double = 0.0
    @Published public var activeRotationDeltaDeg: Double = 0.0
    @Published public var autoDropToBedOnRotate: Bool = true

    // Spacebar "Orient by Side" (Lay Face on Bed / Up / Front) state
    @Published public var orientFaceTarget: OrientFaceTarget = .downOnBed
    @Published public var orientHoveredFace: FacePick? = nil
    @Published public var orientStayInTool: Bool = false

    // Face-to-face Stick & Merge state
    @Published public var stickAnchorFace: FacePick? = nil
    @Published public var stickHoveredFace: FacePick? = nil
    @Published public var stickAlignFaceCenters: Bool = true
    @Published public var stickAutoMerge: Bool = true

    /// Hook registered by ViewportContainerView so MCP `screenshot` can render crisp offscreen Metal PNGs.
    var offscreenRenderHandler: ((Int, Int, OrbitCamera?, RenderSceneSnapshot?) -> Data?)? = nil
    var isDarkModeAppearance: Bool = true

    // Hold-Control tactile resize dots state
    @Published public var isControlPressed: Bool = false
    @Published public var hoveredResizeHandleID: String? = nil
    @Published public var activeResizeHandleID: String? = nil
    @Published public var activeResizeReadout: String? = nil

    // Fit-the-Hole tool state
    @Published public var fitTargetHoleID: UUID? = nil
    @Published public var fitHoveredPartID: UUID? = nil
    @Published public var fitClearancePreset: FitClearancePreset = .snug
    @Published public var fitMatchDepth: Bool = true
    @Published public var fitInsertIntoHole: Bool = true

    // Direct Place-Hinge tool state (live 3D ghost under cursor + R to flip Vertical/Horizontal!)
    @Published public var hingeAnchorFace: FacePick? = nil
    @Published public var hingeHoveredFace: FacePick? = nil
    @Published public var hingeOrientation: HingeOrientation = .vertical
    @Published public var hoverHingeCandidate: DirectHingeCandidate? = nil
    @Published public var hingeStayInTool: Bool = true
    @Published public var hingeDraftMode: HingeMode = .printInPlace
    @Published public var hingeAutoBarrelDiameter: Bool = true
    @Published public var hingeDraftBarrelDiameter: Double = 8.0
    @Published public var hingeDraftFullLength: Bool = false
    @Published public var hingeDraftLengthMM: Double = 24.0
    @Published public var hingeDraftKnuckleCount: Int = 5
    @Published public var hingeDraftClearance: Double = 0.35
    @Published public var hingeDraftPinDiameter: Double = 3.0
    @Published public var hingeDraftSpawnPin: Bool = true
    @Published public var hingeDraftAutoAlign: Bool = false
    private var lastHingeHoverInputs: (ray: Ray3D, freeMove: Bool, altRays: [Ray3D])? = nil

    // Straight-Line Cut / Slice tool state
    @Published public var cutMode: CutMode = .splitBoth
    @Published public var cutDirectionMode: CutDirectionMode = .screenAutoSnap
    @Published public var cutSeparationGapMM: Double = 2.0
    @Published public var cutStayInTool: Bool = false

    // 3D Text Stamp tool state (Emboss / Engrave / Cut-Through + Standalone 3D Text)
    @Published public var textDraft: TextAttachment = TextAttachment(
        text: "ezy3D",
        fontStyle: .boldSans,
        mode: .emboss,
        sizeMM: 10.0,
        depthMM: 1.6,
        rotationDeg: 0.0
    )
    @Published public var hoverTextCandidate: HoverTextCandidate? = nil
    @Published public var textStayInTool: Bool = false
    private var lastTextHoverInputs: (ray: Ray3D, freeMove: Bool)? = nil

    // Honeycomb Plastic-Saver tool state
    @Published public var honeycombDraft: HoneycombAttachment = HoneycombAttachment(
        name: "Honeycomb",
        cellSizeMM: 8.0,
        wallThicknessMM: 1.8,
        outerBorderMM: 3.5,
        isThrough: true,
        depthMM: 3.0,
        rotationDeg: 0.0
    )
    @Published public var hoverHoneycombCandidate: HoverHoneycombCandidate? = nil
    private var lastHoneycombHoverKey: (partID: UUID, normalBucket: SIMD3<Int>, draft: HoneycombAttachment)? = nil
    private var lastHoneycombHoverRay: Ray3D? = nil
    @Published public var activeCutDrag: ActiveCutDrag? = nil

    // Interlocking Slide (Dovetail / T-Slot) tool state
    @Published public var slideDraftProfile: SlideProfile = .dovetail
    @Published public var slideDraftAxisMode: SlideAxisMode = .dropIn
    @Published public var slideDraftDepthMM: Double = 5.0
    @Published public var slideDraftWidthMM: Double = 10.0
    @Published public var slideDraftFullLength: Bool = true
    @Published public var slideDraftLengthMM: Double = 24.0
    @Published public var slideDraftClearanceMM: Double = 0.30
    @Published public var slideDraftHasEndStop: Bool = false
    @Published public var slideDraftSwapSides: Bool = false
    @Published public var slideStayInTool: Bool = true
    @Published public var hoverSlideCandidate: DirectSlideCandidate? = nil
    private var lastSlideHoverInputs: (ray: Ray3D, freeMove: Bool, altRays: [Ray3D])? = nil

    @Published public var showStarterPrompt: Bool = true
    @Published public var showPartsTree: Bool = true
    @Published public var showInspector: Bool = true
    @Published public var snapStepMM: Double = 1.0
    @Published public var toast: ToastMessage? = nil

    // v1.0 Project file state (.ezy3d)
    @Published public var currentProjectURL: URL? = nil
    @Published public var hasUnsavedChanges: Bool = false

    // v1.0 Live Overhang / Printability Heatmap
    @Published public var showOverhangHeatmap: Bool = false
    @Published public var overhangThresholdDeg: Double = 45.0
    @Published public private(set) var printabilityReport: PrintabilityReport = .empty

    // v1.0.1 Measure Caliper Tool
    @Published public var measureStart: MeasureAnchor? = nil
    @Published public var measureEnd: MeasureAnchor? = nil
    @Published public var measureHovered: MeasureAnchor? = nil

    // v1.1.0 Morpho Organic Shape & 3D Clay Sculpt Brush Tool
    @Published public var morphoBrushMode: MorphoBrushMode = .pushOut
    @Published public var morphoBrushRadiusMM: Double = 14.0
    @Published public var morphoBrushStrengthMM: Double = 3.5
    @Published public var morphoHoveredPick: FacePick? = nil

    // v1.3.0 Sweet Teeth Tool (Zip-Tie Ratchet, Gear Rack, Grip Serrations, Square Detents)
    @Published public var sweetTeethDraft: SweetTeethAttachment = SweetTeethAttachment(
        name: "Sweet Teeth",
        profile: .ratchet,
        mode: .raised,
        pitchMM: 2.5,
        toothHeightMM: 1.4,
        lengthMM: 36.0,
        stripWidthMM: 10.0,
        rotationDeg: 0.0,
        flipDirection: false
    )
    @Published public var sweetTeethAutoFitFace: Bool = true
    @Published public var hoverSweetTeethCandidate: HoverSweetTeethCandidate? = nil
    private var lastSweetTeethHoverInputs: (ray: Ray3D, freeMove: Bool)? = nil

    // v1.2.0 Test-Modelo (Fusion-style Assembly Motion, Exploded View & Exact 3D Collision Check)
    @Published public var testMechanisms: [TestMechanism] = []
    @Published public var testPhase: Double = 0.0
    @Published public var testIsPlaying: Bool = false
    @Published public var testBounceMode: Bool = true
    @Published public var testSpeed: Double = 1.0
    @Published public var testExplodeFactor: Double = 0.0
    @Published public private(set) var testPartTransforms: [UUID: simd_double4x4] = [:]
    @Published public private(set) var testCollisionReport: TestCollisionReport = .empty
    @Published public private(set) var testLastSweepReport: TestMotionSweepReport? = nil
    @Published public var testHoveredHandleHint: String? = nil
    @Published public var testActiveDragReadout: String? = nil
    private var testAnimationTimer: Timer? = nil
    private var testPlayDirection: Double = 1.0
    // Post-release flywheel coasting & free-flight fan launch physics!
    private var testCoastMechanismID: String? = nil
    private var testCoastVelPhasePerSec: Double = 0.0
    private var testCoastWrapLoop: Bool = true
    private var testFreeFlightRiderIDs: Set<UUID> = []
    private var testFreeFlightHeightMM: Double = 0.0
    private var testFreeFlightVelZ: Double = 0.0
    private var testFreeFlightSpinDeg: Double = 0.0
    private var testFreeFlightSpinVelDeg: Double = 0.0
    private var testFreeFlightPeakMM: Double = 0.0
    /// Negative Z floor offset (mm) for downward-dropping Beyblade/top riders; `0.0` for upward-flying fans.
    private var testFreeFlightDropFloorMM: Double = 0.0

    // v1.4.0 Assemblo (Smart Magnetic Assembly Studio, Alignment Pins/Magnets, Magic Auto-Assemble & Print-Bed Toggle)
    @Published public var assembloSubMode: AssembloSubMode = .smartMate
    @Published public var assembloClearanceMM: Double = 0.20
    @Published public var assembloFlipped: Bool = false
    @Published public var assembloSpinDeg: Double = 0.0
    @Published public var assembloForcedMateKind: AssembloMateKind? = nil
    @Published public var assembloPickedAnchor: AssembloAnchor? = nil
    @Published public var assembloHoveredAnchor: AssembloAnchor? = nil
    @Published public var assembloSnapPreview: AssembloSnapPreview? = nil
    @Published public var assembloConnectorSpec: AssembloConnectorSpec = AssembloConnectorSpec()
    @Published public var assembloConnectorPreview: AssembloConnectorPreview? = nil
    @Published public var assembloMagicSuggestions: [AssembloMagicSuggestion] = []
    @Published public private(set) var assembloCollisionReport: TestCollisionReport = .empty
    private var assembloLastSnapContext: (movingPartID: UUID, targetPartID: UUID, clearanceAxis: SIMD3<Double>)? = nil

    public var hasSavedAssembledPose: Bool {
        !document.assembledPoseSnapshots.isEmpty
    }

    public var isPrintLayoutActive: Bool {
        document.isPrintLayoutActive
    }

    // v1.5.0 Print Prep (Built-In Exact-Footprint Brim / Mouse Ears & Breakaway Supports for Creality / Any Slicer)
    @Published public private(set) var evaluatedPrintPrep: EvaluatedPrintPrep = .empty
    @Published public var hoveredSupportAnchorID: String? = nil
    @Published public var hoveredManualSupportPreview: (top: SIMD3<Double>, baseZ: Double)? = nil

    // v1.6.0 AI Smart Supports Advisor (Local 6-Orientation + Bridge-Skip + BYOK AI API + MCP!)
    @Published public var smartSupportPlan: SmartSupportPlan? = nil
    @Published public var isAnalyzingSmartSupports: Bool = false
    @Published public var smartSupportError: String? = nil
    private var smartSupportTask: Task<Void, Never>? = nil

    public var printPrep: PrintPrepSpec {
        document.printPrep
    }

    // v1.0.1 Non-Destructive X-Ray Cross-Section Viewer
    @Published public var showSectionView: Bool = false
    @Published public var sectionAxis: SectionAxis = .z
    @Published public var sectionOffsetMM: Double = 10.0
    @Published public var sectionFlipped: Bool = false

    // v1.0.2 BYOK AI CAD Assistant
    @Published public var showAIAssistant: Bool = false
    @Published public var showAISettings: Bool = false
    @Published public var aiSettingsInitialTab: Int = 0 // 0 = API Key, 1 = MCP Server
    @Published public var aiSettings: AISettings = AISettingsStore.load()
    @Published public var aiMessages: [AIChatMessage] = []
    @Published public var aiIsGenerating: Bool = false
    @Published public var aiDraftPrompt: String = ""
    private var aiActiveTask: Task<Void, Never>? = nil

    // v1.0.3 Built-In Live MCP Server (Streamable HTTP on 127.0.0.1 + --mcp-stdio bridge)
    @Published public private(set) var mcpServerRunning: Bool = false
    @Published public private(set) var mcpServerError: String? = nil
    @Published public private(set) var mcpRecentActivity: [MCPActivityEntry] = []
    @Published public private(set) var mcpRequestCount: Int = 0
    private var mcpServer: MCPHTTPServer? = nil

    // v1.6.1 Persistent Printer Bed & Custom Printer Beds Library + v1.7.0 Multi-Bed Side-by-Side Workspace
    @Published public var customPrintBeds: [PrintBedPreset] = []
    @Published public var isShowingAddBedSheet: Bool = false
    @Published public var activeBedIndex: Int = 0
    /// Live Quick-Edit Text sheet target (triggered from right-click menu even on deeply merged children!).
    @Published public var quickEditTextTarget: DocumentOperations.EditableTextTarget? = nil

    // Quick Tool Ring (Double-Tap ⌘ ⌘ radial tool launcher around mouse pointer or screen center)
    @Published public var isQuickToolRingVisible: Bool = false
    @Published public var quickToolRingCenter: CGPoint = CGPoint(x: 450, y: 325)
    public var lastViewportMousePoint: CGPoint? = nil
    public var isPointerInsideViewport: Bool = false
    private var commandDoubleTapDetector = CommandDoubleTapDetector()

    // v2.0 Sketch Me — 2D Free Sketch & 2.5D Beta Multi-Sketch Studio
    @Published public var isSketchMeOpen: Bool = false
    @Published public var showSketchMeModeChooser: Bool = false

    public var allPrintBeds: [PrintBedPreset] {
        PrintBedPreset.all + customPrintBeds
    }

    public var activeBedCenterXY: SIMD2<Double> {
        let clamped = max(0, min(max(0, document.bedCount - 1), activeBedIndex))
        return document.printBed.plateCenterXY(index: clamped)
    }

    // Viewport camera & size (kept in sync with Metal renderer for 3D-to-2D overlay pills)
    @Published public var camera = OrbitCamera()
    @Published public var viewportSize: CGSize = CGSize(width: 900, height: 650)

    private let evaluator = GeometryEvaluator()
    private var undoStack = UndoStack<DesignDocument>()
    private var sketchUndoStack = UndoStack<SketchDocument>()
    private var colorCursor: Int = 0
    private var toastDismissTask: Task<Void, Never>?
    nonisolated(unsafe) private var flagsMonitor: Any?
    nonisolated(unsafe) private var keyMonitor: Any?

    /// Ordered selection list so "Subtract" always knows which part was selected first (base) vs second (cutter).
    public private(set) var selectionOrder: [UUID] = []

    public init(document: DesignDocument? = nil, enableMCPServer: Bool = true) {
        self.customPrintBeds = PrintBedLibrary.customBeds()
        self.document = document ?? DesignDocument(printBed: PrintBedLibrary.lastSelectedBed())
        recomputeGeometry()
        installModifierMonitor()
        if enableMCPServer {
            setupMCPServer()
        }
    }

    deinit {
        if let monitor = flagsMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let km = keyMonitor {
            NSEvent.removeMonitor(km)
        }
    }

    private func installModifierMonitor() {
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let ctrl = mods.contains(.control)
            let cmd = mods.contains(.command)
            let otherMods = !mods.intersection([.shift, .control, .option]).isEmpty
            let ts = event.timestamp
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isControlPressed != ctrl {
                    self.isControlPressed = ctrl
                    if ctrl {
                        self.hoveredHoleID = nil
                    } else if self.activeResizeHandleID == nil {
                        self.hoveredResizeHandleID = nil
                    }
                }
                let typingInText = (NSApp.keyWindow?.firstResponder is NSTextView)
                if typingInText {
                    self.commandDoubleTapDetector.reset()
                } else if self.commandDoubleTapDetector.handleFlagsChanged(
                    commandPressed: cmd,
                    otherModifiersPressed: otherMods,
                    timestamp: ts
                ) {
                    self.toggleQuickToolRing()
                }
            }
            return event
        }

        // Keyboard monitor: invalidates Command taps during shortcuts (⌘Z/⌘S/⌘C), Escape dismisses Quick Tool Ring,
        // and bare Spacebar toggles "Orient by Side" from anywhere in the app (never hijacks typing in text fields!)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                self.commandDoubleTapDetector.handleNonModifierInput()

                // Escape closes Quick Tool Ring first without disturbing active tool
                if event.keyCode == 53, self.isQuickToolRingVisible {
                    self.dismissQuickToolRing()
                    return true
                }

                guard event.keyCode == 49,
                      !event.isARepeat,
                      event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty else {
                    return false
                }
                if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
                    return false
                }
                guard !self.showStarterPrompt, !self.evaluatedParts.isEmpty else {
                    return false
                }
                if self.toolMode == .testModelo {
                    self.toggleTestPlayPause()
                    return true
                }
                self.toggleOrientFaceMode()
                return true
            }
            return handled ? nil : event
        }
    }

    public func notifyNonModifierInputForCommandTap() {
        commandDoubleTapDetector.handleNonModifierInput()
    }

    public func toggleQuickToolRing() {
        if isQuickToolRingVisible {
            isQuickToolRingVisible = false
            return
        }
        guard !showAISettings, !isShowingAddBedSheet, quickEditTextTarget == nil else { return }
        let insideWindow = NSApp.keyWindow.map { $0.frame.contains(NSEvent.mouseLocation) } ?? false
        quickToolRingCenter = QuickToolRingLayout.resolvedCenter(
            pointer: lastViewportMousePoint,
            isPointerInsideViewport: isPointerInsideViewport && insideWindow,
            viewportSize: viewportSize,
            outerRadius: 196.0
        )
        isQuickToolRingVisible = true
    }

    public func dismissQuickToolRing() {
        if isQuickToolRingVisible {
            isQuickToolRingVisible = false
        }
    }

    // MARK: - Computed Selection Helpers

    public var canUndo: Bool { isSketchMeOpen ? sketchUndoStack.canUndo : undoStack.canUndo }
    public var canRedo: Bool { isSketchMeOpen ? sketchUndoStack.canRedo : undoStack.canRedo }
    public var canUndoSketch: Bool { sketchUndoStack.canUndo }
    public var canRedoSketch: Bool { sketchUndoStack.canRedo }

    public var primarySelectedPartID: UUID? {
        if let first = selectionOrder.first, selectedPartIDs.contains(first) {
            return first
        }
        return selectedPartIDs.first
    }

    public var activeInspectedNodeID: UUID? {
        selectedSubNodeID ?? primarySelectedPartID
    }

    public var activeInspectedNode: PartNode? {
        guard let id = activeInspectedNodeID else { return nil }
        return DocumentOperations.findNode(id: id, in: document.parts)
    }

    public var primarySelectedEvaluatedPart: EvaluatedPart? {
        guard let id = primarySelectedPartID else { return nil }
        return evaluatedParts.first { $0.partID == id }
    }

    public var selectedHoleInfo: (ownerPartID: UUID, hole: HoleSpec)? {
        guard let hid = selectedHoleID else { return nil }
        return DocumentOperations.findHole(holeID: hid, in: document.parts)
    }

    public var selectedHolePreview: EvaluatedHolePreview? {
        guard let hid = selectedHoleID else { return nil }
        for part in evaluatedParts {
            if let found = part.holePreviews.first(where: { $0.holeID == hid }) {
                return found
            }
        }
        return nil
    }

    public var activeHoleEdgeGuides: HoleEdgeGuides? {
        if showResizeHandles || showHoleResizeHandles {
            return nil
        }
        if toolMode == .hole {
            return hoverHoleCandidate?.edgeGuides
        }
        return selectedHolePreview?.edgeGuides
    }

    public var rotationGizmoState: RotationGizmoState? {
        guard toolMode == .rotate,
              let eval = primarySelectedEvaluatedPart,
              !eval.boundingBox.isEmpty else {
            return nil
        }
        let radius = max(24.0, simd_length(eval.boundingBox.size) * 0.66)
        return RotationGizmoState(
            partID: eval.partID,
            center: eval.boundingBox.center,
            radius: radius,
            hoveredAxis: hoveredRotationAxis,
            activeAxis: activeRotationDragAxis,
            activeStartAngleRad: activeRotationStartAngleRad,
            activeDeltaDeg: activeRotationDeltaDeg
        )
    }

    public var showResizeHandles: Bool {
        guard !showStarterPrompt,
              (isControlPressed || activeResizeHandleID != nil),
              toolMode != .hole,
              toolMode != .stick,
              toolMode != .fitHole,
              toolMode != .hinge,
              toolMode != .slide,
              toolMode != .cut,
              toolMode != .orientFace,
              toolMode != .text,
              toolMode != .honeycomb,
              toolMode != .measure,
              toolMode != .morpho,
              toolMode != .sweetTeeth,
              toolMode != .testModelo,
              selectedHoleID == nil else {
            return false
        }
        return primarySelectedEvaluatedPart != nil
    }

    public var showHoleResizeHandles: Bool {
        guard !showStarterPrompt,
              (isControlPressed || activeResizeHandleID != nil),
              toolMode == .select,
              selectedHoleID != nil else {
            return false
        }
        return selectedHolePreview != nil
    }

    public var activeHoleResizeHandles: [HoleResizeHandle] {
        guard showHoleResizeHandles,
              let preview = selectedHolePreview else {
            return []
        }
        return HoleResizeHandleBuilder.handles(for: preview)
    }

    public func applyHoleResize(
        initialHole: HoleSpec,
        handle: HoleResizeHandle,
        deltaMM: Double,
        freeMove: Bool
    ) {
        let step = freeMove ? 0.1 : min(snapStepMM, 0.5)
        let result = HoleResizeHandleBuilder.resizedHole(
            from: initialHole,
            handle: handle,
            deltaMM: deltaMM,
            snapStepMM: step
        )
        updateHole(holeID: handle.holeID, recordHistory: false) { hole in
            hole.diameter = result.hole.diameter
            hole.secondarySize = result.hole.secondarySize
            hole.depth = result.hole.depth
            hole.counterboreDiameter = result.hole.counterboreDiameter
        }
        activeResizeReadout = result.readout
    }

    public var activeSelectedHingeAxes: [EvaluatedHingeAxis] {
        guard !selectedPartIDs.isEmpty else { return [] }
        var seenGroups: Set<UUID> = []
        var axes: [EvaluatedHingeAxis] = []
        for part in evaluatedParts where selectedPartIDs.contains(part.partID) {
            for axis in part.hingeAxes where !seenGroups.contains(axis.groupID) {
                seenGroups.insert(axis.groupID)
                axes.append(axis)
            }
        }
        return axes
    }

    public var activeSelectedSlideAxes: [EvaluatedSlideAxis] {
        guard !selectedPartIDs.isEmpty else { return [] }
        var seenGroups: Set<UUID> = []
        var axes: [EvaluatedSlideAxis] = []
        for part in evaluatedParts where selectedPartIDs.contains(part.partID) {
            for axis in part.slideAxes where !seenGroups.contains(axis.groupID) {
                seenGroups.insert(axis.groupID)
                axes.append(axis)
            }
        }
        return axes
    }

    public var hasAnyHoles: Bool {
        evaluatedParts.contains { !$0.holePreviews.isEmpty }
    }

    public var canUseFitHole: Bool {
        hasAnyHoles && document.parts.count >= 2
    }

    public var isSelectionScrewified: Bool {
        if let info = selectedHoleInfo {
            return info.hole.shape == .circle && info.hole.isThreaded
        }
        return activeInspectedNode?.thread != nil
    }

    public var canScrewifySelection: Bool {
        if let info = selectedHoleInfo {
            return info.hole.shape == .circle
        }
        return activeInspectedNode != nil || !document.parts.isEmpty
    }

    public var fitTargetHolePreview: (hostPart: EvaluatedPart, hole: EvaluatedHolePreview)? {
        guard let hid = fitTargetHoleID else { return nil }
        for part in evaluatedParts {
            if let hp = part.holePreviews.first(where: { $0.holeID == hid }) {
                return (part, hp)
            }
        }
        return nil
    }

    public var activeResizeHandles: [ResizeHandle] {
        guard showResizeHandles,
              let eval = primarySelectedEvaluatedPart else {
            return []
        }
        return ResizeHandleBuilder.handles(for: eval)
    }

    public func applyCornerResize(
        initialNode: PartNode,
        handle: ResizeHandle,
        scaleFactor: Double
    ) {
        DocumentOperations.applyCornerUniformResize(
            initialNode: initialNode,
            handle: handle,
            scaleFactor: scaleFactor,
            in: &document.parts
        )
        recomputeGeometry()
        if let eval = evaluatedParts.first(where: { $0.partID == initialNode.id }) {
            let sz = eval.boundingBox.size
            activeResizeReadout = String(format: "%.1f × %.1f × %.1f mm (%.2f×)", sz.x, sz.y, sz.z, scaleFactor)
        }
    }

    public func applyEdgeResize(
        initialNode: PartNode,
        handle: ResizeHandle,
        targetSpanMM: Double
    ) {
        DocumentOperations.applyEdgeDirectionalResize(
            initialNode: initialNode,
            handle: handle,
            targetSpanMM: targetSpanMM,
            in: &document.parts
        )
        recomputeGeometry()
        if case .edge(let axis, _) = handle.kind,
           axis == 2,
           let node = document.parts.first(where: { $0.id == initialNode.id }),
           let boltInfo = BoltBuilder.inspectHeadedBolt(node) {
            activeResizeReadout = String(
                format: "Shaft: %.1f mm (Total %.1f mm)",
                boltInfo.shaftLength,
                boltInfo.headHeight + boltInfo.shaftLength
            )
        } else {
            activeResizeReadout = String(format: "%@: %.1f mm", handle.kind.label, targetSpanMM)
        }
    }

    public var canMergeSelection: Bool {
        selectedPartIDs.count >= 2
    }

    public var canSubtractSelection: Bool {
        selectedPartIDs.count >= 2
    }

    public var canUnmergeSelection: Bool {
        guard selectedPartIDs.count == 1,
              let id = primarySelectedPartID,
              let part = document.parts.first(where: { $0.id == id }) else {
            return false
        }
        return part.isBoolean
    }

    public var totalTriangleCount: Int {
        evaluatedParts.reduce(0) { $0 + $1.solid.triangleCount }
    }

    public var allPartsWatertight: Bool {
        !evaluatedParts.isEmpty && evaluatedParts.allSatisfy(\.isWatertight)
    }

    // MARK: - Geometry Evaluation

    public func recomputeGeometry() {
        evaluatedParts = evaluator.evaluate(document: document)
        printabilityReport = PrintabilityAnalyzer.analyze(
            parts: evaluatedParts,
            bed: document.printBed,
            bedCount: document.bedCount,
            overhangThresholdDeg: overhangThresholdDeg
        )
        recomputePrintPrep()
    }

    public func recomputePrintPrep() {
        if document.printPrep.isAnyEnabled && !evaluatedParts.isEmpty {
            evaluatedPrintPrep = PrintPrepEngine.evaluate(
                spec: document.printPrep,
                parts: evaluatedParts
            )
        } else {
            evaluatedPrintPrep = .empty
        }
    }

    private func recordUndo() {
        undoStack.record(document)
        hasUnsavedChanges = true
    }

    // MARK: - Undo / Redo

    public func undo() {
        if isSketchMeOpen {
            undoSketchMe()
            return
        }
        guard let prev = undoStack.undo(current: document) else { return }
        document = prev
        hasUnsavedChanges = true
        sanitizeSelection()
        recomputeGeometry()
    }

    public func redo() {
        if isSketchMeOpen {
            redoSketchMe()
            return
        }
        guard let next = undoStack.redo(current: document) else { return }
        document = next
        hasUnsavedChanges = true
        sanitizeSelection()
        recomputeGeometry()
    }

    public func recordSketchUndo() {
        sketchUndoStack.record(document.sketchStudio)
        hasUnsavedChanges = true
    }

    public func undoSketchMe() {
        guard let prev = sketchUndoStack.undo(current: document.sketchStudio) else { return }
        document.sketchStudio = prev
        hasUnsavedChanges = true
    }

    public func redoSketchMe() {
        guard let next = sketchUndoStack.redo(current: document.sketchStudio) else { return }
        document.sketchStudio = next
        hasUnsavedChanges = true
    }

    private func sanitizeSelection() {
        let topIDs = Set(document.parts.map(\.id))
        selectedPartIDs = selectedPartIDs.intersection(topIDs)
        selectionOrder = selectionOrder.filter { selectedPartIDs.contains($0) }
        if let sub = selectedSubNodeID, DocumentOperations.findNode(id: sub, in: document.parts) == nil {
            selectedSubNodeID = nil
        }
        if let hid = selectedHoleID, DocumentOperations.findHole(holeID: hid, in: document.parts) == nil {
            selectedHoleID = nil
        }
    }

    // MARK: - Document Lifecycle & Spawning

    public func newDocument(showPrompt: Bool = true) {
        recordUndo()
        document = DesignDocument(printBed: PrintBedLibrary.lastSelectedBed())
        activeBedIndex = 0
        selectedPartIDs = []
        selectionOrder = []
        selectedSubNodeID = nil
        selectedHoleID = nil
        hoverHoleCandidate = nil
        hingeAnchorFace = nil
        hingeHoveredFace = nil
        hoverHingeCandidate = nil
        hoverSlideCandidate = nil
        hoverTextCandidate = nil
        lastTextHoverInputs = nil
        hoverHoneycombCandidate = nil
        lastHoneycombHoverKey = nil
        lastHoneycombHoverRay = nil
        activeCutDrag = nil
        orientHoveredFace = nil
        toolMode = .select
        colorCursor = 0
        currentProjectURL = nil
        hasUnsavedChanges = false
        recomputeGeometry()
        showStarterPrompt = showPrompt
    }

    public func pickStarterShape(_ kind: ShapeKind) {
        showStarterPrompt = false
        document.parts = []
        undoStack.clear()
        colorCursor = 0
        spawnShape(kind, centered: true)
        frameCameraOnSelection()
    }

    public func startBlank() {
        showStarterPrompt = false
    }

    @discardableResult
    public func spawnShape(_ kind: ShapeKind, centered: Bool = false) -> PartNode {
        recordUndo()
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1

        var offsetXY = activeBedCenterXY
        if !centered && !document.parts.isEmpty {
            // Place neatly beside existing parts on the active bed so the user immediately sees the new shape
            let step = Double(document.parts.count)
            var local = SIMD2<Double>(step * 28.0, (step.truncatingRemainder(dividingBy: 2) == 0 ? 0 : 18.0))
            if local.x > 75 { local.x = -55 + (step * 15).truncatingRemainder(dividingBy: 110) }
            offsetXY += local
        }

        let sameCount = document.parts.filter { $0.name.hasPrefix(kind.displayName) }.count
        let name = sameCount == 0 ? kind.displayName : "\(kind.displayName) \(sameCount + 1)"
        let node = PartNode.makePrimitive(kind: kind, name: name, color: color, positionXY: offsetXY)
        document.parts.append(node)
        selectOnly(partID: node.id)
        toolMode = .select
        clearToolHoverStates()
        recomputeGeometry()
        return node
    }

    @discardableResult
    public func spawnHoneycombPlate(centered: Bool = false) -> PartNode {
        recordUndo()
        showStarterPrompt = false
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1

        var offsetXY = activeBedCenterXY
        if !centered && !document.parts.isEmpty {
            let step = Double(document.parts.count)
            var local = SIMD2<Double>(step * 28.0, (step.truncatingRemainder(dividingBy: 2) == 0 ? 0 : 18.0))
            if local.x > 75 { local.x = -55 + (step * 15).truncatingRemainder(dividingBy: 110) }
            offsetXY += local
        }

        let sameCount = document.parts.filter { $0.name.hasPrefix("Honeycomb Plate") }.count
        let name = sameCount == 0 ? "Honeycomb Plate" : "Honeycomb Plate \(sameCount + 1)"
        let node = PartNode.makeHoneycombPlate(name: name, color: color, positionXY: offsetXY)
        document.parts.append(node)
        selectOnly(partID: node.id)
        toolMode = .select
        clearToolHoverStates()
        recomputeGeometry()
        if centered { frameCameraOnSelection() }
        showToast("Created editable Honeycomb Plate (edit cell size & walls in Inspector)")
        return node
    }

    @discardableResult
    public func spawnStandaloneText(
        text: String? = nil,
        fontStyle: TextFontStyle? = nil,
        sizeMM: Double? = nil,
        centered: Bool = false
    ) -> PartNode {
        recordUndo()
        showStarterPrompt = false
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1

        var offsetXY = activeBedCenterXY
        if !centered && !document.parts.isEmpty {
            let step = Double(document.parts.count)
            var local = SIMD2<Double>(step * 24.0, (step.truncatingRemainder(dividingBy: 2) == 0 ? -18.0 : 18.0))
            if local.x > 75 { local.x = -55 + (step * 15).truncatingRemainder(dividingBy: 110) }
            offsetXY += local
        }

        let rawText = (text ?? textDraft.text).trimmingCharacters(in: .whitespacesAndNewlines)
        let spec = Text3DSpec(
            text: rawText.isEmpty ? "ezy3D" : rawText,
            fontStyle: fontStyle ?? textDraft.fontStyle,
            customFontName: textDraft.customFontName,
            sizeMM: max(4.0, sizeMM ?? max(12.0, textDraft.sizeMM)),
            heightMM: 3.5,
            hasBackingPlate: true,
            backingThicknessMM: 2.0,
            backingPaddingMM: 3.5
        )
        let node = PartNode.makeStandaloneText(spec: spec, color: color, positionXY: offsetXY)
        document.parts.append(node)
        selectOnly(partID: node.id)
        toolMode = .select
        clearToolHoverStates()
        recomputeGeometry()
        if centered { frameCameraOnSelection() }
        showToast("Created 3D Text \"\(spec.text)\" on print bed (edit text, font & plaque in Inspector)")
        return node
    }

    public func clearToolHoverStates() {
        hoverHoleCandidate = nil
        hoverTextCandidate = nil
        lastTextHoverInputs = nil
        hoverHoneycombCandidate = nil
        lastHoneycombHoverKey = nil
        lastHoneycombHoverRay = nil
        stickAnchorFace = nil
        stickHoveredFace = nil
        hingeAnchorFace = nil
        hingeHoveredFace = nil
        hoverHingeCandidate = nil
        hoverSlideCandidate = nil
        activeCutDrag = nil
        orientHoveredFace = nil
        fitTargetHoleID = nil
        fitHoveredPartID = nil
        hoveredRotationAxis = nil
        activeRotationDragAxis = nil
        measureStart = nil
        measureEnd = nil
        measureHovered = nil
        morphoHoveredPick = nil
        hoverSweetTeethCandidate = nil
        lastSweetTeethHoverInputs = nil
        clearAssembloHoverStates()
        hoveredSupportAnchorID = nil
        hoveredManualSupportPreview = nil
        smartSupportPlan = nil
        smartSupportError = nil
        smartSupportTask?.cancel()
        isAnalyzingSmartSupports = false
        stopTestModeloSession()
    }

    public func exitToSelectMode() {
        toolMode = .select
        clearToolHoverStates()
    }

    // MARK: - Selection

    public func selectOnly(partID: UUID) {
        selectedPartIDs = [partID]
        selectionOrder = [partID]
        selectedSubNodeID = nil
        selectedHoleID = nil
    }

    public func toggleSelection(partID: UUID) {
        if selectedPartIDs.contains(partID) {
            selectedPartIDs.remove(partID)
            selectionOrder.removeAll { $0 == partID }
        } else {
            selectedPartIDs.insert(partID)
            selectionOrder.append(partID)
        }
        selectedSubNodeID = nil
        selectedHoleID = nil
    }

    public func selectSubNode(nodeID: UUID) {
        if let owner = DocumentOperations.findTopLevelOwner(of: nodeID, in: document.parts) {
            selectedPartIDs = [owner]
            selectionOrder = [owner]
            selectedSubNodeID = (nodeID == owner) ? nil : nodeID
            selectedHoleID = nil
        }
    }

    public func selectHole(holeID: UUID) {
        if let info = DocumentOperations.findHole(holeID: holeID, in: document.parts),
           let owner = DocumentOperations.findTopLevelOwner(of: info.ownerPartID, in: document.parts) {
            selectedPartIDs = [owner]
            selectionOrder = [owner]
            selectedSubNodeID = nil
            selectedHoleID = holeID
            toolMode = .select
            hoverHoleCandidate = nil
        }
    }

    public func clearSelection() {
        selectedPartIDs = []
        selectionOrder = []
        selectedSubNodeID = nil
        selectedHoleID = nil
    }

    // MARK: - Part Mutations (Resize, Transform, Color, Delete, Duplicate)

    public func beginContinuousEdit() {
        recordUndo()
    }

    public func resizeNode(nodeID: UUID, axis: Int, value: Double, recordHistory: Bool = true) {
        if recordHistory { recordUndo() }
        DocumentOperations.resizePrimitive(nodeID: nodeID, axis: axis, newValue: value, keepOnBed: true, in: &document.parts)
        recomputeGeometry()
    }

    public func updatePrimitive(nodeID: UUID, recordHistory: Bool = true, _ mutate: (inout PrimitiveSpec) -> Void) {
        if recordHistory { recordUndo() }
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { node in
            guard case .primitive(var spec) = node.content else { return }
            let oldH = spec.nominalSize.z
            mutate(&spec)
            let newH = spec.nominalSize.z
            if abs(newH - oldH) > 1e-6 {
                node.transform.position.z += (newH - oldH) * 0.5
            }
            node.content = .primitive(spec)
        }
        recomputeGeometry()
    }

    public func updateNodeTransform(nodeID: UUID, recordHistory: Bool = true, _ mutate: (inout Transform3D) -> Void) {
        if recordHistory { recordUndo() }
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { node in
            mutate(&node.transform)
        }
        recomputeGeometry()
    }

    public func updateNodeMetadata(nodeID: UUID, name: String? = nil, color: PartColor? = nil) {
        recordUndo()
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { node in
            if let name = name { node.name = name }
            if let color = color { node.color = color }
        }
        recomputeGeometry()
    }

    public func dropSelectedToBed() {
        guard !selectedPartIDs.isEmpty else { return }
        recordUndo()
        for id in selectedPartIDs {
            if let eval = evaluatedParts.first(where: { $0.partID == id }) {
                DocumentOperations.dropToBed(partID: id, evaluated: eval, in: &document.parts)
            }
        }
        recomputeGeometry()
    }

    public func duplicateSelected() {
        guard let id = primarySelectedPartID else { return }
        recordUndo()
        if let clone = DocumentOperations.duplicatePart(id: id, in: &document.parts) {
            selectOnly(partID: clone.id)
            recomputeGeometry()
        }
    }

    public func deleteSelection() {
        if let holeID = selectedHoleID {
            deleteHole(holeID: holeID)
            return
        }
        if let subID = selectedSubNodeID {
            recordUndo()
            DocumentOperations.removeNode(id: subID, in: &document.parts)
            selectedSubNodeID = nil
            sanitizeSelection()
            recomputeGeometry()
            return
        }
        guard !selectedPartIDs.isEmpty else { return }
        recordUndo()
        for id in selectedPartIDs {
            DocumentOperations.removeNode(id: id, in: &document.parts)
        }
        clearSelection()
        recomputeGeometry()
    }

    // MARK: - Merge & Subtract

    public func mergeSelected() {
        guard selectionOrder.count >= 2 else { return }

        // Check if the selected parts actually overlap; if they are apart, guide the user into
        // Face-to-Face Stick & Merge so they can pick which sides should stick together!
        let selectedEvals = selectionOrder.compactMap { id in
            evaluatedParts.first { $0.partID == id }
        }
        if selectedEvals.count == 2 && !boundingBoxesTouch(selectedEvals[0].boundingBox, selectedEvals[1].boundingBox) {
            enterStickMode()
            showToast("Parts are apart — click one side on each object to stick & merge them!")
            return
        }
        mergeSelectedInPlace()
    }

    public func mergeSelectedInPlace() {
        guard selectionOrder.count >= 2 else { return }
        recordUndo()
        if let merged = DocumentOperations.mergeParts(ids: selectionOrder, in: &document.parts) {
            selectOnly(partID: merged.id)
            recomputeGeometry()
            showToast("Merged into one watertight solid")
        }
    }

    private func boundingBoxesTouch(_ a: BoundingBox3D, _ b: BoundingBox3D, tolerance: Double = 0.25) -> Bool {
        let overlapX = a.min.x <= b.max.x + tolerance && a.max.x >= b.min.x - tolerance
        let overlapY = a.min.y <= b.max.y + tolerance && a.max.y >= b.min.y - tolerance
        let overlapZ = a.min.z <= b.max.z + tolerance && a.max.z >= b.min.z - tolerance
        return overlapX && overlapY && overlapZ
    }

    // MARK: - Rotate Tool Operations

    public func toggleRotateTool() {
        if toolMode == .rotate {
            toolMode = .select
            hoveredRotationAxis = nil
            activeRotationDragAxis = nil
        } else {
            // Ensure a single focused object is selected so the 3D X/Y/Z rings always appear immediately!
            if let primary = primarySelectedPartID {
                selectOnly(partID: primary)
            } else if let first = document.parts.first {
                selectOnly(partID: first.id)
            }
            toolMode = .rotate
            selectedHoleID = nil
            hoverHoleCandidate = nil
            stickAnchorFace = nil
            stickHoveredFace = nil
            fitTargetHoleID = nil
            fitHoveredPartID = nil
            hingeAnchorFace = nil
            hingeHoveredFace = nil
            hoverHingeCandidate = nil
            hoverSlideCandidate = nil
            activeCutDrag = nil
            orientHoveredFace = nil
        }
    }

    // MARK: - Spacebar Orient-by-Side (Lay Face on Bed / Up / Front)

    public func toggleOrientFaceMode() {
        if toolMode == .orientFace {
            exitOrientFaceMode()
        } else {
            enterOrientFaceMode()
        }
    }

    public func enterOrientFaceMode() {
        guard !evaluatedParts.isEmpty else {
            showToast("Add a shape first before orienting a side", isError: true)
            return
        }
        toolMode = .orientFace
        selectedHoleID = nil
        hoverHoleCandidate = nil
        hoveredRotationAxis = nil
        activeRotationDragAxis = nil
        stickAnchorFace = nil
        stickHoveredFace = nil
        fitTargetHoleID = nil
        fitHoveredPartID = nil
        hingeAnchorFace = nil
        hingeHoveredFace = nil
        hoverHingeCandidate = nil
        hoverSlideCandidate = nil
        hoverTextCandidate = nil
        lastTextHoverInputs = nil
        hoverHoneycombCandidate = nil
        lastHoneycombHoverKey = nil
        lastHoneycombHoverRay = nil
        activeCutDrag = nil
        orientHoveredFace = nil
        showToast("Click any side of an object to place it \(orientFaceTarget.label) · Space to exit")
    }

    public func exitOrientFaceMode() {
        toolMode = .select
        orientHoveredFace = nil
    }

    public func updateOrientFaceHover(ray: Ray3D) {
        guard toolMode == .orientFace else {
            if orientHoveredFace != nil { orientHoveredFace = nil }
            return
        }
        guard let hit = evaluator.raycast(origin: ray.origin, direction: ray.direction, parts: evaluatedParts) else {
            orientHoveredFace = nil
            hoveredPartID = nil
            return
        }
        hoveredPartID = hit.topLevelPartID
        orientHoveredFace = FacePick(
            partID: hit.topLevelPartID,
            worldPoint: hit.worldPoint,
            worldNormal: hit.worldNormal
        )
    }

    public func commitOrientFaceClick(ray: Ray3D, keepMode: Bool = false) {
        updateOrientFaceHover(ray: ray)
        guard let face = orientHoveredFace,
              let eval = evaluatedParts.first(where: { $0.partID == face.partID }) else {
            return
        }

        recordUndo()
        let ok = OrientFaceOperations.orientPartByFace(
            face: face,
            target: orientFaceTarget,
            evaluated: eval,
            evaluator: evaluator,
            dropToBed: true,
            in: &document.parts
        )
        recomputeGeometry()
        selectOnly(partID: face.partID)

        if !keepMode && !orientStayInTool {
            exitOrientFaceMode()
        } else {
            orientHoveredFace = nil
        }

        if ok {
            switch orientFaceTarget {
            case .downOnBed:
                showToast("Laid chosen side flat on print bed (Z = 0) ✓")
            case .upTop:
                showToast("Oriented chosen side facing up ✓")
            case .towardFront:
                showToast("Oriented chosen side facing front ✓")
            }
        }
    }

    public func spinSelected90Deg() {
        if primarySelectedPartID == nil, let first = document.parts.first {
            selectOnly(partID: first.id)
        }
        rotateSelected(axis: .z, byDegrees: 90.0)
    }

    public func rotateSelected(axis: RotationAxis, byDegrees deltaDeg: Double) {
        guard let partID = activeInspectedNodeID,
              let eval = primarySelectedEvaluatedPart else { return }
        recordUndo()
        let deltaRot = simd_double4x4.rotation(axis: axis.unitVector, angleRad: deltaDeg * .pi / 180.0)
        let pivot = eval.boundingBox.center
        DocumentOperations.updateNode(id: partID, in: &document.parts) { node in
            node.transform = node.transform.applyingWorldRotation(deltaRot, around: pivot)
        }
        recomputeGeometry()
        if autoDropToBedOnRotate && axis != .z && selectedSubNodeID == nil {
            if let updatedEval = evaluatedParts.first(where: { $0.partID == partID }) {
                DocumentOperations.dropToBed(partID: partID, evaluated: updatedEval, in: &document.parts)
                recomputeGeometry()
            }
        }
    }

    public func resetSelectedRotation() {
        guard let partID = activeInspectedNodeID else { return }
        recordUndo()
        DocumentOperations.updateNode(id: partID, in: &document.parts) { node in
            node.transform.rotationDeg = .zero
        }
        recomputeGeometry()
        if autoDropToBedOnRotate && selectedSubNodeID == nil {
            if let updatedEval = evaluatedParts.first(where: { $0.partID == partID }) {
                DocumentOperations.dropToBed(partID: partID, evaluated: updatedEval, in: &document.parts)
                recomputeGeometry()
            }
        }
    }

    // MARK: - Face-to-Face Stick & Merge Tool

    public func toggleStickMode() {
        if toolMode == .stick {
            exitStickMode()
        } else {
            enterStickMode()
        }
    }

    public func enterStickMode() {
        toolMode = .stick
        selectedHoleID = nil
        hoverHoleCandidate = nil
        hoveredRotationAxis = nil
        activeRotationDragAxis = nil
        stickAnchorFace = nil
        stickHoveredFace = nil
        fitTargetHoleID = nil
        fitHoveredPartID = nil
        hingeAnchorFace = nil
        hingeHoveredFace = nil
        hoverHingeCandidate = nil
        hoverSlideCandidate = nil
        hoverTextCandidate = nil
        lastTextHoverInputs = nil
        hoverHoneycombCandidate = nil
        lastHoneycombHoverKey = nil
        lastHoneycombHoverRay = nil
        activeCutDrag = nil
        orientHoveredFace = nil
    }

    public func exitStickMode() {
        toolMode = .select
        stickAnchorFace = nil
        stickHoveredFace = nil
    }

    // MARK: - Connect-with-Hinge Tool Operations

    public func toggleHingeMode() {
        if toolMode == .hinge {
            exitHingeMode()
        } else {
            enterHingeMode()
        }
    }

    public func enterHingeMode() {
        toolMode = .hinge
        selectedHoleID = nil
        hoverHoleCandidate = nil
        hoveredRotationAxis = nil
        activeRotationDragAxis = nil
        stickAnchorFace = nil
        stickHoveredFace = nil
        fitTargetHoleID = nil
        fitHoveredPartID = nil
        hingeAnchorFace = nil
        hingeHoveredFace = nil
        hoverHingeCandidate = nil
        hoverSlideCandidate = nil
        hoverTextCandidate = nil
        lastTextHoverInputs = nil
        hoverHoneycombCandidate = nil
        lastHoneycombHoverKey = nil
        lastHoneycombHoverRay = nil
        activeCutDrag = nil
        orientHoveredFace = nil
        showToast("Hover any seam (or empty bed) and click to place each hinge · Press R to flip Vertical ↕ / Horizontal ↔")
    }

    public func toggleHingeOrientation() {
        hingeOrientation = hingeOrientation.toggled
        if toolMode == .hinge, let last = lastHingeHoverInputs {
            updateHingeHover(ray: last.ray, freeMove: last.freeMove, altRays: last.altRays)
        }
        showToast("Hinge orientation: \(hingeOrientation.label)")
    }

    public func refreshHingeHoverIfActive() {
        if toolMode == .hinge, let last = lastHingeHoverInputs {
            updateHingeHover(ray: last.ray, freeMove: last.freeMove, altRays: last.altRays)
        }
    }

    public var hingeLivePreview: HingePreviewInfo? { nil }

    private var currentHingeBuildOptions: HingeBuildOptions {
        HingeBuildOptions(
            mode: hingeDraftMode,
            barrelDiameter: hingeAutoBarrelDiameter ? nil : hingeDraftBarrelDiameter,
            lengthMM: hingeDraftFullLength ? nil : max(10.0, hingeDraftLengthMM),
            knuckleCount: hingeDraftKnuckleCount,
            clearance: hingeDraftClearance,
            pinDiameter: hingeDraftPinDiameter,
            spawnMatchingPin: hingeDraftSpawnPin,
            autoAlignParts: hingeDraftAutoAlign
        )
    }

    public func exitHingeMode() {
        toolMode = .select
        hingeAnchorFace = nil
        hingeHoveredFace = nil
        hoverHingeCandidate = nil
        lastHingeHoverInputs = nil
    }

    // MARK: - Straight-Line Cut / Slice Tool Operations

    public func toggleCutMode() {
        if toolMode == .cut {
            exitCutMode()
        } else {
            enterCutMode()
        }
    }

    public func enterCutMode() {
        guard !evaluatedParts.isEmpty else {
            showToast("Add a shape first before using the Cut tool", isError: true)
            return
        }
        toolMode = .cut
        selectedHoleID = nil
        hoverHoleCandidate = nil
        hoveredRotationAxis = nil
        activeRotationDragAxis = nil
        stickAnchorFace = nil
        stickHoveredFace = nil
        fitTargetHoleID = nil
        fitHoveredPartID = nil
        hingeAnchorFace = nil
        hingeHoveredFace = nil
        hoverHingeCandidate = nil
        hoverSlideCandidate = nil
        hoverTextCandidate = nil
        lastTextHoverInputs = nil
        hoverHoneycombCandidate = nil
        lastHoneycombHoverKey = nil
        lastHoneycombHoverRay = nil
        activeCutDrag = nil
        orientHoveredFace = nil
        showToast("Drag a straight line across any object (or multiple objects) to slice cleanly")
    }

    public func exitCutMode() {
        toolMode = .select
        activeCutDrag = nil
    }

    public func updateCutDrag(
        screenStart: CGPoint,
        rawScreenEnd: CGPoint,
        viewportSize: CGSize,
        freeAngle: Bool,
        shiftSnap15: Bool
    ) {
        let dx = Double(rawScreenEnd.x - screenStart.x)
        let dy = Double(rawScreenEnd.y - screenStart.y)
        let distPx = hypot(dx, dy)

        var angleDeg = atan2(-dy, dx) * 180.0 / .pi
        var isSnapped = false
        var snappedEnd = rawScreenEnd

        if distPx >= 4.0 && !freeAngle {
            if shiftSnap15 {
                let s = (angleDeg / 15.0).rounded() * 15.0
                angleDeg = s
                isSnapped = true
            } else {
                let nearest45 = (angleDeg / 45.0).rounded() * 45.0
                if abs(angleDeg - nearest45) <= 6.5 {
                    angleDeg = nearest45
                    isSnapped = true
                }
            }
            if isSnapped {
                let rad = angleDeg * .pi / 180.0
                snappedEnd = CGPoint(
                    x: screenStart.x + CGFloat(distPx * cos(rad)),
                    y: screenStart.y - CGFloat(distPx * sin(rad))
                )
            }
        }

        // Build 3D cut plane from screen segment
        var cutPlane: CutPlaneSpec? = nil
        var targets: Set<UUID> = []

        if distPx >= 8.0 {
            let depthDir = CutOperations.effectiveCutDepthDirection(
                cameraForward: camera.forward,
                mode: cutDirectionMode
            )
            var sceneBox = BoundingBox3D.zero
            for p in evaluatedParts {
                sceneBox = sceneBox.union(p.boundingBox)
            }
            let refOrigin = sceneBox.isEmpty ? SIMD3<Double>(0, 0, 8) : sceneBox.center

            let rayA = camera.ray(at: screenStart, viewportSize: viewportSize)
            let rayB = camera.ray(at: snappedEnd, viewportSize: viewportSize)

            let useDepthPlane = abs(simd_dot(camera.forward, depthDir)) > 0.22
            let projNormal = useDepthPlane ? depthDir : camera.forward

            if var wA = rayA.intersectPlane(planeOrigin: refOrigin, planeNormal: projNormal),
               var wB = rayB.intersectPlane(planeOrigin: refOrigin, planeNormal: projNormal) {
                if !useDepthPlane {
                    wA -= depthDir * simd_dot(wA - refOrigin, depthDir)
                    wB -= depthDir * simd_dot(wB - refOrigin, depthDir)
                }
                let rawDelta = wB - wA
                let len = simd_length(rawDelta)
                if len > 0.5 {
                    if isSnapped {
                        let unit = rawDelta / len
                        let exactAxes: [SIMD3<Double>] = [
                            SIMD3(1, 0, 0), SIMD3(-1, 0, 0),
                            SIMD3(0, 1, 0), SIMD3(0, -1, 0),
                            SIMD3(0, 0, 1), SIMD3(0, 0, -1)
                        ]
                        for ax in exactAxes {
                            if simd_dot(unit, ax) > cos(1.8 * .pi / 180.0) {
                                let mid = (wA + wB) * 0.5
                                wA = mid - ax * (len * 0.5)
                                wB = mid + ax * (len * 0.5)
                                break
                            }
                        }
                    }

                    let plane = CutPlaneSpec(worldStart: wA, worldEnd: wB, depthDirection: depthDir)
                    cutPlane = plane
                    targets = CutOperations.findCandidatePartIDs(plane: plane, evaluatedParts: evaluatedParts)
                }
            }
        }

        var displayAngle = angleDeg.truncatingRemainder(dividingBy: 180.0)
        if displayAngle < 0 { displayAngle += 180.0 }
        if abs(displayAngle - 180.0) < 0.1 { displayAngle = 0.0 }

        activeCutDrag = ActiveCutDrag(
            screenStart: screenStart,
            screenEnd: snappedEnd,
            snappedAngleDeg: displayAngle,
            isAngleSnapped: isSnapped,
            plane: cutPlane,
            targetedPartIDs: targets
        )
    }

    public func commitActiveCut(keepCutMode: Bool = false) {
        guard let drag = activeCutDrag, let plane = drag.plane else {
            activeCutDrag = nil
            return
        }
        activeCutDrag = nil

        guard !drag.targetedPartIDs.isEmpty else {
            showToast("Drag the line directly across an object to cut it", isError: true)
            return
        }

        recordUndo()
        let result = CutOperations.cutParts(
            plane: plane,
            mode: cutMode,
            separationGapMM: cutSeparationGapMM,
            evaluatedParts: evaluatedParts,
            in: &document.parts
        )

        if result.cutObjectCount > 0 {
            recomputeGeometry()
            if !result.createdPartIDs.isEmpty {
                selectedPartIDs = Set(result.createdPartIDs)
                selectionOrder = result.createdPartIDs
                selectedSubNodeID = nil
                selectedHoleID = nil
            }
            if !keepCutMode && !cutStayInTool {
                toolMode = .select
            }
            if cutMode == .splitBoth {
                showToast("Cut \(result.cutObjectCount) object\(result.cutObjectCount == 1 ? "" : "s") into \(result.createdPartIDs.count) watertight pieces ✓")
            } else {
                showToast("Trimmed \(result.cutObjectCount) object\(result.cutObjectCount == 1 ? "" : "s") cleanly ✓")
            }
        } else {
            showToast("Line didn't fully cross any solid — drag straight across the object", isError: true)
        }
    }

    public func updateHingeHover(ray: Ray3D, freeMove: Bool = false, altRays: [Ray3D] = []) {
        guard toolMode == .hinge else {
            if hoverHingeCandidate != nil { hoverHingeCandidate = nil }
            return
        }
        lastHingeHoverInputs = (ray, freeMove, altRays)

        // 1. Primary surface raycast (with narrow-gap fallback so hovering inside a 2 mm Cut gap stays smooth!)
        var surfaceHit = evaluator.raycast(origin: ray.origin, direction: ray.direction, parts: evaluatedParts)
        if surfaceHit == nil && !altRays.isEmpty {
            for alt in altRays {
                if let h = evaluator.raycast(origin: alt.origin, direction: alt.direction, parts: evaluatedParts) {
                    surfaceHit = h
                    break
                }
            }
        }

        if let hit = surfaceHit {
            hoveredPartID = hit.topLevelPartID
            hoverHingeCandidate = DirectHingePlacement.resolveHover(
                worldHitPoint: hit.worldPoint,
                worldHitNormal: hit.worldNormal,
                isOnBed: false,
                orientation: hingeOrientation,
                options: currentHingeBuildOptions,
                snapStepMM: snapStepMM,
                freeMove: freeMove,
                evaluatedParts: evaluatedParts
            )
            return
        }

        // 2. Empty print bed hover -> allow placing a standalone 2-leaf hinge flat on Z = 0!
        hoveredPartID = nil
        if let bedPt = ray.intersectPlane(planeOrigin: .zero, planeNormal: SIMD3<Double>(0, 0, 1)),
           document.printBed.plateIndex(containing: SIMD2<Double>(bedPt.x, bedPt.y), bedCount: document.bedCount, marginMM: 28.0) != nil {
            hoverHingeCandidate = DirectHingePlacement.resolveHover(
                worldHitPoint: bedPt,
                worldHitNormal: SIMD3<Double>(0, 0, 1),
                isOnBed: true,
                orientation: hingeOrientation,
                options: currentHingeBuildOptions,
                snapStepMM: snapStepMM,
                freeMove: freeMove,
                evaluatedParts: evaluatedParts
            )
        } else {
            hoverHingeCandidate = nil
        }
    }

    public func commitHingeClick(keepHingeMode: Bool = false) {
        guard let candidate = hoverHingeCandidate else { return }

        if !candidate.canConnectTwoParts && !candidate.isOnBed {
            if candidate.wouldConnectIfRotated90 {
                showToast("Press R to rotate 90° — it will connect both objects right here!")
            } else {
                showToast("Move onto the seam between 2 objects (or click empty bed for a standalone hinge)", isError: true)
            }
            return
        }

        recordUndo()
        let palette = PartColor.allCases
        let colA = palette[colorCursor % palette.count]
        let colB = palette[(colorCursor + 1) % palette.count]
        let pinCol = palette[(colorCursor + 2) % palette.count]
        if candidate.isOnBed {
            colorCursor += 2
        } else if hingeDraftMode == .removablePin && hingeDraftSpawnPin {
            colorCursor += 1
        }

        let result = DirectHingePlacement.commitCandidate(
            candidate,
            options: currentHingeBuildOptions,
            leafAColor: colA,
            leafBColor: colB,
            pinColor: pinCol,
            in: &document.parts
        )

        recomputeGeometry()

        if let res = result {
            if !keepHingeMode && !hingeStayInTool {
                exitHingeMode()
            } else if let last = lastHingeHoverInputs {
                updateHingeHover(ray: last.ray, freeMove: last.freeMove, altRays: last.altRays)
            }
            selectOnly(partID: res.partBID)
            if candidate.isOnBed {
                showToast(String(format: "Placed standalone %@ hinge (Ø %.1f × %.0f mm · Z = 0 ✓)", res.mode.shortName, res.barrelDiameterMM, res.lengthMM))
            } else {
                showToast(String(format: "Placed %@ %@ hinge (Ø %.1f × %.0f mm · %d knuckles ✓)", hingeOrientation.label, res.mode.shortName, res.barrelDiameterMM, res.lengthMM, res.knuckleCount))
            }
        }
    }

    public func nudgeHingeAlongAxis(groupID: UUID, deltaMM: Double) {
        recordUndo()
        DirectHingePlacement.nudgeAlongAxis(groupID: groupID, deltaMM: deltaMM, in: &document.parts)
        recomputeGeometry()
    }

    // MARK: - Interlocking Slide (Dovetail / T-Slot) Tool Operations

    public func toggleSlideMode() {
        if toolMode == .slide {
            exitSlideMode()
        } else {
            enterSlideMode()
        }
    }

    public func enterSlideMode() {
        guard document.parts.count >= 2 else {
            showToast("Add or cut into at least 2 objects before adding an interlocking slide", isError: true)
            return
        }
        toolMode = .slide
        selectedHoleID = nil
        hoverHoleCandidate = nil
        hoveredRotationAxis = nil
        activeRotationDragAxis = nil
        stickAnchorFace = nil
        stickHoveredFace = nil
        fitTargetHoleID = nil
        fitHoveredPartID = nil
        hingeAnchorFace = nil
        hingeHoveredFace = nil
        hoverHingeCandidate = nil
        activeCutDrag = nil
        orientHoveredFace = nil
        hoverSlideCandidate = nil
        showToast("Hover any seam between 2 objects & click to interlock · R flips Drop-In ↕ / Along Seam ↔ · X swaps Rail ↔ Groove")
    }

    public func exitSlideMode() {
        toolMode = .select
        hoverSlideCandidate = nil
        lastSlideHoverInputs = nil
    }

    public func toggleSlideAxisMode() {
        slideDraftAxisMode = slideDraftAxisMode.toggled
        refreshSlideHoverIfActive()
        showToast("Slide direction: \(slideDraftAxisMode.label)")
    }

    public func toggleSlideSwapSides() {
        slideDraftSwapSides.toggle()
        refreshSlideHoverIfActive()
        showToast("Swapped Rail ↔ Groove sides")
    }

    public func refreshSlideHoverIfActive() {
        if toolMode == .slide, let last = lastSlideHoverInputs {
            updateSlideHover(ray: last.ray, freeMove: last.freeMove, altRays: last.altRays)
        }
    }

    private var currentSlideBuildOptions: SlideBuildOptions {
        SlideBuildOptions(
            profile: slideDraftProfile,
            axisMode: slideDraftAxisMode,
            depthMM: max(2.0, slideDraftDepthMM),
            headWidthMM: max(3.5, slideDraftWidthMM),
            lengthMM: slideDraftFullLength ? nil : max(8.0, slideDraftLengthMM),
            clearanceMM: slideDraftClearanceMM,
            hasEndStop: slideDraftHasEndStop,
            swapRailGroove: slideDraftSwapSides
        )
    }

    public func updateSlideHover(ray: Ray3D, freeMove: Bool = false, altRays: [Ray3D] = []) {
        guard toolMode == .slide else {
            if hoverSlideCandidate != nil { hoverSlideCandidate = nil }
            return
        }
        lastSlideHoverInputs = (ray, freeMove, altRays)

        var surfaceHit = evaluator.raycast(origin: ray.origin, direction: ray.direction, parts: evaluatedParts)
        if surfaceHit == nil && !altRays.isEmpty {
            for alt in altRays {
                if let h = evaluator.raycast(origin: alt.origin, direction: alt.direction, parts: evaluatedParts) {
                    surfaceHit = h
                    break
                }
            }
        }

        if let hit = surfaceHit {
            hoveredPartID = hit.topLevelPartID
            hoverSlideCandidate = DirectSlidePlacement.resolveHover(
                worldHitPoint: hit.worldPoint,
                worldHitNormal: hit.worldNormal,
                options: currentSlideBuildOptions,
                snapStepMM: snapStepMM,
                freeMove: freeMove,
                evaluatedParts: evaluatedParts
            )
        } else {
            hoveredPartID = nil
            hoverSlideCandidate = nil
        }
    }

    public func commitSlideClick(keepSlideMode: Bool = false) {
        guard let candidate = hoverSlideCandidate else { return }
        guard candidate.canConnectTwoParts else {
            showToast("Move cursor onto the seam between 2 objects to place an interlocking slide", isError: true)
            return
        }

        recordUndo()
        let result = DirectSlidePlacement.commitCandidate(candidate, in: &document.parts)
        recomputeGeometry()

        if let res = result {
            if !keepSlideMode && !slideStayInTool {
                exitSlideMode()
            } else if let last = lastSlideHoverInputs {
                updateSlideHover(ray: last.ray, freeMove: last.freeMove, altRays: last.altRays)
            }
            selectOnly(partID: res.groovePartID)
            showToast(String(
                format: "Added interlocking %@ Slide (%@ · %.1f×%.1f mm · print-ready ✓)",
                res.profile.displayName, res.axisMode.label, res.depthMM, res.headWidthMM
            ))
        }
    }

    public func updateSlide(groupID: UUID, recordHistory: Bool = true, _ mutate: (inout SlideAttachment) -> Void) {
        if recordHistory { recordUndo() }
        SlideOperations.updateLinkedSlide(groupID: groupID, in: &document.parts, mutate: mutate)
        recomputeGeometry()
    }

    public func setTestSlideOffset(groupID: UUID, offsetMM: Double, recordHistory: Bool = false) {
        if recordHistory { recordUndo() }
        SlideOperations.setTestSlideOffset(groupID: groupID, newOffsetMM: offsetMM, in: &document.parts)
        recomputeGeometry()
    }

    public func swapSlideRailAndGroove(groupID: UUID) {
        recordUndo()
        SlideOperations.swapRailAndGroove(groupID: groupID, in: &document.parts)
        recomputeGeometry()
        showToast("Swapped Rail ↔ Groove between the two parts")
    }

    public func nudgeSlidePosition(groupID: UUID, deltaMM: Double) {
        recordUndo()
        SlideOperations.nudgeAlongWidth(groupID: groupID, deltaMM: deltaMM, in: &document.parts)
        recomputeGeometry()
    }

    public func removeSlide(groupID: UUID) {
        recordUndo()
        let removed = SlideOperations.removeSlide(groupID: groupID, in: &document.parts)
        recomputeGeometry()
        if removed > 0 {
            showToast("Removed interlocking slide cleanly")
        }
    }

    public func updateHinge(groupID: UUID, recordHistory: Bool = true, _ mutate: (inout HingeAttachment) -> Void) {
        if recordHistory { recordUndo() }
        HingeOperations.updateLinkedHinge(groupID: groupID, in: &document.parts, mutate: mutate)
        recomputeGeometry()
    }

    public func setHingeSwingAngle(groupID: UUID, angleDeg: Double, recordHistory: Bool = false) {
        if recordHistory { recordUndo() }
        HingeOperations.setSwingAngle(groupID: groupID, newAngleDeg: angleDeg, in: &document.parts)
        recomputeGeometry()
    }

    public func removeHinge(groupID: UUID) {
        recordUndo()
        let removed = HingeOperations.removeHinge(groupID: groupID, in: &document.parts)
        recomputeGeometry()
        if removed > 0 {
            showToast("Removed hinge cleanly")
        }
    }

    public func spawnPinForHinge(groupID: UUID) {
        guard let pair = HingeOperations.findHingePair(groupID: groupID, in: document.parts) else { return }
        let att = document.parts[pair.idxA].hinges[pair.hingeIdxA]
        let matA = document.parts[pair.idxA].transform.matrix
        let worldCenter = matA.transformPoint(att.axisCenter)
        let worldDir = matA.transformDirection(att.axisDirection)
        let spawnWorld = worldCenter + worldDir * (att.length * 0.5 + max(14.0, att.barrelDiameter * 1.4))

        recordUndo()
        let color = PartColor.allCases[colorCursor % PartColor.allCases.count]
        colorCursor += 1
        let pin = HingeOperations.makeMatchingPin(
            for: att,
            spawnXY: SIMD2<Double>(spawnWorld.x, spawnWorld.y),
            color: color
        )
        document.parts.append(pin)
        recomputeGeometry()
        selectOnly(partID: pin.id)
        showToast("Created matching printable Hinge Pin flat on bed (Z = 0)")
    }

    // MARK: - Fit the Hole Tool Operations

    public func toggleFitHoleMode(preselectedHoleID: UUID? = nil) {
        if toolMode == .fitHole && preselectedHoleID == nil {
            exitFitHoleMode()
        } else {
            enterFitHoleMode(preselectedHoleID: preselectedHoleID)
        }
    }

    public func enterFitHoleMode(preselectedHoleID: UUID? = nil) {
        guard hasAnyHoles else {
            showToast("Punch a hole in a shape first before using Fit Hole", isError: true)
            return
        }
        guard document.parts.count >= 2 else {
            showToast("Add a second object to fit into the hole", isError: true)
            return
        }

        let initialHole = preselectedHoleID ?? selectedHoleID
        toolMode = .fitHole
        hoverHoleCandidate = nil
        stickAnchorFace = nil
        stickHoveredFace = nil
        hoveredRotationAxis = nil
        activeRotationDragAxis = nil
        hingeAnchorFace = nil
        hingeHoveredFace = nil
        activeCutDrag = nil
        fitHoveredPartID = nil
        fitTargetHoleID = initialHole

        if let hid = initialHole,
           let info = DocumentOperations.findHole(holeID: hid, in: document.parts) {
            showToast("Hole locked (\(info.hole.measurementLabel)) — now click the object you want to fit into it")
        } else {
            showToast("Step 1: Click a hole · Step 2: Click the object to fit into it")
        }
    }

    public func exitFitHoleMode() {
        toolMode = .select
        fitTargetHoleID = nil
        fitHoveredPartID = nil
    }

    // MARK: - Screwify (External & Internal Helical Threads)

    public func toggleScrewifySelection() {
        // Case 1: Round Hole selected -> toggle internal female screw threads!
        if let info = selectedHoleInfo {
            guard info.hole.shape == .circle else {
                showToast("Switch hole shape to Round to add internal screw threads", isError: true)
                return
            }
            let enable = !info.hole.isThreaded
            updateHole(holeID: info.hole.id) { h in
                h.isThreaded = enable
            }
            if enable {
                showToast(String(format: "Screwified hole (%.1f mm pitch · +0.3 mm clearance)", info.hole.threadPitch))
            } else {
                showToast("Removed threads from hole")
            }
            return
        }

        // Case 2: Part or Sub-Part selected (or sole part on bed) -> toggle external screw threads!
        if activeInspectedNodeID == nil, let first = document.parts.first {
            selectOnly(partID: first.id)
        }
        guard let nodeID = activeInspectedNodeID,
              let node = DocumentOperations.findNode(id: nodeID, in: document.parts) else {
            return
        }

        recordUndo()
        let enabling = (node.thread == nil)
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { target in
            target.thread = enabling ? ThreadSpec.standard(pitch: 2.5) : nil
        }
        recomputeGeometry()
        if enabling {
            showToast("Screwified \(node.name) (2.5 mm pitch · 3D-printable ✓)")
        } else {
            showToast("Removed screw threads from \(node.name)")
        }
    }

    public func updateSelectedThread(_ mutate: (inout ThreadSpec) -> Void) {
        guard let nodeID = activeInspectedNodeID else { return }
        recordUndo()
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { target in
            var spec = target.thread ?? ThreadSpec.standard(pitch: 2.5)
            mutate(&spec)
            target.thread = spec
        }
        recomputeGeometry()
    }

    public func removeSelectedThread() {
        guard let nodeID = activeInspectedNodeID else { return }
        recordUndo()
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { target in
            target.thread = nil
        }
        recomputeGeometry()
    }

    public func defaultBoltOptions(for holeID: UUID) -> (hole: HoleSpec, options: BoltBuildOptions)? {
        for part in evaluatedParts {
            if let hp = part.holePreviews.first(where: { $0.holeID == holeID }) {
                let opts = BoltBuildOptions.defaults(
                    for: hp,
                    hostEvaluatedPart: part,
                    allEvaluatedParts: evaluatedParts,
                    clearanceMM: fitClearancePreset.rawValue
                )
                return (hp.spec, opts)
            }
        }
        return nil
    }

    public func setHeadedBoltShaftLength(nodeID: UUID, newLengthMM: Double) {
        recordUndo()
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { node in
            _ = BoltBuilder.resizeHeadedBoltShaft(node: &node, newShaftLengthMM: newLengthMM)
        }
        recomputeGeometry()
    }

    /// Spawns a brand-new matching bolt/peg (and optional locking nut) placed flat on Z = 0.
    public func createMatchingPartForHole(
        holeID: UUID,
        options customOptions: BoltBuildOptions? = nil,
        stretchHint: Bool = false
    ) {
        var foundHost: EvaluatedPart?
        var foundPreview: EvaluatedHolePreview?
        for part in evaluatedParts {
            if let hp = part.holePreviews.first(where: { $0.holeID == holeID }) {
                foundHost = part
                foundPreview = hp
                break
            }
        }
        guard let hostPart = foundHost, let preview = foundPreview else { return }

        let opts = customOptions ?? BoltBuildOptions.defaults(
            for: preview,
            hostEvaluatedPart: hostPart,
            allEvaluatedParts: evaluatedParts,
            clearanceMM: fitClearancePreset.rawValue
        )

        recordUndo()
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1

        let clearanceGap = max(18.0, max(preview.spec.diameter, opts.headDiameterMM) * 0.75)
        let spawnX = hostPart.boundingBox.max.x + clearanceGap
        let spawnY = hostPart.boundingBox.center.y

        let newPart = BoltBuilder.createMatchingPart(
            for: preview,
            hostEvaluatedPart: hostPart,
            options: opts,
            color: color,
            spawnXY: SIMD2<Double>(spawnX, spawnY)
        )
        document.parts.append(newPart)

        let spawnNut = opts.includeNut && preview.spec.shape == .circle
        if spawnNut {
            let nutColor = palette[colorCursor % palette.count]
            colorCursor += 1

            let boltFootprintR = max(
                preview.spec.diameter,
                opts.headStyle == .none ? preview.spec.diameter : opts.headDiameterMM
            ) * 0.6
            let nutFootprintR: Double
            switch opts.nutStyle {
            case .wing:
                nutFootprintR = max(opts.nutDiameterMM * 2.05, opts.nutDiameterMM + 14.0) * 0.5
            case .flange:
                nutFootprintR = max(opts.nutDiameterMM + 3.5, opts.nutDiameterMM * 1.32) * 0.5
            case .hex, .round:
                nutFootprintR = opts.nutDiameterMM * 0.6
            }
            let nutSpawnX = spawnX + boltFootprintR + nutFootprintR + 8.0
            let nutPart = BoltBuilder.createMatchingNut(
                for: preview,
                options: opts,
                color: nutColor,
                spawnXY: SIMD2<Double>(nutSpawnX, spawnY)
            )
            document.parts.append(nutPart)
        }

        recomputeGeometry()
        selectOnly(partID: newPart.id)

        let isThreadedBolt = preview.spec.shape == .circle && (preview.spec.isThreaded || spawnNut)
        let effectivePitch = preview.spec.isThreaded ? preview.spec.threadPitch : opts.customThreadPitchMM

        if stretchHint {
            showToast(
                spawnNut
                    ? "Created bolt + \(opts.nutStyle.displayName) nut — hold ⌃ Control and drag the top dot to stretch!"
                    : "Hold ⌃ Control and drag the top orange dot to stretch the bolt shaft!"
            )
        } else if spawnNut {
            let headNote = opts.headStyle == .none ? "headless" : "\(opts.headStyle.displayName) head"
            showToast(String(
                format: "Created %@ bolt + %@ nut (%.1f mm shaft · %.1f mm pitch · print-ready ✓)",
                headNote, opts.nutStyle.displayName, opts.shaftLengthMM, effectivePitch
            ))
        } else if isThreadedBolt {
            let headNote = opts.headStyle == .none ? "headless" : "\(opts.headStyle.displayName) head"
            showToast(String(
                format: "Created %@ bolt (%.1f mm shaft · %.1f mm pitch · print-ready ✓)",
                headNote, opts.shaftLengthMM, effectivePitch
            ))
        } else {
            showToast(String(format: "Created matching peg (%.1f mm shaft · −%.1f mm clearance)", opts.shaftLengthMM, opts.clearanceMM))
        }
    }

    /// Spawns a print-ready matching internally-threaded Nut for any existing Bolt or Screwified cylinder!
    public func createMatchingNutForPart(nodeID: UUID, style: NutStyle = .hex) {
        guard let node = document.parts.first(where: { $0.id == nodeID }),
              let threadInfo = BoltBuilder.inspectBoltThread(node) else {
            showToast("Enable Screwify threads on this bolt first to build a matching nut", isError: true)
            return
        }

        recordUndo()
        let palette = PartColor.allCases
        let nutColor = palette[colorCursor % palette.count]
        colorCursor += 1

        let clear = fitClearancePreset.rawValue
        let boreDia = threadInfo.shaftDiameterMM + clear
        let defaultOuter = max(boreDia + 4.5, ((boreDia * 1.60) * 2.0).rounded() / 2.0)
        let nutFootprintR: Double
        switch style {
        case .wing:   nutFootprintR = max(defaultOuter * 2.05, defaultOuter + 14.0) * 0.5
        case .flange: nutFootprintR = max(defaultOuter + 3.5, defaultOuter * 1.32) * 0.5
        case .hex, .round: nutFootprintR = defaultOuter * 0.6
        }

        let bbox = evaluatedParts.first(where: { $0.partID == nodeID })?.boundingBox
        let spawnX = (bbox?.max.x ?? node.transform.position.x + 15.0) + nutFootprintR + 8.0
        let spawnY = bbox?.center.y ?? node.transform.position.y

        let nutPart = BoltBuilder.createMatchingNut(
            boltMajorDiameterMM: threadInfo.shaftDiameterMM,
            pitchMM: threadInfo.pitchMM,
            leftHanded: threadInfo.leftHanded,
            clearanceMM: clear,
            style: style,
            color: nutColor,
            spawnXY: SIMD2<Double>(spawnX, spawnY)
        )
        document.parts.append(nutPart)
        recomputeGeometry()
        selectOnly(partID: nutPart.id)
        showToast(String(
            format: "Created matching %@ nut (%.1f mm pitch · print-ready ✓)",
            style.displayName, threadInfo.pitchMM
        ))
    }

    public func pickFitTargetHole(holeID: UUID) {
        guard DocumentOperations.findHole(holeID: holeID, in: document.parts) != nil else { return }
        fitTargetHoleID = holeID
        selectedHoleID = holeID
        fitHoveredPartID = nil
        if let info = DocumentOperations.findHole(holeID: holeID, in: document.parts) {
            showToast("Hole locked (\(info.hole.measurementLabel)) — now click an object to fit into it")
        }
    }

    public func commitFitObjectToHole(partID: UUID) {
        guard let target = fitTargetHolePreview else { return }
        if partID == target.hostPart.partID {
            showToast("Pick a different object to fit inside this hole", isError: true)
            return
        }
        guard let movingEval = evaluatedParts.first(where: { $0.partID == partID }) else { return }

        recordUndo()
        let result = FitHoleOperations.fitPartToHole(
            movingPartID: partID,
            holePreview: target.hole,
            hostEvaluatedPart: target.hostPart,
            movingEvaluatedPart: movingEval,
            allEvaluatedParts: evaluatedParts,
            clearanceMM: fitClearancePreset.rawValue,
            matchDepth: fitMatchDepth,
            insertIntoHole: fitInsertIntoHole,
            in: &document.parts
        )

        exitFitHoleMode()
        recomputeGeometry()
        selectOnly(partID: partID)

        if let res = result {
            let partName = document.parts.first(where: { $0.id == partID })?.name ?? "Object"
            let clearText = res.clearanceMM > 0.001
                ? String(format: "−%.1f mm clearance", res.clearanceMM)
                : "exact fit"
            if target.hole.spec.shape == .circle && target.hole.spec.isThreaded {
                showToast(String(
                    format: "Fitted & Screwified %@ (Ø %.1f × %.1f mm · %.2f mm pitch)",
                    partName,
                    res.targetDiameterOrWidthMM,
                    res.targetHeightMM,
                    target.hole.spec.threadPitch
                ))
            } else {
                showToast(String(
                    format: "Fitted %@ to %@ (%.1f × %.1f mm · %@)",
                    partName,
                    target.hole.spec.name,
                    res.targetDiameterOrWidthMM,
                    res.targetHeightMM,
                    clearText
                ))
            }
        }
    }

    public func updateStickHover(ray: Ray3D) {
        guard toolMode == .stick else {
            if stickHoveredFace != nil { stickHoveredFace = nil }
            return
        }
        guard let hit = evaluator.raycast(origin: ray.origin, direction: ray.direction, parts: evaluatedParts) else {
            stickHoveredFace = nil
            hoveredPartID = nil
            return
        }
        // When Step 2 is active, ignore hovering the same anchor object (can only stick two different objects)
        if let anchor = stickAnchorFace, hit.topLevelPartID == anchor.partID {
            stickHoveredFace = nil
            hoveredPartID = hit.topLevelPartID
            return
        }
        hoveredPartID = hit.topLevelPartID
        stickHoveredFace = FacePick(
            partID: hit.topLevelPartID,
            worldPoint: hit.worldPoint,
            worldNormal: hit.worldNormal
        )
    }

    public func commitStickClick(ray: Ray3D) {
        updateStickHover(ray: ray)
        guard let picked = stickHoveredFace else { return }

        if stickAnchorFace == nil {
            // Step 1 complete: lock anchor face on Object A
            stickAnchorFace = picked
            stickHoveredFace = nil
            selectOnly(partID: picked.partID)
            showToast("Side 1 locked — now click a side on another shape to stick onto it")
            return
        }

        // Step 2: stick Object B's chosen face flush onto Object A's locked face!
        guard let anchor = stickAnchorFace,
              anchor.partID != picked.partID,
              let evalA = evaluatedParts.first(where: { $0.partID == anchor.partID }),
              let evalB = evaluatedParts.first(where: { $0.partID == picked.partID }) else {
            return
        }

        recordUndo()
        let resultID = StickOperations.stickParts(
            anchorFace: anchor,
            movingFace: picked,
            evaluatedAnchor: evalA,
            evaluatedMoving: evalB,
            alignFaceCenters: stickAlignFaceCenters,
            autoMerge: stickAutoMerge,
            in: &document.parts
        )

        stickAnchorFace = nil
        stickHoveredFace = nil
        toolMode = .select
        recomputeGeometry()

        if let id = resultID {
            selectOnly(partID: id)
            if stickAutoMerge {
                showToast("Stuck flush & merged into one watertight solid!")
            } else {
                showToast("Stuck flush together!")
            }
        }
    }

    public func subtractSelected() {
        guard selectionOrder.count >= 2 else { return }
        recordUndo()
        let baseID = selectionOrder[0]
        let cutters = Array(selectionOrder.dropFirst())
        if let result = DocumentOperations.subtractParts(baseID: baseID, cutterIDs: cutters, in: &document.parts) {
            selectOnly(partID: result.id)
            recomputeGeometry()
            showToast("Subtracted shape (still editable in Parts Tree)")
        }
    }

    public func unmergeSelected() {
        guard let id = primarySelectedPartID else { return }
        recordUndo()
        let restored = DocumentOperations.unmergePart(id: id, in: &document.parts)
        if !restored.isEmpty {
            selectedPartIDs = Set(restored.map(\.id))
            selectionOrder = restored.map(\.id)
            selectedSubNodeID = nil
            selectedHoleID = nil
            recomputeGeometry()
            showToast("Split back into \(restored.count) parts")
        }
    }

    // MARK: - Hole Tool & Editable Hole Operations

    public func toggleHoleTool() {
        if toolMode == .hole {
            toolMode = .select
            hoverHoleCandidate = nil
        } else {
            toolMode = .hole
            selectedHoleID = nil
            hoverHoleCandidate = nil
            stickAnchorFace = nil
            stickHoveredFace = nil
            fitTargetHoleID = nil
            fitHoveredPartID = nil
            hingeAnchorFace = nil
            hingeHoveredFace = nil
            activeCutDrag = nil
            hoveredRotationAxis = nil
            activeRotationDragAxis = nil
        }
    }

    public func updateHoleHover(ray: Ray3D, freeMove: Bool = false) {
        guard toolMode == .hole else {
            if hoverHoleCandidate != nil { hoverHoleCandidate = nil }
            return
        }
        guard let hit = evaluator.raycast(origin: ray.origin, direction: ray.direction, parts: evaluatedParts),
              let evalPart = evaluatedParts.first(where: { $0.partID == hit.topLevelPartID }) else {
            hoverHoleCandidate = nil
            hoveredPartID = nil
            return
        }

        hoveredPartID = evalPart.partID
        let invMat = evalPart.node.transform.inverseMatrix
        var localPoint = invMat.transformPoint(hit.worldPoint)
        var localNormal = invMat.transformDirection(hit.worldNormal)

        // Snap on the tangent plane of the hit face (1mm grid + magnetic snap to true face center!)
        let snapped = snapPointOnFace(
            localPoint: localPoint,
            localNormal: localNormal,
            part: evalPart,
            freeMove: freeMove
        )
        localPoint = snapped.point

        let initialWorldPoint = evalPart.node.transform.matrix.transformPoint(localPoint)
        let probeDia = max(holeDraft.diameter, holeDraft.shape == .slot ? holeDraft.secondarySize : holeDraft.diameter)
        let resolved = MultiObjectHoleOperations.resolveSnappedWorldAxisAndPoint(
            rawWorldPoint: hit.worldPoint,
            rawWorldNormal: hit.worldNormal,
            snappedWorldPoint: initialWorldPoint,
            snappedToCenter: snapped.snappedToCenter,
            targetPart: evalPart,
            evaluatedParts: evaluatedParts,
            holeDiameter: probeDia,
            throughAllObjects: holeThroughAllObjects,
            freeMove: freeMove
        )

        let worldSnapped = resolved.worldPoint
        let worldNormal = resolved.worldNormal
        localPoint = invMat.transformPoint(worldSnapped)
        localNormal = invMat.transformDirection(worldNormal)

        var previewSpec = holeDraft
        previewSpec.id = UUID()
        previewSpec.surfacePoint = localPoint
        previewSpec.surfaceNormal = localNormal

        let localBBox = evalPart.hostLocalBoundingBox.isEmpty ? evalPart.boundingBox : evalPart.hostLocalBoundingBox
        let edgeGuides = HoleEdgeGuideCalculator.compute(
            hole: previewSpec,
            holeID: nil,
            hostPartID: evalPart.partID,
            hostLocalBBox: localBBox,
            hostLocalToWorld: evalPart.node.transform.matrix
        )

        let previewMesh: RenderMesh
        let piercedCount: Int
        if holeThroughAllObjects, let span = resolved.span {
            previewSpec.isThrough = true
            piercedCount = max(1, span.hits.count)
            previewMesh = span.hits.count >= 2
                ? MultiObjectHoleOperations.buildMultiObjectHoverPreview(spec: previewSpec, span: span)
                : evaluator.buildHoverHolePreview(spec: previewSpec, hostPart: evalPart)
        } else {
            piercedCount = 1
            previewMesh = evaluator.buildHoverHolePreview(spec: previewSpec, hostPart: evalPart)
        }

        hoverHoleCandidate = HoverHoleCandidate(
            targetPartID: evalPart.partID,
            localSpec: previewSpec,
            worldEntryPoint: worldSnapped,
            worldNormal: worldNormal,
            snappedToCenter: snapped.snappedToCenter,
            piercedObjectCount: piercedCount,
            previewMesh: previewMesh,
            edgeGuides: edgeGuides
        )
    }

    public func commitHoveredHole(keepHoleMode: Bool = false) {
        guard let candidate = hoverHoleCandidate else { return }
        recordUndo()
        let hostCount = document.parts.first(where: { $0.id == candidate.targetPartID })?.holes.count ?? 0
        var newHole = candidate.localSpec
        newHole.id = UUID()
        if newHole.name == "Hole" || newHole.name.isEmpty {
            newHole.name = "\(newHole.shape.displayName) Hole \(hostCount + 1)"
        }

        let createdHoleID: UUID
        let piercedCount: Int
        if holeThroughAllObjects,
           let res = MultiObjectHoleOperations.punchHoleAcrossObjects(
                template: newHole,
                worldOrigin: candidate.worldEntryPoint,
                worldNormal: candidate.worldNormal,
                primaryPartID: candidate.targetPartID,
                evaluatedParts: evaluatedParts,
                in: &document.parts
           ) {
            createdHoleID = res.primaryHoleID
            piercedCount = res.piercedCount
        } else {
            DocumentOperations.addHole(newHole, toPartID: candidate.targetPartID, in: &document.parts)
            createdHoleID = newHole.id
            piercedCount = 1
        }
        recomputeGeometry()

        if !keepHoleMode {
            toolMode = .select
            hoverHoleCandidate = nil
            selectHole(holeID: createdHoleID)
        }
        if piercedCount >= 2 {
            let threadNote = (newHole.shape == .circle && newHole.isThreaded) ? " · continuous threads ✓" : ""
            showToast("Punched linked \(newHole.measurementLabel) across \(piercedCount) objects\(threadNote)")
        } else {
            showToast("Added \(newHole.measurementLabel) (\(newHole.depthLabel))")
        }
    }

    public func updateHole(holeID: UUID, recordHistory: Bool = true, _ mutate: (inout HoleSpec) -> Void) {
        if recordHistory { recordUndo() }

        let oldPreview = evaluatedParts.lazy.flatMap(\.holePreviews).first { $0.holeID == holeID }
        let ownerEval = oldPreview.flatMap { prev in
            evaluatedParts.first { $0.partID == prev.ownerPartID }
        }
        let oldHole = DocumentOperations.findHole(holeID: holeID, in: document.parts)?.hole
        let oldLocalPoint = oldHole?.surfacePoint
        let oldRotDeg = oldHole?.rotationDeg ?? 0.0

        DocumentOperations.updateHole(holeID: holeID, in: &document.parts, mutate)
        let newRotDeg = DocumentOperations.findHole(holeID: holeID, in: document.parts)?.hole.rotationDeg ?? oldRotDeg
        MultiObjectHoleOperations.syncLinkedProperties(
            from: holeID,
            rotationDeltaDeg: newRotDeg - oldRotDeg,
            in: &document.parts
        )

        if let oldLocal = oldLocalPoint,
           let newLocal = DocumentOperations.findHole(holeID: holeID, in: document.parts)?.hole.surfacePoint,
           simd_length(newLocal - oldLocal) > 1e-6,
           let owner = ownerEval {
            let mat = owner.node.transform.matrix
            let worldDelta = mat.transformPoint(newLocal) - mat.transformPoint(oldLocal)
            MultiObjectHoleOperations.translateLinkedSiblings(
                leaderHoleID: holeID,
                worldDelta: worldDelta,
                evaluatedParts: evaluatedParts,
                in: &document.parts
            )
        }

        recomputeGeometry()
    }

    public func linkedHoleCount(for holeID: UUID) -> Int {
        MultiObjectHoleOperations.linkedHoleCount(for: holeID, in: document.parts)
    }

    public func extendHoleThroughAllObjects(holeID: UUID) {
        recordUndo()
        let count = MultiObjectHoleOperations.extendExistingHoleAcrossAllObjects(
            holeID: holeID,
            evaluatedParts: evaluatedParts,
            in: &document.parts
        )
        recomputeGeometry()
        if count >= 2 {
            showToast("Extended & linked hole across \(count) objects (threads & edits synced ✓)")
        } else {
            showToast("No other objects are lined up along this hole's path", isError: true)
        }
    }

    public func unlinkHole(holeID: UUID) {
        recordUndo()
        MultiObjectHoleOperations.unlinkHole(holeID: holeID, in: &document.parts)
        recomputeGeometry()
        showToast("Unlinked hole — edits now apply only to this object")
    }

    public func setHoleEdgeDistance(holeID: UUID, slot: EdgeGuideSlot, distanceMM: Double) {
        guard let info = DocumentOperations.findHole(holeID: holeID, in: document.parts),
              let guides = selectedHolePreview?.edgeGuides,
              guides.holeID == holeID else {
            return
        }
        let newPoint = HoleEdgeGuideCalculator.adjustedSurfacePoint(
            for: info.hole,
            guides: guides,
            slot: slot,
            targetDistanceMM: distanceMM,
            referenceMode: holeEdgeReferenceMode
        )
        updateHole(holeID: holeID) { hole in
            hole.surfacePoint = newPoint
        }
    }

    public func centerHoleOnFace(holeID: UUID, centerU: Bool = true, centerV: Bool = true) {
        guard let info = DocumentOperations.findHole(holeID: holeID, in: document.parts),
              let guides = selectedHolePreview?.edgeGuides,
              guides.holeID == holeID else {
            return
        }
        let newPoint = HoleEdgeGuideCalculator.centeredSurfacePoint(
            for: info.hole,
            guides: guides,
            centerU: centerU,
            centerV: centerV
        )
        updateHole(holeID: holeID) { hole in
            hole.surfacePoint = newPoint
        }
    }

    public func deleteHole(holeID: UUID) {
        recordUndo()
        let linkedCount = MultiObjectHoleOperations.linkedHoleCount(for: holeID, in: document.parts)
        MultiObjectHoleOperations.removeHoleGroup(holeID: holeID, deleteAllLinked: true, in: &document.parts)
        if selectedHoleID == holeID {
            selectedHoleID = nil
        }
        recomputeGeometry()
        if linkedCount >= 2 {
            showToast("Deleted linked hole across \(linkedCount) objects")
        }
    }

    /// Snaps a local surface point to the face's tangent grid (or magnetic center of the host's local bounding box).
    private func snapPointOnFace(
        localPoint: SIMD3<Double>,
        localNormal: SIMD3<Double>,
        part: EvaluatedPart,
        freeMove: Bool
    ) -> (point: SIMD3<Double>, snappedToCenter: Bool) {
        let n = simd_normalize(localNormal)
        let step = freeMove ? 0.1 : snapStepMM

        let localCenter = part.hostLocalBoundingBox.isEmpty ? SIMD3<Double>.zero : part.hostLocalBoundingBox.center
        // Check axis-aligned faces for effortless center-snapping (e.g., top/bottom/side of box, cut half, or cylinder)
        let centerSnapRadius: Double = freeMove ? 0.0 : 2.5

        if abs(n.z) > 0.92 {
            if hypot(localPoint.x - localCenter.x, localPoint.y - localCenter.y) <= centerSnapRadius {
                return (SIMD3<Double>(localCenter.x, localCenter.y, localPoint.z), true)
            }
            return (SIMD3<Double>(snap(localPoint.x, step), snap(localPoint.y, step), localPoint.z), false)
        } else if abs(n.x) > 0.92 {
            if hypot(localPoint.y - localCenter.y, localPoint.z - localCenter.z) <= centerSnapRadius {
                return (SIMD3<Double>(localPoint.x, localCenter.y, localCenter.z), true)
            }
            return (SIMD3<Double>(localPoint.x, snap(localPoint.y, step), snap(localPoint.z, step)), false)
        } else if abs(n.y) > 0.92 {
            if hypot(localPoint.x - localCenter.x, localPoint.z - localCenter.z) <= centerSnapRadius {
                return (SIMD3<Double>(localCenter.x, localPoint.y, localCenter.z), true)
            }
            return (SIMD3<Double>(snap(localPoint.x, step), localPoint.y, snap(localPoint.z, step)), false)
        }
        return (localPoint, false)
    }

    public func snap(_ value: Double, _ step: Double) -> Double {
        guard step > 1e-6 else { return value }
        return (value / step).rounded() * step
    }

    // MARK: - Align & Mirror Operations

    public func alignSelected(axis: AlignAxis, mode: AlignMode) {
        guard selectedPartIDs.count >= 2 else { return }
        recordUndo()
        let moved = AlignMirrorOperations.alignParts(
            partIDs: selectedPartIDs,
            axis: axis,
            mode: mode,
            evaluatedParts: evaluatedParts,
            in: &document.parts
        )
        recomputeGeometry()
        if moved > 0 {
            showToast("Aligned \(selectedPartIDs.count) shapes (\(mode.label(for: axis)))")
        } else {
            showToast("Already aligned (\(mode.label(for: axis)))")
        }
    }

    public func distributeSelected(axis: AlignAxis) {
        guard selectedPartIDs.count >= 3 else {
            showToast("Select at least 3 shapes to distribute evenly", isError: true)
            return
        }
        recordUndo()
        let moved = AlignMirrorOperations.distributeParts(
            partIDs: selectedPartIDs,
            axis: axis,
            evaluatedParts: evaluatedParts,
            in: &document.parts
        )
        recomputeGeometry()
        if moved > 0 {
            showToast("Evenly distributed \(selectedPartIDs.count) shapes along \(axis.label)")
        } else {
            showToast("Shapes are already evenly spaced along \(axis.label)")
        }
    }

    public func mirrorSelectedInPlace(axis: MirrorAxis) {
        guard !selectedPartIDs.isEmpty else { return }
        recordUndo()
        var count = 0
        for id in selectedPartIDs {
            if let eval = evaluatedParts.first(where: { $0.partID == id }),
               AlignMirrorOperations.mirrorPartInPlace(
                    partID: id,
                    axis: axis,
                    evaluated: eval,
                    evaluator: evaluator,
                    in: &document.parts
               ) {
                count += 1
            }
        }
        recomputeGeometry()
        if count > 0 {
            showToast("Mirrored \(count == 1 ? "shape" : "\(count) shapes") across \(axis.label)")
        }
    }

    public func mirrorCopySelected(axis: MirrorAxis) {
        guard !selectedPartIDs.isEmpty else { return }
        recordUndo()
        var createdIDs: [UUID] = []
        for id in selectionOrder where selectedPartIDs.contains(id) {
            if let eval = evaluatedParts.first(where: { $0.partID == id }),
               let twin = AlignMirrorOperations.mirrorCopyPart(
                    partID: id,
                    axis: axis,
                    gapMM: 6.0,
                    evaluated: eval,
                    evaluator: evaluator,
                    in: &document.parts
               ) {
                createdIDs.append(twin.id)
            }
        }
        recomputeGeometry()
        if let first = createdIDs.first {
            if createdIDs.count == 1 {
                selectOnly(partID: first)
            } else {
                selectedPartIDs = Set(createdIDs)
                selectionOrder = createdIDs
            }
            showToast("Created mirrored \(axis.label) twin\(createdIDs.count == 1 ? "" : "s") beside original")
        }
    }

    // MARK: - 3D Text Tool (Face Emboss / Engrave / Cut-Through & Standalone Text)

    public func toggleTextTool() {
        if toolMode == .text {
            exitToSelectMode()
        } else {
            clearToolHoverStates()
            toolMode = .text
            selectedHoleID = nil
        }
    }

    public func rotateTextDraft(by deg: Double = 15.0) {
        var next = (textDraft.rotationDeg + deg).truncatingRemainder(dividingBy: 360.0)
        if next > 180.0 { next -= 360.0 }
        if next <= -180.0 { next += 360.0 }
        textDraft.rotationDeg = next.rounded()
        refreshTextHoverIfActive()
    }

    public func refreshTextHoverIfActive() {
        guard toolMode == .text, let last = lastTextHoverInputs else { return }
        updateTextHover(ray: last.ray, freeMove: last.freeMove)
    }

    public func updateTextHover(ray: Ray3D, freeMove: Bool = false) {
        guard toolMode == .text else {
            if hoverTextCandidate != nil { hoverTextCandidate = nil }
            lastTextHoverInputs = nil
            return
        }
        lastTextHoverInputs = (ray, freeMove)
        let trimmed = textDraft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let hit = evaluator.raycast(origin: ray.origin, direction: ray.direction, parts: evaluatedParts),
              let evalPart = evaluatedParts.first(where: { $0.partID == hit.topLevelPartID }) else {
            hoverTextCandidate = nil
            hoveredPartID = nil
            return
        }

        hoveredPartID = evalPart.partID
        let invMat = evalPart.node.transform.inverseMatrix
        let rawLocalPt = invMat.transformPoint(hit.worldPoint)
        let localNormal = invMat.transformDirection(hit.worldNormal)
        let snapped = snapPointOnFace(
            localPoint: rawLocalPt,
            localNormal: localNormal,
            part: evalPart,
            freeMove: freeMove
        )

        var att = textDraft
        att.id = UUID()
        att.surfacePoint = snapped.point
        att.surfaceNormal = localNormal

        let worldPt = evalPart.node.transform.matrix.transformPoint(snapped.point)
        let mesh = Text3DBuilder.buildHoverPreview(attachment: att, hostPart: evalPart)
        hoverTextCandidate = HoverTextCandidate(
            targetPartID: evalPart.partID,
            localAttachment: att,
            worldPoint: worldPt,
            worldNormal: hit.worldNormal,
            snappedToCenter: snapped.snappedToCenter,
            previewMesh: mesh
        )
    }

    public func commitHoveredText(keepTextMode: Bool = false) {
        guard let candidate = hoverTextCandidate else { return }
        recordUndo()
        var att = candidate.localAttachment
        att.id = UUID()
        DocumentOperations.updateNode(id: candidate.targetPartID, in: &document.parts) { node in
            node.texts.append(att)
        }
        recomputeGeometry()
        selectOnly(partID: candidate.targetPartID)
        if !keepTextMode && !textStayInTool {
            exitToSelectMode()
        }
        showToast("Stamped \(att.mode.displayName.lowercased()) text \"\(att.text)\"")
    }

    public func updateStandaloneText(nodeID: UUID, recordHistory: Bool = true, _ mutate: (inout Text3DSpec) -> Void) {
        if recordHistory { recordUndo() }
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { node in
            guard case .text3D(var spec) = node.content else { return }
            let oldTotalH = spec.hasBackingPlate ? (max(0.8, spec.backingThicknessMM) + max(0.8, spec.heightMM)) : max(0.8, spec.heightMM)
            mutate(&spec)
            let newTotalH = spec.hasBackingPlate ? (max(0.8, spec.backingThicknessMM) + max(0.8, spec.heightMM)) : max(0.8, spec.heightMM)
            node.content = .text3D(spec)
            node.transform.position.z += (newTotalH - oldTotalH) * 0.5
        }
        recomputeGeometry()
    }

    public func updateTextAttachment(partID: UUID, textID: UUID, recordHistory: Bool = true, _ mutate: (inout TextAttachment) -> Void) {
        if recordHistory { recordUndo() }
        DocumentOperations.updateNode(id: partID, in: &document.parts) { node in
            if let idx = node.texts.firstIndex(where: { $0.id == textID }) {
                mutate(&node.texts[idx])
            }
        }
        recomputeGeometry()
    }

    public func removeTextAttachment(partID: UUID, textID: UUID) {
        recordUndo()
        DocumentOperations.updateNode(id: partID, in: &document.parts) { node in
            node.texts.removeAll { $0.id == textID }
        }
        recomputeGeometry()
        showToast("Removed text stamp")
    }

    // MARK: - Right-Click Context Menu Helpers (Merged Sub-Parts & Instant Live Text Editing)

    public func raycastTopLevel(ray: Ray3D) -> SceneRaycastHit? {
        evaluator.raycast(origin: ray.origin, direction: ray.direction, parts: evaluatedParts)
    }

    public func findClickedSubNode(in topLevelPartID: UUID, ray: Ray3D) -> UUID? {
        guard let node = document.parts.first(where: { $0.id == topLevelPartID }) else { return nil }
        return evaluator.findClickedSubNodeID(in: node, rayOrigin: ray.origin, rayDirection: ray.direction)
    }

    public func selectSubNodeForEditing(topLevelPartID: UUID, subNodeID: UUID) {
        exitToSelectMode()
        selectedPartIDs = [topLevelPartID]
        selectionOrder = [topLevelPartID]
        selectedSubNodeID = (subNodeID == topLevelPartID) ? nil : subNodeID
        selectedHoleID = nil
        showInspector = true
        if let sub = DocumentOperations.findNode(id: subNodeID, in: document.parts) {
            showToast("Editing merged part \"\(sub.name)\" separately in Inspector")
        }
    }

    public func returnToWholeMergedObject() {
        selectedSubNodeID = nil
        selectedHoleID = nil
        if let id = primarySelectedPartID, let top = document.parts.first(where: { $0.id == id }) {
            showToast("Selected whole object \"\(top.name)\"")
        }
    }

    public func selectHoleForEditing(topLevelPartID: UUID, holeID: UUID) {
        exitToSelectMode()
        selectedPartIDs = [topLevelPartID]
        selectionOrder = [topLevelPartID]
        if let found = DocumentOperations.findHole(holeID: holeID, in: document.parts) {
            selectedSubNodeID = (found.ownerPartID == topLevelPartID) ? nil : found.ownerPartID
        }
        selectedHoleID = holeID
        showInspector = true
    }

    public func extractSubNodeCopyToBed(topLevelPartID: UUID, subNodeID: UUID) {
        guard let root = document.parts.first(where: { $0.id == topLevelPartID }),
              var extracted = DocumentOperations.extractSubNodeCopy(nodeID: subNodeID, in: root) else {
            return
        }
        recordUndo()
        extracted.name = "\(extracted.name) (Copy)"
        if let parentEval = evaluatedParts.first(where: { $0.partID == topLevelPartID }), !parentEval.boundingBox.isEmpty {
            extracted.transform.position.x += parentEval.boundingBox.size.x * 0.5 + 24.0
        } else {
            extracted.transform.position.x += 40.0
        }
        document.parts.append(extracted)
        recomputeGeometry()
        if let evalCopy = evaluatedParts.first(where: { $0.partID == extracted.id }) {
            DocumentOperations.dropToBed(partID: extracted.id, evaluated: evalCopy, in: &document.parts)
            recomputeGeometry()
        }
        selectOnly(partID: extracted.id)
        showInspector = true
        showToast("Extracted copy \"\(extracted.name)\" to print bed ✓")
    }

    public func deleteSubNode(topLevelPartID: UUID, subNodeID: UUID) {
        guard let sub = DocumentOperations.findNode(id: subNodeID, in: document.parts) else { return }
        let removedName = sub.name
        recordUndo()
        DocumentOperations.removeNode(id: subNodeID, in: &document.parts)
        sanitizeSelection()
        recomputeGeometry()
        showToast("Removed merged sub-part \"\(removedName)\" (⌘Z to undo)")
    }

    public func openQuickEditText(_ target: DocumentOperations.EditableTextTarget) {
        recordUndo()
        switch target {
        case .standalone(let topID, let nodeID, _, _):
            selectedPartIDs = [topID]
            selectionOrder = [topID]
            selectedSubNodeID = (nodeID == topID) ? nil : nodeID
            selectedHoleID = nil
        case .stamp(let topID, let ownerID, _, _):
            selectedPartIDs = [topID]
            selectionOrder = [topID]
            selectedSubNodeID = (ownerID == topID) ? nil : ownerID
            selectedHoleID = nil
        }
        quickEditTextTarget = target
    }

    /// Stamps a new editable 3D text attachment right where the user right-clicked and immediately opens
    /// the live Quick-Edit Text sheet so they can type their text and watch it update in 3D!
    public func stampAndQuickEditText(
        on topLevelPartID: UUID,
        worldPoint: SIMD3<Double>,
        worldNormal: SIMD3<Double>
    ) {
        guard let evalPart = evaluatedParts.first(where: { $0.partID == topLevelPartID }) else { return }
        recordUndo()
        let invMat = evalPart.node.transform.inverseMatrix
        let localPt = invMat.transformPoint(worldPoint)
        let localN = simd_normalize(invMat.transformDirection(worldNormal))
        let att = TextAttachment(
            text: textDraft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "ezy3D" : textDraft.text,
            fontStyle: textDraft.fontStyle,
            customFontName: textDraft.customFontName,
            mode: textDraft.mode,
            sizeMM: max(5.0, textDraft.sizeMM),
            depthMM: max(0.6, textDraft.depthMM),
            rotationDeg: textDraft.rotationDeg,
            surfacePoint: localPt,
            surfaceNormal: localN
        )
        DocumentOperations.updateNode(id: topLevelPartID, in: &document.parts) { node in
            node.texts.append(att)
        }
        recomputeGeometry()
        selectOnly(partID: topLevelPartID)
        quickEditTextTarget = .stamp(
            topLevelPartID: topLevelPartID,
            ownerNodeID: topLevelPartID,
            ownerName: evalPart.node.name,
            attachment: att
        )
    }

    public func orientPartFaceFlatOnBed(partID: UUID, worldPoint: SIMD3<Double>, worldNormal: SIMD3<Double>) {
        guard let eval = evaluatedParts.first(where: { $0.partID == partID }) else { return }
        recordUndo()
        let face = FacePick(partID: partID, worldPoint: worldPoint, worldNormal: worldNormal)
        let ok = OrientFaceOperations.orientPartByFace(
            face: face,
            target: .downOnBed,
            evaluated: eval,
            evaluator: evaluator,
            dropToBed: true,
            in: &document.parts
        )
        recomputeGeometry()
        selectOnly(partID: partID)
        if ok {
            showToast("Laid clicked side flat on print bed (Z = 0) ✓")
        }
    }

    // MARK: - Honeycomb Plastic-Saver Tool

    public func toggleHoneycombTool() {
        if toolMode == .honeycomb {
            exitToSelectMode()
        } else {
            clearToolHoverStates()
            toolMode = .honeycomb
            selectedHoleID = nil
        }
    }

    public func toggleHoneycombOrientation() {
        honeycombDraft.rotationDeg = abs(honeycombDraft.rotationDeg) < 1.0 ? 30.0 : 0.0
        lastHoneycombHoverKey = nil
        refreshHoneycombHoverIfActive()
    }

    public func refreshHoneycombHoverIfActive() {
        lastHoneycombHoverKey = nil
        guard toolMode == .honeycomb, let ray = lastHoneycombHoverRay else { return }
        updateHoneycombHover(ray: ray)
    }

    public func updateHoneycombHover(ray: Ray3D) {
        guard toolMode == .honeycomb else {
            if hoverHoneycombCandidate != nil { hoverHoneycombCandidate = nil }
            lastHoneycombHoverRay = nil
            return
        }
        lastHoneycombHoverRay = ray
        guard let hit = evaluator.raycast(origin: ray.origin, direction: ray.direction, parts: evaluatedParts),
              let evalPart = evaluatedParts.first(where: { $0.partID == hit.topLevelPartID }) else {
            hoverHoneycombCandidate = nil
            lastHoneycombHoverKey = nil
            hoveredPartID = nil
            return
        }

        hoveredPartID = evalPart.partID
        let invMat = evalPart.node.transform.inverseMatrix
        let localPoint = invMat.transformPoint(hit.worldPoint)
        let localNormal = invMat.transformDirection(hit.worldNormal)

        // Quantize normal bucket so hovering across the same flat face reuses the preview mesh smoothly at 60fps!
        let bucket = SIMD3<Int>(
            Int((localNormal.x * 20.0).rounded()),
            Int((localNormal.y * 20.0).rounded()),
            Int((localNormal.z * 20.0).rounded())
        )
        if let prev = lastHoneycombHoverKey,
           prev.partID == evalPart.partID,
           prev.normalBucket == bucket,
           prev.draft == honeycombDraft,
           var existing = hoverHoneycombCandidate {
            existing.worldPoint = hit.worldPoint
            hoverHoneycombCandidate = existing
            return
        }

        var att = honeycombDraft
        att.id = UUID()
        att.surfacePoint = localPoint
        att.surfaceNormal = localNormal

        let preview = HoneycombBuilder.buildHoverPreview(attachment: att, hostPart: evalPart)
        lastHoneycombHoverKey = (evalPart.partID, bucket, honeycombDraft)
        hoverHoneycombCandidate = HoverHoneycombCandidate(
            targetPartID: evalPart.partID,
            localAttachment: att,
            worldPoint: hit.worldPoint,
            worldNormal: hit.worldNormal,
            previewMesh: preview.mesh,
            estimatedSavingsPercent: preview.estimatedSavingsPercent
        )
    }

    public func commitHoveredHoneycomb(keepMode: Bool = false) {
        guard let candidate = hoverHoneycombCandidate else { return }
        guard !candidate.previewMesh.vertices.isEmpty else {
            showToast("Face is too small for the current border & cell size — try a smaller cell or border", isError: true)
            return
        }
        recordUndo()
        let beforeVol = evaluatedParts.first(where: { $0.partID == candidate.targetPartID })?.volumeMM3 ?? 0.0
        var att = candidate.localAttachment
        att.id = UUID()
        DocumentOperations.updateNode(id: candidate.targetPartID, in: &document.parts) { node in
            att.name = "Honeycomb \(node.honeycombs.count + 1)"
            node.honeycombs.append(att)
        }
        recomputeGeometry()
        selectOnly(partID: candidate.targetPartID)
        if !keepMode {
            exitToSelectMode()
        } else {
            lastHoneycombHoverKey = nil
        }
        let afterVol = evaluatedParts.first(where: { $0.partID == candidate.targetPartID })?.volumeMM3 ?? beforeVol
        let savedPct = beforeVol > 1e-6 ? max(0.0, ((beforeVol - afterVol) / beforeVol) * 100.0) : candidate.estimatedSavingsPercent
        let savedCC = max(0.0, (beforeVol - afterVol) / 1000.0)
        showToast(String(format: "Applied Honeycomb · saved %.0f%% plastic (−%.1f cm³ ✓)", savedPct, savedCC))
    }

    public func updateHoneycombAttachment(partID: UUID, honeycombID: UUID, _ mutate: (inout HoneycombAttachment) -> Void) {
        recordUndo()
        DocumentOperations.updateNode(id: partID, in: &document.parts) { node in
            if let idx = node.honeycombs.firstIndex(where: { $0.id == honeycombID }) {
                mutate(&node.honeycombs[idx])
            }
        }
        recomputeGeometry()
    }

    public func removeHoneycombAttachment(partID: UUID, honeycombID: UUID) {
        recordUndo()
        DocumentOperations.updateNode(id: partID, in: &document.parts) { node in
            node.honeycombs.removeAll { $0.id == honeycombID }
        }
        recomputeGeometry()
        showToast("Removed honeycomb grid")
    }

    // MARK: - Raycasting Helpers for Viewport

    public func raycastScene(ray: Ray3D) -> SceneRaycastHit? {
        evaluator.raycast(origin: ray.origin, direction: ray.direction, parts: evaluatedParts)
    }

    public func raycastHoles(ray: Ray3D) -> (partID: UUID, holeID: UUID, distance: Double)? {
        evaluator.raycastHoles(origin: ray.origin, direction: ray.direction, parts: evaluatedParts)
    }

    // MARK: - Camera Helpers

    public func setCameraPreset(_ preset: CameraPreset) {
        let focus = computeFocusTarget()
        camera.apply(preset: preset, focusTarget: focus)
    }

    public func frameCameraOnSelection() {
        if selectedPartIDs.isEmpty && document.bedCount > 1 {
            frameAllBeds()
            return
        }
        let box = computeSelectedOrSceneBoundingBox()
        if box.isEmpty {
            camera.target = SIMD3<Double>(0, 0, 8)
            camera.distance = max(165.0, max(document.printBed.width, document.printBed.depth) * 1.15)
        } else {
            camera.target = box.center
            let radius = max(18.0, simd_length(box.size) * 0.5)
            camera.distance = min(max(radius * 3.1, 75.0), 2600.0)
        }
    }

    public func focusBed(_ index: Int) {
        let clamped = max(0, min(max(0, document.bedCount - 1), index))
        activeBedIndex = clamped
        let c = document.printBed.plateCenterXY(index: clamped)
        let bedParts = partsOnBed(clamped)
        if bedParts.isEmpty {
            camera.target = SIMD3<Double>(c.x, c.y, 12.0)
            let span = max(document.printBed.width, document.printBed.depth)
            camera.distance = min(max(span * 1.38, 180.0), 2200.0)
        } else {
            var box = BoundingBox3D.zero
            for p in bedParts { box = box.union(p.boundingBox) }
            camera.target = SIMD3<Double>(c.x, c.y, max(12.0, box.center.z))
            let span = max(max(document.printBed.width, document.printBed.depth), simd_length(box.size))
            camera.distance = min(max(span * 1.42, 180.0), 2400.0)
        }
    }

    public func frameAllBeds() {
        var box = document.printBed.combinedBounds(bedCount: document.bedCount)
        for p in evaluatedParts where !p.boundingBox.isEmpty {
            box = box.union(p.boundingBox)
        }
        camera.target = SIMD3<Double>(box.center.x, box.center.y, max(12.0, box.center.z * 0.5))
        let radius = max(120.0, simd_length(box.size) * 0.5)
        camera.distance = min(max(radius * 2.55, 220.0), 3200.0)
    }

    public func partsOnBed(_ index: Int) -> [EvaluatedPart] {
        let count = max(1, document.bedCount)
        return evaluatedParts.filter { ev in
            guard !ev.boundingBox.isEmpty else { return index == 0 }
            let c = SIMD2<Double>(ev.boundingBox.center.x, ev.boundingBox.center.y)
            return document.printBed.nearestPlateIndex(to: c, bedCount: count) == index
        }
    }

    private func computeFocusTarget() -> SIMD3<Double> {
        let box = computeSelectedOrSceneBoundingBox()
        return box.isEmpty ? SIMD3<Double>(0, 0, 8) : box.center
    }

    private func computeSelectedOrSceneBoundingBox() -> BoundingBox3D {
        let subset = evaluatedParts.filter { selectedPartIDs.isEmpty || selectedPartIDs.contains($0.partID) }
        var box = BoundingBox3D.zero
        for p in subset {
            box = box.union(p.boundingBox)
        }
        return box
    }

    // MARK: - Hollow / Shell & 45° Edge Chamfer (v1.0 Non-Destructive Modifiers)

    public func updateSelectedShell(_ mutate: (inout ShellSpec) -> Void) {
        guard let nodeID = activeInspectedNodeID else { return }
        updateShell(nodeID: nodeID, mutate)
    }

    public func updateShell(nodeID: UUID, _ mutate: (inout ShellSpec) -> Void) {
        recordUndo()
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { target in
            var spec = target.shell ?? ShellSpec()
            mutate(&spec)
            target.shell = spec
        }
        recomputeGeometry()
    }

    public func removeSelectedShell() {
        guard let nodeID = activeInspectedNodeID else { return }
        removeShell(nodeID: nodeID)
    }

    public func removeShell(nodeID: UUID) {
        recordUndo()
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { target in
            target.shell = nil
        }
        recomputeGeometry()
    }

    public func updateSelectedBevel(_ mutate: (inout EdgeBevelSpec) -> Void) {
        guard let nodeID = activeInspectedNodeID else { return }
        updateBevel(nodeID: nodeID, mutate)
    }

    public func updateBevel(nodeID: UUID, _ mutate: (inout EdgeBevelSpec) -> Void) {
        recordUndo()
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { target in
            var spec = target.bevel ?? EdgeBevelSpec()
            mutate(&spec)
            target.bevel = spec
        }
        recomputeGeometry()
    }

    public func removeSelectedBevel() {
        guard let nodeID = activeInspectedNodeID else { return }
        removeBevel(nodeID: nodeID)
    }

    public func removeBevel(nodeID: UUID) {
        recordUndo()
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { target in
            target.bevel = nil
        }
        recomputeGeometry()
    }

    public func updateThread(nodeID: UUID, _ mutate: (inout ThreadSpec) -> Void) {
        recordUndo()
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { target in
            var spec = target.thread ?? ThreadSpec()
            mutate(&spec)
            target.thread = spec
        }
        recomputeGeometry()
    }

    public func removeThread(nodeID: UUID) {
        recordUndo()
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { target in
            target.thread = nil
        }
        recomputeGeometry()
    }

    // MARK: - Live Overhang / Printability Heatmap (v1.0)

    public func toggleOverhangHeatmap() {
        showOverhangHeatmap.toggle()
        if showOverhangHeatmap {
            printabilityReport = PrintabilityAnalyzer.analyze(
                parts: evaluatedParts,
                bed: document.printBed,
                bedCount: document.bedCount,
                overhangThresholdDeg: overhangThresholdDeg
            )
            if printabilityReport.needsSupports {
                showToast(String(format: "Print Check ON — %.1f%% overhangs > %.0f° highlighted in red", printabilityReport.overhangPercent, overhangThresholdDeg))
            } else if !evaluatedParts.isEmpty {
                showToast("Print Check ON — 100% support-free ✓")
            }
        }
    }

    public func setOverhangThreshold(_ deg: Double) {
        overhangThresholdDeg = min(max(deg, 25.0), 75.0)
        printabilityReport = PrintabilityAnalyzer.analyze(
            parts: evaluatedParts,
            bed: document.printBed,
            bedCount: document.bedCount,
            overhangThresholdDeg: overhangThresholdDeg
        )
    }

    // MARK: - Save & Open .ezy3d Project Files (v1.0)

    public func saveProject() {
        if let url = currentProjectURL {
            do {
                try ProjectFileIO.save(document: document, to: url)
                hasUnsavedChanges = false
                showToast("Saved \(url.lastPathComponent) ✓")
            } catch {
                showToast("Save failed: \(error.localizedDescription)", isError: true)
            }
        } else {
            saveProjectAs()
        }
    }

    public func saveProjectAs() {
        let panel = NSSavePanel()
        panel.title = "Save ezy3D Project"
        panel.nameFieldStringValue = "\(document.name).\(ProjectFileIO.fileExtension)"
        panel.allowedContentTypes = [UTType(filenameExtension: ProjectFileIO.fileExtension) ?? .json]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }

        let baseName = url.deletingPathExtension().lastPathComponent
        if !baseName.isEmpty {
            document.name = baseName
        }
        do {
            try ProjectFileIO.save(document: document, to: url)
            currentProjectURL = url
            hasUnsavedChanges = false
            showToast("Saved \(url.lastPathComponent) ✓")
        } catch {
            showToast("Save failed: \(error.localizedDescription)", isError: true)
        }
    }

    public func openProject() {
        let panel = NSOpenPanel()
        panel.title = "Open ezy3D Project"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: ProjectFileIO.fileExtension) ?? .json]

        guard panel.runModal() == .OK, let url = panel.url else { return }
        openProject(at: url)
    }

    public func openProject(at url: URL) {
        do {
            let loaded = try ProjectFileIO.load(from: url)
            document = loaded
            undoStack.clear()
            sketchUndoStack.clear()
            selectedPartIDs = []
            selectionOrder = []
            selectedSubNodeID = nil
            selectedHoleID = nil
            exitToSelectMode()
            currentProjectURL = url
            hasUnsavedChanges = false
            showStarterPrompt = false
            recomputeGeometry()
            frameCameraOnSelection()
            let n = document.parts.count
            showToast("Opened \(url.lastPathComponent) (\(n) part\(n == 1 ? "" : "s"))")
        } catch {
            showToast("Could not open project: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Import .STL to Remix (v1.0)

    public func importSTL() {
        let panel = NSOpenPanel()
        panel.title = "Import .STL Mesh to Remix"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "stl") ?? .data]

        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        for url in panel.urls {
            importSTL(at: url)
        }
    }

    public func importSTL(at url: URL) {
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1

        do {
            let result = try STLImporter.importFile(at: url, color: color)
            var node = result.part

            if !evaluatedParts.isEmpty {
                var sceneBox = BoundingBox3D.zero
                for p in evaluatedParts {
                    sceneBox = sceneBox.union(p.boundingBox)
                }
                if !sceneBox.isEmpty {
                    node.transform.position.x = sceneBox.max.x + (result.boundingBoxSize.x * 0.5) + 8.0
                }
            }

            recordUndo()
            document.parts.append(node)
            showStarterPrompt = false
            exitToSelectMode()
            recomputeGeometry()
            selectOnly(partID: node.id)
            if document.parts.count == 1 {
                frameCameraOnSelection()
            }

            if result.isWatertight {
                showToast(String(
                    format: "Imported %@ (%.1f × %.1f × %.1f mm · %d tris · watertight ✓)",
                    node.name, result.boundingBoxSize.x, result.boundingBoxSize.y, result.boundingBoxSize.z, result.triangleCount
                ))
            } else {
                showToast(String(
                    format: "Imported %@ (%d tris · non-manifold mesh)",
                    node.name, result.triangleCount
                ))
            }
        } catch {
            showToast("STL import failed: \(error.localizedDescription)", isError: true)
        }
    }

    public func handleDroppedFiles(_ urls: [URL]) {
        let projectURLs = urls.filter { $0.pathExtension.lowercased() == ProjectFileIO.fileExtension }
        let stlURLs = urls.filter { $0.pathExtension.lowercased() == "stl" }
        let svgURLs = urls.filter { $0.pathExtension.lowercased() == "svg" }

        if let firstProject = projectURLs.first {
            openProject(at: firstProject)
            return
        }
        var importedAny = false
        for url in stlURLs {
            importSTL(at: url)
            importedAny = true
        }
        for url in svgURLs {
            importSVG(at: url)
            importedAny = true
        }
        if !importedAny {
            showToast("Drop .stl, .svg, or .ezy3d files onto the print bed", isError: true)
        }
    }

    // MARK: - v1.0.1 Feature 1: 1-Click Matching Lid for Hollow / Shell Enclosures

    public func createMatchingLidForSelected(
        lidThicknessMM: Double = 2.4,
        lipDepthMM: Double = 3.5,
        clearanceMM: Double = 0.25
    ) {
        guard let eval = primarySelectedEvaluatedPart else { return }
        guard eval.node.shell != nil, eval.node.shell?.openFace != .closed else {
            showToast("Enable Hollow / Shell with an open face first", isError: true)
            return
        }
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1

        guard let lid = ShellBevelOperations.createMatchingLid(
            for: eval,
            lidThicknessMM: lidThicknessMM,
            lipDepthMM: lipDepthMM,
            clearanceMM: clearanceMM,
            color: color
        ) else {
            showToast("Could not build matching lid for this shell", isError: true)
            return
        }
        recordUndo()
        document.parts.append(lid)
        recomputeGeometry()
        selectOnly(partID: lid.id)
        showToast(String(format: "Created %@ flat on Z = 0 (%.2f mm clearance ✓)", lid.name, clearanceMM))
    }

    // MARK: - v1.0.1 Feature 2: Linear & Circular Pattern / Array (Shapes & Holes)

    public func applyLinearPartPattern(
        partID: UUID,
        countX: Int,
        countY: Int,
        spacingXMM: Double,
        spacingYMM: Double
    ) {
        recordUndo()
        let created = PatternOperations.createLinearPartPattern(
            partID: partID,
            countX: countX,
            countY: countY,
            spacingXMM: spacingXMM,
            spacingYMM: spacingYMM,
            in: &document.parts
        )
        guard !created.isEmpty else { return }
        recomputeGeometry()
        showToast("Created \(countX) × \(countY) pattern (+\(created.count) copies)")
    }

    public func applyCircularPartPattern(
        partID: UUID,
        count: Int,
        radiusMM: Double,
        rotateCopies: Bool = true
    ) {
        recordUndo()
        let created = PatternOperations.createCircularPartPattern(
            partID: partID,
            count: count,
            radiusMM: radiusMM,
            rotateCopies: rotateCopies,
            in: &document.parts
        )
        guard !created.isEmpty else { return }
        recomputeGeometry()
        showToast(String(format: "Created %d-part circular ring (R %.1f mm)", count, radiusMM))
    }

    public func applyLinearHolePattern(
        holeID: UUID,
        countU: Int,
        countV: Int,
        spacingUMM: Double,
        spacingVMM: Double
    ) {
        recordUndo()
        let created = PatternOperations.createLinearHolePattern(
            holeID: holeID,
            countU: countU,
            countV: countV,
            spacingUMM: spacingUMM,
            spacingVMM: spacingVMM,
            in: &document.parts
        )
        guard !created.isEmpty else { return }
        recomputeGeometry()
        showToast("Created \(countU) × \(countV) hole grid (+\(created.count) editable holes)")
    }

    public func applyCircularHolePattern(
        holeID: UUID,
        count: Int,
        radiusMM: Double,
        rotateNonCircular: Bool = true
    ) {
        recordUndo()
        let created = PatternOperations.createCircularHolePattern(
            holeID: holeID,
            count: count,
            radiusMM: radiusMM,
            rotateNonCircular: rotateNonCircular,
            in: &document.parts
        )
        guard !created.isEmpty else { return }
        recomputeGeometry()
        showToast(String(format: "Created %d-hole Bolt Circle (Ø %.1f mm PCD)", count, radiusMM * 2.0))
    }

    // MARK: - v1.0.1 Feature 3: Import .SVG Logo / Outline → 3D Extrude

    public func importSVG() {
        let panel = NSOpenPanel()
        panel.title = "Import .SVG Logo or Outline"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType.svg]

        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        for url in panel.urls {
            importSVG(at: url)
        }
    }

    public func importSVG(at url: URL) {
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1

        do {
            let result = try SVGImporter.importFile(at: url, color: color)
            var node = result.part
            if !evaluatedParts.isEmpty {
                var sceneBox = BoundingBox3D.zero
                for p in evaluatedParts {
                    sceneBox = sceneBox.union(p.boundingBox)
                }
                if !sceneBox.isEmpty {
                    node.transform.position.x = sceneBox.max.x + (result.boundingBoxSize.x * 0.5) + 8.0
                }
            }
            recordUndo()
            document.parts.append(node)
            showStarterPrompt = false
            exitToSelectMode()
            recomputeGeometry()
            selectOnly(partID: node.id)
            if document.parts.count == 1 {
                frameCameraOnSelection()
            }
            showToast(String(
                format: "Imported SVG %@ (%.1f × %.1f × %.1f mm · watertight ✓)",
                node.name, result.boundingBoxSize.x, result.boundingBoxSize.y, result.boundingBoxSize.z
            ))
        } catch {
            showToast("SVG import failed: \(error.localizedDescription)", isError: true)
        }
    }

    public func updateStandaloneSVG(nodeID: UUID, recordHistory: Bool = true, _ mutate: (inout SVG3DSpec) -> Void) {
        if recordHistory { recordUndo() }
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { node in
            guard case .svg3D(var spec) = node.content else { return }
            let oldH = spec.totalHeightMM
            mutate(&spec)
            let newH = spec.totalHeightMM
            node.content = .svg3D(spec)
            node.transform.position.z += (newH - oldH) * 0.5
        }
        recomputeGeometry()
    }

    // MARK: - v1.0.1 Feature 4: Measure Caliper Tool & Non-Destructive X-Ray Cross-Section

    public var activeMeasureReading: MeasureReading? {
        guard let start = measureStart, let end = measureEnd ?? measureHovered else { return nil }
        return MeasureReading(start: start, end: end)
    }

    public func toggleMeasureTool() {
        if toolMode == .measure {
            exitToSelectMode()
        } else {
            guard !evaluatedParts.isEmpty else {
                showToast("Add a shape before using the Measure tool", isError: true)
                return
            }
            clearToolHoverStates()
            toolMode = .measure
            selectedHoleID = nil
            showToast("Measure Tool (D) — click any two points, faces, or hole centers")
        }
    }

    public func updateMeasureHover(ray: Ray3D, freeSnap: Bool) {
        guard toolMode == .measure else {
            if measureHovered != nil { measureHovered = nil }
            return
        }
        measureHovered = MeasureOperations.pickAnchor(
            rayOrigin: ray.origin,
            rayDirection: ray.direction,
            evaluatedParts: evaluatedParts,
            freeSnap: freeSnap
        )
    }

    public func commitMeasureClick(ray: Ray3D, freeSnap: Bool) {
        guard toolMode == .measure else { return }
        guard let picked = MeasureOperations.pickAnchor(
            rayOrigin: ray.origin,
            rayDirection: ray.direction,
            evaluatedParts: evaluatedParts,
            freeSnap: freeSnap
        ) else {
            return
        }
        if measureStart == nil || measureEnd != nil {
            measureStart = picked
            measureEnd = nil
        } else {
            measureEnd = picked
            if let r = activeMeasureReading {
                showToast("Measured \(r.primaryLabel) (\(r.breakdownLabel))")
            }
        }
    }

    public func clearMeasurement() {
        measureStart = nil
        measureEnd = nil
    }

    // MARK: - v1.1.0 Parametric Involute Gears & Morpho Organic Shape Sculpting

    @discardableResult
    public func spawnGear(spec: GearSpec = GearSpec(), centered: Bool = false) -> PartNode {
        recordUndo()
        showStarterPrompt = false
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1

        var offsetXY = SIMD2<Double>.zero
        if !centered && !document.parts.isEmpty {
            var sceneBox = BoundingBox3D.zero
            for p in evaluatedParts { sceneBox = sceneBox.union(p.boundingBox) }
            if !sceneBox.isEmpty {
                offsetXY = SIMD2<Double>(sceneBox.max.x + spec.outerDiameterMM * 0.5 + 8.0, sceneBox.center.y)
            }
        }

        let node = PartNode.makeGear(spec: spec, color: color, positionXY: offsetXY)
        document.parts.append(node)
        selectOnly(partID: node.id)
        toolMode = .select
        clearToolHoverStates()
        recomputeGeometry()
        if centered || document.parts.count == 1 { frameCameraOnSelection() }
        showToast(String(format: "Added %@ (%dT · M%.1f · Pitch Ø %.1f mm)", node.name, spec.teeth, spec.moduleMM, spec.pitchDiameterMM))
        return node
    }

    public func updateGearSpec(nodeID: UUID, recordHistory: Bool = true, _ mutate: (inout GearSpec) -> Void) {
        if recordHistory { recordUndo() }
        DocumentOperations.updateNode(id: nodeID, in: &document.parts) { node in
            guard case .gear(var spec) = node.content else { return }
            let oldH = spec.thicknessMM
            mutate(&spec)
            spec.teeth = max(6, min(120, spec.teeth))
            spec.moduleMM = max(0.5, min(8.0, spec.moduleMM))
            spec.thicknessMM = max(1.0, min(120.0, spec.thicknessMM))
            spec.pressureAngleDeg = max(14.5, min(28.0, spec.pressureAngleDeg))
            spec.backlashMM = max(0.0, min(0.8, spec.backlashMM))
            spec.helixAngleDeg = max(-45.0, min(45.0, spec.helixAngleDeg))
            spec.boreDiameterMM = max(0.0, spec.boreDiameterMM)
            node.content = .gear(spec)
            if abs(spec.thicknessMM - oldH) > 1e-4 {
                node.transform.position.z += (spec.thicknessMM - oldH) * 0.5
            }
        }
        recomputeGeometry()
    }

    @discardableResult
    public func createMeshingMateGear(forPartID partID: UUID, mateTeeth: Int, radialClearanceMM: Double = 0.15) -> PartNode? {
        guard let eval = evaluatedParts.first(where: { $0.partID == partID }) else { return nil }
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1
        guard let mate = GearBuilder.createMeshingMate(
            for: eval,
            mateTeeth: mateTeeth,
            radialClearanceMM: radialClearanceMM,
            color: color
        ) else {
            showToast("Select a parametric Gear to generate a meshing mate", isError: true)
            return nil
        }
        recordUndo()
        document.parts.append(mate)
        selectOnly(partID: mate.id)
        recomputeGeometry()
        if case .gear(let specA) = eval.node.content, case .gear(let specB) = mate.content {
            let ratio = Double(specA.teeth) / Double(max(1, specB.teeth))
            showToast(String(format: "Created meshing %@ (ratio %.2f:1 · 0 collision ✓)", mate.name, ratio))
        }
        return mate
    }

    public func toggleMorphoTool() {
        if toolMode == .morpho {
            exitToSelectMode()
        } else {
            guard !evaluatedParts.isEmpty else {
                showToast("Add a shape before using Morpho", isError: true)
                return
            }
            clearToolHoverStates()
            toolMode = .morpho
            selectedHoleID = nil
            showToast("Morpho (W) — click or drag any surface to push/sculpt · ⌥ inverts Push Out ↔ Push In")
        }
    }

    public func updateMorphoHover(ray: Ray3D) {
        guard toolMode == .morpho else {
            if morphoHoveredPick != nil { morphoHoveredPick = nil }
            return
        }
        guard let hit = raycastScene(ray: ray) else {
            if morphoHoveredPick != nil { morphoHoveredPick = nil }
            return
        }
        morphoHoveredPick = FacePick(
            partID: hit.topLevelPartID,
            worldPoint: hit.worldPoint,
            worldNormal: hit.worldNormal
        )
    }

    /// Commits a single non-destructive 3D clay sculpt stroke at the hovered/raycast surface point.
    /// Returns `(partID, worldPoint)` when a stroke was applied (used by continuous drag painting).
    @discardableResult
    public func commitMorphoBrushStroke(
        ray: Ray3D,
        invertMode: Bool = false,
        recordHistory: Bool = true,
        targetPartIDFilter: UUID? = nil
    ) -> (partID: UUID, worldPoint: SIMD3<Double>)? {
        guard toolMode == .morpho else { return nil }
        guard let hit = raycastScene(ray: ray) else { return nil }
        if let filter = targetPartIDFilter, hit.topLevelPartID != filter { return nil }
        guard let eval = evaluatedParts.first(where: { $0.partID == hit.topLevelPartID }) else { return nil }

        let inv = eval.node.transform.inverseMatrix
        let localPt = inv.transformPoint(hit.worldPoint)
        let localNormRaw = inv.transformDirection(hit.worldNormal)
        let localNorm = simd_length(localNormRaw) > 1e-6 ? simd_normalize(localNormRaw) : SIMD3<Double>(0, 0, 1)

        let effectiveMode = invertMode ? morphoBrushMode.toggled : morphoBrushMode
        let signedStrength = effectiveMode == .pushOut ? abs(morphoBrushStrengthMM) : -abs(morphoBrushStrengthMM)
        let scaleAvg = max(0.1, (abs(eval.node.transform.scale.x) + abs(eval.node.transform.scale.y) + abs(eval.node.transform.scale.z)) / 3.0)
        let localRadius = max(2.0, morphoBrushRadiusMM / scaleAvg)
        let localStrength = signedStrength / scaleAvg

        let stroke = MorphoSculptStroke(
            localCenter: localPt,
            localDirection: localNorm,
            radiusMM: localRadius,
            strengthMM: localStrength
        )

        if recordHistory { recordUndo() }
        DocumentOperations.updateNode(id: hit.topLevelPartID, in: &document.parts) { node in
            var spec = node.morpho ?? MorphoSpec()
            spec.sculptStrokes.append(stroke)
            node.morpho = spec
        }
        if !selectedPartIDs.contains(hit.topLevelPartID) {
            selectOnly(partID: hit.topLevelPartID)
        }
        recomputeGeometry()
        // Refresh hover pick immediately on the newly sculpted surface!
        updateMorphoHover(ray: ray)
        return (hit.topLevelPartID, hit.worldPoint)
    }

    public func updateSelectedMorpho(recordHistory: Bool = true, _ mutate: (inout MorphoSpec) -> Void) {
        guard let targetID = activeInspectedNodeID ?? primarySelectedPartID else { return }
        if recordHistory { recordUndo() }
        DocumentOperations.updateNode(id: targetID, in: &document.parts) { node in
            var spec = node.morpho ?? MorphoSpec()
            mutate(&spec)
            spec.twistDeg = max(-360.0, min(360.0, spec.twistDeg))
            spec.taperPercent = max(-75.0, min(100.0, spec.taperPercent))
            spec.bulgePercent = max(-60.0, min(80.0, spec.bulgePercent))
            spec.bendDeg = max(-180.0, min(180.0, spec.bendDeg))
            spec.waveAmplitudeMM = max(0.0, min(8.0, spec.waveAmplitudeMM))
            spec.waveFrequency = max(2, min(18, spec.waveFrequency))
            node.morpho = spec.isIdentity ? nil : spec
        }
        recomputeGeometry()
    }

    public func applyMorphoPresetToSelected(_ preset: MorphoPreset) {
        let targetID = activeInspectedNodeID ?? primarySelectedPartID ?? document.parts.first?.id
        guard let id = targetID else { return }
        if selectedPartIDs.isEmpty { selectOnly(partID: id) }
        recordUndo()
        DocumentOperations.updateNode(id: id, in: &document.parts) { node in
            let keepStrokes = node.morpho?.sculptStrokes ?? []
            var next = preset.spec
            next.sculptStrokes = keepStrokes
            node.morpho = next
        }
        recomputeGeometry()
        showToast("Applied Morpho preset: \(preset.displayName)")
    }

    public func undoLastMorphoStroke() {
        let targetID = activeInspectedNodeID ?? primarySelectedPartID ?? document.parts.first?.id
        guard let id = targetID,
              let node = DocumentOperations.findNode(id: id, in: document.parts),
              let existing = node.morpho,
              !existing.sculptStrokes.isEmpty else { return }
        recordUndo()
        DocumentOperations.updateNode(id: id, in: &document.parts) { n in
            guard var m = n.morpho, !m.sculptStrokes.isEmpty else { return }
            m.sculptStrokes.removeLast()
            n.morpho = m.isIdentity ? nil : m
        }
        recomputeGeometry()
        showToast("Undid last Morpho sculpt stroke")
    }

    public func resetSelectedMorpho() {
        let targetID = activeInspectedNodeID ?? primarySelectedPartID ?? document.parts.first?.id
        guard let id = targetID else { return }
        recordUndo()
        DocumentOperations.updateNode(id: id, in: &document.parts) { node in
            node.morpho = nil
        }
        recomputeGeometry()
        showToast("Reset Morpho deformations")
    }

    // MARK: - v1.3.0 Sweet Teeth Tool (Zip-Tie Ratchet, Linear Gear Rack, Grip & Square Teeth)

    public func toggleSweetTeethTool() {
        if toolMode == .sweetTeeth {
            exitToSelectMode()
        } else {
            clearToolHoverStates()
            selectedHoleID = nil
            toolMode = .sweetTeeth
            showToast("Sweet Teeth (K) — hover any face & click to add teeth · R rotate 90° · X flip ratchet")
        }
    }

    public func selectSweetTeethProfile(_ profile: SweetTeethProfile) {
        sweetTeethDraft.profile = profile
        sweetTeethDraft.pitchMM = profile.defaultPitchMM
        sweetTeethDraft.toothHeightMM = profile.defaultHeightMM
        refreshSweetTeethHoverIfActive()
    }

    public func rotateSweetTeethDraft(by degrees: Double = 90.0) {
        var next = (sweetTeethDraft.rotationDeg + degrees).truncatingRemainder(dividingBy: 360.0)
        if next < 0 { next += 360.0 }
        sweetTeethDraft.rotationDeg = next
        refreshSweetTeethHoverIfActive()
    }

    public func flipSweetTeethDraftDirection() {
        sweetTeethDraft.flipDirection.toggle()
        refreshSweetTeethHoverIfActive()
    }

    public func refreshSweetTeethHoverIfActive() {
        guard toolMode == .sweetTeeth, let last = lastSweetTeethHoverInputs else { return }
        updateSweetTeethHover(ray: last.ray, freeMove: last.freeMove)
    }

    public func updateSweetTeethHover(ray: Ray3D, freeMove: Bool) {
        guard toolMode == .sweetTeeth else {
            if hoverSweetTeethCandidate != nil { hoverSweetTeethCandidate = nil }
            return
        }
        lastSweetTeethHoverInputs = (ray, freeMove)
        guard let hit = raycastScene(ray: ray),
              let eval = evaluatedParts.first(where: { $0.partID == hit.topLevelPartID }) else {
            if hoverSweetTeethCandidate != nil { hoverSweetTeethCandidate = nil }
            return
        }

        let inv = eval.node.transform.inverseMatrix
        var localPt = inv.transformPoint(hit.worldPoint)
        let localNormRaw = inv.transformDirection(hit.worldNormal)
        let localNorm = simd_length(localNormRaw) > 1e-6 ? simd_normalize(localNormRaw) : SIMD3<Double>(0, 0, 1)
        let localBox = eval.hostLocalBoundingBox.isEmpty ? eval.boundingBox : eval.hostLocalBoundingBox
        let boxCenter = localBox.center

        // Gentle snap to face center along the face plane when close (unless holding ⌥)
        var snapped = false
        if !freeMove {
            let rel = localPt - boxCenter
            let alongN = localNorm * simd_dot(rel, localNorm)
            let inPlane = rel - alongN
            if simd_length(inPlane) < 4.5 {
                localPt = boxCenter + alongN
                snapped = true
            }
        }

        var att = sweetTeethDraft
        att.id = UUID()
        att.name = "\(att.profile.displayName) Teeth"
        att.surfacePoint = localPt
        att.surfaceNormal = localNorm
        if sweetTeethAutoFitFace {
            let fit = SweetTeethBuilder.autoFitStripDimensions(
                hostLocalBBox: localBox,
                localNormal: localNorm,
                rotationDeg: att.rotationDeg
            )
            att.lengthMM = fit.lengthMM
            att.stripWidthMM = fit.stripWidthMM
        }

        let localSolid = SweetTeethBuilder.buildLocalSolid(attachment: att)
        let worldSolid = localSolid.transformed(by: eval.node.transform.matrix)
        let previewMesh = worldSolid.extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 30.0)

        hoverSweetTeethCandidate = HoverSweetTeethCandidate(
            targetPartID: eval.partID,
            localAttachment: att,
            worldPoint: eval.node.transform.matrix.transformPoint(localPt),
            worldNormal: hit.worldNormal,
            snappedToCenter: snapped,
            previewMesh: previewMesh
        )
    }

    public func commitHoveredSweetTeeth(keepMode: Bool = false) {
        guard let cand = hoverSweetTeethCandidate else { return }
        recordUndo()
        DocumentOperations.updateNode(id: cand.targetPartID, in: &document.parts) { node in
            node.sweetTeeth.append(cand.localAttachment)
        }
        selectOnly(partID: cand.targetPartID)
        recomputeGeometry()
        showToast("Added \(cand.localAttachment.mode.displayName) \(cand.localAttachment.profile.displayName) Sweet Teeth (\(cand.localAttachment.toothCount) teeth)")
        if !keepMode {
            exitToSelectMode()
        } else {
            refreshSweetTeethHoverIfActive()
        }
    }

    @discardableResult
    public func spawnZipTie(centered: Bool = false) -> PartNode {
        recordUndo()
        showStarterPrompt = false
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1

        var offsetXY = SIMD2<Double>.zero
        if !centered && !document.parts.isEmpty {
            var sceneBox = BoundingBox3D.zero
            for p in evaluatedParts { sceneBox = sceneBox.union(p.boundingBox) }
            if !sceneBox.isEmpty {
                offsetXY = SIMD2<Double>(sceneBox.center.x, sceneBox.max.y + 18.0)
            }
        }

        let node = PartNode.makeZipTie(color: color, positionXY: offsetXY)
        document.parts.append(node)
        selectOnly(partID: node.id)
        toolMode = .select
        clearToolHoverStates()
        recomputeGeometry()
        if centered || document.parts.count == 1 { frameCameraOnSelection() }
        showToast("Created 3D-printable Zip-Tie Strap with editable Ratchet Sweet Teeth")
        return node
    }

    @discardableResult
    public func spawnGearRack(moduleMM: Double = 2.0, teethCount: Int = 12, centered: Bool = false) -> PartNode {
        recordUndo()
        showStarterPrompt = false
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1

        var offsetXY = SIMD2<Double>.zero
        if !centered && !document.parts.isEmpty {
            var sceneBox = BoundingBox3D.zero
            for p in evaluatedParts { sceneBox = sceneBox.union(p.boundingBox) }
            if !sceneBox.isEmpty {
                offsetXY = SIMD2<Double>(sceneBox.center.x, sceneBox.max.y + 16.0)
            }
        }

        let node = PartNode.makeGearRack(moduleMM: moduleMM, teethCount: teethCount, color: color, positionXY: offsetXY)
        document.parts.append(node)
        selectOnly(partID: node.id)
        toolMode = .select
        clearToolHoverStates()
        recomputeGeometry()
        if centered || document.parts.count == 1 { frameCameraOnSelection() }
        showToast(String(format: "Created Linear Gear Rack M%.1f (%dT) — meshes with M%.1f Gears!", moduleMM, teethCount, moduleMM))
        return node
    }

    public func updateSweetTeethAttachment(
        partID: UUID,
        teethID: UUID,
        recordHistory: Bool = true,
        _ mutate: (inout SweetTeethAttachment) -> Void
    ) {
        if recordHistory { recordUndo() }
        DocumentOperations.updateNode(id: partID, in: &document.parts) { node in
            guard let idx = node.sweetTeeth.firstIndex(where: { $0.id == teethID }) else { return }
            mutate(&node.sweetTeeth[idx])
            node.sweetTeeth[idx].pitchMM = max(0.8, min(25.0, node.sweetTeeth[idx].pitchMM))
            node.sweetTeeth[idx].toothHeightMM = max(0.35, min(18.0, node.sweetTeeth[idx].toothHeightMM))
            node.sweetTeeth[idx].lengthMM = max(3.0, min(300.0, node.sweetTeeth[idx].lengthMM))
            node.sweetTeeth[idx].stripWidthMM = max(1.0, min(200.0, node.sweetTeeth[idx].stripWidthMM))
        }
        recomputeGeometry()
    }

    public func removeSweetTeethAttachment(partID: UUID, teethID: UUID) {
        recordUndo()
        DocumentOperations.updateNode(id: partID, in: &document.parts) { node in
            node.sweetTeeth.removeAll { $0.id == teethID }
        }
        recomputeGeometry()
        showToast("Removed Sweet Teeth strip")
    }

    // MARK: - v1.4.0 Assemblo (Smart Magnetic Assembly Studio, Connectors & Print-Bed Toggle)

    private func clearAssembloHoverStates() {
        assembloPickedAnchor = nil
        assembloHoveredAnchor = nil
        assembloSnapPreview = nil
        assembloConnectorPreview = nil
        assembloFlipped = false
        assembloSpinDeg = 0.0
        assembloForcedMateKind = nil
        assembloCollisionReport = .empty
    }

    public func toggleAssembloMode() {
        if toolMode == .assemblo {
            exitToSelectMode()
        } else {
            enterAssembloMode()
        }
    }

    public func enterAssembloMode(subMode: AssembloSubMode? = nil) {
        guard evaluatedParts.count >= 1 else {
            showToast("Add at least two parts before opening Assemblo", isError: true)
            return
        }
        clearToolHoverStates()
        selectedHoleID = nil
        toolMode = .assemblo
        if let m = subMode {
            assembloSubMode = m
        }
        refreshAssembloDiagnostics()

        if !assembloMagicSuggestions.isEmpty {
            showToast("Assemblo ready — click 2 parts to snap, or click Magic Assemble (\(assembloMagicSuggestions.count) smart match\(assembloMagicSuggestions.count == 1 ? "" : "es"))!")
        } else if assembloCollisionReport.hasCollisions {
            showToast(String(format: "Assemblo ready — %.1f mm³ overlap detected (click Auto-Clear or snap parts!)", assembloCollisionReport.totalCollisionVolumeMM3))
        } else {
            showToast("Assemblo (A) — click Moving Part, then click Target Part to snap magnetically! (R spin · F flip)")
        }
    }

    public func setAssembloSubMode(_ mode: AssembloSubMode) {
        assembloSubMode = mode
        assembloPickedAnchor = nil
        assembloHoveredAnchor = nil
        assembloSnapPreview = nil
        assembloConnectorPreview = nil
        assembloFlipped = false
        assembloSpinDeg = 0.0
    }

    public func setAssembloConnectorKind(_ kind: AssembloConnectorKind) {
        assembloConnectorSpec.kind = kind
        assembloConnectorSpec.diameterMM = kind.defaultDiameterMM
        assembloConnectorSpec.lengthMM = kind.defaultLengthMM
        assembloConnectorPreview = nil
    }

    public func refreshAssembloDiagnostics() {
        assembloMagicSuggestions = AssembloEngine.discoverMagicAssemblies(
            in: evaluatedParts,
            clearanceMM: assembloClearanceMM
        )
        assembloCollisionReport = TestModeloEngine.analyzeCollisions(
            evaluatedParts: evaluatedParts,
            transforms: [:],
            phase: 0.0
        )
    }

    public func cancelAssembloStep() {
        if assembloPickedAnchor != nil {
            assembloPickedAnchor = nil
            assembloSnapPreview = nil
            assembloFlipped = false
            assembloSpinDeg = 0.0
            assembloForcedMateKind = nil
            showToast("Cancelled pick — click any part to start a new snap")
        } else {
            exitToSelectMode()
        }
    }

    public func updateAssembloHover(ray: Ray3D) {
        guard toolMode == .assemblo else { return }

        guard let hit = raycastScene(ray: ray),
              let part = evaluatedParts.first(where: { $0.partID == hit.topLevelPartID }) else {
            hoveredPartID = nil
            assembloHoveredAnchor = nil
            assembloSnapPreview = nil
            assembloConnectorPreview = nil
            return
        }

        hoveredPartID = part.partID
        let facePick = FacePick(
            partID: part.partID,
            worldPoint: hit.worldPoint,
            worldNormal: hit.worldNormal
        )

        switch assembloSubMode {
        case .smartMate:
            assembloConnectorPreview = nil
            let anchor = AssembloEngine.pickAnchor(for: facePick, in: part)
            assembloHoveredAnchor = anchor

            if let pickedA = assembloPickedAnchor,
               pickedA.partID != part.partID,
               let movingPart = evaluatedParts.first(where: { $0.partID == pickedA.partID }) {
                assembloSnapPreview = AssembloEngine.computeSmartMate(
                    movingPart: movingPart,
                    anchorA: pickedA,
                    targetPart: part,
                    anchorB: anchor,
                    clearanceMM: assembloClearanceMM,
                    flipped: assembloFlipped,
                    spinDeg: assembloSpinDeg,
                    forcedKind: assembloForcedMateKind
                )
            } else {
                assembloSnapPreview = nil
            }

        case .connector:
            assembloHoveredAnchor = nil
            assembloSnapPreview = nil
            assembloConnectorPreview = AssembloEngine.detectSeamConnectorPreview(
                hit: facePick,
                parts: evaluatedParts,
                spec: assembloConnectorSpec
            )
        }
    }

    public func recomputeAssembloLivePreview() {
        guard toolMode == .assemblo,
              assembloSubMode == .smartMate,
              let pickedA = assembloPickedAnchor,
              let hoveredB = assembloHoveredAnchor,
              pickedA.partID != hoveredB.partID,
              let movingPart = evaluatedParts.first(where: { $0.partID == pickedA.partID }),
              let targetPart = evaluatedParts.first(where: { $0.partID == hoveredB.partID }) else {
            return
        }
        assembloSnapPreview = AssembloEngine.computeSmartMate(
            movingPart: movingPart,
            anchorA: pickedA,
            targetPart: targetPart,
            anchorB: hoveredB,
            clearanceMM: assembloClearanceMM,
            flipped: assembloFlipped,
            spinDeg: assembloSpinDeg,
            forcedKind: assembloForcedMateKind
        )
    }

    public func flipAssembloMate() {
        assembloFlipped.toggle()
        recomputeAssembloLivePreview()
    }

    public func spinAssembloMate(by deltaDeg: Double = 90.0) {
        assembloSpinDeg = (assembloSpinDeg + deltaDeg).truncatingRemainder(dividingBy: 360.0)
        recomputeAssembloLivePreview()
    }

    public func nudgeAssembloClearance(by deltaMM: Double) {
        let next = ((assembloClearanceMM + deltaMM) * 20.0).rounded() / 20.0
        assembloClearanceMM = max(0.0, min(5.0, next))
        recomputeAssembloLivePreview()
    }

    public func setAssembloClearance(_ valueMM: Double) {
        assembloClearanceMM = max(0.0, min(5.0, valueMM))
        recomputeAssembloLivePreview()
    }

    public func commitAssembloClick(ray: Ray3D) {
        guard toolMode == .assemblo else { return }
        updateAssembloHover(ray: ray)

        switch assembloSubMode {
        case .smartMate:
            if let preview = assembloSnapPreview {
                guard let idx = document.parts.firstIndex(where: { $0.id == preview.movingPartID }) else { return }
                recordUndo()
                document.parts[idx].transform = preview.proposedTransform
                document.isPrintLayoutActive = false
                assembloLastSnapContext = (preview.movingPartID, preview.targetPartID, preview.clearanceAxis)
                assembloPickedAnchor = nil
                assembloSnapPreview = nil
                assembloFlipped = false
                assembloSpinDeg = 0.0
                assembloForcedMateKind = nil
                recomputeGeometry()
                refreshAssembloDiagnostics()

                if assembloCollisionReport.hasCollisions {
                    showToast(String(format: "%@ · %.1f mm³ overlap — click Auto-Clear to separate cleanly!", preview.summary, assembloCollisionReport.totalCollisionVolumeMM3))
                } else {
                    showToast("\(preview.summary) ✓ · 0.00 mm³ clean fit!")
                }
            } else if let hovered = assembloHoveredAnchor {
                assembloPickedAnchor = hovered
                assembloFlipped = false
                assembloSpinDeg = 0.0
                assembloForcedMateKind = nil
                selectOnly(partID: hovered.partID)
                showToast("Picked \(hovered.partName) (\(hovered.label)) — hover & click target part to snap! (R spin · F flip)")
            }

        case .connector:
            guard let preview = assembloConnectorPreview else {
                showToast("Hover a touching seam between 2 parts to place \(assembloConnectorSpec.kind.displayName)", isError: true)
                return
            }
            recordUndo()
            let msg = AssembloEngine.applyConnector(
                preview: preview,
                parts: &document.parts,
                evaluatedParts: evaluatedParts
            )
            assembloConnectorPreview = nil
            recomputeGeometry()
            refreshAssembloDiagnostics()
            showToast("\(msg) ✓")
        }
    }

    public func applyMagicAssembleAll() {
        let suggestions = AssembloEngine.discoverMagicAssemblies(
            in: evaluatedParts,
            clearanceMM: assembloClearanceMM
        )
        guard !suggestions.isEmpty else {
            showToast("All compatible parts are already assembled! (Use 2-click Snap Mate for custom faces)")
            return
        }
        recordUndo()
        var appliedCount = 0
        for s in suggestions {
            if let idx = document.parts.firstIndex(where: { $0.id == s.movingPartID }) {
                document.parts[idx].transform = s.proposedTransform
                appliedCount += 1
            }
        }
        document.isPrintLayoutActive = false
        assembloPickedAnchor = nil
        assembloSnapPreview = nil
        recomputeGeometry()
        refreshAssembloDiagnostics()
        if assembloCollisionReport.hasCollisions {
            showToast(String(format: "Magic Assembled %d part%@ · %.1f mm³ overlap — click Auto-Clear!", appliedCount, appliedCount == 1 ? "" : "s", assembloCollisionReport.totalCollisionVolumeMM3))
        } else {
            showToast("Magic Assembled \(appliedCount) part\(appliedCount == 1 ? "" : "s") ✓ · 0.00 mm³ clean fit!")
        }
    }

    public func runAssembloCheckFit() {
        refreshAssembloDiagnostics()
        if assembloCollisionReport.hasCollisions {
            let pairText = assembloCollisionReport.collisions.prefix(2).map { "\($0.partAName) ↔ \($0.partBName)" }.joined(separator: ", ")
            showToast(String(format: "Overlap detected: %.2f mm³ (%@) — click Auto-Clear!", assembloCollisionReport.totalCollisionVolumeMM3, pairText), isError: true)
        } else {
            showToast("Assemblo Check Fit: 0.00 mm³ — Clean 3D Clearance ✓")
        }
    }

    public func runAssembloAutoClear() {
        refreshAssembloDiagnostics()
        let pair: (movingID: UUID, targetID: UUID, axis: SIMD3<Double>)?
        if let last = assembloLastSnapContext,
           assembloCollisionReport.collisions.contains(where: {
               ($0.partAID == last.movingPartID && $0.partBID == last.targetPartID) ||
               ($0.partBID == last.movingPartID && $0.partAID == last.targetPartID)
           }) {
            pair = (last.movingPartID, last.targetPartID, last.clearanceAxis)
        } else if let first = assembloCollisionReport.collisions.first,
                  let evA = evaluatedParts.first(where: { $0.partID == first.partAID }),
                  let evB = evaluatedParts.first(where: { $0.partID == first.partBID }) {
            let diff = evA.boundingBox.center - evB.boundingBox.center
            let axis = simd_length(diff) > 1e-4 ? simd_normalize(diff) : SIMD3<Double>(0, 0, 1)
            pair = (first.partAID, first.partBID, axis)
        } else {
            pair = nil
        }

        guard let p = pair,
              let movingEval = evaluatedParts.first(where: { $0.partID == p.movingID }),
              let targetEval = evaluatedParts.first(where: { $0.partID == p.targetID }),
              let idx = document.parts.firstIndex(where: { $0.id == p.movingID }) else {
            showToast("No overlapping parts to clear — already 0.00 mm³ ✓")
            return
        }

        let cleared = AssembloEngine.autoClearCollision(
            movingPart: movingEval,
            proposedTransform: document.parts[idx].transform,
            against: targetEval,
            alongAxis: p.axis,
            safetyMarginMM: max(0.15, assembloClearanceMM)
        )
        guard cleared.backedOutMM > 1e-4 else {
            showToast("Could not auto-separate along mate axis — try flipping (F) or adjusting manually", isError: true)
            return
        }
        recordUndo()
        document.parts[idx].transform = cleared.transform
        recomputeGeometry()
        refreshAssembloDiagnostics()
        showToast(String(format: "Auto-Cleared %@ by %.2f mm → %.2f mm³ ✓", movingEval.node.name, cleared.backedOutMM, cleared.finalVolumeMM3))
    }

    public func saveAssembledPoseSnapshot() {
        guard !document.parts.isEmpty else { return }
        recordUndo()
        var snap: [String: Transform3D] = [:]
        for p in document.parts {
            snap[p.id.uuidString] = p.transform
        }
        document.assembledPoseSnapshots = snap
        document.isPrintLayoutActive = false
        showToast("Saved Assembled Pose for \(snap.count) part\(snap.count == 1 ? "" : "s") ✓")
    }

    public func toggleAssembledPrintLayout() {
        guard !evaluatedParts.isEmpty else { return }
        recordUndo()
        if !document.isPrintLayoutActive {
            // Snapshot exact assembled 3D transforms, then lay everything cleanly flat on Z = 0 for printing!
            var snap: [String: Transform3D] = [:]
            for p in document.parts {
                snap[p.id.uuidString] = p.transform
            }
            document.assembledPoseSnapshots = snap
            let res = BedAutoPacker.packFlatOnBed(
                parts: &document.parts,
                evaluatedParts: evaluatedParts,
                bed: document.printBed,
                bedCount: document.bedCount,
                gapMM: 8.0
            )
            document.isPrintLayoutActive = true
            assembloPickedAnchor = nil
            assembloSnapPreview = nil
            recomputeGeometry()
            refreshAssembloDiagnostics()
            frameCameraOnSelection()
            showToast("Print Bed Layout (\(res.packedCount) parts flat on Z = 0) — click Assembled anytime to snap back!")
        } else {
            // Restore exact assembled 3D layout!
            var restored = 0
            for idx in document.parts.indices {
                if let saved = document.assembledPoseSnapshots[document.parts[idx].id.uuidString] {
                    document.parts[idx].transform = saved
                    restored += 1
                }
            }
            document.isPrintLayoutActive = false
            assembloPickedAnchor = nil
            assembloSnapPreview = nil
            recomputeGeometry()
            refreshAssembloDiagnostics()
            frameCameraOnSelection()
            showToast("Restored Assembled 3D Layout (\(restored) part\(restored == 1 ? "" : "s")) ✓")
        }
    }

    // MARK: - v1.2.0 Test-Modelo (Assembly Motion Studio, Exploded View & 3D Collision Check)

    public func toggleTestModelo() {
        if toolMode == .testModelo {
            exitToSelectMode()
        } else {
            enterTestModelo()
        }
    }

    public func enterTestModelo(autoPlay: Bool? = nil) {
        guard !evaluatedParts.isEmpty else {
            showToast("Add shapes or mechanisms before opening Test-Modelo", isError: true)
            return
        }
        clearToolHoverStates()
        selectedHoleID = nil
        toolMode = .testModelo

        let detected = TestModeloEngine.detectMechanisms(in: evaluatedParts)
        testMechanisms = detected
        testPhase = 0.0
        testExplodeFactor = 0.0
        testPlayDirection = 1.0
        testLastSweepReport = nil
        clearTestInteractivePhysics()

        // Continuous loop when rotary / ripcord launcher mechanisms exist; smooth ping-pong for hinges/slides/screws!
        let hasRackPullTab = detected.contains { !$0.rackMembers.isEmpty }
        let onlyRotary = !detected.isEmpty && detected.allSatisfy { $0.kind == .gearTrain || $0.kind == .customSpin }
        testBounceMode = !onlyRotary

        refreshTestTransforms()
        testCollisionReport = TestModeloEngine.analyzeCollisions(
            evaluatedParts: evaluatedParts,
            transforms: testPartTransforms,
            phase: testPhase
        )

        // For interactive pull-tab/rack models, start ready at 0% so the user can immediately grab & pull the tab in 3D!
        let shouldAutoPlay = autoPlay ?? (!detected.isEmpty && !hasRackPullTab)
        if shouldAutoPlay && !detected.isEmpty {
            startTestPlayback()
            let mechSummary = detected.count == 1 ? detected[0].title : "\(detected.count) working mechanisms"
            if testCollisionReport.hasCollisions {
                showToast(String(format: "Test-Modelo: %@ · Collision %.1f mm³ at start!", mechSummary, testCollisionReport.totalCollisionVolumeMM3), isError: true)
            } else {
                showToast("Test-Modelo live — playing \(mechSummary) · Grab any part in 3D to move by hand!")
            }
        } else {
            testIsPlaying = false
            if hasRackPullTab {
                showToast("Interactive Test-Modelo ready — grab & pull the Ripcord Pull-Tab right in 3D! (Space = Auto-Play)")
            } else if testCollisionReport.hasCollisions {
                showToast(String(format: "Test-Modelo: %.1f mm³ overlap detected — inspect red highlight or add Custom Spin/Slide", testCollisionReport.totalCollisionVolumeMM3), isError: true)
            } else {
                showToast("Test-Modelo ready — grab any moving part in 3D, or press Space to Play!")
            }
        }
    }

    private func clearTestInteractivePhysics() {
        testHoveredHandleHint = nil
        testActiveDragReadout = nil
        testCoastMechanismID = nil
        testCoastVelPhasePerSec = 0.0
        testFreeFlightRiderIDs = []
        testFreeFlightHeightMM = 0.0
        testFreeFlightVelZ = 0.0
        testFreeFlightSpinDeg = 0.0
        testFreeFlightSpinVelDeg = 0.0
        testFreeFlightPeakMM = 0.0
        testFreeFlightDropFloorMM = 0.0
    }

    private func stopTestModeloSession() {
        testAnimationTimer?.invalidate()
        testAnimationTimer = nil
        testIsPlaying = false
        testPhase = 0.0
        testExplodeFactor = 0.0
        testPlayDirection = 1.0
        testMechanisms = []
        testPartTransforms = [:]
        testCollisionReport = .empty
        testLastSweepReport = nil
        clearTestInteractivePhysics()
    }

    public func toggleTestPlayPause() {
        guard toolMode == .testModelo else { return }
        if testIsPlaying {
            pauseTestPlayback()
        } else {
            if testMechanisms.filter(\.isEnabled).isEmpty {
                showToast("Enable a mechanism or click + Spin / + Slide in Inspector to animate", isError: true)
                return
            }
            clearTestInteractivePhysics()
            for idx in testMechanisms.indices {
                testMechanisms[idx].manualPhaseOverride = nil
            }
            startTestPlayback()
        }
    }

    private func ensureTestTimerRunning() {
        if testAnimationTimer != nil { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.advanceTestAnimationFrame(dt: 1.0 / 60.0)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        testAnimationTimer = timer
    }

    private func startTestPlayback() {
        testIsPlaying = true
        ensureTestTimerRunning()
    }

    public func pauseTestPlayback() {
        testIsPlaying = false
        if testCoastMechanismID == nil && testFreeFlightRiderIDs.isEmpty {
            testAnimationTimer?.invalidate()
            testAnimationTimer = nil
        }
    }

    private func advanceTestAnimationFrame(dt: Double) {
        guard toolMode == .testModelo else {
            stopTestModeloSession()
            return
        }

        var didStep = false

        // 1. Standard Auto-Play Timeline
        if testIsPlaying {
            didStep = true
            let delta = (dt / 3.6) * max(0.2, testSpeed)
            if testBounceMode {
                var next = testPhase + delta * testPlayDirection
                if next >= 1.0 {
                    next = 1.0
                    testPlayDirection = -1.0
                } else if next <= 0.0 {
                    next = 0.0
                    testPlayDirection = 1.0
                }
                testPhase = next
            } else {
                var next = testPhase + delta
                if next >= 1.0 { next -= floor(next) }
                testPhase = next
            }
        }

        // 2. Post-Release Flywheel Coasting (when user flicks a gear or yanks a ripcord!)
        if let coastID = testCoastMechanismID, abs(testCoastVelPhasePerSec) > 0.015 {
            didStep = true
            var next = testPhase + testCoastVelPhasePerSec * dt
            if testCoastWrapLoop {
                next = next - floor(next)
            } else if next >= 1.0 {
                next = 1.0
                testCoastVelPhasePerSec = 0.0
            } else if next <= 0.0 {
                next = 0.0
                testCoastVelPhasePerSec = 0.0
            }
            testPhase = next
            // Synchronize any manual override on the coasting mechanism
            if let idx = testMechanisms.firstIndex(where: { $0.id == coastID }), testMechanisms[idx].manualPhaseOverride != nil {
                testMechanisms[idx].manualPhaseOverride = next
            }
            // Realistic mechanical friction decay
            testCoastVelPhasePerSec *= pow(0.14, dt)
            if abs(testCoastVelPhasePerSec) <= 0.015 {
                testCoastMechanismID = nil
                testCoastVelPhasePerSec = 0.0
            }
        }

        // 3. Free-Flight Fan Launch OR Beyblade Drop & Stadium Spin Physics!
        if !testFreeFlightRiderIDs.isEmpty {
            didStep = true
            if testFreeFlightDropFloorMM < -0.1 {
                // Downward-dropping Beyblade / Spinning Top: drops onto Z = 0 floor, micro-bounces, and spins wildly in place!
                let gravityMMPerSec2 = 460.0
                if testFreeFlightHeightMM > testFreeFlightDropFloorMM || testFreeFlightVelZ > 0.0 {
                    testFreeFlightVelZ -= gravityMMPerSec2 * dt
                    testFreeFlightHeightMM += testFreeFlightVelZ * dt
                    if testFreeFlightHeightMM <= testFreeFlightDropFloorMM {
                        testFreeFlightHeightMM = testFreeFlightDropFloorMM
                        if abs(testFreeFlightVelZ) > 38.0 {
                            testFreeFlightVelZ = -testFreeFlightVelZ * 0.22
                        } else {
                            testFreeFlightVelZ = 0.0
                        }
                    }
                }
                testFreeFlightSpinDeg += testFreeFlightSpinVelDeg * dt
                testFreeFlightSpinVelDeg *= pow(0.74, dt)
                let rpm = abs(testFreeFlightSpinVelDeg) / 6.0
                if abs(testFreeFlightSpinVelDeg) < 48.0 && abs(testFreeFlightVelZ) < 1.0 {
                    testFreeFlightSpinVelDeg = 0.0
                    testFreeFlightRiderIDs = []
                    testActiveDragReadout = "Beyblade stopped — pull Ripcord to launch again!"
                } else {
                    testActiveDragReadout = String(format: "LET IT RIP! Beyblade Spinning · %.0f RPM", rpm)
                }
            } else {
                // Upward-flying Fan / Rotor: launches high into +Z and glides back onto spindle
                let gravityMMPerSec2 = 165.0
                testFreeFlightVelZ -= gravityMMPerSec2 * dt
                testFreeFlightHeightMM += testFreeFlightVelZ * dt
                testFreeFlightSpinDeg += testFreeFlightSpinVelDeg * dt
                testFreeFlightSpinVelDeg *= pow(0.68, dt)
                if testFreeFlightHeightMM > testFreeFlightPeakMM {
                    testFreeFlightPeakMM = testFreeFlightHeightMM
                }

                if testFreeFlightHeightMM <= 0.0 && testFreeFlightVelZ < 0.0 {
                    // Smooth touchdown back on the launch spindle!
                    testFreeFlightHeightMM = 0.0
                    testFreeFlightVelZ = 0.0
                    testFreeFlightSpinVelDeg = 0.0
                    testFreeFlightRiderIDs = []
                    testActiveDragReadout = String(format: "Fan landed! Peak altitude: %.0f mm — yank again!", testFreeFlightPeakMM)
                } else {
                    testActiveDragReadout = String(format: "Fan Flying! Altitude +%.0f mm · Spin %.0f RPM",
                                                   max(0.0, testFreeFlightHeightMM),
                                                   abs(testFreeFlightSpinVelDeg) / 6.0)
                }
            }
        }

        if didStep {
            refreshTestTransforms()
        } else {
            testAnimationTimer?.invalidate()
            testAnimationTimer = nil
        }
    }

    public func setTestPhase(_ phase: Double) {
        if testIsPlaying { pauseTestPlayback() }
        testCoastMechanismID = nil
        testFreeFlightRiderIDs = []
        testActiveDragReadout = nil
        testPhase = max(0.0, min(1.0, phase))
        refreshTestTransforms()
    }

    public func setTestExplode(_ factor: Double) {
        testExplodeFactor = max(0.0, min(1.0, factor))
        refreshTestTransforms()
    }

    public func resetTestPose() {
        pauseTestPlayback()
        clearTestInteractivePhysics()
        testPhase = 0.0
        testExplodeFactor = 0.0
        testPlayDirection = 1.0
        for idx in testMechanisms.indices {
            testMechanisms[idx].manualPhaseOverride = nil
        }
        refreshTestTransforms()
        testCollisionReport = TestModeloEngine.analyzeCollisions(
            evaluatedParts: evaluatedParts,
            transforms: testPartTransforms,
            phase: 0.0
        )
    }

    public func refreshTestTransforms() {
        guard toolMode == .testModelo else { return }
        var flightOverrides: [UUID: (liftMM: Double, extraSpinDeg: Double)] = [:]
        if !testFreeFlightRiderIDs.isEmpty {
            for rid in testFreeFlightRiderIDs {
                flightOverrides[rid] = (liftMM: testFreeFlightHeightMM, extraSpinDeg: testFreeFlightSpinDeg)
            }
        } else if testActiveDragReadout != nil {
            // While user is actively hand-pulling, keep the fan/Beyblade seated on the spindle until past 72% pull!
            for mech in testMechanisms where mech.isEnabled {
                let t = max(0.0, min(1.0, mech.manualPhaseOverride ?? testPhase))
                for rider in mech.riderMembers where abs(rider.launchLiftMM) > 0.1 {
                    let lift: Double = t > 0.72 ? (rider.launchLiftMM * pow((t - 0.72) / 0.28, 1.8)) : 0.0
                    flightOverrides[rider.partID] = (liftMM: lift, extraSpinDeg: 0.0)
                }
            }
        }

        testPartTransforms = TestModeloEngine.computeWorldTransforms(
            mechanisms: testMechanisms,
            evaluatedParts: evaluatedParts,
            masterPhase: testPhase,
            explodeFactor: testExplodeFactor,
            freeFlightOverrides: flightOverrides
        )
    }

    // MARK: - Interactive 3D Direct Manipulation in Test-Modelo (Pull Ripcord, Spin Gears, Swing Hinges!)

    public func raycastTestModelo(ray: Ray3D) -> TestLiveRaycastHit? {
        guard toolMode == .testModelo else { return nil }
        return TestModeloEngine.raycastLiveParts(
            rayOrigin: ray.origin,
            rayDirection: ray.direction,
            evaluatedParts: evaluatedParts,
            transforms: testPartTransforms
        )
    }

    public func interactiveTestHandle(for partID: UUID) -> TestInteractiveHandle? {
        guard toolMode == .testModelo else { return nil }
        return TestModeloEngine.interactiveHandle(forPartID: partID, in: testMechanisms)
    }

    /// Updates hover highlight & interactive hint when hovering over moving parts in Test-Modelo.
    /// Returns `true` when hovering a directly draggable mechanism part (so viewport shows open-hand cursor!).
    @discardableResult
    public func updateTestModeloHover(ray: Ray3D) -> Bool {
        guard toolMode == .testModelo else {
            testHoveredHandleHint = nil
            return false
        }
        if let hit = raycastTestModelo(ray: ray),
           let handle = interactiveTestHandle(for: hit.partID) {
            hoveredPartID = hit.partID
            testHoveredHandleHint = handle.hintLabel
            return true
        }
        hoveredPartID = nil
        testHoveredHandleHint = nil
        return false
    }

    public func currentPhase(forMechanismID id: String) -> Double {
        if let m = testMechanisms.first(where: { $0.id == id }) {
            return m.manualPhaseOverride ?? testPhase
        }
        return testPhase
    }

    public func beginInteractiveTestDrag(handle: TestInteractiveHandle) {
        testIsPlaying = false
        testCoastMechanismID = nil
        testCoastVelPhasePerSec = 0.0
        testFreeFlightRiderIDs = []
        testFreeFlightHeightMM = 0.0
        testFreeFlightVelZ = 0.0
        testFreeFlightSpinDeg = 0.0
        testFreeFlightSpinVelDeg = 0.0
        testActiveDragReadout = "Grabbed \(handle.partName) — drag to drive!"
        selectOnly(partID: handle.partID)
    }

    public func applyInteractiveTestDrag(handle: TestInteractiveHandle, newPhase: Double, velocityPhasePerSec: Double) {
        let clamped: Double
        if case .rotary(_, _, _, let wrap) = handle.dragKind, wrap {
            var w = newPhase.truncatingRemainder(dividingBy: 1.0)
            if w < 0 { w += 1.0 }
            clamped = w
        } else {
            clamped = max(0.0, min(1.0, newPhase))
        }

        testPhase = clamped
        if let idx = testMechanisms.firstIndex(where: { $0.id == handle.mechanismID }) {
            testMechanisms[idx].manualPhaseOverride = nil
            let mech = testMechanisms[idx]
            switch handle.dragKind {
            case .linear(_, let mmPerPhase):
                let pulledMM = abs(mmPerPhase * clamped)
                let maxBoost = mech.gearMembers.map { abs($0.speedRatio) }.max() ?? 1.0
                if handle.hasLaunchingRider {
                    let rpm = abs(velocityPhasePerSec) * (mech.rangeMax * maxBoost / 360.0) * 60.0
                    let isDrop = mech.riderMembers.contains { $0.launchLiftMM < -0.1 }
                    let label = isDrop ? "Beyblade" : "Fan"
                    testActiveDragReadout = String(format: "Pulling %@: %.1f mm · %@ %.0f RPM", handle.partName, pulledMM, label, rpm)
                } else {
                    testActiveDragReadout = String(format: "%@: %.1f mm", handle.partName, pulledMM)
                }
            case .rotary(_, _, let degPerPhase, _):
                let deg = degPerPhase * clamped
                testActiveDragReadout = String(format: "Turning %@: %.0f°", handle.partName, deg)
            }
        }
        refreshTestTransforms()
    }

    public func endInteractiveTestDrag(handle: TestInteractiveHandle, releaseVelocityPhasePerSec: Double) {
        let speed = abs(releaseVelocityPhasePerSec)
        let mech = testMechanisms.first(where: { $0.id == handle.mechanismID })

        // 1. Free-Flight Fan Launch OR Beyblade Drop & Spin!! Triggered when pulling a ripcord briskly OR past 55%!
        if handle.hasLaunchingRider, let mech,
           (releaseVelocityPhasePerSec > 0.25 || (testPhase > 0.55 && speed > 0.08)) {
            let launchPower = max(0.75, min(2.2, max(releaseVelocityPhasePerSec, testPhase * 1.1)))
            let riders = mech.riderMembers.filter { abs($0.launchLiftMM) > 0.1 }
            testFreeFlightRiderIDs = Set(riders.map(\.partID))
            let primaryLift = riders.first?.launchLiftMM ?? 68.0
            let currentLift = testPhase > 0.72 ? (primaryLift * pow((testPhase - 0.72) / 0.28, 1.8)) : 0.0
            testFreeFlightHeightMM = currentLift
            testFreeFlightPeakMM = currentLift
            let maxRatio = riders.first?.speedRatio ?? -2.4
            let spinDir = maxRatio >= 0 ? 1.0 : -1.0
            testFreeFlightSpinDeg = 0.0
            if primaryLift < -0.1 {
                testFreeFlightDropFloorMM = primaryLift
                testFreeFlightVelZ = -35.0
                testFreeFlightSpinVelDeg = spinDir * min(3400.0, max(1500.0, launchPower * 1950.0))
            } else {
                testFreeFlightDropFloorMM = 0.0
                testFreeFlightVelZ = min(230.0, max(110.0, launchPower * 138.0))
                testFreeFlightSpinVelDeg = spinDir * min(2600.0, max(1080.0, launchPower * 1450.0))
            }

            // Also let the Ripcord finish coasting smoothly out to the end of its pull!
            if releaseVelocityPhasePerSec > 0.2 && testPhase < 0.99 {
                testCoastMechanismID = handle.mechanismID
                testCoastVelPhasePerSec = min(2.8, releaseVelocityPhasePerSec * 0.85)
                testCoastWrapLoop = false
            }
            ensureTestTimerRunning()
            return
        }

        // 2. Smooth Flywheel Coasting when flicking a Gear or spinning mechanism!
        if speed > 0.22 {
            let wrap: Bool
            if case .rotary(_, _, _, let w) = handle.dragKind { wrap = w } else { wrap = false }
            testCoastMechanismID = handle.mechanismID
            testCoastVelPhasePerSec = max(-3.5, min(3.5, releaseVelocityPhasePerSec * 0.75))
            testCoastWrapLoop = wrap
            testActiveDragReadout = nil
            ensureTestTimerRunning()
        } else {
            testActiveDragReadout = nil
            refreshTestTransforms()
        }
    }

    public func toggleTestMechanismEnabled(id: String) {
        guard let idx = testMechanisms.firstIndex(where: { $0.id == id }) else { return }
        testMechanisms[idx].isEnabled.toggle()
        refreshTestTransforms()
    }

    public func updateTestMechanismRange(id: String, rangeMax: Double) {
        guard let idx = testMechanisms.firstIndex(where: { $0.id == id }) else { return }
        testMechanisms[idx].rangeMax = rangeMax
        refreshTestTransforms()
    }

    public func setTestMechanismManualPhase(id: String, phase: Double?) {
        guard let idx = testMechanisms.firstIndex(where: { $0.id == id }) else { return }
        if phase != nil && testIsPlaying { pauseTestPlayback() }
        testMechanisms[idx].manualPhaseOverride = phase
        refreshTestTransforms()
    }

    public func addCustomTestMotion(isSpin: Bool, axis: MirrorAxis) {
        guard toolMode == .testModelo else { return }
        let targetID = primarySelectedPartID ?? evaluatedParts.first?.partID
        guard let pid = targetID,
              let eval = evaluatedParts.first(where: { $0.partID == pid }) else {
            return
        }
        let mech = TestModeloEngine.makeCustomMechanism(for: eval, isSpin: isSpin, axis: axis)
        testMechanisms.removeAll { $0.id == mech.id }
        testMechanisms.append(mech)
        refreshTestTransforms()
        if !testIsPlaying {
            startTestPlayback()
        }
        showToast("Added \(mech.title)")
    }

    public func removeTestMechanism(id: String) {
        testMechanisms.removeAll { $0.id == id }
        refreshTestTransforms()
    }

    public func runTestCollisionCheckAtCurrentFrame() {
        guard toolMode == .testModelo else { return }
        refreshTestTransforms()
        let rep = TestModeloEngine.analyzeCollisions(
            evaluatedParts: evaluatedParts,
            transforms: testPartTransforms,
            phase: testPhase
        )
        testCollisionReport = rep
        if rep.hasCollisions {
            let names = rep.collisions.prefix(2).map { "\($0.partAName) ↔ \($0.partBName)" }.joined(separator: ", ")
            showToast(String(format: "Collision detected: %.2f mm³ (%@)", rep.totalCollisionVolumeMM3, names), isError: true)
        } else {
            showToast("0.0 mm³ — Clean Clearance at current pose ✓")
        }
    }

    public func runTestFullMotionSweep(samples: Int = 7) {
        guard toolMode == .testModelo else { return }
        pauseTestPlayback()
        let sweep = TestModeloEngine.sweepFullMotion(
            mechanisms: testMechanisms,
            evaluatedParts: evaluatedParts,
            sampleCount: samples,
            explodeFactor: testExplodeFactor
        )
        testLastSweepReport = sweep
        if sweep.isCleanAcrossFullMotion {
            testCollisionReport = sweep.worstReport
            showToast("100% Collision-Free Across Full Motion (\(sweep.samplesTested) poses verified ✓)")
        } else {
            // Jump directly to the exact worst collision pose and highlight the red overlap mesh!
            testPhase = sweep.worstPhase
            refreshTestTransforms()
            testCollisionReport = sweep.worstReport
            showToast(
                String(format: "Peak collision %.2f mm³ at %.0f%% motion — highlighted in red", sweep.peakCollisionVolumeMM3, sweep.worstPhase * 100.0),
                isError: true
            )
        }
    }

    public var sectionBoundsMM: (min: Double, max: Double) {
        var box = BoundingBox3D.zero
        for p in evaluatedParts {
            box = box.union(p.boundingBox)
        }
        guard !box.isEmpty else { return (0.0, 50.0) }
        switch sectionAxis {
        case .x: return (box.min.x - 1.0, box.max.x + 1.0)
        case .y: return (box.min.y - 1.0, box.max.y + 1.0)
        case .z: return (box.min.z - 0.5, box.max.z + 1.0)
        }
    }

    public func toggleSectionView() {
        showSectionView.toggle()
        if showSectionView {
            let b = sectionBoundsMM
            sectionOffsetMM = (b.min + b.max) * 0.5
        }
    }

    public func setSectionAxis(_ axis: SectionAxis) {
        sectionAxis = axis
        let b = sectionBoundsMM
        sectionOffsetMM = (b.min + b.max) * 0.5
    }

    public func flipSectionDirection() {
        sectionFlipped.toggle()
    }

    // MARK: - v1.0.1 Feature 5: Printer Bed Presets, Auto-Pack & Maker Cutout Presets

    public func setPrintBed(_ spec: PrintBedSpec) {
        recordUndo()
        document.printBed = spec
        PrintBedLibrary.saveLastSelectedBed(spec)
        printabilityReport = PrintabilityAnalyzer.analyze(
            parts: evaluatedParts,
            bed: document.printBed,
            bedCount: document.bedCount,
            overhangThresholdDeg: overhangThresholdDeg
        )
        showToast("Print bed set to \(spec.name)")
    }

    public func setBedCount(_ count: Int) {
        let clamped = max(1, min(PrintBedSpec.maxBedCount, count))
        guard clamped != document.bedCount else { return }
        recordUndo()
        document.bedCount = clamped
        if activeBedIndex >= clamped {
            activeBedIndex = clamped - 1
        }
        printabilityReport = PrintabilityAnalyzer.analyze(
            parts: evaluatedParts,
            bed: document.printBed,
            bedCount: document.bedCount,
            overhangThresholdDeg: overhangThresholdDeg
        )
        frameAllBeds()
        showToast("Workspace set to \(clamped) build bed\(clamped == 1 ? "" : "s") side-by-side")
    }

    public func addBed() {
        guard document.bedCount < PrintBedSpec.maxBedCount else {
            showToast("Maximum \(PrintBedSpec.maxBedCount) beds reached", isError: true)
            return
        }
        recordUndo()
        document.bedCount += 1
        activeBedIndex = document.bedCount - 1
        printabilityReport = PrintabilityAnalyzer.analyze(
            parts: evaluatedParts,
            bed: document.printBed,
            bedCount: document.bedCount,
            overhangThresholdDeg: overhangThresholdDeg
        )
        frameAllBeds()
        showToast("Added Bed \(document.bedCount) beside Bed \(document.bedCount - 1) ✓")
    }

    public func removeBed() {
        guard document.bedCount > 1 else { return }
        recordUndo()
        document.bedCount -= 1
        if activeBedIndex >= document.bedCount {
            activeBedIndex = document.bedCount - 1
        }
        printabilityReport = PrintabilityAnalyzer.analyze(
            parts: evaluatedParts,
            bed: document.printBed,
            bedCount: document.bedCount,
            overhangThresholdDeg: overhangThresholdDeg
        )
        if document.bedCount == 1 {
            frameCameraOnSelection()
        } else {
            frameAllBeds()
        }
        showToast("Now showing \(document.bedCount) build bed\(document.bedCount == 1 ? "" : "s")")
    }

    public func addCustomPrintBed(name: String, width: Double, depth: Double, height: Double) {
        let created = PrintBedLibrary.addCustomBed(
            name: name,
            width: width,
            depth: depth,
            height: height
        )
        customPrintBeds = PrintBedLibrary.customBeds()
        setPrintBed(created.spec)
        showToast("Added & selected \(created.name) (\(created.subtitle)) ✓")
    }

    public func deleteCustomPrintBed(id: String) {
        let removedName = customPrintBeds.first(where: { $0.id == id })?.name
        PrintBedLibrary.deleteCustomBed(id: id)
        customPrintBeds = PrintBedLibrary.customBeds()
        if let name = removedName {
            showToast("Removed custom bed \"\(name)\"")
        }
    }

    public func autoPackPartsOnBed(gapMM: Double = 6.0) {
        guard !evaluatedParts.isEmpty else { return }
        recordUndo()
        let result = BedAutoPacker.packFlatOnBed(
            parts: &document.parts,
            evaluatedParts: evaluatedParts,
            bed: document.printBed,
            bedCount: document.bedCount,
            gapMM: gapMM
        )
        recomputeGeometry()
        if document.bedCount > 1 {
            frameAllBeds()
        } else {
            frameCameraOnSelection()
        }
        if result.fitsOnBed {
            let bedLabel = document.bedCount > 1 ? "\(document.bedCount) beds" : document.printBed.name
            showToast("Packed \(result.packedCount) part\(result.packedCount == 1 ? "" : "s") flat across \(bedLabel) ✓")
        } else {
            showToast("Packed \(result.packedCount) parts flat on Z = 0 (add another bed with + to spread them out)", isError: true)
        }
    }

    public func applyMakerCutoutPresetToDraft(_ preset: MakerCutoutPreset) {
        preset.apply(to: &holeDraft)
        showToast("Preset: \(preset.name) (\(preset.detail))")
    }

    public func applyMakerCutoutPreset(_ preset: MakerCutoutPreset, toHoleID holeID: UUID) {
        updateHole(holeID: holeID) { h in
            preset.apply(to: &h)
        }
        showToast("Applied \(preset.name) (\(preset.detail))")
    }

    // MARK: - v1.0.2 BYOK AI CAD Copilot

    public func toggleAIAssistant() {
        showAIAssistant.toggle()
        if showAIAssistant {
            showStarterPrompt = false
        }
    }

    public func saveAISettings(_ updated: AISettings) {
        aiSettings = updated
        AISettingsStore.save(updated)
        showToast("Saved \(updated.provider.displayName) AI settings ✓")
    }

    public func clearAIChat() {
        aiActiveTask?.cancel()
        aiIsGenerating = false
        aiMessages.removeAll()
    }

    public func cancelAIRequest() {
        aiActiveTask?.cancel()
        aiActiveTask = nil
        aiIsGenerating = false
    }

    public func sendAIPrompt(_ rawPrompt: String? = nil) {
        let prompt = (rawPrompt ?? aiDraftPrompt).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        guard !aiIsGenerating else { return }

        if !aiSettings.isConfigured {
            showAISettings = true
            showToast("Add your \(aiSettings.provider.displayName) API key first", isError: true)
            return
        }

        if rawPrompt == nil {
            aiDraftPrompt = ""
        }
        showStarterPrompt = false

        let historySnapshot = aiMessages
        aiMessages.append(AIChatMessage(role: .user, text: prompt))
        aiIsGenerating = true

        let sceneJSON = AICADPromptBuilder.serializeScene(
            document: document,
            evaluatedParts: evaluatedParts,
            selectedPartIDs: selectedPartIDs,
            selectedHoleID: selectedHoleID,
            printability: printabilityReport
        )
        let activeSettings = aiSettings

        aiActiveTask = Task { [weak self] in
            do {
                let response = try await AICADService.generateCADPlan(
                    prompt: prompt,
                    sceneJSON: sceneJSON,
                    history: historySnapshot,
                    settings: activeSettings
                )
                guard let self, !Task.isCancelled else { return }
                self.applyAICADResponse(response)
                self.aiIsGenerating = false
                self.aiActiveTask = nil
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.aiIsGenerating = false
                self.aiActiveTask = nil
                self.aiMessages.append(AIChatMessage(
                    role: .error,
                    text: error.localizedDescription
                ))
            }
        }
    }

    private func applyAICADResponse(_ response: AICADResponse) {
        if response.actions.isEmpty {
            aiMessages.append(AIChatMessage(role: .assistant, text: response.message))
            return
        }

        // Snapshot one atomic undo step before applying the entire AI modification batch!
        let previousDoc = document
        let hadPartsBefore = !document.parts.isEmpty
        var workingDoc = document

        let report = AICADExecutor.execute(
            actions: response.actions,
            in: &workingDoc,
            selectedPartIDs: selectedPartIDs,
            selectedHoleID: selectedHoleID,
            evaluator: evaluator
        )

        if report.didModifyDocument {
            undoStack.record(previousDoc)
            hasUnsavedChanges = true
            document = workingDoc
            if workingDoc.printBed != previousDoc.printBed {
                PrintBedLibrary.saveLastSelectedBed(workingDoc.printBed)
            }
            exitToSelectMode()
            recomputeGeometry()
            selectedPartIDs = report.selectedPartIDs.intersection(Set(document.parts.map(\.id)))
            selectionOrder = Array(selectedPartIDs)
            selectedHoleID = report.selectedHoleID
            selectedSubNodeID = nil
            if !hadPartsBefore && !document.parts.isEmpty {
                frameCameraOnSelection()
            }
        }

        // Only the newest modifying message shows the inline 1-click Undo button
        for idx in aiMessages.indices {
            aiMessages[idx].canUndo = false
        }

        aiMessages.append(AIChatMessage(
            role: .assistant,
            text: response.message,
            appliedActions: report.appliedSummaries,
            warnings: report.warnings,
            canUndo: report.didModifyDocument
        ))

        if !report.appliedSummaries.isEmpty {
            let count = report.appliedSummaries.count
            showToast("AI applied \(count) change\(count == 1 ? "" : "s") (⌘Z to undo)")
        }
    }

    public func undoLastAIEdit(messageID: UUID) {
        guard canUndo else { return }
        undo()
        if let idx = aiMessages.firstIndex(where: { $0.id == messageID }) {
            aiMessages[idx].canUndo = false
        }
        showToast("Reverted AI changes")
    }

    // MARK: - v1.5.0 Print Prep (Built-In Brim / Mouse Ears & Breakaway Pillar/Tree Supports)

    public func togglePrintPrepMode() {
        if toolMode == .printPrep {
            exitToSelectMode()
        } else {
            enterPrintPrepMode()
        }
    }

    public func enterPrintPrepMode() {
        guard !evaluatedParts.isEmpty else {
            showToast("Add a 3D model before opening Print Prep", isError: true)
            return
        }
        clearToolHoverStates()
        selectedHoleID = nil
        toolMode = .printPrep
        overhangThresholdDeg = document.printPrep.supports.overhangAngleDeg
        recomputePrintPrep()
        showToast("Print Prep (P) — toggle Brim or Supports, or click any overhang in 3D to add/remove pillars!")
    }

    public func updatePrintPrep(_ mutate: (inout PrintPrepSpec) -> Void, toast: String? = nil) {
        recordUndo()
        mutate(&document.printPrep)
        overhangThresholdDeg = document.printPrep.supports.overhangAngleDeg
        recomputePrintPrep()
        if let t = toast {
            showToast(t)
        }
    }

    public var isBrimEnabledForSelection: Bool {
        if !selectedPartIDs.isEmpty {
            return selectedPartIDs.allSatisfy { document.printPrep.brimApplies(to: $0) }
        }
        return document.printPrep.brim.isEnabled
    }

    public var isSupportsEnabledForSelection: Bool {
        if !selectedPartIDs.isEmpty {
            return selectedPartIDs.allSatisfy { document.printPrep.supportsApply(to: $0) }
        }
        return document.printPrep.supports.isEnabled
    }

    public var printPrepSelectionLabel: String {
        if selectedPartIDs.count == 1,
           let id = selectedPartIDs.first,
           let name = document.parts.first(where: { $0.id == id })?.name {
            return name
        }
        if selectedPartIDs.count > 1 {
            return "\(selectedPartIDs.count) Selected"
        }
        return "All Parts"
    }

    public func togglePrintBrim() {
        let allIDs = document.parts.map(\.id)
        let targetIDs = selectedPartIDs.isEmpty ? [] : Array(selectedPartIDs)
        let enabling = !isBrimEnabledForSelection
        updatePrintPrep {
            $0.setBrim(enabled: enabling, for: targetIDs, allPartIDs: allIDs)
        }
        let scope = printPrepSelectionLabel
        if enabling {
            if evaluatedPrintPrep.hasBrim {
                showToast(String(format: "Brim ON for %@ (%.0f mm · +%.1f g PLA) ✓",
                                 scope,
                                 document.printPrep.brim.widthMM,
                                 evaluatedPrintPrep.brimGramsPLA))
            } else {
                showToast("\(scope) doesn't touch Z = 0 — drop to bed for Brim!", isError: true)
            }
        } else {
            showToast("Brim OFF for \(scope)")
        }
    }

    public func togglePrintBrim(for partID: UUID) {
        let allIDs = document.parts.map(\.id)
        let enabling = !document.printPrep.brimApplies(to: partID)
        let name = document.parts.first(where: { $0.id == partID })?.name ?? "Part"
        updatePrintPrep {
            $0.setBrim(enabled: enabling, for: [partID], allPartIDs: allIDs)
        }
        showToast(enabling ? "Brim ON for \(name) ✓" : "Brim OFF for \(name)")
    }

    public func setPrintBrimForAll(_ enabled: Bool) {
        let allIDs = document.parts.map(\.id)
        updatePrintPrep {
            $0.setBrim(enabled: enabled, for: [], allPartIDs: allIDs)
        }
        showToast(enabled ? "Brim ON for all parts ✓" : "Brim OFF for all parts")
    }

    public func togglePrintSupports() {
        let allIDs = document.parts.map(\.id)
        let targetIDs = selectedPartIDs.isEmpty ? [] : Array(selectedPartIDs)
        let enabling = !isSupportsEnabledForSelection
        updatePrintPrep {
            $0.setSupports(enabled: enabling, for: targetIDs, allPartIDs: allIDs)
        }
        let scope = printPrepSelectionLabel
        if enabling {
            if evaluatedPrintPrep.supportContactCount > 0 {
                showToast(String(format: "Supports ON for %@ (%d pts · +%.1f g PLA) ✓",
                                 scope,
                                 evaluatedPrintPrep.supportContactCount,
                                 evaluatedPrintPrep.supportGramsPLA))
            } else {
                showToast("\(scope) has no overhangs past \(Int(document.printPrep.supports.overhangAngleDeg))° — already support-free!")
            }
        } else {
            showToast("Supports OFF for \(scope)")
        }
    }

    public func togglePrintSupports(for partID: UUID) {
        let allIDs = document.parts.map(\.id)
        let enabling = !document.printPrep.supportsApply(to: partID)
        let name = document.parts.first(where: { $0.id == partID })?.name ?? "Part"
        updatePrintPrep {
            $0.setSupports(enabled: enabling, for: [partID], allPartIDs: allIDs)
        }
        showToast(enabling ? "Supports ON for \(name) ✓" : "Supports OFF for \(name)")
    }

    public func setPrintSupportsForAll(_ enabled: Bool) {
        let allIDs = document.parts.map(\.id)
        updatePrintPrep {
            $0.setSupports(enabled: enabled, for: [], allPartIDs: allIDs)
        }
        showToast(enabled ? "Supports ON for all parts ✓" : "Supports OFF for all parts")
    }

    public func clearCustomSupports() {
        updatePrintPrep({
            $0.supports.manualPins.removeAll()
            $0.supports.excludedAutoCells.removeAll()
        }, toast: "Reset manual support edits ✓")
    }

    // MARK: - v1.6.0 AI Smart Supports Advisor (Local 6-Orientation + Bridge-Skip + BYOK AI API)

    public func runSmartSupportsAnalysis() {
        guard !evaluatedParts.isEmpty else {
            showToast("Add a 3D model before running Smart Supports", isError: true)
            return
        }
        smartSupportTask?.cancel()
        smartSupportError = nil

        let basePlan = SmartSupportAnalyzer.analyzeScene(
            parts: evaluatedParts,
            currentSpec: document.printPrep,
            overhangAngleDeg: document.printPrep.supports.overhangAngleDeg
        )
        smartSupportPlan = basePlan

        if aiSettings.isConfigured {
            isAnalyzingSmartSupports = true
            let activeSettings = aiSettings
            smartSupportTask = Task { [weak self] in
                do {
                    let aiPlan = try await AICADService.refineSmartSupportPlan(
                        basePlan: basePlan,
                        settings: activeSettings
                    )
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        self?.smartSupportPlan = aiPlan
                        self?.isAnalyzingSmartSupports = false
                        self?.showToast("Smart Supports plan ready (\(activeSettings.provider.displayName)) ✓")
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        self?.isAnalyzingSmartSupports = false
                        self?.smartSupportError = "AI API fallback (\(error.localizedDescription)) — showing local Smart Plan"
                    }
                }
            }
        } else {
            isAnalyzingSmartSupports = false
            showToast("\(basePlan.headline) — click Apply Minimal Pins!")
        }
    }

    public func dismissSmartSupportPlan() {
        smartSupportTask?.cancel()
        isAnalyzingSmartSupports = false
        smartSupportPlan = nil
        smartSupportError = nil
    }

    public func applySmartSupportPlan(reorientParts: Bool) {
        guard let plan = smartSupportPlan else { return }
        recordUndo()
        let msg = SmartSupportAnalyzer.applyPlan(
            plan,
            to: &document,
            evaluator: evaluator,
            applyReorientations: reorientParts
        )
        recomputeGeometry()
        smartSupportPlan = nil
        showToast("\(msg) ✓ (⌘Z to undo)")
    }

    public func updatePrintPrepHover(ray: Ray3D) {
        guard toolMode == .printPrep else { return }

        // 1. Check if hovering an existing support pillar (click to delete just that pillar!)
        if let hitAnc = PrintPrepEngine.hitTestSupportAnchor(
            rayOrigin: ray.origin,
            rayDirection: ray.direction,
            anchors: evaluatedPrintPrep.supportAnchors
        ) {
            hoveredSupportAnchorID = hitAnc.id
            hoveredManualSupportPreview = nil
            hoveredPartID = nil
            return
        }
        hoveredSupportAnchorID = nil

        // 2. Hovering a downward-facing overhang adds a custom support pin; hovering top/sides selects that object!
        if let hit = raycastScene(ray: ray) {
            hoveredPartID = hit.topLevelPartID
            if hit.worldNormal.z < -0.22 && hit.worldPoint.z > 1.2,
               let pin = PrintPrepEngine.makeManualPin(at: hit.worldPoint, parts: evaluatedParts, spec: document.printPrep.supports) {
                hoveredManualSupportPreview = (top: pin.worldTopPoint, baseZ: pin.baseZ)
            } else {
                hoveredManualSupportPreview = nil
            }
        } else {
            hoveredPartID = nil
            hoveredManualSupportPreview = nil
        }
    }

    public func commitPrintPrepClick(ray: Ray3D, shiftSelect: Bool = false) {
        guard toolMode == .printPrep else { return }
        updatePrintPrepHover(ray: ray)

        // 1. Clicking an existing support pillar deletes just that pillar!
        if let hoveredID = hoveredSupportAnchorID,
           let anc = evaluatedPrintPrep.supportAnchors.first(where: { $0.id == hoveredID }) {
            recordUndo()
            if anc.isManual, let pinID = anc.manualPinID {
                document.printPrep.supports.manualPins.removeAll { $0.id == pinID }
            } else if let cellKey = anc.cellKey {
                document.printPrep.supports.excludedAutoCells.append(cellKey)
            }
            hoveredSupportAnchorID = nil
            recomputePrintPrep()
            showToast("Removed support pillar (⌘Z to undo)")
            return
        }

        // 2. Clicking a downward-facing overhang adds a custom breakaway support pillar straight down!
        if let preview = hoveredManualSupportPreview, !shiftSelect {
            recordUndo()
            document.printPrep.supports.manualPins.append(ManualSupportPin(
                worldTopPoint: preview.top,
                baseZ: preview.baseZ,
                pillarDiameterMM: document.printPrep.supports.pillarDiameterMM
            ))
            hoveredManualSupportPreview = nil
            recomputePrintPrep()
            showToast(String(format: "Added custom support pillar at Z = %.1f mm ✓", preview.top.z))
            return
        }

        // 3. Clicking any object selects it so you can toggle Brim or Supports specifically for that object!
        if let hitID = hoveredPartID {
            if shiftSelect {
                toggleSelection(partID: hitID)
            } else {
                selectOnly(partID: hitID)
            }
        } else {
            clearSelection()
        }
    }

    // MARK: - Export STL & 3MF

    public func exportModel(format: ExportFormat, forceAllParts: Bool = false) {
        let baseTargets: [EvaluatedPart]
        if !forceAllParts && !selectedPartIDs.isEmpty {
            baseTargets = evaluatedParts.filter { selectedPartIDs.contains($0.partID) }
        } else {
            baseTargets = evaluatedParts
        }
        guard !baseTargets.isEmpty else {
            showToast("Add a shape before exporting", isError: true)
            return
        }

        let targets = PrintPrepEngine.exportParts(from: baseTargets, spec: document.printPrep)

        let panel = NSSavePanel()
        panel.title = format == .stl ? "Export STL for 3D Printing" : "Export 3MF for 3D Printing"
        panel.nameFieldStringValue = "\(document.name).\(format.fileExtension)"
        panel.allowedContentTypes = [format.utType]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            switch format {
            case .stl:
                try STLExporter.writeBinary(parts: targets, to: url)
            case .threeMF:
                try ThreeMFExporter.write(parts: targets, to: url)
            }
            let tris = targets.reduce(0) { $0 + $1.solid.triangleCount }
            var prepTags: [String] = []
            if document.printPrep.brim.isEnabled && evaluatedPrintPrep.hasBrim {
                prepTags.append(document.printPrep.brim.style.displayName)
            }
            if evaluatedPrintPrep.hasSupports {
                prepTags.append("\(evaluatedPrintPrep.supportContactCount) Supports")
            }
            let suffix = prepTags.isEmpty ? "" : " + \(prepTags.joined(separator: " & "))"
            showToast("Exported \(url.lastPathComponent)\(suffix) (\(tris) tris · watertight ✓)")
        } catch {
            showToast("Export failed: \(error.localizedDescription)", isError: true)
        }
    }

    /// Exports only the parts resting on build plate `index` (`0`-based), automatically re-centered to `(0, 0)`
    /// so Creality Print / Bambu Studio / OrcaSlicer drops the plate dead-center on your printer!
    public func exportBed(_ index: Int, format: ExportFormat) {
        let baseTargets = partsOnBed(index)
        guard !baseTargets.isEmpty else {
            showToast("Bed \(index + 1) has no parts to export", isError: true)
            return
        }
        let prepTargets = PrintPrepEngine.exportParts(from: baseTargets, spec: document.printPrep)
        let centerXY = document.printBed.plateCenterXY(index: index)
        let recenterMat = Transform3D(position: SIMD3<Double>(-centerXY.x, -centerXY.y, 0.0)).matrix
        let centeredTargets: [EvaluatedPart] = prepTargets.map { part in
            var copy = part
            if abs(centerXY.x) > 1e-4 || abs(centerXY.y) > 1e-4 {
                copy.solid = part.solid.transformed(by: recenterMat)
                copy.boundingBox = copy.solid.boundingBox
            }
            return copy
        }

        let panel = NSSavePanel()
        panel.title = "Export Bed \(index + 1) (\(format.fileExtension.uppercased()))"
        panel.nameFieldStringValue = "\(document.name)_Bed\(index + 1).\(format.fileExtension)"
        panel.allowedContentTypes = [format.utType]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            switch format {
            case .stl:
                try STLExporter.writeBinary(parts: centeredTargets, to: url)
            case .threeMF:
                try ThreeMFExporter.write(parts: centeredTargets, to: url)
            }
            let tris = centeredTargets.reduce(0) { $0 + $1.solid.triangleCount }
            showToast("Exported Bed \(index + 1) → \(url.lastPathComponent) (centered at 0,0 · \(tris) tris ✓)")
        } catch {
            showToast("Export Bed \(index + 1) failed: \(error.localizedDescription)", isError: true)
        }
    }

    public func showToast(_ text: String, isError: Bool = false) {
        toastDismissTask?.cancel()
        toast = ToastMessage(text: text, isError: isError)
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    // MARK: - v1.0.3 Built-In Live MCP Server Controls

    private func setupMCPServer() {
        let server = MCPHTTPServer(host: self)
        server.onStateChanged = { [weak self] running, _, err in
            guard let self else { return }
            self.mcpServerRunning = running
            self.mcpServerError = err
        }
        self.mcpServer = server
        if aiSettings.mcpEnabled {
            let safePort = UInt16(max(1024, min(65535, aiSettings.mcpPort)))
            server.start(port: safePort)
        }
    }

    public func setMCPEnabled(_ enabled: Bool) {
        aiSettings.mcpEnabled = enabled
        AISettingsStore.save(aiSettings)
        if enabled {
            if mcpServer == nil { setupMCPServer() }
            let safePort = UInt16(max(1024, min(65535, aiSettings.mcpPort)))
            mcpServer?.start(port: safePort)
            showToast("Live MCP Server listening on 127.0.0.1:\(safePort)/mcp")
        } else {
            mcpServer?.stop()
            mcpServerRunning = false
            mcpServerError = nil
            showToast("Stopped MCP Server")
        }
    }

    public func setMCPPort(_ port: Int) {
        let clamped = max(1024, min(65535, port))
        aiSettings.mcpPort = clamped
        AISettingsStore.save(aiSettings)
        if aiSettings.mcpEnabled {
            if mcpServer == nil { setupMCPServer() }
            mcpServer?.start(port: UInt16(clamped))
            showToast("MCP Server moved to 127.0.0.1:\(clamped)/mcp")
        }
    }

    public func openAISettings(tab: Int = 0) {
        aiSettingsInitialTab = tab
        showAISettings = true
    }

    public func clearMCPActivity() {
        mcpRecentActivity.removeAll()
    }

    public func copyToClipboard(_ text: String, toastMessage: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast(toastMessage)
    }

    public var currentExecutablePath: String {
        Bundle.main.executablePath ?? CommandLine.arguments.first ?? "/Applications/ezy3D.app/Contents/MacOS/ezy3D"
    }
}

// MARK: - MCPCADHost Live Scene Conformance

extension StudioViewModel: MCPCADHost {
    public func mcpGetSceneJSON() -> String {
        AICADPromptBuilder.serializeScene(
            document: document,
            evaluatedParts: evaluatedParts,
            selectedPartIDs: selectedPartIDs,
            selectedHoleID: selectedHoleID,
            printability: printabilityReport
        )
    }

    public func mcpGetPrintabilityJSON(overhangThresholdDeg: Double?) -> String {
        let report = PrintabilityAnalyzer.analyze(
            parts: evaluatedParts,
            bed: document.printBed,
            bedCount: document.bedCount,
            overhangThresholdDeg: overhangThresholdDeg ?? self.overhangThresholdDeg
        )
        let dict: [String: Any] = [
            "thresholdDeg": report.thresholdDeg,
            "overhangPercent": (report.overhangPercent * 100).rounded() / 100,
            "overhangAreaMM2": (report.overhangAreaMM2 * 100).rounded() / 100,
            "needsSupports": report.needsSupports,
            "totalVolumeCM3": (report.totalVolumeCM3 * 100).rounded() / 100,
            "estimatedPLAGrams": (report.estimatedPLAGrams * 10).rounded() / 10,
            "floatingPartCount": report.floatingPartCount,
            "allWatertight": report.allWatertight,
            "fitsOnBed": report.fitsOnBed,
            "bedName": document.printBed.name
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    public func mcpAnalyzeSmartSupportsJSON(overhangAngleDeg: Double, maxBridgeSpanMM: Double) -> String {
        let plan = SmartSupportAnalyzer.analyzeScene(
            parts: evaluatedParts,
            currentSpec: document.printPrep,
            overhangAngleDeg: overhangAngleDeg,
            maxBridgeSpanMM: maxBridgeSpanMM
        )
        return SmartSupportAnalyzer.serializePlanJSON(plan)
    }

    public func mcpRunTestModeloJSON(samples: Int, explodeFactor: Double, openInteractiveMode: Bool) -> String {
        let mechs = TestModeloEngine.detectMechanisms(in: evaluatedParts)
        let sweep = TestModeloEngine.sweepFullMotion(
            mechanisms: mechs,
            evaluatedParts: evaluatedParts,
            sampleCount: samples,
            explodeFactor: explodeFactor
        )

        if openInteractiveMode && !evaluatedParts.isEmpty {
            enterTestModelo()
            if explodeFactor > 0.01 {
                setTestExplode(explodeFactor)
            }
        }

        let mechList: [[String: Any]] = mechs.map { m in
            [
                "kind": m.kind.rawValue,
                "title": m.title,
                "subtitle": m.subtitle,
                "rangeMax": (m.rangeMax * 100).rounded() / 100
            ]
        }
        let colList: [[String: Any]] = sweep.worstReport.collisions.map { c in
            [
                "partA": c.partAName,
                "partB": c.partBName,
                "volumeMM3": (c.volumeMM3 * 100).rounded() / 100
            ]
        }
        let payload: [String: Any] = [
            "mechanismCount": mechs.count,
            "mechanisms": mechList,
            "samplesTested": sweep.samplesTested,
            "isCleanAcrossFullMotion": sweep.isCleanAcrossFullMotion,
            "peakCollisionVolumeMM3": (sweep.peakCollisionVolumeMM3 * 100).rounded() / 100,
            "worstPhase": (sweep.worstPhase * 100).rounded() / 100,
            "collisions": colList
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    public func mcpApplyCADActions(_ actions: [AICADAction], summaryTitle: String?) -> AICADExecutionReport {
        let previousDoc = document
        let hadPartsBefore = !document.parts.isEmpty
        var workingDoc = document

        let report = AICADExecutor.execute(
            actions: actions,
            in: &workingDoc,
            selectedPartIDs: selectedPartIDs,
            selectedHoleID: selectedHoleID,
            evaluator: evaluator
        )

        if report.didModifyDocument {
            undoStack.record(previousDoc)
            hasUnsavedChanges = true
            showStarterPrompt = false
            document = workingDoc
            if workingDoc.printBed != previousDoc.printBed {
                PrintBedLibrary.saveLastSelectedBed(workingDoc.printBed)
            }
            exitToSelectMode()
            recomputeGeometry()
            selectedPartIDs = report.selectedPartIDs.intersection(Set(document.parts.map(\.id)))
            selectionOrder = Array(selectedPartIDs)
            selectedHoleID = report.selectedHoleID
            selectedSubNodeID = nil
            if !hadPartsBefore && !document.parts.isEmpty {
                frameCameraOnSelection()
            }
            let count = report.appliedSummaries.count
            showToast("MCP applied \(count) change\(count == 1 ? "" : "s") (⌘Z to undo)")
        }
        return report
    }

    public func mcpExportModel(format: String, path: String, selectedOnly: Bool) throws -> String {
        let baseTargets: [EvaluatedPart] = (selectedOnly && !selectedPartIDs.isEmpty)
            ? evaluatedParts.filter { selectedPartIDs.contains($0.partID) }
            : evaluatedParts
        guard !baseTargets.isEmpty else {
            throw NSError(domain: "ezy3D.MCP", code: 1, userInfo: [NSLocalizedDescriptionKey: "No parts on the print bed to export."])
        }
        let targets = PrintPrepEngine.exportParts(from: baseTargets, spec: document.printPrep)
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if format.lowercased() == "stl" {
            try STLExporter.writeBinary(parts: targets, to: url)
        } else {
            try ThreeMFExporter.write(parts: targets, to: url)
        }
        let tris = targets.reduce(0) { $0 + $1.solid.triangleCount }
        var extra: [String] = []
        if document.printPrep.brim.isEnabled { extra.append("Brim") }
        if document.printPrep.supports.isEnabled || !document.printPrep.supports.manualPins.isEmpty { extra.append("Supports") }
        let tag = extra.isEmpty ? "" : " + \(extra.joined(separator: " & "))"
        return "Exported \(url.lastPathComponent) (\(targets.count) mesh(es)\(tag), \(tris) tris, watertight ✓) to \(url.path)"
    }

    public func mcpSaveProject(path: String) throws -> String {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let baseName = url.deletingPathExtension().lastPathComponent
        if !baseName.isEmpty { document.name = baseName }
        try ProjectFileIO.save(document: document, to: url)
        currentProjectURL = url
        hasUnsavedChanges = false
        return "Saved project to \(url.path)"
    }

    public func mcpOpenProject(path: String) throws -> String {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let loaded = try ProjectFileIO.load(from: url)
        document = loaded
        undoStack.clear()
        sketchUndoStack.clear()
        selectedPartIDs = []
        selectionOrder = []
        selectedSubNodeID = nil
        selectedHoleID = nil
        exitToSelectMode()
        currentProjectURL = url
        hasUnsavedChanges = false
        showStarterPrompt = false
        recomputeGeometry()
        frameCameraOnSelection()
        return "Opened \(url.lastPathComponent) (\(document.parts.count) part(s))"
    }

    public func mcpImportFile(path: String) throws -> String {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let ext = url.pathExtension.lowercased()
        let palette = PartColor.allCases
        let color = palette[colorCursor % palette.count]
        colorCursor += 1

        if ext == "stl" {
            let result = try STLImporter.importFile(at: url, color: color)
            var node = result.part
            if !evaluatedParts.isEmpty {
                var box = BoundingBox3D.zero
                for p in evaluatedParts { box = box.union(p.boundingBox) }
                if !box.isEmpty { node.transform.position.x = box.max.x + result.boundingBoxSize.x * 0.5 + 8.0 }
            }
            recordUndo()
            document.parts.append(node)
            showStarterPrompt = false
            exitToSelectMode()
            recomputeGeometry()
            selectOnly(partID: node.id)
            if document.parts.count == 1 { frameCameraOnSelection() }
            return String(format: "Imported STL \"%@\" (%.1f × %.1f × %.1f mm, %d tris, watertight: %@)", node.name, result.boundingBoxSize.x, result.boundingBoxSize.y, result.boundingBoxSize.z, result.triangleCount, result.isWatertight ? "yes" : "no")
        } else if ext == "svg" {
            let result = try SVGImporter.importFile(at: url, color: color)
            var node = result.part
            if !evaluatedParts.isEmpty {
                var box = BoundingBox3D.zero
                for p in evaluatedParts { box = box.union(p.boundingBox) }
                if !box.isEmpty { node.transform.position.x = box.max.x + result.boundingBoxSize.x * 0.5 + 8.0 }
            }
            recordUndo()
            document.parts.append(node)
            showStarterPrompt = false
            exitToSelectMode()
            recomputeGeometry()
            selectOnly(partID: node.id)
            if document.parts.count == 1 { frameCameraOnSelection() }
            return String(format: "Imported SVG \"%@\" (%.1f × %.1f × %.1f mm)", node.name, result.boundingBoxSize.x, result.boundingBoxSize.y, result.boundingBoxSize.z)
        }
        throw NSError(domain: "ezy3D.MCP", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unsupported file extension '.\(ext)'. Expected .stl or .svg."])
    }

    public func mcpUndo() -> Bool {
        guard canUndo else { return false }
        undo()
        return true
    }

    public func mcpRedo() -> Bool {
        guard canRedo else { return false }
        redo()
        return true
    }

    public func mcpClearScene() -> String {
        let n = document.parts.count
        newDocument(showPrompt: false)
        return "Cleared \(n) part(s) from the print bed."
    }

    public func mcpSetCameraPreset(_ presetName: String) -> String {
        let lower = presetName.lowercased()
        if lower == "frame" {
            frameCameraOnSelection()
            return "Framed camera on scene."
        }
        if let preset = CameraPreset.allCases.first(where: { $0.rawValue.lowercased() == lower }) {
            setCameraPreset(preset)
            return "Switched camera to \(preset.rawValue) view."
        }
        frameCameraOnSelection()
        return "Framed camera on scene."
    }

    public func mcpRenderScreenshot(
        view: String,
        width: Int,
        height: Int,
        showOverhangs: Bool?,
        savePath: String?
    ) throws -> MCPRenderResult {
        guard let renderHandler = offscreenRenderHandler else {
            throw NSError(domain: "ezy3D.MCP", code: 503, userInfo: [NSLocalizedDescriptionKey: "Metal viewport renderer is not initialized yet."])
        }

        let snap = RenderSceneSnapshot(
            evaluatedParts: evaluatedParts,
            selectedPartIDs: [],
            selectedHoleID: nil,
            hoveredPartID: nil,
            hoveredHoleID: nil,
            bedSize: SIMD2<Double>(document.printBed.width, document.printBed.depth),
            bedCount: document.bedCount,
            activeBedIndex: activeBedIndex,
            isDarkMode: isDarkModeAppearance,
            showOverhangHeatmap: showOverhangs ?? showOverhangHeatmap,
            overhangAngleDeg: overhangThresholdDeg,
            sectionPlaneEnabled: showSectionView,
            sectionAxis: sectionAxis,
            sectionOffsetMM: sectionOffsetMM,
            sectionFlipped: sectionFlipped,
            isTestModeloMode: toolMode == .testModelo,
            testPartTransforms: toolMode == .testModelo ? testPartTransforms : [:],
            testMechanisms: toolMode == .testModelo ? testMechanisms : [],
            testCollisionMeshes: toolMode == .testModelo ? testCollisionReport.collisions.map(\.renderMesh) : [],
            testCollidingPartIDs: toolMode == .testModelo ? testCollisionReport.collidingPartIDs : [],
            printPrepBrimMesh: (!evaluatedPrintPrep.brimRenderMesh.isEmpty && toolMode != .testModelo) ? evaluatedPrintPrep.brimRenderMesh : nil,
            printPrepSupportMesh: (!evaluatedPrintPrep.supportRenderMesh.isEmpty && toolMode != .testModelo) ? evaluatedPrintPrep.supportRenderMesh : nil,
            isPrintPrepMode: toolMode == .printPrep
        )

        let lower = view.lowercased()
        var renderCam = camera
        if lower != "current" {
            var box = BoundingBox3D.zero
            for p in evaluatedParts {
                box = box.union(p.boundingBox)
            }
            if box.isEmpty {
                renderCam.target = SIMD3<Double>(0, 0, 8)
                renderCam.distance = max(165.0, max(document.printBed.width, document.printBed.depth) * 1.1)
            } else {
                renderCam.target = box.center
                let radius = max(16.0, simd_length(box.size) * 0.5)
                renderCam.distance = min(max(radius * 2.65, 55.0), 2600.0)
            }

            switch lower {
            case "iso", "3d":
                renderCam.azimuth = -0.68
                renderCam.elevation = 0.56
            case "iso_back", "isoback", "back_iso":
                renderCam.azimuth = .pi - 0.68
                renderCam.elevation = 0.56
            case "top":
                renderCam.azimuth = 0.0
                renderCam.elevation = 1.52
            case "bottom":
                renderCam.azimuth = 0.0
                renderCam.elevation = -1.48
            case "front":
                renderCam.azimuth = 0.0
                renderCam.elevation = 0.02
            case "back":
                renderCam.azimuth = .pi
                renderCam.elevation = 0.02
            case "left":
                renderCam.azimuth = -.pi * 0.5
                renderCam.elevation = 0.02
            case "right":
                renderCam.azimuth = .pi * 0.5
                renderCam.elevation = 0.02
            default:
                renderCam.azimuth = -0.68
                renderCam.elevation = 0.56
            }
        }

        guard let pngData = renderHandler(width, height, renderCam, snap) else {
            throw NSError(domain: "ezy3D.MCP", code: 500, userInfo: [NSLocalizedDescriptionKey: "Failed to render offscreen Metal PNG."])
        }

        var writtenPath: String? = nil
        if let sp = savePath, !sp.isEmpty {
            let url = URL(fileURLWithPath: sp)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try pngData.write(to: url, options: .atomic)
            writtenPath = url.path
        }

        return MCPRenderResult(
            pngData: pngData,
            width: width,
            height: height,
            view: lower,
            savedPath: writtenPath,
            partCount: evaluatedParts.count
        )
    }

    public func mcpGetSketchPackage(
        sketchName: String?,
        view: String,
        includeImages: Bool,
        width: Int,
        height: Int
    ) -> SketchExportPackage {
        SketchMeRenderer.buildExportPackage(
            document: document.sketchStudio,
            sketchNameFilter: sketchName,
            viewMode: view,
            includeImages: includeImages,
            width: width,
            height: height
        )
    }

    public func mcpRecordActivity(method: String, summary: String, isError: Bool) {
        mcpRequestCount += 1
        mcpRecentActivity.insert(MCPActivityEntry(method: method, summary: summary, isError: isError), at: 0)
        if mcpRecentActivity.count > 20 {
            mcpRecentActivity.removeLast(mcpRecentActivity.count - 20)
        }
    }

    // MARK: - v2.0 Sketch Me (2D Free Sketch & 2.5D Beta Multi-Sketch Studio, AI & MCP Handoff)

    public func toggleSketchMe() {
        isQuickToolRingVisible = false
        showStarterPrompt = false
        if isSketchMeOpen {
            isSketchMeOpen = false
            showSketchMeModeChooser = false
        } else if showSketchMeModeChooser {
            showSketchMeModeChooser = false
        } else {
            showSketchMeModeChooser = true
        }
    }

    public func openSketchMe() {
        isQuickToolRingVisible = false
        showStarterPrompt = false
        showSketchMeModeChooser = true
    }

    public func openSketchMe(mode: SketchStudioMode) {
        isQuickToolRingVisible = false
        showStarterPrompt = false
        showSketchMeModeChooser = false
        document.sketchStudio.studioMode = mode
        isSketchMeOpen = true
    }

    public func switchSketchStudioMode(to mode: SketchStudioMode) {
        guard document.sketchStudio.studioMode != mode else { return }
        document.sketchStudio.studioMode = mode
    }

    public func closeSketchMe() {
        isSketchMeOpen = false
        showSketchMeModeChooser = false
    }

    public func updateSketchStudio(recordUndo: Bool = true, _ mutate: (inout SketchDocument) -> Void) {
        if recordUndo {
            sketchUndoStack.record(document.sketchStudio)
        }
        mutate(&document.sketchStudio)
        hasUnsavedChanges = true
    }

    /// Runs the offline 2.5D In-Engine Compiler to build every visible Sketch into watertight 3D `PartNode`s
    /// (executing Screw → Hole fits, Gear ↔ Gear meshes, Hinges, Slides, and 2-View Silhouette Carving!).
    public func buildSketchMeTo3D(closeAfterBuild: Bool = true) {
        let sketchDoc = document.sketchStudio
        let report = SketchMeBuilder.build(document: sketchDoc, evaluator: evaluator)
        guard !report.generatedParts.isEmpty else {
            let msg = report.warnings.first ?? "Draw at least one Solid, Gear, or Screw shape first!"
            showToast(msg, isError: true)
            return
        }

        recordUndo()
        showStarterPrompt = false
        let bedOffset = activeBedCenterXY
        var newIDs: [UUID] = []
        for var part in report.generatedParts {
            part.transform.position.x += bedOffset.x
            part.transform.position.y += bedOffset.y
            document.parts.append(part)
            newIDs.append(part.id)
        }
        selectedPartIDs = Set(newIDs)
        selectionOrder = newIDs
        recomputeGeometry()
        frameCameraOnSelection()

        if closeAfterBuild {
            isSketchMeOpen = false
        }

        let partWord = report.generatedParts.count == 1 ? "part" : "parts"
        if !report.appliedConnections.isEmpty {
            showToast("Built \(report.generatedParts.count) \(partWord) + \(report.appliedConnections.count) smart connection\(report.appliedConnections.count == 1 ? "" : "s") ✓")
        } else if let warn = report.warnings.first {
            showToast("Built \(report.generatedParts.count) \(partWord) (\(warn))")
        } else {
            showToast("Built \(report.generatedParts.count) 3D \(partWord) from Sketch Me ✓")
        }
    }

    /// Saves the active Sketch Me drawings (2D Free Sketch OR 2.5D Beta) live in ezy3D for MCP (`get_sketch` tool)
    /// and copies a handy prompt to the clipboard if desired.
    public func saveSketchMeForMCP(copyPromptToClipboard: Bool = false) {
        document.sketchStudio.savedForMCPAt = Date()
        hasUnsavedChanges = true
        let is2D = document.sketchStudio.studioMode == .free2D

        if copyPromptToClipboard {
            let pb = NSPasteboard.general
            pb.clearContents()
            let prompt = is2D
                ? "Read my 2D Sketch Me drawings from ezy3D using get_sketch and build it in 3D."
                : "Read my Sketch Me blueprint from ezy3D using get_sketch and build it in 3D."
            pb.setString(prompt, forType: .string)
            showToast("Saved for MCP ✓ · Prompt copied — paste into Antigravity / Cursor / Claude!")
        } else if is2D {
            let sideCount = document.sketchStudio.free2D.drawnSides.count
            let noteCount = document.sketchStudio.free2D.totalNoteCount
            let imgCount = document.sketchStudio.free2D.totalImageCount
            showToast("Saved 2D Sketch for MCP ✓ (\(sideCount) side\(sideCount == 1 ? "" : "s"), \(noteCount) note\(noteCount == 1 ? "" : "s"), \(imgCount) img)")
        } else {
            let sCount = document.sketchStudio.sketches.count
            let cCount = document.sketchStudio.connections.count
            let iCount = document.sketchStudio.totalReferenceImageCount
            showToast("Saved for MCP ✓ (\(sCount) sketch\(sCount == 1 ? "" : "es"), \(cCount) link\(cCount == 1 ? "" : "s"), \(iCount) img)")
        }
    }

    /// Sends the rendered Sketch Me sheets (2D multi-side storyboard + drawn side sheets OR 2.5D multi-view sheets)
    /// plus the structured JSON directly to ezy3D AI (Gemini / OpenAI / Claude multimodal Vision API!).
    public func sendSketchMeToAI(extraInstructions: String = "") {
        guard !aiIsGenerating else {
            showToast("ezy3D AI is already generating a response…", isError: true)
            return
        }
        if !aiSettings.isConfigured {
            showAISettings = true
            showToast("Add your \(aiSettings.provider.displayName) API key first, or click Save for MCP!", isError: true)
            return
        }

        let is2D = document.sketchStudio.studioMode == .free2D
        let pkg = SketchMeRenderer.buildExportPackage(
            document: document.sketchStudio,
            viewMode: "all",
            includeImages: true,
            width: 960,
            height: 640
        )

        let attachments: [AIImageAttachment] = pkg.sheets.prefix(7).map {
            AIImageAttachment(label: $0.title, mimeType: "image/png", data: $0.pngData)
        }

        let fullPrompt: String
        let visibleSummary: String

        if is2D {
            let pad = document.sketchStudio.free2D
            let ideaPart = [
                pad.overallIdea.trimmingCharacters(in: .whitespacesAndNewlines),
                extraInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
            ].filter { !$0.isEmpty }.joined(separator: "\n")

            fullPrompt = """
            Build the 3D printable model(s) from my 2D Free Sketch side drawings attached as images + structured notes JSON below.
            Each attached sheet is a side view (Top, Front, Right, Left, Back, or Bottom) I sketched freely.
            COLOR KEY: Blue = Solid body, Red = Hole / Cutout, Orange = Screw Hole, Yellow = Screw / Gear, Green = Hinge / Joint, Purple = Connect / Fit Arrow, White = General Outline.
            SIZING INSTRUCTION: \(pad.sizePolicy.guidanceText)
            Carefully read every color-coded shape, written note, dimension tag, arrow, and outline across all drawn sides and combine them into clean, watertight, 3D-printable geometry on the print bed.

            \(ideaPart.isEmpty ? "" : "USER IDEA:\n\(ideaPart)\n\n")2D SKETCH NOTES & SIDES JSON:
            \(pkg.blueprintJSON)
            """
            visibleSummary = "2D Sketch Me → ezy3D AI (\(pad.drawnSides.count) side\(pad.drawnSides.count == 1 ? "" : "s"), \(pad.totalNoteCount) note\(pad.totalNoteCount == 1 ? "" : "s"), \(attachments.count) sheet\(attachments.count == 1 ? "" : "s"))"
        } else {
            let notePart = [
                document.sketchStudio.globalPrompt.trimmingCharacters(in: .whitespacesAndNewlines),
                extraInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
            ].filter { !$0.isEmpty }.joined(separator: "\n")

            fullPrompt = """
            Build the 3D model(s) from my Sketch Me 2.5D multi-sketch blueprint attached as images + exact millimeter JSON below.
            Respect every sketch layer as its own color-coded part, follow all traced reference images & proportions, and honor EVERY purple arrow connection (screw→screwHole fits, gear↔gear meshes, hinges, slides, and custom notes).

            \(notePart.isEmpty ? "" : "USER DESIGN GOAL:\n\(notePart)\n\n")SKETCH ME 2.5D MILLIMETER BLUEPRINT JSON:
            \(pkg.blueprintJSON)
            """
            visibleSummary = "Sketch Me → ezy3D AI (\(document.sketchStudio.sketches.count) sketch\(document.sketchStudio.sketches.count == 1 ? "" : "es"), \(attachments.count) image\(attachments.count == 1 ? "" : "s"), \(document.sketchStudio.connections.count) connection\(document.sketchStudio.connections.count == 1 ? "" : "s"))"
        }

        isSketchMeOpen = false
        showStarterPrompt = false
        showAIAssistant = true

        let historySnapshot = aiMessages
        aiMessages.append(AIChatMessage(role: .user, text: visibleSummary))
        aiIsGenerating = true

        let sceneJSON = AICADPromptBuilder.serializeScene(
            document: document,
            evaluatedParts: evaluatedParts,
            selectedPartIDs: selectedPartIDs,
            selectedHoleID: selectedHoleID,
            printability: printabilityReport
        )
        let activeSettings = aiSettings

        aiActiveTask = Task { [weak self] in
            do {
                let response = try await AICADService.generateCADPlan(
                    prompt: fullPrompt,
                    sceneJSON: sceneJSON,
                    history: historySnapshot,
                    settings: activeSettings,
                    images: attachments
                )
                guard let self, !Task.isCancelled else { return }
                self.applyAICADResponse(response)
                self.aiIsGenerating = false
                self.aiActiveTask = nil
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.aiIsGenerating = false
                self.aiActiveTask = nil
                self.aiMessages.append(AIChatMessage(
                    role: .error,
                    text: error.localizedDescription
                ))
            }
        }
    }

    /// Opens a native macOS image picker and imports the chosen photo (PNG/JPG/HEIC/WebP) onto `plane` of `sketchID`.
    public func importReferenceImageForSketch(plane: SketchViewPlane, sketchID: UUID) {
        let panel = NSOpenPanel()
        panel.title = "Import Reference Image for \(plane.displayName) View"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else {
            return
        }
        attachReferenceImageData(data, fileName: url.lastPathComponent, plane: plane, sketchID: sketchID, isSnapshotFrom3D: false)
    }

    /// Pastes an image from the macOS clipboard (`⌘V`) directly onto `plane` of `sketchID`.
    public func pasteReferenceImageForSketch(plane: SketchViewPlane, sketchID: UUID) -> Bool {
        let pb = NSPasteboard.general
        if let png = pb.data(forType: .png) {
            return attachReferenceImageData(png, fileName: "Clipboard Image.png", plane: plane, sketchID: sketchID, isSnapshotFrom3D: false)
        }
        if let tiff = pb.data(forType: .tiff) {
            return attachReferenceImageData(tiff, fileName: "Clipboard Image.png", plane: plane, sketchID: sketchID, isSnapshotFrom3D: false)
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL],
           let first = urls.first,
           let data = try? Data(contentsOf: first) {
            return attachReferenceImageData(data, fileName: first.lastPathComponent, plane: plane, sketchID: sketchID, isSnapshotFrom3D: false)
        }
        showToast("No image found in clipboard", isError: true)
        return false
    }

    // MARK: - 2D Free Sketch Reference Photo & 3D Snapshot Helpers

    public func importReferenceImageForFree2D(plane: SketchViewPlane) {
        let panel = NSOpenPanel()
        panel.title = "Import Reference Photo for \(plane.displayName) Side"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else {
            return
        }
        attachReferenceImageDataForFree2D(data, fileName: url.lastPathComponent, plane: plane, isSnapshotFrom3D: false)
    }

    @discardableResult
    public func pasteReferenceImageForFree2D(plane: SketchViewPlane) -> Bool {
        let pb = NSPasteboard.general
        if let png = pb.data(forType: .png) {
            return attachReferenceImageDataForFree2D(png, fileName: "Clipboard Image.png", plane: plane, isSnapshotFrom3D: false)
        }
        if let tiff = pb.data(forType: .tiff) {
            return attachReferenceImageDataForFree2D(tiff, fileName: "Clipboard Image.png", plane: plane, isSnapshotFrom3D: false)
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL],
           let first = urls.first,
           let data = try? Data(contentsOf: first) {
            return attachReferenceImageDataForFree2D(data, fileName: first.lastPathComponent, plane: plane, isSnapshotFrom3D: false)
        }
        showToast("No image found in clipboard", isError: true)
        return false
    }

    public func capture3DSnapshotForFree2D(plane: SketchViewPlane) {
        guard !evaluatedParts.isEmpty else {
            showToast("Place a 3D model on the bed first to snapshot it", isError: true)
            return
        }
        do {
            let rendered = try mcpRenderScreenshot(view: plane.rawValue, width: 960, height: 640, showOverhangs: false, savePath: nil)
            attachReferenceImageDataForFree2D(rendered.pngData, fileName: "3D \(plane.displayName) View.png", plane: plane, isSnapshotFrom3D: true)
        } catch {
            showToast("Could not snapshot 3D view: \(error.localizedDescription)", isError: true)
        }
    }

    @discardableResult
    public func attachReferenceImageDataForFree2D(
        _ data: Data,
        fileName: String,
        plane: SketchViewPlane,
        isSnapshotFrom3D: Bool = false
    ) -> Bool {
        guard let ref = SketchImageCodec.makeReferenceImage(
            from: data,
            fileName: fileName,
            targetWidthMM: 100.0,
            maxEdgePx: 1200,
            isSnapshotFrom3D: isSnapshotFrom3D
        ) else {
            showToast("Could not decode image file", isError: true)
            return false
        }
        updateSketchStudio { doc in
            doc.free2D.mutateSheet(for: plane) { $0.referenceImage = ref }
        }
        showToast("Added photo to \(plane.displayName) side ✓")
        return true
    }

    /// Captures the live 3D ezy3D Metal viewport from `plane`'s orthographic angle and attaches it directly
    /// as a traceable reference background so the user can sketch edits & red arrows right over their live 3D model!
    public func capture3DSnapshotForSketch(plane: SketchViewPlane, sketchID: UUID) {
        guard !evaluatedParts.isEmpty else {
            showToast("Place a 3D model on the bed first to snapshot it", isError: true)
            return
        }
        do {
            let rendered = try mcpRenderScreenshot(view: plane.rawValue, width: 960, height: 640, showOverhangs: false, savePath: nil)
            // Auto-size image roughly to the live 3D model's bounding width on this view
            var box = BoundingBox3D.zero
            for p in evaluatedParts { box = box.union(p.boundingBox) }
            let approxW: Double = {
                switch plane {
                case .top, .bottom, .front, .back: return max(50.0, box.size.x * 1.45)
                case .right, .left:                return max(50.0, box.size.y * 1.45)
                }
            }()
            if let ref = SketchImageCodec.makeReferenceImage(
                from: rendered.pngData,
                fileName: "3D \(plane.displayName) Snapshot.png",
                targetWidthMM: approxW,
                maxEdgePx: 1200,
                isSnapshotFrom3D: true
            ) {
                var calibrated = ref
                if plane.isSideElevation {
                    calibrated.centerMM = SIMD2(0, max(0, box.center.z))
                }
                updateSketchStudio { doc in
                    if let idx = doc.sketches.firstIndex(where: { $0.id == sketchID }) {
                        doc.sketches[idx].setReferenceImage(calibrated, for: plane)
                    }
                }
                showToast("Captured live 3D \(plane.displayName) view into Sketch Me ✓")
            }
        } catch {
            showToast("Could not snapshot 3D view: \(error.localizedDescription)", isError: true)
        }
    }

    @discardableResult
    public func attachReferenceImageData(
        _ data: Data,
        fileName: String,
        plane: SketchViewPlane,
        sketchID: UUID,
        isSnapshotFrom3D: Bool = false
    ) -> Bool {
        guard let ref = SketchImageCodec.makeReferenceImage(
            from: data,
            fileName: fileName,
            targetWidthMM: 90.0,
            maxEdgePx: 1400,
            isSnapshotFrom3D: isSnapshotFrom3D
        ) else {
            showToast("Unsupported image file: \(fileName)", isError: true)
            return false
        }
        var placed = ref
        if plane.isSideElevation {
            placed.centerMM = SIMD2(0, placed.heightMM * 0.5)
        }
        updateSketchStudio { doc in
            if let idx = doc.sketches.firstIndex(where: { $0.id == sketchID }) {
                doc.sketches[idx].setReferenceImage(placed, for: plane)
            }
        }
        showToast("Imported \"\(fileName)\" onto \(plane.displayName) view ✓")
        return true
    }
}

public enum ExportFormat: String, CaseIterable, Identifiable {
    case threeMF
    case stl

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .threeMF: return "3mf"
        case .stl: return "stl"
        }
    }

    public var label: String {
        switch self {
        case .threeMF: return "3MF (Recommended)"
        case .stl: return "Binary STL"
        }
    }

    public var utType: UTType {
        UTType(filenameExtension: fileExtension) ?? .data
    }
}
