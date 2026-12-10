import AppKit
import Ezy3DCore
import simd
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Sketch Me Mode Chooser Overlay (2D Free Sketch vs 2.5D Beta)

struct SketchMeModeChooserOverlay: View {
    @ObservedObject var viewModel: StudioViewModel

    private var doc: SketchDocument { viewModel.document.sketchStudio }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.16)) {
                        viewModel.showSketchMeModeChooser = false
                    }
                }

            VStack(spacing: 18) {
                // Header
                HStack(alignment: .center) {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.pink.opacity(0.85), Color.indigo.opacity(0.85)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 36, height: 36)
                            Image(systemName: "pencil.and.outline")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sketch Me")
                                .font(.system(size: 17, weight: .bold))
                            Text("Choose how you want to sketch your 3D idea")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            viewModel.showSketchMeModeChooser = false
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])
                }

                // Two Mode Cards
                HStack(spacing: 14) {
                    modeCard(
                        mode: .free2D,
                        icon: "scribble.variable",
                        title: "2D Free Sketch",
                        badge: "FAST · FOR AI",
                        badgeColor: .cyan,
                        accent: .cyan,
                        tagline: "Draw each side freely like pen on paper — no CAD setup.",
                        bullets: [
                            "Sketch Top, Front, Right, Left, Back & Bottom freely",
                            "Write sizes as quick notes — or let AI decide sizes",
                            "Send all drawn sides straight to ezy3D AI or MCP"
                        ],
                        existingStatus: free2DStatusText,
                        ctaTitle: "Open 2D Sketch"
                    )

                    modeCard(
                        mode: .cad25D,
                        icon: "cube.transparent",
                        title: "2.5D CAD Studio",
                        badge: "2.5D BETA",
                        badgeColor: .orange,
                        accent: .indigo,
                        tagline: "Exact millimeter multi-sketch CAD with 3D Angled view.",
                        bullets: [
                            "Draw shapes, Holes, Screws, Gears & Hinges in mm",
                            "Draw directly on 3D Angled view & link parts with arrows",
                            "Offline Build to 3D Engine + ezy3D AI / MCP"
                        ],
                        existingStatus: cad25DStatusText,
                        ctaTitle: "Open 2.5D Beta"
                    )
                }
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("You can switch between 2D and 2.5D anytime from the top bar without losing your drawings.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(22)
            .frame(width: 650)
            .fixedSize(horizontal: false, vertical: true)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.38), radius: 34, y: 14)
        }
    }

    private var free2DStatusText: String? {
        let sides = doc.free2D.drawnSides.count
        let notes = doc.free2D.totalNoteCount
        guard sides > 0 else { return nil }
        return "\(sides) side\(sides == 1 ? "" : "s") drawn" + (notes > 0 ? " · \(notes) note\(notes == 1 ? "" : "s")" : "")
    }

    private var cad25DStatusText: String? {
        guard doc.hasAny25DContent else { return nil }
        return "\(doc.sketches.count) sketch\(doc.sketches.count == 1 ? "" : "es") · \(doc.totalItemCount) item\(doc.totalItemCount == 1 ? "" : "s")"
    }

    private func modeCard(
        mode: SketchStudioMode,
        icon: String,
        title: String,
        badge: String,
        badgeColor: Color,
        accent: Color,
        tagline: String,
        bullets: [String],
        existingStatus: String?,
        ctaTitle: String
    ) -> some View {
        Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                viewModel.openSketchMe(mode: mode)
            }
        } label: {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(accent.opacity(0.18))
                            .frame(width: 36, height: 36)
                        Image(systemName: icon)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(accent)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(title)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.primary)
                        }
                        Text(badge)
                            .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(badgeColor.opacity(0.20), in: Capsule())
                            .overlay(Capsule().strokeBorder(badgeColor.opacity(0.50), lineWidth: 0.8))
                            .foregroundStyle(badgeColor)
                    }
                    Spacer()
                }

                Text(tagline)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(bullets, id: \.self) { b in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(accent)
                                .padding(.top, 2)
                            Text(b)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Spacer(minLength: 4)

                if let status = existingStatus {
                    HStack(spacing: 5) {
                        Circle().fill(accent).frame(width: 6, height: 6)
                        Text(status)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(accent.opacity(0.12), in: Capsule())
                }

                HStack {
                    Text(ctaTitle)
                        .font(.system(size: 12, weight: .bold))
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 248, maxHeight: 274, alignment: .topLeading)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(accent.opacity(0.32), lineWidth: 1.2)
            )
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 2D Free Sketch Tools & Tabs

private enum Free2DTool: String, CaseIterable, Identifiable {
    case pen
    case line
    case box
    case circle
    case arrow
    case note
    case eraser

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pen:    return "Pen"
        case .line:   return "Line"
        case .box:    return "Box"
        case .circle: return "Circle"
        case .arrow:  return "Arrow"
        case .note:   return "Size / Note"
        case .eraser: return "Eraser"
        }
    }

    var icon: String {
        switch self {
        case .pen:    return "pencil.tip"
        case .line:   return "line.diagonal"
        case .box:    return "rectangle"
        case .circle: return "circle"
        case .arrow:  return "arrow.up.right"
        case .note:   return "ruler"
        case .eraser: return "eraser"
        }
    }

    var accent: Color {
        switch self {
        case .pen:    return .cyan
        case .line:   return .blue
        case .box:    return .blue
        case .circle: return .blue
        case .arrow:  return .purple
        case .note:   return .orange
        case .eraser: return .red
        }
    }
}

private enum Free2DTab: Equatable, Hashable {
    case side(SketchViewPlane)
    case allSides

    var plane: SketchViewPlane? {
        if case .side(let p) = self { return p }
        return nil
    }
}

// MARK: - 2D Free Sketch Multi-Side Studio Workspace

struct Free2DSketchWorkspaceView: View {
    @ObservedObject var viewModel: StudioViewModel

    @State private var activeTab: Free2DTab = .side(.top)
    @State private var activeTool: Free2DTool = .pen
    @State private var strokeColor: Free2DStrokeColor = .skyBlue
    @State private var penWidth: Double = 4.0

    // Live drawing & partial brush eraser state (normalized 0...1 points on current canvas)
    @State private var activePoints: [SIMD2<Double>] = []
    @State private var erasedInCurrentDrag: Bool = false
    @State private var lastEraserNormPt: SIMD2<Double>? = nil
    @State private var eraserCursorPt: CGPoint? = nil

    // Note creation / editing
    @State private var pendingNotePos: SIMD2<Double>? = nil
    @State private var noteTextDraft: String = ""
    @State private var noteIsDimensionDraft: Bool = true
    @State private var draggingNoteID: UUID? = nil

    // Quick inline sidebar note composer
    @State private var quickSidebarNoteText: String = ""
    @State private var quickSidebarIsDim: Bool = true

    // Photo drop & decoded image cache
    @State private var isDropTargeted: Bool = false
    @State private var decodedImages: [UUID: NSImage] = [:]

    private var pad: Free2DSketchDocument {
        viewModel.document.sketchStudio.free2D
    }

    private var activePlane: SketchViewPlane {
        activeTab.plane ?? .top
    }

    private var activeSheet: Free2DSideSheet {
        pad.sheet(for: activePlane)
    }

    var body: some View {
        VStack(spacing: 0) {
            topHeaderBar
            Divider()
            HStack(spacing: 0) {
                if activeTab == .allSides {
                    allSidesStoryboardView
                } else {
                    singleSideCanvasWorkspace(plane: activePlane)
                }
                Divider()
                rightSendSidebar
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { refreshImageCache() }
        .onChange(of: pad.totalImageCount) { _, _ in refreshImageCache() }
        .sheet(isPresented: Binding(
            get: { pendingNotePos != nil },
            set: { if !$0 { pendingNotePos = nil } }
        )) {
            noteCreationSheet
        }
    }

    // MARK: - Top Header Bar

    private var topHeaderBar: some View {
        HStack(spacing: 10) {
            // Brand + Mode Switcher
            HStack(spacing: 8) {
                Image(systemName: "scribble.variable")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.cyan)
                Text("Sketch Me")
                    .font(.system(size: 13, weight: .bold))

                // Instant 2D <-> 2.5D Beta mode switcher
                HStack(spacing: 2) {
                    modeSwitchButton(mode: .free2D, label: "2D", accent: .cyan)
                    modeSwitchButton(mode: .cad25D, label: "2.5D Beta", accent: .orange)
                }
                .padding(2)
                .background(Color.primary.opacity(0.08), in: Capsule())
            }
            .padding(.leading, 4)

            // Undo / Redo (⌘Z / ⇧⌘Z)
            HStack(spacing: 2) {
                Button { viewModel.undoSketchMe() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 24)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canUndoSketch)
                .opacity(viewModel.canUndoSketch ? 1.0 : 0.35)
                .help("Undo (⌘Z)")

                Button { viewModel.redoSketchMe() } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 24)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canRedoSketch)
                .opacity(viewModel.canRedoSketch ? 1.0 : 0.35)
                .help("Redo (⇧⌘Z)")
            }

            Spacer(minLength: 6)

            // Side Selector Tabs: Top | Front | Right | Left | Back | Bottom | All Sides
            HStack(spacing: 2) {
                ForEach(SketchViewPlane.allCases) { plane in
                    let isSelected = activeTab == .side(plane)
                    let sheet = pad.sheet(for: plane)
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            activeTab = .side(plane)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(plane.displayName)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            if sheet.referenceImage != nil {
                                Image(systemName: "photo.fill")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(isSelected ? .white.opacity(0.9) : .cyan)
                            } else if sheet.hasContent {
                                Circle()
                                    .fill(isSelected ? Color.white : Color.cyan)
                                    .frame(width: 5.5, height: 5.5)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isSelected ? Color.cyan : Color.clear, in: Capsule())
                        .foregroundStyle(isSelected ? Color.black.opacity(0.92) : Color.primary)
                    }
                    .buttonStyle(.plain)
                }

                Divider().frame(height: 15).padding(.horizontal, 4)

                let isAll = activeTab == .allSides
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) { activeTab = .allSides }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.grid.3x2.fill")
                            .font(.system(size: 10.5))
                        Text("All Sides")
                            .font(.system(size: 11.5, weight: isAll ? .semibold : .medium))
                        if !pad.drawnSides.isEmpty {
                            Text("\(pad.drawnSides.count)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background((isAll ? Color.white.opacity(0.25) : Color.cyan.opacity(0.2)), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(isAll ? Color.indigo : Color.clear, in: Capsule())
                    .foregroundStyle(isAll ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
            }
            .padding(3)
            .background(Color.primary.opacity(0.06), in: Capsule())

            Spacer(minLength: 6)

            // Header Action Buttons
            HStack(spacing: 6) {
                Button {
                    viewModel.sendSketchMeToAI()
                } label: {
                    Label("Send to AI", systemImage: "sparkles")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(Color.purple.opacity(0.22), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.purple.opacity(0.55), lineWidth: 1))
                        .foregroundStyle(.purple)
                }
                .buttonStyle(.plain)
                .disabled(!pad.hasAnyContent)
                .opacity(pad.hasAnyContent ? 1.0 : 0.45)

                Button {
                    viewModel.saveSketchMeForMCP(copyPromptToClipboard: true)
                } label: {
                    Label("Save for MCP", systemImage: "network")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(Color.green.opacity(0.18), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.green.opacity(0.5), lineWidth: 1))
                        .foregroundStyle(.green)
                }
                .buttonStyle(.plain)
                .help("Save all drawn 2D sides for MCP get_sketch and copy prompt to clipboard")

                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        viewModel.closeSketchMe()
                    }
                } label: {
                    Text("Done")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5.5)
                        .background(Color.primary.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func modeSwitchButton(mode: SketchStudioMode, label: String, accent: Color) -> some View {
        let isActive = viewModel.document.sketchStudio.studioMode == mode
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                viewModel.switchSketchStudioMode(to: mode)
            }
        } label: {
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(isActive ? accent.opacity(0.25) : Color.clear, in: Capsule())
                .overlay(Capsule().strokeBorder(isActive ? accent.opacity(0.7) : Color.clear, lineWidth: 0.9))
                .foregroundStyle(isActive ? accent : .secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Single-Side Freehand Drawing Canvas

    private func singleSideCanvasWorkspace(plane: SketchViewPlane) -> some View {
        let sheet = pad.sheet(for: plane)
        return GeometryReader { geo in
            let size = geo.size
            ZStack {
                // Interactive Dot-Paper Drawing Surface
                Canvas { ctx, sz in
                    drawFree2DCanvas(ctx: &ctx, size: sz, sheet: sheet, showActiveStroke: true)
                }
                .background(Color(red: 0.088, green: 0.095, blue: 0.116))
                .gesture(canvasDragGesture(canvasSize: size, plane: plane))
                .onTapGesture { loc in
                    handleCanvasTap(at: loc, canvasSize: size, plane: plane)
                }
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc):
                        eraserCursorPt = (activeTool == .eraser) ? loc : nil
                    case .ended:
                        eraserCursorPt = nil
                    }
                }
                .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
                    handleDroppedImage(providers: providers, plane: plane)
                }

                // Live circular partial-eraser brush preview ring
                if activeTool == .eraser, let cur = eraserCursorPt {
                    let radiusPx = CGFloat(eraserRadiusNorm) * max(1, size.height)
                    Circle()
                        .fill(Color.red.opacity(0.14))
                        .overlay(Circle().strokeBorder(Color.red.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                        .frame(width: radiusPx * 2, height: radiusPx * 2)
                        .position(cur)
                        .allowsHitTesting(false)
                }

                // Draggable Note & Size Pills Overlay (click to delete or drag to reposition!)
                ForEach(sheet.notes) { note in
                    noteChipOverlay(note: note, plane: plane, canvasSize: size)
                }

                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.cyan, style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
                        .background(Color.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(
                            Label("Drop Photo onto \(plane.displayName) Side", systemImage: "photo.badge.plus")
                                .font(.system(size: 15, weight: .bold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(.regularMaterial, in: Capsule())
                        )
                        .padding(16)
                }

                // Helpful centered hint when side is blank
                if !sheet.hasContent && activePoints.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "scribble.variable")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(.cyan.opacity(0.45))
                        Text("Draw the \(plane.displayName) side freely")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                        Text("Sketch shapes with Pen, Box, or Circle · Drop size notes anywhere — or leave sizes to AI")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.32))
                    }
                    .allowsHitTesting(false)
                }

                // Top HUD + Bottom Floating Tool Dock
                VStack {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Text("\(plane.shortLabel) SIDE")
                                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(.cyan)
                            Text("· Freehand 2D")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())

                        Button {
                            viewModel.importReferenceImageForFree2D(plane: plane)
                        } label: {
                            Label("Photo", systemImage: "photo.badge.plus")
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(.regularMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Import a photo to trace on the \(plane.displayName) side")

                        Button {
                            viewModel.capture3DSnapshotForFree2D(plane: plane)
                        } label: {
                            Label("Trace 3D", systemImage: "camera.viewfinder")
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(.regularMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Snapshot your live 3D model from \(plane.displayName) to draw edits over it")

                        Button {
                            viewModel.pasteReferenceImageForFree2D(plane: plane)
                        } label: {
                            Label("Paste", systemImage: "doc.on.clipboard")
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(.regularMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut("v", modifiers: .command)

                        if sheet.referenceImage != nil {
                            Button {
                                viewModel.updateSketchStudio { doc in
                                    doc.free2D.mutateSheet(for: plane) { $0.referenceImage = nil }
                                }
                            } label: {
                                Label("Remove Photo", systemImage: "photo.badge.minus")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.red)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(.regularMaterial, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer()

                        if sheet.hasContent {
                            Button {
                                viewModel.updateSketchStudio { $0.free2D.clearSide(plane) }
                                viewModel.showToast("Cleared \(plane.displayName) side (⌘Z to undo)")
                            } label: {
                                Label("Clear \(plane.displayName)", systemImage: "trash")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.red)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(.regularMaterial, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(12)

                    Spacer()

                    floatingToolDock
                        .padding(.bottom, 12)
                }
            }
        }
    }

    private func noteChipOverlay(note: Free2DNote, plane: SketchViewPlane, canvasSize: CGSize) -> some View {
        let accent: Color = note.isDimension ? .orange : .pink
        let pos = CGPoint(x: CGFloat(note.position.x) * canvasSize.width, y: CGFloat(note.position.y) * canvasSize.height)

        return HStack(spacing: 4) {
            Image(systemName: note.isDimension ? "ruler.fill" : "note.text")
                .font(.system(size: 9.5, weight: .bold))
            Text(note.text)
                .font(.system(size: 11, weight: .bold))
                .lineLimit(1)
            Button {
                viewModel.updateSketchStudio { doc in
                    doc.free2D.mutateSheet(for: plane) { s in
                        s.notes.removeAll { $0.id == note.id }
                    }
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(accent.opacity(0.85))
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(accent)
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .background(Color(red: 0.12, green: 0.11, blue: 0.14).opacity(0.92), in: Capsule())
        .overlay(Capsule().strokeBorder(accent.opacity(0.85), lineWidth: 1.2))
        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
        .position(
            x: min(max(60, pos.x), max(60, canvasSize.width - 60)),
            y: min(max(50, pos.y), max(50, canvasSize.height - 64))
        )
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { val in
                    if draggingNoteID != note.id {
                        draggingNoteID = note.id
                        viewModel.recordSketchUndo()
                    }
                    let nx = min(0.96, max(0.04, Double(val.location.x / max(1, canvasSize.width))))
                    let ny = min(0.94, max(0.06, Double(val.location.y / max(1, canvasSize.height))))
                    viewModel.updateSketchStudio(recordUndo: false) { doc in
                        doc.free2D.mutateSheet(for: plane) { s in
                            if let idx = s.notes.firstIndex(where: { $0.id == note.id }) {
                                s.notes[idx].position = SIMD2(nx, ny)
                            }
                        }
                    }
                }
                .onEnded { _ in draggingNoteID = nil }
        )
    }

    private var eraserRadiusNorm: Double {
        if penWidth <= 2.8 { return 0.016 }
        if penWidth >= 6.0 { return 0.048 }
        return 0.028
    }

    private var floatingToolDock: some View {
        VStack(spacing: 6) {
            // Row 1: Semantic CAD Color System (matches 2.5D color legend!)
            HStack(spacing: 4) {
                ForEach(Free2DStrokeColor.allCases) { col in
                    let isSel = strokeColor == col && activeTool != .eraser
                    let c = swiftColor(col)
                    Button {
                        strokeColor = col
                        if activeTool == .eraser || activeTool == .note {
                            activeTool = (col == .violet) ? .arrow : .pen
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: col.symbolName)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(c)
                            Text(col.cadRoleShort)
                                .font(.system(size: 10, weight: isSel ? .bold : .medium))
                                .lineLimit(1)
                                .foregroundStyle(isSel ? c : Color.primary.opacity(0.82))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(isSel ? c.opacity(0.20) : Color.primary.opacity(0.05), in: Capsule())
                        .overlay(Capsule().strokeBorder(isSel ? c.opacity(0.85) : Color.clear, lineWidth: 1.1))
                    }
                    .buttonStyle(.plain)
                    .help("\(col.displayName) — \(col.cadRoleMeaning)")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.11), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 10, y: 3)

            // Row 2: Drawing Tools + Stroke/Eraser Size
            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    ForEach(Free2DTool.allCases) { tool in
                        let isSelected = activeTool == tool
                        let toolTint: Color = {
                            if tool == .eraser { return .red }
                            if tool == .note { return .orange }
                            return swiftColor(strokeColor)
                        }()
                        Button {
                            activeTool = tool
                            if tool == .arrow && (strokeColor == .skyBlue || strokeColor == .inkWhite) {
                                strokeColor = .violet
                            }
                            if tool != .eraser { eraserCursorPt = nil }
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: tool.icon)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(tool.label)
                                    .font(.system(size: 9, weight: isSelected ? .bold : .medium))
                                    .lineLimit(1)
                            }
                            .frame(minWidth: 48, minHeight: 36)
                            .padding(.horizontal, 4)
                            .background(
                                isSelected ? toolTint.opacity(0.22) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(isSelected ? toolTint : Color.clear, lineWidth: 1.2)
                            )
                            .foregroundStyle(isSelected ? toolTint : Color.primary.opacity(0.88))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().frame(height: 26)

                // Pen & Eraser Brush Size (S / M / L)
                HStack(spacing: 3) {
                    ForEach([(2.2, "S"), (4.0, "M"), (7.2, "L")], id: \.1) { widthVal, label in
                        let isSel = abs(penWidth - widthVal) < 0.8
                        let sizeAccent: Color = activeTool == .eraser ? .red : swiftColor(strokeColor)
                        Button {
                            penWidth = widthVal
                        } label: {
                            Text(label)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .frame(width: 24, height: 24)
                                .background(isSel ? sizeAccent.opacity(0.24) : Color.primary.opacity(0.06), in: Circle())
                                .overlay(Circle().strokeBorder(isSel ? sizeAccent.opacity(0.75) : Color.clear, lineWidth: 1))
                                .foregroundStyle(isSel ? sizeAccent : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help(activeTool == .eraser ? "Eraser brush size (\(label))" : "Pen width (\(label))")
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.28), radius: 14, y: 5)
        }
    }

    // MARK: - All Sides 2×3 Storyboard Overview

    private var allSidesStoryboardView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("All 6 Sides — Visual Review")
                            .font(.system(size: 15, weight: .bold))
                        Text("Click any side to draw or add size notes. Every drawn side is sent together to AI / MCP.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if pad.hasAnyContent {
                        Button {
                            viewModel.updateSketchStudio { $0.free2D.clearAll() }
                            viewModel.showToast("Cleared all 2D sides (⌘Z to undo)")
                        } label: {
                            Label("Clear All Sides", systemImage: "trash")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.red)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.red.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(SketchViewPlane.allCases) { plane in
                        let sheet = pad.sheet(for: plane)
                        VStack(spacing: 0) {
                            HStack(spacing: 6) {
                                Text(plane.shortLabel)
                                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                                    .foregroundStyle(sheet.hasContent ? .cyan : .secondary)
                                Spacer()
                                if sheet.hasContent {
                                    Text("\(sheet.strokes.count)s · \(sheet.notes.count)n")
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    Button {
                                        viewModel.updateSketchStudio { $0.free2D.clearSide(plane) }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.red.opacity(0.8))
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    Text("Empty")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.05))

                            Canvas { ctx, sz in
                                drawFree2DCanvas(ctx: &ctx, size: sz, sheet: sheet, showActiveStroke: false, compact: true)
                            }
                            .frame(height: 178)
                            .background(Color(red: 0.088, green: 0.095, blue: 0.116))
                            .overlay {
                                if !sheet.hasContent {
                                    Text("Click to draw \(plane.displayName)")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.28))
                                }
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(sheet.hasContent ? Color.cyan.opacity(0.50) : Color.primary.opacity(0.10), lineWidth: 1.2)
                        )
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                activeTab = .side(plane)
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.075, green: 0.080, blue: 0.098))
    }

    // MARK: - Compact Right Send-to-AI & Size Notes Sidebar

    private func shortPolicyLabel(_ p: Free2DSizePolicy) -> String {
        switch p {
        case .mixNotesAndAI: return "Notes + AI"
        case .aiDecides:     return "AI Decides"
        case .followNotes:   return "My Notes"
        }
    }

    private var rightSendSidebar: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 13) {
                // 1. Sizing Policy (Custom compact 3-pill selector — never overflows!)
                VStack(alignment: .leading, spacing: 6) {
                    Label("DIMENSIONS & SIZING", systemImage: "ruler")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 3) {
                        ForEach(Free2DSizePolicy.allCases) { p in
                            let isSel = pad.sizePolicy == p
                            Button {
                                viewModel.updateSketchStudio(recordUndo: false) { $0.free2D.sizePolicy = p }
                            } label: {
                                Text(shortPolicyLabel(p))
                                    .font(.system(size: 10, weight: isSel ? .bold : .medium))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5.5)
                                    .background(isSel ? Color.purple : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .foregroundStyle(isSel ? Color.white : Color.primary.opacity(0.85))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                    Text(pad.sizePolicy.guidanceText)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()

                // 2. Overall Object Description
                VStack(alignment: .leading, spacing: 6) {
                    Label("WHAT ARE YOU BUILDING?", systemImage: "text.bubble")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)

                    TextEditor(text: Binding(
                        get: { pad.overallIdea },
                        set: { txt in
                            viewModel.updateSketchStudio(recordUndo: false) { $0.free2D.overallIdea = txt }
                        }
                    ))
                    .font(.system(size: 11.5))
                    .scrollContentBackground(.hidden)
                    .frame(height: 62)
                    .padding(6)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))

                    Text("Optional — e.g. \"Phone stand with USB slot\"")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()

                // 3. Active Side Size & Feature Notes
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label("\(activePlane.shortLabel) SIDE NOTES", systemImage: "note.text")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(activeSheet.notes.count)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    // Quick Add field
                    HStack(spacing: 5) {
                        Button {
                            quickSidebarIsDim.toggle()
                        } label: {
                            Image(systemName: quickSidebarIsDim ? "ruler.fill" : "note.text")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(quickSidebarIsDim ? .orange : .pink)
                                .frame(width: 24, height: 24)
                                .background((quickSidebarIsDim ? Color.orange : Color.pink).opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .help(quickSidebarIsDim ? "Size / Dimension note" : "General feature note")

                        TextField(quickSidebarIsDim ? "e.g. 120 mm wide" : "e.g. hollow with lid", text: $quickSidebarNoteText)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                            .onSubmit { addQuickSidebarNote() }

                        Button {
                            addQuickSidebarNote()
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(.cyan)
                        }
                        .buttonStyle(.plain)
                        .disabled(quickSidebarNoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    // 1-Tap Quick Feature Chips (2 clean columns — zero truncation!)
                    let quickChips: [(String, String, Bool)] = [
                        ("Hollow + Lid", "Hollow + Lid", false),
                        ("Honeycomb", "Honeycomb here", false),
                        ("Round Edges", "Round edges", false),
                        ("USB-C Slot", "USB-C slot", false),
                        ("M4 Hole", "M4 screw hole", true),
                        ("Cable Slot", "Cable passthrough", false)
                    ]
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                        ForEach(quickChips, id: \.0) { label, noteValue, isDim in
                            Button {
                                appendNote(text: noteValue, isDimension: isDim, plane: activePlane, pos: smartNewNotePos(for: activeSheet))
                            } label: {
                                Text("+ \(label)")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 4)
                                    .frame(maxWidth: .infinity)
                                    .background(Color.primary.opacity(0.07), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !activeSheet.notes.isEmpty {
                        VStack(spacing: 4) {
                            ForEach(activeSheet.notes) { note in
                                HStack(spacing: 6) {
                                    Image(systemName: note.isDimension ? "ruler.fill" : "note.text")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(note.isDimension ? .orange : .pink)
                                    Text(note.text)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .lineLimit(2)
                                    Spacer(minLength: 4)
                                    Button {
                                        viewModel.updateSketchStudio { doc in
                                            doc.free2D.mutateSheet(for: activePlane) { s in
                                                s.notes.removeAll { $0.id == note.id }
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.red.opacity(0.75))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
                            }
                        }
                    }
                }

                Divider()

                // 4. Drawn Sides Checklist (6 clickable chips)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("SIDES INCLUDED", systemImage: "cube")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(pad.drawnSides.count) / 6")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.cyan)
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                        ForEach(SketchViewPlane.allCases) { plane in
                            let sheet = pad.sheet(for: plane)
                            let isCur = activeTab == .side(plane)
                            Button {
                                activeTab = .side(plane)
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: sheet.hasContent ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 9))
                                        .foregroundStyle(sheet.hasContent ? .cyan : .secondary.opacity(0.5))
                                    Text(plane.displayName)
                                        .font(.system(size: 10, weight: isCur ? .bold : .medium))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(
                                    isCur ? Color.cyan.opacity(0.20) : Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 7)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .strokeBorder(isCur ? Color.cyan.opacity(0.7) : Color.clear, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

                // 5. Send Actions
                VStack(spacing: 7) {
                    Button {
                        viewModel.sendSketchMeToAI()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .bold))
                            Text("Send All Sides to ezy3D AI")
                                .font(.system(size: 11.5, weight: .bold))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.purple, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(!pad.hasAnyContent)
                    .opacity(pad.hasAnyContent ? 1.0 : 0.45)

                    HStack(spacing: 6) {
                        Button {
                            viewModel.saveSketchMeForMCP(copyPromptToClipboard: false)
                        } label: {
                            Label("Save MCP", systemImage: "network")
                                .font(.system(size: 10.5, weight: .semibold))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(Color.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                                .foregroundStyle(.green)
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.saveSketchMeForMCP(copyPromptToClipboard: true)
                        } label: {
                            Label("Copy Prompt", systemImage: "doc.on.doc")
                                .font(.system(size: 10.5, weight: .semibold))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(Color.cyan.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                                .foregroundStyle(.cyan)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(12)
            .frame(width: 280, alignment: .leading)
        }
        .frame(width: 280)
        .clipped()
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    // MARK: - Note / Size Creation Sheet

    private var noteCreationSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: noteIsDimensionDraft ? "ruler.fill" : "note.text")
                    .foregroundStyle(noteIsDimensionDraft ? .orange : .pink)
                Text("Add Size or Note (\(activePlane.displayName) Side)")
                    .font(.system(size: 14, weight: .bold))
                Spacer()
            }

            Picker("Type", selection: $noteIsDimensionDraft) {
                Text("📏 Size / Dimension").tag(true)
                Text("💬 Feature Note").tag(false)
            }
            .pickerStyle(.segmented)

            TextField(
                noteIsDimensionDraft ? "e.g. 120 mm wide, Ø 8 mm hole, 30 mm tall" : "e.g. hollow with lid, honeycomb here, smooth curves",
                text: $noteTextDraft
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12.5))
            .onSubmit { commitPendingNote() }

            // Quick preset buttons
            let presets = noteIsDimensionDraft
                ? ["100 mm", "80 mm", "50 mm", "30 mm", "Ø 10 mm", "M4 hole"]
                : ["Hollow + lid", "Honeycomb here", "Cutout hole", "Round corners", "Snap fit", "Flat bottom"]
            HStack(spacing: 5) {
                ForEach(presets, id: \.self) { p in
                    Button(p) {
                        noteTextDraft = p
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    pendingNotePos = nil
                    noteTextDraft = ""
                }
                Button("Add") {
                    commitPendingNote()
                }
                .buttonStyle(.borderedProminent)
                .tint(noteIsDimensionDraft ? .orange : .pink)
                .disabled(noteTextDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 410)
    }

    // MARK: - Canvas Rendering

    private func drawFree2DCanvas(
        ctx: inout GraphicsContext,
        size: CGSize,
        sheet: Free2DSideSheet,
        showActiveStroke: Bool,
        compact: Bool = false
    ) {
        // Subtle dot paper
        let step: CGFloat = compact ? 18 : 28
        var dots = Path()
        var gx = step * 0.5
        while gx < size.width {
            var gy = step * 0.5
            while gy < size.height {
                dots.addEllipse(in: CGRect(x: gx - 0.8, y: gy - 0.8, width: 1.6, height: 1.6))
                gy += step
            }
            gx += step
        }
        ctx.fill(dots, with: .color(.white.opacity(0.08)))

        // Optional Reference Image Underlay
        if let ref = sheet.referenceImage, ref.isVisible, let nsImg = decodedImages[ref.id] {
            let imgW = max(1.0, Double(ref.pixelWidth))
            let imgH = max(1.0, Double(ref.pixelHeight))
            let imgAspect = CGFloat(imgW / imgH)
            let canvasAspect = size.width / max(1, size.height)
            let drawRect: CGRect
            if imgAspect > canvasAspect {
                let w = size.width * 0.90
                let h = w / imgAspect
                drawRect = CGRect(x: (size.width - w) * 0.5, y: (size.height - h) * 0.5, width: w, height: h)
            } else {
                let h = size.height * 0.90
                let w = h * imgAspect
                drawRect = CGRect(x: (size.width - w) * 0.5, y: (size.height - h) * 0.5, width: w, height: h)
            }
            ctx.drawLayer { layer in
                layer.opacity = ref.opacity
                layer.draw(Image(nsImage: nsImg), in: drawRect)
            }
        }

        let scale: CGFloat = compact ? 0.58 : 1.0

        // Existing strokes
        for stroke in sheet.strokes {
            drawStroke(ctx: &ctx, stroke: stroke, size: size, widthScale: scale)
        }

        // Compact overview also paints tiny note badges right inside the canvas
        if compact {
            for note in sheet.notes {
                let p = CGPoint(x: CGFloat(note.position.x) * size.width, y: CGFloat(note.position.y) * size.height)
                let col: Color = note.isDimension ? .orange : .pink
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(col))
                let t = Text(note.text)
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(col)
                ctx.draw(t, at: CGPoint(x: min(size.width - 36, max(36, p.x + 14)), y: max(12, p.y - 6)))
            }
        }

        // Live preview stroke while drawing
        if showActiveStroke && !activePoints.isEmpty {
            let kind: Free2DStrokeKind
            switch activeTool {
            case .pen:    kind = .freehand
            case .line:   kind = .line
            case .box:    kind = .rectangle
            case .circle: kind = .circle
            case .arrow:  kind = .arrow
            default:      return
            }
            let preview = Free2DStroke(kind: kind, points: activePoints, color: strokeColor, lineWidth: penWidth)
            drawStroke(ctx: &ctx, stroke: preview, size: size, widthScale: 1.0)
        }
    }

    private func drawStroke(ctx: inout GraphicsContext, stroke: Free2DStroke, size: CGSize, widthScale: CGFloat) {
        guard !stroke.points.isEmpty else { return }
        func pt(_ p: SIMD2<Double>) -> CGPoint {
            CGPoint(x: CGFloat(p.x) * size.width, y: CGFloat(p.y) * size.height)
        }
        let col = swiftColor(stroke.color)
        let style = StrokeStyle(lineWidth: max(1.2, CGFloat(stroke.lineWidth) * widthScale), lineCap: .round, lineJoin: .round)

        switch stroke.kind {
        case .freehand:
            if stroke.points.count == 1 {
                let c = pt(stroke.points[0])
                let r = max(1.5, CGFloat(stroke.lineWidth) * widthScale * 0.5)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(col))
            } else {
                var path = Path()
                path.move(to: pt(stroke.points[0]))
                for p in stroke.points.dropFirst() { path.addLine(to: pt(p)) }
                ctx.stroke(path, with: .color(col), style: style)
            }
        case .line:
            if let a = stroke.points.first, let b = stroke.points.last {
                var path = Path()
                path.move(to: pt(a))
                path.addLine(to: pt(b))
                ctx.stroke(path, with: .color(col), style: style)
            }
        case .rectangle:
            if let a = stroke.points.first, let b = stroke.points.last {
                let pa = pt(a), pb = pt(b)
                let r = CGRect(x: min(pa.x, pb.x), y: min(pa.y, pb.y), width: abs(pb.x - pa.x), height: abs(pb.y - pa.y))
                ctx.stroke(Path(r), with: .color(col), style: style)
            }
        case .circle:
            if let a = stroke.points.first, let b = stroke.points.last {
                let pa = pt(a), pb = pt(b)
                let r = CGRect(x: min(pa.x, pb.x), y: min(pa.y, pb.y), width: abs(pb.x - pa.x), height: abs(pb.y - pa.y))
                ctx.stroke(Path(ellipseIn: r), with: .color(col), style: style)
            }
        case .arrow:
            if let a = stroke.points.first, let b = stroke.points.last {
                let pa = pt(a), pb = pt(b)
                var path = Path()
                path.move(to: pa)
                path.addLine(to: pb)
                ctx.stroke(path, with: .color(col), style: style)

                let dx = pb.x - pa.x, dy = pb.y - pa.y
                if hypot(dx, dy) > 6 {
                    let ang = atan2(dy, dx)
                    let hl: CGFloat = 11 * widthScale
                    let sp: CGFloat = 0.45
                    var head = Path()
                    head.move(to: pb)
                    head.addLine(to: CGPoint(x: pb.x - hl * cos(ang - sp), y: pb.y - hl * sin(ang - sp)))
                    head.addLine(to: CGPoint(x: pb.x - hl * cos(ang + sp), y: pb.y - hl * sin(ang + sp)))
                    head.closeSubpath()
                    ctx.fill(head, with: .color(col))
                }
            }
        }
    }

    // MARK: - Gestures & Helpers

    private func normPt(_ pt: CGPoint, size: CGSize) -> SIMD2<Double> {
        SIMD2(
            min(1.0, max(0.0, Double(pt.x / max(1, size.width)))),
            min(1.0, max(0.0, Double(pt.y / max(1, size.height))))
        )
    }

    private func canvasDragGesture(canvasSize: CGSize, plane: SketchViewPlane) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { val in
                let pStart = normPt(val.startLocation, size: canvasSize)
                let pCurr = normPt(val.location, size: canvasSize)

                if activeTool == .eraser {
                    eraserCursorPt = val.location
                    let aspect = Double(max(1, canvasSize.width) / max(1, canvasSize.height))
                    eraseBrushSegment(from: lastEraserNormPt ?? pStart, to: pCurr, plane: plane, aspectRatio: aspect)
                    lastEraserNormPt = pCurr
                    return
                }
                if activeTool == .note { return }

                if activeTool == .pen {
                    if activePoints.isEmpty {
                        activePoints = [pStart]
                    }
                    if let last = activePoints.last, simd_distance(last, pCurr) >= 0.003 {
                        activePoints.append(pCurr)
                    }
                } else {
                    activePoints = [pStart, pCurr]
                }
            }
            .onEnded { val in
                defer {
                    activePoints = []
                    erasedInCurrentDrag = false
                    lastEraserNormPt = nil
                }
                if activeTool == .eraser { return }
                if activeTool == .note {
                    pendingNotePos = normPt(val.location, size: canvasSize)
                    return
                }
                guard !activePoints.isEmpty else { return }

                let kind: Free2DStrokeKind
                switch activeTool {
                case .pen:    kind = .freehand
                case .line:   kind = .line
                case .box:    kind = .rectangle
                case .circle: kind = .circle
                case .arrow:  kind = .arrow
                default:      return
                }

                if kind != .freehand, let a = activePoints.first, let b = activePoints.last, simd_distance(a, b) < 0.008 {
                    return
                }

                let stroke = Free2DStroke(kind: kind, points: activePoints, color: strokeColor, lineWidth: penWidth)
                viewModel.updateSketchStudio { doc in
                    doc.free2D.mutateSheet(for: plane) { $0.strokes.append(stroke) }
                }
            }
    }

    private func handleCanvasTap(at pt: CGPoint, canvasSize: CGSize, plane: SketchViewPlane) {
        let np = normPt(pt, size: canvasSize)
        if activeTool == .note {
            pendingNotePos = np
            return
        }
        if activeTool == .eraser {
            let aspect = Double(max(1, canvasSize.width) / max(1, canvasSize.height))
            eraseBrushSegment(from: np, to: np, plane: plane, aspectRatio: aspect)
            erasedInCurrentDrag = false
            lastEraserNormPt = nil
        }
    }

    /// True partial brush eraser: sweeps circular brush stamps from `fromPt` to `toPt`,
    /// erasing ONLY the portion of each stroke inside the circular brush while keeping the rest intact!
    private func eraseBrushSegment(from fromPt: SIMD2<Double>, to toPt: SIMD2<Double>, plane: SketchViewPlane, aspectRatio: Double) {
        let r = eraserRadiusNorm
        let aScale = max(0.2, aspectRatio)
        let isoDelta = SIMD2((toPt.x - fromPt.x) * aScale, toPt.y - fromPt.y)
        let dist = simd_length(isoDelta)
        let steps = max(1, min(32, Int(ceil(dist / max(0.004, r * 0.45)))))

        var stampCenters: [SIMD2<Double>] = []
        stampCenters.reserveCapacity(steps + 1)
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            stampCenters.append(fromPt + (toPt - fromPt) * t)
        }

        let currentSheet = pad.sheet(for: plane)
        var nextStrokes = currentSheet.strokes
        var didChange = false

        for c in stampCenters {
            var updated: [Free2DStroke] = []
            updated.reserveCapacity(nextStrokes.count)
            for stroke in nextStrokes {
                if stroke.hitTest(normalizedPoint: c, tolerance: r, aspectRatio: aScale) {
                    let remaining = stroke.erasingCircle(center: c, radius: r, aspectRatio: aScale)
                    updated.append(contentsOf: remaining)
                    didChange = true
                } else {
                    updated.append(stroke)
                }
            }
            nextStrokes = updated
        }

        guard didChange else { return }

        if !erasedInCurrentDrag {
            viewModel.recordSketchUndo()
            erasedInCurrentDrag = true
        }
        viewModel.updateSketchStudio(recordUndo: false) { doc in
            doc.free2D.mutateSheet(for: plane) { s in
                s.strokes = nextStrokes
            }
        }
    }

    private func commitPendingNote() {
        let trimmed = noteTextDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let pos = pendingNotePos else { return }
        appendNote(text: trimmed, isDimension: noteIsDimensionDraft, plane: activePlane, pos: pos)
        noteTextDraft = ""
        pendingNotePos = nil
    }

    private func addQuickSidebarNote() {
        let trimmed = quickSidebarNoteText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        appendNote(text: trimmed, isDimension: quickSidebarIsDim, plane: activePlane, pos: smartNewNotePos(for: activeSheet))
        quickSidebarNoteText = ""
    }

    private func smartNewNotePos(for sheet: Free2DSideSheet) -> SIMD2<Double> {
        let count = sheet.notes.count
        let col = count % 3
        let row = (count / 3) % 4
        return SIMD2(0.24 + Double(col) * 0.25, 0.22 + Double(row) * 0.16)
    }

    private func appendNote(text: String, isDimension: Bool, plane: SketchViewPlane, pos: SIMD2<Double>) {
        let note = Free2DNote(position: pos, text: text, isDimension: isDimension)
        viewModel.updateSketchStudio { doc in
            doc.free2D.mutateSheet(for: plane) { $0.notes.append(note) }
        }
    }

    private func swiftColor(_ c: Free2DStrokeColor) -> Color {
        let rgb = c.rgb
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    private func handleDroppedImage(providers: [NSItemProvider], plane: SketchViewPlane) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil),
                   let imgData = try? Data(contentsOf: url) {
                    Task { @MainActor in
                        viewModel.attachReferenceImageDataForFree2D(imgData, fileName: url.lastPathComponent, plane: plane)
                    }
                } else if let url = item as? URL, let imgData = try? Data(contentsOf: url) {
                    Task { @MainActor in
                        viewModel.attachReferenceImageDataForFree2D(imgData, fileName: url.lastPathComponent, plane: plane)
                    }
                }
            }
            return true
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                if let data {
                    Task { @MainActor in
                        viewModel.attachReferenceImageDataForFree2D(data, fileName: "Dropped Image.png", plane: plane)
                    }
                }
            }
            return true
        }
        return false
    }

    private func refreshImageCache() {
        var next = decodedImages
        var activeIDs = Set<UUID>()
        for sheet in pad.sides.values {
            if let img = sheet.referenceImage {
                activeIDs.insert(img.id)
                if next[img.id] == nil, let data = img.decodedData, let nsImg = NSImage(data: data) {
                    next[img.id] = nsImg
                }
            }
        }
        decodedImages = next.filter { activeIDs.contains($0.key) }
    }
}
