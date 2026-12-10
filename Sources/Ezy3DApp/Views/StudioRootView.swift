import Ezy3DCore
import SwiftUI

enum StudioToolCategory: String, CaseIterable, Identifiable {
    case transform
    case holes
    case sculpt
    case joints

    var id: String { rawValue }

    var title: String {
        switch self {
        case .transform: return "Transform"
        case .holes:     return "Holes"
        case .sculpt:    return "Sculpt"
        case .joints:    return "Joints"
        }
    }

    var icon: String {
        switch self {
        case .transform: return "rotate.3d"
        case .holes:     return "circle.dashed"
        case .sculpt:    return "waveform.path"
        case .joints:    return "rectangle.split.2x1"
        }
    }

    var accent: Color {
        switch self {
        case .transform: return .blue
        case .holes:     return .orange
        case .sculpt:    return .purple
        case .joints:    return .indigo
        }
    }

    static func category(for mode: ToolMode) -> StudioToolCategory? {
        switch mode {
        case .rotate, .orientFace, .measure:
            return .transform
        case .hole, .fitHole, .honeycomb:
            return .holes
        case .morpho, .sweetTeeth, .text, .cut:
            return .sculpt
        case .hinge, .slide, .stick:
            return .joints
        case .select, .assemblo, .testModelo, .printPrep:
            return nil
        }
    }
}

struct StudioRootView: View {
    @ObservedObject var viewModel: StudioViewModel
    @State private var showAddShapePopover = false
    @State private var openToolCategory: StudioToolCategory? = nil

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                // Main 3-pane studio workspace
                HStack(spacing: 0) {
                if viewModel.showPartsTree {
                    PartsTreeSidebar(viewModel: viewModel)
                    Divider()
                }

                // Center Metal 3D Viewport + Overlays (exact shared bounds — zero safe-area offset!)
                ZStack {
                    ViewportContainerView(viewModel: viewModel)

                    DimensionOverlaysView(viewModel: viewModel)

                    if viewModel.document.bedCount > 1 {
                        multiBedLabelsOverlay
                    }

                    // Floating Toast Banner & Live Print Check HUD (keeps ViewCube top-right completely clear!)
                    VStack(spacing: 8) {
                        if let toast = viewModel.toast {
                            HStack(spacing: 6) {
                                Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                    .foregroundStyle(toast.isError ? .red : .green)
                                Text(toast.text)
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(.regularMaterial, in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.14), radius: 10, y: 3)
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }

                        if viewModel.showOverhangHeatmap {
                            printCheckHUD
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }

                        if viewModel.showSectionView {
                            sectionViewHUD
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        Spacer()
                    }
                    .padding(.top, 12)

                    // Left Vertical Secondary Tool Rail (or sleek Print Prep Card + Smart AI Advisor Card!)
                    if viewModel.toolMode == .printPrep {
                        VStack {
                            HStack(alignment: .top, spacing: 10) {
                                leftPrintPrepPanel
                                if let plan = viewModel.smartSupportPlan {
                                    smartSupportAdvisorCard(plan: plan)
                                        .transition(.move(edge: .leading).combined(with: .opacity))
                                }
                                Spacer()
                            }
                            .padding(.leading, 12)
                            .padding(.top, 12)
                            Spacer()
                        }
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    } else if let activeCategory = openToolCategory {
                        VStack {
                            HStack {
                                leftSecondaryToolRail(for: activeCategory)
                                    .padding(.leading, 12)
                                    .padding(.top, 12)
                                Spacer()
                            }
                            Spacer()
                        }
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    }

                    // Floating Bottom Action Bar (Hole Tool controls or Merge/Subtract bar)
                    VStack {
                        Spacer()
                        BottomFloatingActionBar(viewModel: viewModel)
                            .padding(.bottom, 16)
                    }

                    // Floating BYOK AI CAD Assistant Panel (bottom-left of viewport — never covers ViewCube!)
                    if viewModel.showAIAssistant {
                        VStack {
                            Spacer()
                            HStack {
                                AIAssistantPanel(viewModel: viewModel)
                                    .padding(.leading, 14)
                                    .padding(.bottom, 14)
                                Spacer()
                            }
                        }
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    }

                    // First-Launch Starter Shape Prompt
                    if viewModel.showStarterPrompt {
                        StarterShapeSheet(viewModel: viewModel)
                    }

                    // Double-Tap ⌘ ⌘ Quick Tool Ring (Radial Apple Frosted-Glass Launcher around Mouse or Screen Center)
                    if viewModel.isQuickToolRingVisible {
                        QuickToolRingOverlay(viewModel: viewModel)
                            .zIndex(50)
                            .transition(.opacity)
                    }
                }
                .animation(.spring(response: 0.22, dampingFraction: 0.80), value: viewModel.isQuickToolRingVisible)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if viewModel.showInspector {
                    Divider()
                    InspectorSidebar(viewModel: viewModel)
                }
            }

            Divider()

            // Minimal Bottom Status Bar
            statusBar
            }

            if viewModel.showSketchMeModeChooser && !viewModel.isSketchMeOpen {
                SketchMeModeChooserOverlay(viewModel: viewModel)
                    .zIndex(78)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if viewModel.isSketchMeOpen {
                SketchMeStudioView(viewModel: viewModel)
                    .zIndex(80)
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: viewModel.isSketchMeOpen)
        .animation(.spring(response: 0.22, dampingFraction: 0.88), value: viewModel.showSketchMeModeChooser)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.showPartsTree.toggle()
                    }
                } label: {
                    Label("Parts Tree", systemImage: "sidebar.left")
                }
                .help("Toggle Parts & Holes Sidebar")

                Button {
                    showAddShapePopover.toggle()
                } label: {
                    Label("Add Shape", systemImage: "plus.square.fill")
                }
                .popover(isPresented: $showAddShapePopover, arrowEdge: .bottom) {
                    addShapePopover
                }
                .help("Spawn a new 3D shape")
            }

            ToolbarItem(placement: .principal) {
                unifiedToolbarTools
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    viewModel.undo()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .disabled(!viewModel.canUndo)
                .help("Undo (⌘Z)")

                Button {
                    viewModel.redo()
                } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                }
                .disabled(!viewModel.canRedo)
                .help("Redo (⇧⌘Z)")

                Button {
                    viewModel.saveProject()
                } label: {
                    Label("Save Project", systemImage: "square.and.arrow.down")
                }
                .help("Save .ezy3d Project (⌘S)")

                Menu {
                    Button {
                        viewModel.exportModel(format: .threeMF)
                    } label: {
                        Label("Export .3MF (Recommended)", systemImage: "cube.box")
                    }
                    Button {
                        viewModel.exportModel(format: .stl)
                    } label: {
                        Label("Export Binary .STL", systemImage: "square.and.arrow.up")
                    }
                    if viewModel.document.bedCount > 1 {
                        Divider()
                        Section("Export Single Bed (Centered at 0, 0)") {
                            ForEach(0..<viewModel.document.bedCount, id: \.self) { idx in
                                let count = viewModel.partsOnBed(idx).count
                                Menu("Bed \(idx + 1) (\(count) part\(count == 1 ? "" : "s"))") {
                                    Button {
                                        viewModel.exportBed(idx, format: .threeMF)
                                    } label: {
                                        Label("Export Bed \(idx + 1) as .3MF", systemImage: "cube.box")
                                    }
                                    Button {
                                        viewModel.exportBed(idx, format: .stl)
                                    } label: {
                                        Label("Export Bed \(idx + 1) as .STL", systemImage: "square.and.arrow.up")
                                    }
                                }
                                .disabled(count == 0)
                            }
                        }
                    }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .disabled(viewModel.evaluatedParts.isEmpty)
                .help("Export watertight STL or 3MF for 3D printing")

                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        viewModel.toggleAIAssistant()
                    }
                } label: {
                    Label("AI Assistant", systemImage: "sparkles")
                        .foregroundStyle(viewModel.showAIAssistant ? Color.purple : Color.primary)
                }
                .help("Open ezy3D AI Assistant (⌘J) — connect your API key to build or modify models")

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.showInspector.toggle()
                    }
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .help("Toggle Properties Inspector")
            }
        }
        .sheet(isPresented: $viewModel.showAISettings) {
            AISettingsSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isShowingAddBedSheet) {
            AddPrintBedSheet(viewModel: viewModel)
        }
        .sheet(item: $viewModel.quickEditTextTarget) { target in
            QuickEditTextSheet(viewModel: viewModel, target: target)
        }
        .onChange(of: viewModel.toolMode) { _, newMode in
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                if let mapped = StudioToolCategory.category(for: newMode) {
                    openToolCategory = mapped
                } else if newMode == .assemblo || newMode == .testModelo || newMode == .printPrep {
                    openToolCategory = nil
                }
            }
        }
        .navigationTitle("\(viewModel.document.name)\(viewModel.hasUnsavedChanges ? " •" : "")")
        .navigationSubtitle(
            viewModel.document.bedCount > 1
                ? "ezy3D v\(MCPProtocolRouter.serverVersion) · \(Int(viewModel.document.printBed.width)) × \(Int(viewModel.document.printBed.depth)) mm × \(viewModel.document.bedCount) beds"
                : "ezy3D v\(MCPProtocolRouter.serverVersion) · \(Int(viewModel.document.printBed.width)) × \(Int(viewModel.document.printBed.depth)) mm"
        )
    }

    private var sectionViewHUD: some View {
        let bounds = viewModel.sectionBoundsMM
        let lo = bounds.min
        let hi = max(lo + 0.5, bounds.max)
        return HStack(spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "square.split.1x2")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.cyan)
                Text("Section X-Ray")
                    .font(.system(size: 11.5, weight: .semibold))
            }

            Divider().frame(height: 14)

            HStack(spacing: 3) {
                ForEach(SectionAxis.allCases) { axis in
                    let active = viewModel.sectionAxis == axis
                    Button(axis.label) {
                        viewModel.setSectionAxis(axis)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .frame(width: 22, height: 20)
                    .background(
                        active ? Color.cyan.opacity(0.24) : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
                    .foregroundStyle(active ? Color.cyan : Color.primary)
                }
            }

            Slider(
                value: Binding(
                    get: { min(max(viewModel.sectionOffsetMM, lo), hi) },
                    set: { viewModel.sectionOffsetMM = $0 }
                ),
                in: lo...hi
            )
            .frame(width: 148)
            .controlSize(.small)

            Text(String(format: "%@ = %.1f mm", viewModel.sectionAxis.label, viewModel.sectionOffsetMM))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(minWidth: 74, alignment: .trailing)

            Button {
                viewModel.flipSectionDirection()
            } label: {
                Text("Flip")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Flip which half of the model is hidden")

            Button("Done") {
                viewModel.toggleSectionView()
            }
            .buttonStyle(.borderedProminent)
            .tint(.cyan)
            .controlSize(.mini)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .fixedSize(horizontal: true, vertical: true)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule().strokeBorder(Color.cyan.opacity(0.38), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 10, y: 3)
    }

    private var printCheckHUD: some View {
        let report = viewModel.printabilityReport
        let accent: Color = report.needsSupports ? .red : .green

        return HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: report.needsSupports ? "exclamationmark.triangle.fill" : "checkmark.shield.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                if report.needsSupports {
                    Text(String(format: "%.1f%% Overhangs", report.overhangPercent))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.red)
                } else {
                    Text("Support-Free ✓")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.green)
                }
            }

            Divider().frame(height: 14)

            HStack(spacing: 3) {
                Text("Limit:")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                ForEach([45.0, 50.0, 55.0], id: \.self) { deg in
                    let active = abs(viewModel.overhangThresholdDeg - deg) < 0.5
                    Button("\(Int(deg))°") {
                        viewModel.setOverhangThreshold(deg)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(
                        active ? accent.opacity(0.20) : Color.primary.opacity(0.06),
                        in: Capsule()
                    )
                    .foregroundStyle(active ? accent : Color.primary)
                }
            }

            Divider().frame(height: 14)

            Text(String(format: "~%.1f g PLA (%.1f cm³)", report.estimatedPLAGrams, report.totalVolumeCM3))
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            if report.floatingPartCount > 0 {
                Button {
                    viewModel.dropSelectedToBed()
                } label: {
                    Text("\(report.floatingPartCount) Floating")
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.orange.opacity(0.20), in: Capsule())
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .help("Some parts are floating above Z = 0 — select and drop flat to bed")
            }

            if !report.fitsOnBed {
                Text("Exceeds Bed")
                    .font(.system(size: 10.5, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.red.opacity(0.20), in: Capsule())
                    .foregroundStyle(.red)
            }

            if report.needsSupports {
                Button {
                    viewModel.toggleOrientFaceMode()
                } label: {
                    Label("Lay Flat", systemImage: "arrow.down.to.line")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Click any flat side of your model to re-orient it onto the print bed (Space)")
            }

            HStack(spacing: 6) {
                Circle().fill(.red).frame(width: 7, height: 7).help("Red stripes: Overhangs needing supports")
                Circle().fill(.orange).frame(width: 7, height: 7).help("Amber: Borderline angle")
                Circle().fill(.green).frame(width: 7, height: 7).help("Green: Flat bed contact (Z = 0)")
            }

            Button {
                viewModel.toggleOverhangHeatmap()
            } label: {
                Text("Done")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .fixedSize(horizontal: true, vertical: true)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule().strokeBorder(accent.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 10, y: 3)
    }

    /// Ultra-clean 7-pill top category bar: clicking Transform, Holes, Sculpt, or Joints reveals its tools in the Left Vertical Tool Rail!
    private var unifiedToolbarTools: some View {
        HStack(spacing: 3) {
            modePillButton(
                title: "Select",
                icon: "cursorarrow",
                active: viewModel.toolMode == .select && openToolCategory == nil,
                accent: .accentColor,
                helpText: "Select & Move Shapes (Esc)"
            ) {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    openToolCategory = nil
                }
                viewModel.exitToSelectMode()
            }

            ForEach(StudioToolCategory.allCases) { cat in
                let activeToolInCat = (StudioToolCategory.category(for: viewModel.toolMode) == cat)
                    || (cat == .holes && viewModel.isSelectionScrewified && openToolCategory == .holes)
                let isHighlighted = (openToolCategory == cat) || activeToolInCat
                let badge = activeCategoryDisplay(for: cat)

                modePillButton(
                    title: badge.title,
                    icon: badge.icon,
                    active: isHighlighted,
                    accent: badge.accent,
                    helpText: "Show \(cat.title) tools in the left toolbar"
                ) {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        if openToolCategory == cat && !activeToolInCat {
                            openToolCategory = nil
                        } else {
                            openToolCategory = cat
                        }
                    }
                }
            }

            toolbarHairlineDivider

            let sketchReady = viewModel.document.sketchStudio.savedForMCPAt != nil
            modePillButton(
                title: sketchReady && !viewModel.isSketchMeOpen ? "Sketch •" : "Sketch Me",
                icon: "pencil.and.outline",
                active: viewModel.isSketchMeOpen || viewModel.showSketchMeModeChooser,
                accent: .pink,
                helpText: "Sketch Me (⇧⌘K) — Choose 2D Free Sketch (draw each side for AI/MCP) or 2.5D Beta CAD Studio"
            ) {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    openToolCategory = nil
                    viewModel.toggleSketchMe()
                }
            }

            modePillButton(
                title: "Assemblo",
                icon: "link.circle.fill",
                active: viewModel.toolMode == .assemblo,
                accent: .teal,
                disabled: viewModel.evaluatedParts.isEmpty,
                helpText: "Assemblo (A) — 2-click magnetic smart assembly, pins/magnets & Print-Bed toggle"
            ) {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    openToolCategory = nil
                }
                viewModel.toggleAssembloMode()
            }

            modePillButton(
                title: "Test",
                icon: "play.circle.fill",
                active: viewModel.toolMode == .testModelo,
                accent: .green,
                disabled: viewModel.evaluatedParts.isEmpty,
                helpText: "Test-Modelo (V) — interactive motion & 3D collision studio"
            ) {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    openToolCategory = nil
                }
                viewModel.toggleTestModelo()
            }

            let prepActive = viewModel.toolMode == .printPrep
            let prepArmed = viewModel.printPrep.isAnyEnabled
            modePillButton(
                title: prepArmed && !prepActive ? "Print •" : "Print",
                icon: "printer.fill",
                active: prepActive,
                accent: .cyan,
                disabled: viewModel.evaluatedParts.isEmpty,
                helpText: "Print Prep (P) — add 3D-printable Brim / Mouse Ears & Breakaway Supports before exporting to Creality Slicer!"
            ) {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    openToolCategory = nil
                }
                viewModel.togglePrintPrepMode()
            }
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 2)
    }

    private func activeCategoryDisplay(for category: StudioToolCategory) -> (title: String, icon: String, accent: Color) {
        switch category {
        case .transform:
            switch viewModel.toolMode {
            case .rotate:     return ("Rotate", "rotate.3d", .blue)
            case .orientFace: return ("Lay Flat", "arrow.down.to.line", .cyan)
            case .measure:    return ("Measure", "ruler", .orange)
            default:          return (category.title, category.icon, category.accent)
            }
        case .holes:
            switch viewModel.toolMode {
            case .hole:      return ("Hole", "circle.dashed", .orange)
            case .fitHole:   return ("Fit Hole", "arrow.down.to.line.circle", .purple)
            case .honeycomb: return ("Honeycomb", "circle.hexagongrid", .orange)
            default:         return (category.title, category.icon, category.accent)
            }
        case .sculpt:
            switch viewModel.toolMode {
            case .morpho:     return ("Morpho", "waveform.path", .purple)
            case .sweetTeeth: return ("Sweet Teeth", "comb.fill", .pink)
            case .text:       return ("Text", "textformat", .cyan)
            case .cut:        return ("Cut", "scissors", .red)
            default:          return (category.title, category.icon, category.accent)
            }
        case .joints:
            switch viewModel.toolMode {
            case .hinge: return ("Hinge", "rectangle.split.2x1", .indigo)
            case .slide: return ("Slide", "puzzlepiece.extension", .mint)
            case .stick: return ("Stick", "arrow.right.and.line.vertical.and.arrow.left", .green)
            default:     return (category.title, category.icon, category.accent)
            }
        }
    }

    /// Sleek Apple-style floating Left Print Prep Card — 1-click Brim / Mouse Ears + Breakaway Supports + Direct Slicer Export!
    private var leftPrintPrepPanel: some View {
        let brim = viewModel.printPrep.brim
        let sup = viewModel.printPrep.supports
        let evalPrep = viewModel.evaluatedPrintPrep

        return VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 6) {
                Image(systemName: "printer.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.cyan)
                Text("PRINT PREP")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .tracking(0.5)
                Spacer()
                Button {
                    viewModel.exitToSelectMode()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Close Print Prep (Esc)")
            }

            // 1-Click Smart AI Supports Strategist Button (Local 6-Orientation + Bridge-Skip + BYOK AI API!)
            Button {
                viewModel.runSmartSupportsAnalysis()
            } label: {
                HStack(spacing: 6) {
                    if viewModel.isAnalyzingSmartSupports {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11, weight: .bold))
                    }
                    Text(viewModel.isAnalyzingSmartSupports ? "Analyzing Supports…" : "Smart Supports")
                        .font(.system(size: 11, weight: .semibold))
                    Spacer()
                    Text(viewModel.aiSettings.isConfigured ? viewModel.aiSettings.provider.displayName : "Auto")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(0.22), in: Capsule())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    LinearGradient(
                        colors: [Color.purple, Color.indigo],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isAnalyzingSmartSupports)
            .help("Analyze all 6 print orientations, skip self-bridging holes/ledges, and cut wasted supports using AI + local geometry!")

            // PER-OBJECT SELECTOR (Pick exactly which parts get Brim and/or Supports!)
            if !viewModel.document.parts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("OBJECTS")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .tracking(0.4)
                        Spacer()
                        Text("Brim")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.cyan.opacity(0.85))
                            .frame(width: 24)
                        Text("Sup")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.orange.opacity(0.85))
                            .frame(width: 24)
                    }

                    ScrollView {
                        VStack(spacing: 3) {
                            ForEach(viewModel.document.parts) { part in
                                printPrepObjectRow(for: part)
                            }
                        }
                    }
                    .frame(maxHeight: viewModel.document.parts.count > 4 ? 104 : nil)
                }
                .padding(7)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            // SECTION 1: BRIM / MOUSE EARS
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    Label("Brim", systemImage: "oval.inset.filled")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(brim.isEnabled ? .cyan : .primary)
                    Text("· \(viewModel.printPrepSelectionLabel)")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Button(brim.isEnabled && viewModel.printPrep.brimApplyToAll ? "None" : "All") {
                        let turnOn = !(brim.isEnabled && viewModel.printPrep.brimApplyToAll)
                        viewModel.setPrintBrimForAll(turnOn)
                    }
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.cyan)
                    .buttonStyle(.plain)
                    Toggle("", isOn: Binding(
                        get: { viewModel.isBrimEnabledForSelection },
                        set: { _ in viewModel.togglePrintBrim() }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .tint(.cyan)
                }

                if brim.isEnabled {
                    HStack(spacing: 4) {
                        ForEach(PrintBrimStyle.allCases) { st in
                            let sel = brim.style == st
                            Button(st.displayName) {
                                viewModel.updatePrintPrep { $0.brim.style = st }
                            }
                            .font(.system(size: 10, weight: sel ? .bold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(sel ? Color.cyan.opacity(0.24) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(sel ? Color.cyan.opacity(0.65) : .clear, lineWidth: 1))
                            .buttonStyle(.plain)
                            .help(st.shortDescription)
                        }
                    }

                    // Width (Outer Brim) or Disc Diameter (Mouse Ears)
                    HStack(spacing: 4) {
                        Text(brim.style == .outerBrim ? "Width" : "Disc")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .leading)
                        let choices: [Double] = brim.style == .outerBrim ? [5, 8, 12] : [12, 16, 20]
                        let curVal = brim.style == .outerBrim ? brim.widthMM : brim.earDiameterMM
                        ForEach(choices, id: \.self) { val in
                            let sel = abs(curVal - val) < 0.5
                            Button("\(Int(val)) mm") {
                                viewModel.updatePrintPrep {
                                    if $0.brim.style == .outerBrim { $0.brim.widthMM = val }
                                    else { $0.brim.earDiameterMM = val }
                                }
                            }
                            .font(.system(size: 10, weight: sel ? .bold : .medium, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .background(sel ? Color.cyan.opacity(0.22) : Color.primary.opacity(0.05), in: Capsule())
                            .buttonStyle(.plain)
                        }
                    }

                    // Peel Gap (0.0 attached vs easy-peel)
                    HStack(spacing: 4) {
                        Text("Peel")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .leading)
                        ForEach([(0.0, "0.0"), (0.12, "0.12"), (0.20, "0.2")], id: \.0) { item in
                            let sel = abs(brim.peelGapMM - item.0) < 0.02
                            Button(item.1) {
                                viewModel.updatePrintPrep { $0.brim.peelGapMM = item.0 }
                            }
                            .font(.system(size: 10, weight: sel ? .bold : .medium, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .background(sel ? Color.cyan.opacity(0.22) : Color.primary.opacity(0.05), in: Capsule())
                            .buttonStyle(.plain)
                            .help(item.0 == 0.0 ? "Attached directly to first layer for maximum bed grip" : "Tiny tear-off gap for effortless finger removal")
                        }
                    }

                    // Brim Layer Height (1 layer 0.24 mm vs 2 layers 0.40 mm)
                    HStack(spacing: 4) {
                        Text("Layer")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .leading)
                        ForEach([(0.24, "1L · 0.24"), (0.40, "2L · 0.40")], id: \.0) { item in
                            let sel = abs(brim.thicknessMM - item.0) < 0.03
                            Button(item.1) {
                                viewModel.updatePrintPrep { $0.brim.thicknessMM = item.0 }
                            }
                            .font(.system(size: 10, weight: sel ? .bold : .medium, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .background(sel ? Color.cyan.opacity(0.22) : Color.primary.opacity(0.05), in: Capsule())
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(8)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            // SECTION 2: BREAKAWAY SUPPORTS
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    Label("Supports", systemImage: "building.columns.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(sup.isEnabled ? .orange : .primary)
                    Text("· \(viewModel.printPrepSelectionLabel)")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Button(sup.isEnabled && viewModel.printPrep.supportApplyToAll ? "None" : "All") {
                        let turnOn = !(sup.isEnabled && viewModel.printPrep.supportApplyToAll)
                        viewModel.setPrintSupportsForAll(turnOn)
                    }
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.orange)
                    .buttonStyle(.plain)
                    Toggle("", isOn: Binding(
                        get: { viewModel.isSupportsEnabledForSelection },
                        set: { _ in viewModel.togglePrintSupports() }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .tint(.orange)
                }

                if sup.isEnabled || !sup.manualPins.isEmpty {
                    // Style: Pillars vs Tree
                    HStack(spacing: 4) {
                        ForEach(PrintSupportStyle.allCases) { st in
                            let sel = sup.style == st
                            Button(st.displayName) {
                                viewModel.updatePrintPrep { $0.supports.style = st }
                            }
                            .font(.system(size: 10, weight: sel ? .bold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(sel ? Color.orange.opacity(0.24) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(sel ? Color.orange.opacity(0.65) : .clear, lineWidth: 1))
                            .buttonStyle(.plain)
                            .help(st.shortDescription)
                        }
                    }

                    // Placement: Bed Only vs Everywhere
                    HStack(spacing: 4) {
                        ForEach(PrintSupportPlacement.allCases) { pl in
                            let sel = sup.placement == pl
                            Button(pl.displayName) {
                                viewModel.updatePrintPrep { $0.supports.placement = pl }
                            }
                            .font(.system(size: 10, weight: sel ? .bold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3.5)
                            .background(sel ? Color.orange.opacity(0.20) : Color.primary.opacity(0.05), in: Capsule())
                            .buttonStyle(.plain)
                        }
                    }

                    // Overhang Angle
                    HStack(spacing: 4) {
                        Text("Angle")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .leading)
                        ForEach([45.0, 50.0, 55.0], id: \.self) { deg in
                            let sel = abs(sup.overhangAngleDeg - deg) < 1.0
                            Button("\(Int(deg))°") {
                                viewModel.updatePrintPrep { $0.supports.overhangAngleDeg = deg }
                            }
                            .font(.system(size: 10, weight: sel ? .bold : .medium, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .background(sel ? Color.orange.opacity(0.22) : Color.primary.opacity(0.05), in: Capsule())
                            .buttonStyle(.plain)
                        }
                    }

                    // Density
                    HStack(spacing: 4) {
                        Text("Grid")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .leading)
                        ForEach(PrintSupportDensity.allCases) { d in
                            let sel = sup.density == d
                            Button(d.displayName) {
                                viewModel.updatePrintPrep { $0.supports.density = d }
                            }
                            .font(.system(size: 10, weight: sel ? .bold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .background(sel ? Color.orange.opacity(0.22) : Color.primary.opacity(0.05), in: Capsule())
                            .buttonStyle(.plain)
                        }
                    }

                    // Breakaway Z-Gap (Creality snap-off distance)
                    HStack(spacing: 4) {
                        Text("Z-Gap")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .leading)
                        ForEach([0.15, 0.20, 0.25], id: \.self) { g in
                            let sel = abs(sup.zGapMM - g) < 0.02
                            Button(String(format: "%.2f", g)) {
                                viewModel.updatePrintPrep { $0.supports.zGapMM = g }
                            }
                            .font(.system(size: 10, weight: sel ? .bold : .medium, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .background(sel ? Color.orange.opacity(0.22) : Color.primary.opacity(0.05), in: Capsule())
                            .buttonStyle(.plain)
                            .help("Vertical breakaway air gap between support tip & model (0.20 mm = 1 layer easy snap-off)")
                        }
                    }

                    HStack(spacing: 6) {
                        Button {
                            viewModel.toggleOverhangHeatmap()
                        } label: {
                            Label("Heatmap", systemImage: "flame")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(viewModel.showOverhangHeatmap ? .red : nil)

                        if !sup.manualPins.isEmpty || !sup.excludedAutoCells.isEmpty {
                            Spacer()
                            Button("Reset Pins") {
                                viewModel.clearCustomSupports()
                            }
                            .font(.system(size: 10, weight: .medium))
                            .buttonStyle(.plain)
                            .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .padding(8)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            // Filament Summary & Direct Slicer Export Buttons
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(String(format: "Model %.0fg", viewModel.printabilityReport.estimatedPLAGrams))
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                    if evalPrep.hasAnyGeometry {
                        Text(String(format: "· Prep +%.1fg", evalPrep.totalPrepGramsPLA))
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.cyan)
                    }
                    Spacer()
                    if evalPrep.supportContactCount > 0 {
                        Text("\(evalPrep.supportContactCount) pts")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.orange)
                    }
                }

                HStack(spacing: 6) {
                    Button {
                        viewModel.exportModel(format: .threeMF, forceAllParts: true)
                    } label: {
                        Label("Export .3MF", systemImage: "square.and.arrow.up")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                    .controlSize(.small)
                    .help("Export model + Brim & Supports baked into .3MF — drop straight into Creality Slicer & print!")

                    Button {
                        viewModel.exportModel(format: .stl, forceAllParts: true)
                    } label: {
                        Text(".STL")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Export model + Brim & Supports baked into a single Binary .STL")
                }
            }
        }
        .padding(10)
        .frame(width: 244)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.cyan.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    private func smartSupportAdvisorCard(plan: SmartSupportPlan) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.purple)
                Text("SMART SUPPORTS")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .tracking(0.5)
                Spacer()
                if let aiModel = plan.usedAIModel {
                    Text(aiModel)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(.purple)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.purple.opacity(0.14), in: Capsule())
                        .lineLimit(1)
                } else {
                    Button("Connect AI") {
                        viewModel.aiSettingsInitialTab = 0
                        viewModel.showAISettings = true
                    }
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.purple)
                    .buttonStyle(.plain)
                    .help("Optional: connect Gemini, OpenAI, or Claude API key (or MCP) for LLM support reasoning")
                }
                Button {
                    viewModel.dismissSmartSupportPlan()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
            }

            // Hero Savings Banner
            VStack(alignment: .leading, spacing: 4) {
                Text(plan.headline)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.primary)
                Text(plan.summary)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if plan.currentSupportCount > 0 {
                    HStack(spacing: 8) {
                        Label("\(plan.currentSupportCount) → \(plan.optimizedSupportCount) pins", systemImage: "arrow.down.right.circle.fill")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.green)
                        Text(String(format: "%.1fg → %.1fg", plan.currentSupportGramsPLA, plan.optimizedSupportGramsPLA))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.purple.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            if let err = viewModel.smartSupportError {
                Text(err)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.orange)
            }

            // Per-Part Engineering Breakdown
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(plan.parts) { rec in
                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(spacing: 5) {
                                Text(rec.partName)
                                    .font(.system(size: 10.5, weight: .bold))
                                    .lineLimit(1)
                                Spacer()
                                if rec.reorientSavesSupports {
                                    Text("\(rec.recommendedFaceToBed.capitalized) ↓")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(Color.indigo, in: Capsule())
                                }
                                if rec.recommendedBrim {
                                    Text(rec.recommendedBrimStyle == .mouseEars ? "Ears" : "Brim")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.cyan)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(Color.cyan.opacity(0.16), in: Capsule())
                                }
                            }
                            Text(rec.reason)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
            .frame(maxHeight: 175)

            if !plan.slicerTip.isEmpty {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "lightbulb.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text(plan.slicerTip)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // 1-Click Apply Buttons
            HStack(spacing: 6) {
                Button {
                    viewModel.applySmartSupportPlan(reorientParts: false)
                } label: {
                    Label("Apply Minimal Pins", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .controlSize(.small)
                .help("Keep current part orientations, install surgical bridge-aware support pins & selective per-part Brim!")

                if plan.anyReorientationRecommended {
                    Button {
                        viewModel.applySmartSupportPlan(reorientParts: true)
                    } label: {
                        Label("Re-Orient", systemImage: "rotate.3d")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(.indigo)
                    .controlSize(.small)
                    .help("Rotate recommended parts onto their lowest-support face on Z = 0 and apply minimal pins!")
                }
            }
        }
        .padding(10)
        .frame(width: 290)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.purple.opacity(0.38), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    private func printPrepObjectRow(for part: PartNode) -> some View {
        let isSel = viewModel.selectedPartIDs.contains(part.id)
        let hasBrim = viewModel.printPrep.brimApplies(to: part.id)
        let hasSup = viewModel.printPrep.supportsApply(to: part.id)
        let rgba = part.color.rgba
        let dotColor = Color(red: Double(rgba.x), green: Double(rgba.y), blue: Double(rgba.z))

        return HStack(spacing: 5) {
            Button {
                viewModel.selectOnly(partID: part.id)
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                    Text(part.name)
                        .font(.system(size: 10.5, weight: isSel ? .semibold : .regular))
                        .foregroundStyle(isSel ? .primary : .secondary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                viewModel.togglePrintBrim(for: part.id)
            } label: {
                Image(systemName: hasBrim ? "oval.inset.filled" : "oval")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(hasBrim ? Color.white : Color.secondary.opacity(0.55))
                    .frame(width: 22, height: 18)
                    .background(
                        hasBrim ? Color.cyan : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .help("Toggle Brim on \(part.name)")

            Button {
                viewModel.togglePrintSupports(for: part.id)
            } label: {
                Image(systemName: "building.columns.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(hasSup ? Color.white : Color.secondary.opacity(0.55))
                    .frame(width: 22, height: 18)
                    .background(
                        hasSup ? Color.orange : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .help("Toggle Supports on \(part.name)")
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(
            isSel ? Color.accentColor.opacity(0.14) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
    }

    /// Floating frosted-glass Left Vertical Tool Rail displaying the sub-tools for the chosen top category.
    private func leftSecondaryToolRail(for category: StudioToolCategory) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: category.icon)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(category.accent)
                Text(category.title.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .tracking(0.5)
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                        openToolCategory = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Close \(category.title) tool rail")
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 2)

            switch category {
            case .transform:
                leftRailToolButton(
                    title: "Rotate",
                    icon: "rotate.3d",
                    shortcut: "R",
                    active: viewModel.toolMode == .rotate,
                    accent: .blue,
                    disabled: viewModel.evaluatedParts.isEmpty,
                    helpText: "Rotate Object with 3D Rings (R)"
                ) { viewModel.toggleRotateTool() }

                leftRailToolButton(
                    title: "Lay Flat",
                    icon: "arrow.down.to.line",
                    shortcut: "Space",
                    active: viewModel.toolMode == .orientFace,
                    accent: .cyan,
                    disabled: viewModel.evaluatedParts.isEmpty,
                    helpText: "Click any side of an object to lay it flat on the print bed (Space)"
                ) { viewModel.toggleOrientFaceMode() }

                leftRailToolButton(
                    title: "Measure",
                    icon: "ruler",
                    shortcut: "D",
                    active: viewModel.toolMode == .measure,
                    accent: .orange,
                    disabled: viewModel.evaluatedParts.isEmpty,
                    helpText: "3D Caliper — measure exact mm between faces, points, or hole centers (D)"
                ) { viewModel.toggleMeasureTool() }

            case .holes:
                leftRailToolButton(
                    title: "Punch Hole",
                    icon: "circle.dashed",
                    shortcut: "H",
                    active: viewModel.toolMode == .hole,
                    accent: .orange,
                    disabled: viewModel.evaluatedParts.isEmpty,
                    helpText: "Punch an editable round, square, slot, or hex hole (H)"
                ) { viewModel.toggleHoleTool() }

                leftRailToolButton(
                    title: "Fit the Hole",
                    icon: "arrow.down.to.line.circle",
                    shortcut: "⌘5",
                    active: viewModel.toolMode == .fitHole,
                    accent: .purple,
                    disabled: !viewModel.canUseFitHole,
                    helpText: "Resize & align any object to fit cleanly inside a hole (⌘5)"
                ) { viewModel.toggleFitHoleMode() }

                leftRailToolButton(
                    title: viewModel.isSelectionScrewified ? "Un-Screwify" : "Screwify",
                    icon: "cylinder.split.1x2",
                    shortcut: "⌘T",
                    active: viewModel.isSelectionScrewified,
                    accent: .teal,
                    disabled: !viewModel.canScrewifySelection,
                    helpText: "Engrave 3D-printable screw threads on selected object or round hole (⌘T)"
                ) { viewModel.toggleScrewifySelection() }

                leftRailToolButton(
                    title: "Honeycomb",
                    icon: "circle.hexagongrid",
                    shortcut: "Y",
                    active: viewModel.toolMode == .honeycomb,
                    accent: .orange,
                    disabled: viewModel.evaluatedParts.isEmpty,
                    helpText: "Honeycomb Plastic-Saver — punch hex grid to save 30–60% plastic (Y)"
                ) { viewModel.toggleHoneycombTool() }

            case .sculpt:
                leftRailToolButton(
                    title: "Morpho",
                    icon: "waveform.path",
                    shortcut: "W",
                    active: viewModel.toolMode == .morpho,
                    accent: .purple,
                    disabled: viewModel.evaluatedParts.isEmpty,
                    helpText: "Morpho — twist, taper, bulge, bend & 3D clay sculpt any shape (W)"
                ) { viewModel.toggleMorphoTool() }

                leftRailToolButton(
                    title: "Sweet Teeth",
                    icon: "comb.fill",
                    shortcut: "K",
                    active: viewModel.toolMode == .sweetTeeth,
                    accent: .pink,
                    helpText: "Sweet Teeth — add Zip-Tie Ratchet, Gear Rack, Grip, or Square teeth (K)"
                ) { viewModel.toggleSweetTeethTool() }

                leftRailToolButton(
                    title: "3D Text",
                    icon: "textformat",
                    shortcut: "T",
                    active: viewModel.toolMode == .text,
                    accent: .cyan,
                    helpText: "Stamp 3D Raised, Engraved, or Cut-Through text onto any face (T)"
                ) { viewModel.toggleTextTool() }

                leftRailToolButton(
                    title: "Cut / Slice",
                    icon: "scissors",
                    shortcut: "C",
                    active: viewModel.toolMode == .cut,
                    accent: .red,
                    disabled: viewModel.evaluatedParts.isEmpty,
                    helpText: "Drag a straight line to cut one or multiple objects cleanly (C)"
                ) { viewModel.toggleCutMode() }

            case .joints:
                leftRailToolButton(
                    title: "Hinge",
                    icon: "rectangle.split.2x1",
                    shortcut: "G",
                    active: viewModel.toolMode == .hinge,
                    accent: .indigo,
                    helpText: "Hover & click to place Vertical or Horizontal 3D-printable hinges (G)"
                ) { viewModel.toggleHingeMode() }

                leftRailToolButton(
                    title: "Slide",
                    icon: "puzzlepiece.extension",
                    shortcut: "S",
                    active: viewModel.toolMode == .slide,
                    accent: .mint,
                    disabled: viewModel.document.parts.count < 2,
                    helpText: "Hover a seam between 2 objects & click to add Dovetail or T-Slot slides (S)"
                ) { viewModel.toggleSlideMode() }

                leftRailToolButton(
                    title: "Stick & Merge",
                    icon: "arrow.right.and.line.vertical.and.arrow.left",
                    shortcut: "M",
                    active: viewModel.toolMode == .stick,
                    accent: .green,
                    disabled: viewModel.document.parts.count < 2,
                    helpText: "Pick a side on two objects to stick flush & merge cleanly (M)"
                ) { viewModel.toggleStickMode() }
            }
        }
        .padding(9)
        .frame(width: 164)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(category.accent.opacity(0.32), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
    }

    private func leftRailToolButton(
        title: String,
        icon: String,
        shortcut: String,
        active: Bool,
        accent: Color,
        disabled: Bool = false,
        helpText: String = "",
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 16)
                    .foregroundStyle(active ? Color.white : (disabled ? Color.secondary.opacity(0.42) : accent))

                Text(title)
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? Color.white : (disabled ? Color.secondary.opacity(0.45) : Color.primary))
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text(shortcut)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(active ? Color.white.opacity(0.85) : Color.secondary.opacity(disabled ? 0.35 : 0.72))
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1.5)
                    .background(
                        active ? Color.white.opacity(0.18) : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                    )
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6.5)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous).fill(accent.gradient)
                } else {
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous).fill(Color.primary.opacity(0.04))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(helpText)
    }

    private var toolbarHairlineDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.14))
            .frame(width: 1, height: 14)
            .padding(.horizontal, 3)
    }

    private func modePillButton(
        title: String,
        icon: String,
        active: Bool,
        accent: Color,
        disabled: Bool = false,
        helpText: String = "",
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 6.5)
            .padding(.vertical, 4)
            .background {
                if active {
                    Capsule().fill(accent.gradient)
                }
            }
            .foregroundStyle(active ? Color.white : (disabled ? Color.secondary.opacity(0.42) : Color.primary))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(helpText)
    }

    private var addShapePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Spawn Shape")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.fixed(118)), GridItem(.fixed(118))], spacing: 8) {
                ForEach(ShapeKind.allCases) { kind in
                    Button {
                        viewModel.spawnShape(kind)
                        showAddShapePopover = false
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: kind.symbolName)
                                .font(.system(size: 14, weight: .medium))
                                .frame(width: 20)
                                .foregroundStyle(Color.accentColor)
                            Text(kind.displayName)
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Text("Maker Templates")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.fixed(118)), GridItem(.fixed(118))], spacing: 8) {
                Button {
                    viewModel.spawnGear()
                    showAddShapePopover = false
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "gearshape.2.fill")
                            .font(.system(size: 13.5, weight: .medium))
                            .frame(width: 20)
                            .foregroundStyle(.yellow)
                        Text("Gear")
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(Color.yellow.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.spawnHoneycombPlate()
                    showAddShapePopover = false
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "circle.hexagongrid.fill")
                            .font(.system(size: 13.5, weight: .medium))
                            .frame(width: 20)
                            .foregroundStyle(.orange)
                        Text("Honeycomb")
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.spawnStandaloneText()
                    showAddShapePopover = false
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "textformat")
                            .font(.system(size: 13.5, weight: .medium))
                            .frame(width: 20)
                            .foregroundStyle(.cyan)
                        Text("3D Text")
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(Color.cyan.opacity(0.11), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    _ = viewModel.spawnZipTie()
                    showAddShapePopover = false
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "comb.fill")
                            .font(.system(size: 13.5, weight: .medium))
                            .frame(width: 20)
                            .foregroundStyle(.pink)
                        Text("Zip-Tie")
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(Color.pink.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    _ = viewModel.spawnGearRack()
                    showAddShapePopover = false
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "comb")
                            .font(.system(size: 13.5, weight: .medium))
                            .frame(width: 20)
                            .foregroundStyle(.blue)
                        Text("Gear Rack")
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Divider()

            Button {
                showAddShapePopover = false
                viewModel.importSTL()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(width: 20)
                        .foregroundStyle(.purple)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Import .STL to Remix…")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Or drag & drop any .stl onto the bed")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(Color.purple.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                showAddShapePopover = false
                viewModel.importSVG()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "scribble.variable")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(width: 20)
                        .foregroundStyle(.teal)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Import .SVG Logo / Outline…")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Extrude logos, icons & keychains in 3D")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(Color.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
    }

    private var statusBar: some View {
        HStack(spacing: 14) {
            Menu {
                Section("Built-In Printers") {
                    ForEach(PrintBedPreset.all) { preset in
                        Button {
                            viewModel.setPrintBed(preset.spec)
                        } label: {
                            HStack {
                                Text("\(preset.name) (\(preset.subtitle))")
                                if viewModel.document.printBed == preset.spec {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                if !viewModel.customPrintBeds.isEmpty {
                    Section("My Printer Beds") {
                        ForEach(viewModel.customPrintBeds) { preset in
                            Button {
                                viewModel.setPrintBed(preset.spec)
                            } label: {
                                HStack {
                                    Text("\(preset.name) (\(preset.subtitle))")
                                    if viewModel.document.printBed == preset.spec {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                }
                Divider()
                Button {
                    viewModel.isShowingAddBedSheet = true
                } label: {
                    Label("Add / Manage Printer Beds…", systemImage: "plus.circle")
                }
                Divider()
                Button {
                    viewModel.autoPackPartsOnBed()
                } label: {
                    Label("Auto-Pack Parts Flat on Bed", systemImage: "square.grid.2x2")
                }
                .disabled(viewModel.evaluatedParts.isEmpty)
            } label: {
                Label(viewModel.document.printBed.name, systemImage: "square.grid.3x3")
                    .font(.system(size: 11, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Choose your 3D printer bed size or auto-pack parts cleanly onto Z = 0")

            // Multi-Bed Side-by-Side Quick Stepper ([ - ] 3 Beds [ + ])
            HStack(spacing: 3) {
                Button {
                    viewModel.removeBed()
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 9.5, weight: .bold))
                        .frame(width: 17, height: 17)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.document.bedCount <= 1)
                .opacity(viewModel.document.bedCount <= 1 ? 0.35 : 0.85)
                .help("Remove last build bed")

                Menu {
                    Section("Jump to Build Bed") {
                        ForEach(0..<viewModel.document.bedCount, id: \.self) { idx in
                            let count = viewModel.partsOnBed(idx).count
                            Button {
                                viewModel.focusBed(idx)
                            } label: {
                                HStack {
                                    Text("Bed \(idx + 1) (\(count) part\(count == 1 ? "" : "s"))")
                                    if viewModel.activeBedIndex == idx {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                    Divider()
                    Button {
                        viewModel.frameAllBeds()
                    } label: {
                        Label("Frame All Beds", systemImage: "rectangle.3.group")
                    }
                    Button {
                        viewModel.autoPackPartsOnBed()
                    } label: {
                        Label("Pack Parts Across Beds", systemImage: "square.grid.2x2")
                    }
                    .disabled(viewModel.evaluatedParts.isEmpty)
                    Divider()
                    Button {
                        viewModel.addBed()
                    } label: {
                        Label("Add Another Bed Beside", systemImage: "plus.rectangle.on.rectangle")
                    }
                    .disabled(viewModel.document.bedCount >= PrintBedSpec.maxBedCount)
                } label: {
                    Text(viewModel.document.bedCount == 1 ? "1 Bed" : "\(viewModel.document.bedCount) Beds")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .padding(.horizontal, 4)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button {
                    viewModel.addBed()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9.5, weight: .bold))
                        .frame(width: 17, height: 17)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.document.bedCount >= PrintBedSpec.maxBedCount)
                .opacity(viewModel.document.bedCount >= PrintBedSpec.maxBedCount ? 0.35 : 0.9)
                .help("Add another print bed right beside this one in the live view (up to \(PrintBedSpec.maxBedCount))")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)
            .background(Color.primary.opacity(0.06), in: Capsule())

            Divider().frame(height: 12)

            Menu {
                Button("Snap: 0.5 mm") { viewModel.snapStepMM = 0.5 }
                Button("Snap: 1.0 mm") { viewModel.snapStepMM = 1.0 }
                Button("Snap: 5.0 mm") { viewModel.snapStepMM = 5.0 }
            } label: {
                Text(String(format: "Snap %.1f mm", viewModel.snapStepMM))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Divider().frame(height: 12)

            Text(statusHint)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer()

            Button {
                viewModel.openAISettings(tab: 1)
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(viewModel.mcpServerRunning ? Color.green : Color.secondary.opacity(0.4))
                        .frame(width: 6, height: 6)
                    Text(viewModel.mcpServerRunning ? "MCP :\(viewModel.aiSettings.mcpPort)" : "MCP Off")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .padding(.horizontal, 7.5)
                .padding(.vertical, 2.5)
                .background(
                    (viewModel.mcpServerRunning ? Color.green : Color.primary).opacity(0.11),
                    in: Capsule()
                )
                .foregroundStyle(viewModel.mcpServerRunning ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(viewModel.mcpServerRunning ? "Live MCP Server running on http://127.0.0.1:\(viewModel.aiSettings.mcpPort)/mcp — click to copy client config" : "Enable ezy3D Live MCP Server")

            if !viewModel.evaluatedParts.isEmpty {
                let report = viewModel.printabilityReport
                HStack(spacing: 10) {
                    Text("\(viewModel.evaluatedParts.count) part\(viewModel.evaluatedParts.count == 1 ? "" : "s") · \(viewModel.totalTriangleCount) tris")
                        .font(.system(size: 11, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.toggleSectionView()
                        }
                    } label: {
                        let on = viewModel.showSectionView
                        HStack(spacing: 4) {
                            Image(systemName: "square.split.1x2")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(on ? "Section ON" : "Section")
                                .font(.system(size: 11, weight: on ? .semibold : .medium))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            on ? Color.cyan : Color.cyan.opacity(0.13),
                            in: Capsule()
                        )
                        .foregroundStyle(on ? Color.white : Color.cyan)
                    }
                    .buttonStyle(.plain)
                    .help("Toggle Non-Destructive X-Ray Cross-Section Cutaway (X or ⌘\\)")

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.toggleOverhangHeatmap()
                        }
                    } label: {
                        let isOn = viewModel.showOverhangHeatmap
                        let statusColor: Color = report.needsSupports ? .red : (viewModel.allPartsWatertight ? .green : .orange)
                        HStack(spacing: 5) {
                            Image(systemName: isOn ? "printer.fill" : (report.needsSupports ? "exclamationmark.triangle.fill" : "checkmark.shield.fill"))
                                .font(.system(size: 10.5, weight: .semibold))
                            if isOn {
                                Text("Print Check ON")
                                    .font(.system(size: 11, weight: .semibold))
                            } else if report.needsSupports {
                                Text(String(format: "Overhangs %.0f%% · ~%.0fg", report.overhangPercent, report.estimatedPLAGrams))
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                            } else {
                                Text(String(format: "Print-Ready · ~%.0fg", report.estimatedPLAGrams))
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            isOn ? statusColor : statusColor.opacity(0.13),
                            in: Capsule()
                        )
                        .foregroundStyle(isOn ? Color.white : statusColor)
                    }
                    .buttonStyle(.plain)
                    .help("Toggle Live Overhang & Printability Heatmap (P or ⌘K)")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .background(.bar)
    }

    private var multiBedLabelsOverlay: some View {
        let bed = viewModel.document.printBed
        let count = viewModel.document.bedCount
        return GeometryReader { geo in
            let size = geo.size
            ZStack {
                ForEach(0..<count, id: \.self) { idx in
                    let center = bed.plateCenterXY(index: idx)
                    let anchor = SIMD3<Double>(center.x, center.y - bed.depth * 0.5 - 12.0, 0.0)
                    if let pt = viewModel.camera.project(anchor, viewportSize: size),
                       pt.x >= -60, pt.x <= size.width + 60,
                       pt.y >= -30, pt.y <= size.height + 30 {
                        let isActive = viewModel.activeBedIndex == idx
                        let partCount = viewModel.partsOnBed(idx).count
                        HStack(spacing: 5) {
                            Button {
                                viewModel.focusBed(idx)
                            } label: {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(isActive ? Color.accentColor : Color.secondary.opacity(0.45))
                                        .frame(width: 6, height: 6)
                                    Text("Bed \(idx + 1)")
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    if partCount > 0 {
                                        Text("· \(partCount)")
                                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            if partCount > 0 {
                                Button {
                                    viewModel.exportBed(idx, format: .threeMF)
                                } label: {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("Export Bed \(idx + 1) as centered .3MF")
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(
                                isActive ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.10),
                                lineWidth: isActive ? 1.25 : 0.8
                            )
                        )
                        .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
                        .position(x: pt.x, y: pt.y)
                    }
                }
            }
        }
    }

    private var statusHint: String {
        if viewModel.toolMode == .hole {
            return "Hole Tool active — hover any surface to see edge-to-edge mm, click to punch"
        }
        if viewModel.toolMode == .rotate {
            return "Rotate Tool active — drag any Red (X), Green (Y), or Blue (Z) ring · Press Space to orient by clicking a side"
        }
        if viewModel.toolMode == .orientFace {
            return "Orient by Side (Space) — click any side on an object to place it \(viewModel.orientFaceTarget.label) · Press Space or Esc to exit"
        }
        if viewModel.toolMode == .stick {
            if viewModel.stickAnchorFace == nil {
                return "Stick & Merge (Step 1 of 2) — click a side on the first object"
            }
            return "Stick & Merge (Step 2 of 2) — click the side on the second object to snap & merge together"
        }
        if viewModel.toolMode == .hinge {
            return "Place Hinge (\(viewModel.hingeOrientation.label)) — hover any seam between 2 objects (or empty bed) and click to place · Press R to flip 90°"
        }
        if viewModel.toolMode == .slide {
            return "Slide Joint (\(viewModel.slideDraftProfile.displayName) · \(viewModel.slideDraftAxisMode.label)) — hover a seam & click · R flips direction · X swaps Rail ↔ Groove"
        }
        if viewModel.toolMode == .cut {
            return "Cut Tool active — drag a straight line across one or more objects to slice · Auto-snaps 0°/45°/90° (hold ⌥ free · ⇧ 15°)"
        }
        if viewModel.toolMode == .text {
            return "3D Text Tool — type below, hover any face & click to stamp \(viewModel.textDraft.mode.displayName) text · R rotates 15° · ⇧ multi-stamp"
        }
        if viewModel.toolMode == .honeycomb {
            return "Honeycomb Plastic-Saver — hover any face to preview filament savings, click to punch · R flips 0°/30° · Keeps outer border & hole walls solid"
        }
        if viewModel.toolMode == .sweetTeeth {
            return "Sweet Teeth (K) — hover any face & click to add \(viewModel.sweetTeethDraft.mode.displayName) \(viewModel.sweetTeethDraft.profile.displayName) teeth · R rotates 90° · X flips ratchet"
        }
        if viewModel.toolMode == .measure {
            return "Measure Tool (D) — click any two points, faces, or hole centers for exact mm (ΔX / ΔY / ΔZ) · Hold ⌥ for free surface snap"
        }
        if viewModel.toolMode == .morpho {
            return "Morpho (W) — click or drag any surface to sculpt clay (\(viewModel.morphoBrushMode.displayName) · R \(Int(viewModel.morphoBrushRadiusMM)) mm) · Hold ⌥ to invert · [ / ] brush size"
        }
        if viewModel.toolMode == .printPrep {
            if viewModel.hoveredSupportAnchorID != nil {
                return "Print Prep — click highlighted red support pillar to remove it · ⌘Z to undo"
            }
            if viewModel.hoveredManualSupportPreview != nil {
                return "Print Prep — click underside overhang to add a custom support pillar"
            }
            return "Print Prep (P) — click any object in 3D (or in the left list) to toggle Brim or Supports only on that object, then Export .3MF / .STL!"
        }
        if viewModel.toolMode == .assemblo {
            if viewModel.assembloSubMode == .connector {
                return "Assemblo · Add \(viewModel.assembloConnectorSpec.kind.displayName) — hover any seam between 2 parts & click to add real 3D-printable pegs/magnets · Esc exits"
            }
            if let snap = viewModel.assembloSnapPreview {
                return "Assemblo Snap Ready: \(snap.summary) (\(snap.detail)) — Click to Snap · R spin 90° · F flip · [ / ] clearance"
            }
            if let picked = viewModel.assembloPickedAnchor {
                return "Assemblo (Step 2 of 2) — picked \(picked.partName) (\(picked.label)) · Hover & click Target Part to snap magnetically · R spin · F flip · Esc cancel"
            }
            return "Assemblo (A) — click Moving Part (face, hole, gear, rack, or shaft), then click Target Part to snap together! Or click Magic Assemble"
        }
        if viewModel.toolMode == .testModelo {
            return "Test-Modelo (V) — Space Play/Pause · Scrub timeline or Explode · Check Fit & Sweep Motion verify 0.0 mm³ clearance · Esc exits cleanly"
        }
        if viewModel.toolMode == .fitHole {
            if viewModel.fitTargetHoleID == nil {
                return "Fit the Hole (Step 1 of 2) — click any hole you want an object to fit into"
            }
            return "Fit the Hole (Step 2 of 2) — click the object to resize & align it to fit the hole"
        }
        if viewModel.showHoleResizeHandles {
            return "⌃ Hole Resize active — drag any dot around the hole to resize live (0.5 mm snap · hold ⌥ for 0.1 mm precision)"
        }
        if viewModel.selectedHoleID != nil {
            return "Editing hole — hold ⌃ Control to resize · drag on face to move · click any edge pill for exact mm"
        }
        if viewModel.selectedPartIDs.count >= 2 {
            return "Multiple parts selected — click Stick Sides & Merge, Merge Here, or Subtract"
        }
        if viewModel.showResizeHandles {
            return "⌃ Resize active — drag any blue corner dot to scale proportionally, or orange edge dot to stretch one side"
        }
        if viewModel.primarySelectedPartID != nil {
            return "Drag to move · Right-click to edit merged parts · Double-tap ⌘ for Tool Ring · Space orient · P print prep"
        }
        return "Double-tap ⌘ for Quick Tool Ring · Right-click objects to edit · Drop .stl or .ezy3d onto the bed"
    }
}

// MARK: - Add & Manage Custom Printer Beds Sheet

private struct AddPrintBedSheet: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var printerName: String = ""
    @State private var widthText: String = "300"
    @State private var depthText: String = "300"
    @State private var heightText: String = "300"

    private var parsedWidth: Double { Double(widthText.trimmingCharacters(in: .whitespaces)) ?? 0 }
    private var parsedDepth: Double { Double(depthText.trimmingCharacters(in: .whitespaces)) ?? 0 }
    private var parsedHeight: Double { Double(heightText.trimmingCharacters(in: .whitespaces)) ?? 0 }
    private var isValidSize: Bool {
        parsedWidth >= 50 && parsedWidth <= 1000 &&
        parsedDepth >= 50 && parsedDepth <= 1000 &&
        parsedHeight >= 50 && parsedHeight <= 1000
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "square.grid.3x3.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Printer Beds")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Add custom printer sizes — ezy3D remembers your active bed automatically.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("ADD NEW PRINTER BED")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)

                TextField("Printer Name (e.g. Creality K2 Pro, Bambu H2D)", text: $printerName)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 10) {
                    bedDimensionField(label: "Width (X)", text: $widthText)
                    bedDimensionField(label: "Depth (Y)", text: $depthText)
                    bedDimensionField(label: "Height (Z)", text: $heightText)
                }

                // Quick-fill popular dimensions
                HStack(spacing: 6) {
                    Text("Quick:")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    quickSizeChip("180³", w: 180, d: 180, h: 180)
                    quickSizeChip("256³", w: 256, d: 256, h: 256)
                    quickSizeChip("300³", w: 300, d: 300, h: 300)
                    quickSizeChip("350³", w: 350, d: 350, h: 350)
                    quickSizeChip("420³", w: 420, d: 420, h: 420)
                    Spacer()
                }

                HStack {
                    if isValidSize {
                        Text("\(Int(parsedWidth.rounded())) × \(Int(parsedDepth.rounded())) × \(Int(parsedHeight.rounded())) mm")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else {
                        Text("Enter dimensions between 50 and 1000 mm")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Button {
                        viewModel.addCustomPrintBed(
                            name: printerName,
                            width: parsedWidth,
                            depth: parsedDepth,
                            height: parsedHeight
                        )
                        printerName = ""
                        dismiss()
                    } label: {
                        Label("Add & Use Bed", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!isValidSize)
                }
            }

            if !viewModel.customPrintBeds.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("MY SAVED CUSTOM BEDS (\(viewModel.customPrintBeds.count))")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)

                    ScrollView {
                        VStack(spacing: 5) {
                            ForEach(viewModel.customPrintBeds) { bed in
                                let isActive = viewModel.document.printBed == bed.spec
                                HStack(spacing: 8) {
                                    Image(systemName: isActive ? "checkmark.circle.fill" : "square.grid.3x3")
                                        .font(.system(size: 12))
                                        .foregroundStyle(isActive ? Color.accentColor : .secondary)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(bed.name)
                                            .font(.system(size: 12, weight: .medium))
                                        Text(bed.subtitle)
                                            .font(.system(size: 10.5, design: .rounded))
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                    Spacer()
                                    if !isActive {
                                        Button("Use") {
                                            viewModel.setPrintBed(bed.spec)
                                            dismiss()
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                    Button(role: .destructive) {
                                        viewModel.deleteCustomPrintBed(id: bed.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 11))
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Delete custom printer bed")
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(
                                    (isActive ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.04)),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                            }
                        }
                    }
                    .frame(maxHeight: 160)
                }
            }
        }
        .padding(18)
        .frame(width: 420)
        .onAppear {
            widthText = "\(Int(viewModel.document.printBed.width.rounded()))"
            depthText = "\(Int(viewModel.document.printBed.depth.rounded()))"
            heightText = "\(Int(viewModel.document.printBed.height.rounded()))"
        }
    }

    private func bedDimensionField(label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                TextField("300", text: text)
                    .textFieldStyle(.roundedBorder)
                    .monospacedDigit()
                Text("mm")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func quickSizeChip(_ label: String, w: Int, d: Int, h: Int) -> some View {
        Button(label) {
            widthText = "\(w)"
            depthText = "\(d)"
            heightText = "\(h)"
        }
        .buttonStyle(.bordered)
        .controlSize(.mini)
    }
}

// MARK: - Quick Live 3D Text Editor Sheet (Right-Click Edit Text on Single or Merged Objects)

private struct QuickEditTextSheet: View {
    @ObservedObject var viewModel: StudioViewModel
    let target: DocumentOperations.EditableTextTarget
    @Environment(\.dismiss) private var dismiss

    @State private var textString: String = ""
    @State private var fontStyle: TextFontStyle = .boldSans
    @State private var customFontName: String? = nil
    @State private var stampMode: TextStampMode = .emboss
    @State private var sizeMM: Double = 10.0
    @State private var depthMM: Double = 1.6
    @State private var rotationDeg: Double = 0.0
    @State private var initialized: Bool = false

    private var isStamp: Bool {
        if case .stamp = target { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "textformat")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Edit 3D Text")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Inside \"\(target.ownerName)\" · updates live in 3D")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                TextField("Enter 3D text…", text: $textString)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 14, weight: .medium))
                    .onChange(of: textString) { _, _ in applyLiveUpdate() }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Font (macOS · العربية & English)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        FontPickerButton(
                            fontStyle: fontStyle,
                            customFontName: customFontName,
                            sampleText: textString
                        ) { style, custom in
                            fontStyle = style
                            customFontName = custom
                            applyLiveUpdate()
                        }
                    }

                    if isStamp {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Style")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Picker("Style", selection: $stampMode) {
                                ForEach(TextStampMode.allCases) { m in
                                    Text(m.displayName).tag(m)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 112)
                            .onChange(of: stampMode) { _, _ in applyLiveUpdate() }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Text Size")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.1f mm", sizeMM))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    Slider(value: $sizeMM, in: 4.0...48.0, step: 0.5)
                        .onChange(of: sizeMM) { _, _ in applyLiveUpdate() }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(isStamp ? "Relief / Cut Depth" : "Extrude Height")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.1f mm", depthMM))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    Slider(value: $depthMM, in: 0.4...12.0, step: 0.2)
                        .onChange(of: depthMM) { _, _ in applyLiveUpdate() }
                }

                if isStamp {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Angle")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.0f°", rotationDeg))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        Slider(value: $rotationDeg, in: -180.0...180.0, step: 15.0)
                            .onChange(of: rotationDeg) { _, _ in applyLiveUpdate() }
                    }
                }
            }

            Divider()

            HStack {
                if case .stamp(_, let ownerID, _, let att) = target {
                    Button(role: .destructive) {
                        viewModel.removeTextAttachment(partID: ownerID, textID: att.id)
                        dismiss()
                    } label: {
                        Label("Remove Text", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: [])
            }
        }
        .padding(18)
        .frame(width: 370)
        .onAppear {
            switch target {
            case .standalone(_, _, _, let spec):
                textString = spec.text
                fontStyle = spec.fontStyle
                customFontName = spec.customFontName
                sizeMM = spec.sizeMM
                depthMM = spec.heightMM
            case .stamp(_, _, _, let att):
                textString = att.text
                fontStyle = att.fontStyle
                customFontName = att.customFontName
                stampMode = att.mode
                sizeMM = att.sizeMM
                depthMM = att.depthMM
                rotationDeg = att.rotationDeg
            }
            initialized = true
        }
    }

    private func applyLiveUpdate() {
        guard initialized else { return }
        let safeText = textString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? " " : textString
        switch target {
        case .standalone(_, let nodeID, _, _):
            viewModel.updateStandaloneText(nodeID: nodeID, recordHistory: false) { spec in
                spec.text = safeText
                spec.fontStyle = fontStyle
                spec.customFontName = customFontName
                spec.sizeMM = max(4.0, sizeMM)
                spec.heightMM = max(0.6, depthMM)
            }
        case .stamp(_, let ownerID, _, let att):
            viewModel.updateTextAttachment(partID: ownerID, textID: att.id, recordHistory: false) { item in
                item.text = safeText
                item.fontStyle = fontStyle
                item.customFontName = customFontName
                item.mode = stampMode
                item.sizeMM = max(4.0, sizeMM)
                item.depthMM = max(0.4, depthMM)
                item.rotationDeg = rotationDeg
            }
        }
    }
}

// MARK: - Double-Tap Command (⌘ ⌘) Radial Quick Tool Ring

private struct QuickToolRingEntry: Identifiable {
    let id: String
    let shortLabel: String
    let fullTitle: String
    let shortcut: String?
    let symbol: String
    let accent: Color
    let isActive: Bool
    let isDisabled: Bool
    let action: () -> Void
}

private struct QuickToolRingOverlay: View {
    @ObservedObject var viewModel: StudioViewModel
    @State private var hoveredID: String? = nil
    @State private var appeared: Bool = false

    private let ringRadius: CGFloat = 158.0

    private var entries: [QuickToolRingEntry] {
        let hasParts = !viewModel.evaluatedParts.isEmpty
        let hasSelected = viewModel.primarySelectedPartID != nil
        let isScrewified = viewModel.activeInspectedNode?.thread != nil
        return [
            // Transform (Blue)
            QuickToolRingEntry(
                id: "rotate", shortLabel: "Rotate", fullTitle: "3D Rotate", shortcut: "R",
                symbol: "rotate.3d", accent: .blue,
                isActive: viewModel.toolMode == .rotate, isDisabled: !hasSelected
            ) { viewModel.toggleRotateTool() },
            QuickToolRingEntry(
                id: "orient", shortLabel: "Orient", fullTitle: "Orient by Side", shortcut: "Space",
                symbol: "cube.transparent", accent: .blue,
                isActive: viewModel.toolMode == .orientFace, isDisabled: !hasParts
            ) { viewModel.toggleOrientFaceMode() },
            QuickToolRingEntry(
                id: "measure", shortLabel: "Measure", fullTitle: "Measure", shortcut: "M",
                symbol: "ruler", accent: .blue,
                isActive: viewModel.toolMode == .measure, isDisabled: !hasParts
            ) { viewModel.toggleMeasureTool() },

            // Holes (Orange)
            QuickToolRingEntry(
                id: "hole", shortLabel: "Hole", fullTitle: "Punch Hole", shortcut: "H",
                symbol: "circle.dashed", accent: .orange,
                isActive: viewModel.toolMode == .hole, isDisabled: !hasParts
            ) { viewModel.toggleHoleTool() },
            QuickToolRingEntry(
                id: "fitHole", shortLabel: "Fit Hole", fullTitle: "Fit to Hole", shortcut: nil,
                symbol: "arrow.down.circle", accent: .orange,
                isActive: viewModel.toolMode == .fitHole, isDisabled: !hasParts
            ) { viewModel.toggleFitHoleMode() },
            QuickToolRingEntry(
                id: "screwify", shortLabel: "Screwify", fullTitle: "Screwify", shortcut: nil,
                symbol: "cylinder.split.1x2", accent: .orange,
                isActive: isScrewified, isDisabled: !hasSelected
            ) { viewModel.toggleScrewifySelection() },
            QuickToolRingEntry(
                id: "honeycomb", shortLabel: "Honey", fullTitle: "Honeycomb", shortcut: "Y",
                symbol: "hexagon", accent: .orange,
                isActive: viewModel.toolMode == .honeycomb, isDisabled: !hasParts
            ) { viewModel.toggleHoneycombTool() },

            // Sculpt (Purple)
            QuickToolRingEntry(
                id: "morpho", shortLabel: "Morpho", fullTitle: "Morpho Sculpt", shortcut: nil,
                symbol: "waveform.path", accent: .purple,
                isActive: viewModel.toolMode == .morpho, isDisabled: !hasParts
            ) { viewModel.toggleMorphoTool() },
            QuickToolRingEntry(
                id: "teeth", shortLabel: "Teeth", fullTitle: "Sweet Teeth", shortcut: nil,
                symbol: "bolt.horizontal.fill", accent: .purple,
                isActive: viewModel.toolMode == .sweetTeeth, isDisabled: !hasParts
            ) { viewModel.toggleSweetTeethTool() },
            QuickToolRingEntry(
                id: "text", shortLabel: "3D Text", fullTitle: "3D Text Stamp", shortcut: "T",
                symbol: "textformat", accent: .purple,
                isActive: viewModel.toolMode == .text, isDisabled: false
            ) { viewModel.toggleTextTool() },
            QuickToolRingEntry(
                id: "cut", shortLabel: "Cut", fullTitle: "Straight Cut", shortcut: "C",
                symbol: "scissors", accent: .purple,
                isActive: viewModel.toolMode == .cut, isDisabled: !hasParts
            ) { viewModel.toggleCutMode() },

            // Joints (Indigo)
            QuickToolRingEntry(
                id: "hinge", shortLabel: "Hinge", fullTitle: "Place Hinge", shortcut: "G",
                symbol: "rectangle.split.2x1", accent: .indigo,
                isActive: viewModel.toolMode == .hinge, isDisabled: false
            ) { viewModel.toggleHingeMode() },
            QuickToolRingEntry(
                id: "slide", shortLabel: "Slide", fullTitle: "Interlock Slide", shortcut: "S",
                symbol: "puzzlepiece.extension", accent: .indigo,
                isActive: viewModel.toolMode == .slide, isDisabled: !hasParts
            ) { viewModel.toggleSlideMode() },
            QuickToolRingEntry(
                id: "stick", shortLabel: "Stick", fullTitle: "Stick & Merge", shortcut: nil,
                symbol: "link", accent: .indigo,
                isActive: viewModel.toolMode == .stick, isDisabled: viewModel.evaluatedParts.count < 2
            ) { viewModel.toggleStickMode() },

            // Pro Studio (Pink / Cyan / Teal / Mint)
            QuickToolRingEntry(
                id: "sketchMe", shortLabel: "Sketch Me", fullTitle: "Sketch Me (2D & 2.5D Beta)", shortcut: "⇧⌘K",
                symbol: "pencil.and.outline", accent: .pink,
                isActive: viewModel.isSketchMeOpen, isDisabled: false
            ) { viewModel.toggleSketchMe() },
            QuickToolRingEntry(
                id: "assemblo", shortLabel: "Assemblo", fullTitle: "Assemblo", shortcut: "A",
                symbol: "magnet", accent: .cyan,
                isActive: viewModel.toolMode == .assemblo, isDisabled: !hasParts
            ) { viewModel.toggleAssembloMode() },
            QuickToolRingEntry(
                id: "test", shortLabel: "Test", fullTitle: "Test-Modelo", shortcut: "V",
                symbol: "play.circle", accent: .teal,
                isActive: viewModel.toolMode == .testModelo, isDisabled: !hasParts
            ) { viewModel.toggleTestModelo() },
            QuickToolRingEntry(
                id: "print", shortLabel: "Print", fullTitle: "Print Prep", shortcut: "P",
                symbol: "printer", accent: .mint,
                isActive: viewModel.toolMode == .printPrep, isDisabled: !hasParts
            ) { viewModel.togglePrintPrepMode() }
        ]
    }

    var body: some View {
        let items = entries
        let hoveredItem = items.first(where: { $0.id == hoveredID })

        GeometryReader { geo in
            let center = QuickToolRingLayout.resolvedCenter(
                pointer: viewModel.quickToolRingCenter,
                isPointerInsideViewport: true,
                viewportSize: geo.size,
                outerRadius: ringRadius + 40.0
            )

            ZStack {
                // Click-anywhere-outside backdrop
                Color.black.opacity(0.10)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.dismissQuickToolRing()
                    }

                // Radial Glass Ring Container anchored at pointer (or viewport center)
                ZStack {
                    // Continuous frosted-glass outer ring band
                    Circle()
                        .strokeBorder(.ultraThinMaterial, lineWidth: 56)
                        .frame(width: (ringRadius + 28) * 2, height: (ringRadius + 28) * 2)
                        .shadow(color: .black.opacity(0.22), radius: 24, y: 10)

                    Circle()
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.9)
                        .frame(width: (ringRadius + 28) * 2, height: (ringRadius + 28) * 2)

                    Circle()
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8)
                        .frame(width: (ringRadius - 28) * 2, height: (ringRadius - 28) * 2)

                    // Glowing radial pointer spoke toward hovered tool orb
                    if let hov = hoveredItem, let idx = items.firstIndex(where: { $0.id == hov.id }) {
                        let off = QuickToolRingLayout.itemOffset(index: idx, count: items.count, radius: ringRadius - 26)
                        Path { path in
                            path.move(to: CGPoint(x: ringRadius + 36, y: ringRadius + 36))
                            path.addLine(to: CGPoint(x: ringRadius + 36 + off.x, y: ringRadius + 36 + off.y))
                        }
                        .stroke(
                            LinearGradient(
                                colors: [hov.accent.opacity(0.12), hov.accent.opacity(0.75)],
                                startPoint: .center,
                                endPoint: .trailing
                            ),
                            style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                        )
                        .frame(width: (ringRadius + 36) * 2, height: (ringRadius + 36) * 2)
                        .allowsHitTesting(false)
                    }

                    // All 17 tools arrayed evenly around the ring
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let off = QuickToolRingLayout.itemOffset(index: index, count: items.count, radius: ringRadius)
                        ringToolButton(item: item)
                            .offset(x: off.x, y: off.y)
                    }

                    // Dynamic Apple-Glass Center Hub (Select or Live Hovered Tool Preview)
                    centerHub(hoveredItem: hoveredItem)
                }
                .scaleEffect(appeared ? 1.0 : 0.72)
                .opacity(appeared ? 1.0 : 0.0)
                .position(x: center.x, y: center.y)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.20, dampingFraction: 0.78)) {
                appeared = true
            }
        }
        .onDisappear {
            appeared = false
            hoveredID = nil
        }
    }

    private func ringToolButton(item: QuickToolRingEntry) -> some View {
        let isHovered = hoveredID == item.id
        return Button {
            item.action()
            viewModel.dismissQuickToolRing()
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    Circle()
                        .fill(
                            item.isActive
                                ? item.accent
                                : (isHovered ? item.accent.opacity(0.24) : Color.primary.opacity(0.06))
                        )
                        .frame(width: 34, height: 34)
                        .overlay(
                            Circle().strokeBorder(
                                (item.isActive || isHovered) ? item.accent.opacity(0.85) : Color.primary.opacity(0.12),
                                lineWidth: (item.isActive || isHovered) ? 1.4 : 0.75
                            )
                        )
                    Image(systemName: item.symbol)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(item.isActive ? Color.white : (isHovered ? item.accent : Color.primary))
                }
                Text(item.shortLabel)
                    .font(.system(size: 8.5, weight: (isHovered || item.isActive) ? .bold : .medium, design: .rounded))
                    .foregroundStyle(item.isActive || isHovered ? item.accent : .primary)
                    .lineLimit(1)
            }
            .frame(width: 48, height: 48)
            .scaleEffect(isHovered ? 1.16 : 1.0)
            .opacity(item.isDisabled ? 0.34 : 1.0)
            .animation(.spring(response: 0.16, dampingFraction: 0.76), value: isHovered)
        }
        .buttonStyle(.plain)
        .disabled(item.isDisabled)
        .onHover { inside in
            hoveredID = inside ? item.id : (hoveredID == item.id ? nil : hoveredID)
        }
        .help(item.shortcut != nil ? "\(item.fullTitle) (\(item.shortcut!))" : item.fullTitle)
    }

    private func centerHub(hoveredItem: QuickToolRingEntry?) -> some View {
        let isSelectActive = viewModel.toolMode == .select
        return Button {
            viewModel.exitToSelectMode()
            viewModel.dismissQuickToolRing()
        } label: {
            VStack(spacing: 3) {
                if let hov = hoveredItem {
                    Image(systemName: hov.symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(hov.accent)
                    Text(hov.fullTitle)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let key = hov.shortcut {
                        Text(key)
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(hov.accent.opacity(0.18), in: Capsule())
                            .foregroundStyle(hov.accent)
                    }
                } else {
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(isSelectActive ? Color.accentColor : Color.primary)
                    Text("Select")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text("⌘ ⌘")
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .frame(width: 96, height: 96)
            .background(.regularMaterial, in: Circle())
            .overlay(
                Circle().strokeBorder(
                    (hoveredItem?.accent ?? (isSelectActive ? Color.accentColor : Color.primary)).opacity(0.45),
                    lineWidth: 1.25
                )
            )
            .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
        .help("Click for Select tool, or double-tap ⌘ / Esc to close")
    }
}
