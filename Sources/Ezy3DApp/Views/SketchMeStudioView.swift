import AppKit
import Ezy3DCore
import simd
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Sketch Me Studio Tabs & Drawing Tools

private enum SketchStudioTab: Hashable {
    case ortho(SketchViewPlane)
    case angled3D
    case board

    var title: String {
        switch self {
        case .ortho(let p): return p.displayName
        case .angled3D:     return "3D Angled"
        case .board:        return "Board"
        }
    }

    var orthoPlane: SketchViewPlane? {
        if case .ortho(let p) = self { return p }
        return nil
    }
}

private enum SketchDrawTool: String, CaseIterable, Identifiable {
    case select
    case solidRect
    case solidCircle
    case solidFreehand
    case hole
    case screwHole
    case screw
    case gear
    case hinge
    case connect
    case note
    case ruler

    var id: String { rawValue }

    var label: String {
        switch self {
        case .select:        return "Select"
        case .solidRect:     return "Box"
        case .solidCircle:   return "Circle"
        case .solidFreehand: return "Draw"
        case .hole:          return "Hole"
        case .screwHole:     return "Screw Hole"
        case .screw:         return "Screw"
        case .gear:          return "Gear"
        case .hinge:         return "Hinge"
        case .connect:       return "Connect →"
        case .note:          return "Note"
        case .ruler:         return "Scale"
        }
    }

    var icon: String {
        switch self {
        case .select:        return "cursorarrow"
        case .solidRect:     return "rectangle"
        case .solidCircle:   return "circle"
        case .solidFreehand: return "scribble.variable"
        case .hole:          return "circle.dashed"
        case .screwHole:     return "record.circle"
        case .screw:         return "cylinder.split.1x2"
        case .gear:          return "gearshape.fill"
        case .hinge:         return "rectangle.split.2x1"
        case .connect:       return "arrow.up.right"
        case .note:          return "text.bubble"
        case .ruler:         return "ruler"
        }
    }

    var accent: Color {
        switch self {
        case .select:                               return .primary
        case .solidRect, .solidCircle, .solidFreehand: return .blue
        case .hole:                                 return .red
        case .screwHole:                            return .orange
        case .screw:                                return Color(red: 1.0, green: 0.68, blue: 0.18)
        case .gear:                                 return .yellow
        case .hinge:                                return .green
        case .connect:                              return .purple
        case .note:                                 return .pink
        case .ruler:                                return .cyan
        }
    }
}

// MARK: - Main Dedicated Sketch Me 2.5D Studio (Option A + Live 3D Angled View + Multi-Sketch Board)

struct SketchMeStudioView: View {
    @ObservedObject var viewModel: StudioViewModel

    @State private var activeTab: SketchStudioTab = .ortho(.top)
    @State private var activeSketchID: UUID = UUID()
    @State private var selectedItemID: UUID? = nil
    @State private var selectedConnectionID: UUID? = nil
    @State private var activeTool: SketchDrawTool = .solidRect

    // 2D Orthographic Canvas pan/zoom state (mm <-> screen px)
    @State private var canvasPan: CGSize = .zero
    @State private var pxPerMM: CGFloat = 4.2
    @State private var dragStartUV: SIMD2<Double>? = nil
    @State private var dragCurrentUV: SIMD2<Double>? = nil
    @State private var freehandPointsUV: [SIMD2<Double>] = []
    @State private var movingItemOrigin: SketchShapeGeometry? = nil
    @State private var connectSourceRef: (sketchID: UUID, itemID: UUID?)? = nil
    @State private var isDropTargeted: Bool = false

    // 1-Line Photo Scale Calibration Ruler Sheet
    @State private var pendingCalibrationDistanceMM: Double? = nil
    @State private var calibrationInputMM: String = "50"

    // Quick Note / Quick Cross-Sketch Connect Popover
    @State private var pendingNoteUV: SIMD2<Double>? = nil
    @State private var noteDraftText: String = ""
    @State private var showQuickConnectPopover: Bool = false
    @State private var quickConnFromSketchID: UUID? = nil
    @State private var quickConnToSketchID: UUID? = nil
    @State private var quickConnKind: SketchConnectionKind = .screwFit
    @State private var quickConnLabel: String = ""

    // 3D Angled View Orbit & Direct 3D Drawing State (shared between mini corner card & full 3D Angled tab!)
    @State private var angledAzimuth: Double = -0.66
    @State private var angledElevation: Double = 0.48
    @State private var angledExplodeMM: Double = 0.0
    @State private var angledShowExtrusion: Bool = true
    @State private var angledShowImages: Bool = true
    @State private var angledShowConnections: Bool = true
    @State private var angledDragLast: CGPoint? = nil
    @State private var angledDrawPlane: SketchViewPlane = .top
    @State private var angledOrbitMode: Bool = false
    @State private var frozenAngledCam: SketchAngledCamera? = nil
    @State private var angledConnectStartPt: CGPoint? = nil
    @State private var angledConnectEndPt: CGPoint? = nil

    private var activeDrawingPlane: SketchViewPlane? {
        switch activeTab {
        case .ortho(let p): return p
        case .angled3D:     return angledDrawPlane
        case .board:        return nil
        }
    }

    // Multi-Sketch Board Drag State
    @State private var boardDragSketchID: UUID? = nil
    @State private var boardDragStartPos: SIMD2<Double> = .zero
    @State private var boardArrowFromSketchID: UUID? = nil
    @State private var boardArrowCurrentPt: CGPoint? = nil

    // Cached decoded NSImages keyed by reference image UUID for smooth 60fps canvas drawing
    @State private var decodedImageCache: [UUID: NSImage] = [:]

    private var sketchDoc: SketchDocument {
        viewModel.document.sketchStudio
    }

    private var activeSketchIndex: Int {
        if let idx = sketchDoc.sketches.firstIndex(where: { $0.id == activeSketchID }) {
            return idx
        }
        return 0
    }

    private var activeSketch: SketchLayer {
        sketchDoc.sketches[min(activeSketchIndex, max(0, sketchDoc.sketches.count - 1))]
    }

    var body: some View {
        Group {
            if sketchDoc.studioMode == .free2D {
                Free2DSketchWorkspaceView(viewModel: viewModel)
            } else {
                cad25DStudioBody
            }
        }
    }

    private var cad25DStudioBody: some View {
        VStack(spacing: 0) {
            topHeaderBar
            Divider()
            HStack(spacing: 0) {
                leftSketchesSidebar
                Divider()
                centerWorkspace
                Divider()
                rightInspectorPanel
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if let first = sketchDoc.sketches.first {
                activeSketchID = first.id
            }
            refreshImageCache()
        }
        .onChange(of: sketchDoc.totalReferenceImageCount) { _, _ in
            refreshImageCache()
        }
        .sheet(isPresented: Binding(
            get: { pendingCalibrationDistanceMM != nil },
            set: { if !$0 { pendingCalibrationDistanceMM = nil } }
        )) {
            scaleCalibrationSheet
        }
        .sheet(isPresented: Binding(
            get: { pendingNoteUV != nil },
            set: { if !$0 { pendingNoteUV = nil } }
        )) {
            noteCreationSheet
        }
    }

    // MARK: - Top Studio Header Bar

    private var topHeaderBar: some View {
        HStack(spacing: 10) {
            // Studio Brand + Instant 2D <-> 2.5D Beta Mode Switcher
            HStack(spacing: 8) {
                Image(systemName: "pencil.and.outline")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.blue)
                Text("Sketch Me")
                    .font(.system(size: 13, weight: .bold))

                HStack(spacing: 2) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.switchSketchStudioMode(to: .free2D)
                        }
                    } label: {
                        Text("2D")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.switchSketchStudioMode(to: .cad25D)
                        }
                    } label: {
                        Text("2.5D Beta")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Color.orange.opacity(0.24), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.orange.opacity(0.65), lineWidth: 0.9))
                            .foregroundStyle(.orange)
                    }
                    .buttonStyle(.plain)
                }
                .padding(2)
                .background(Color.primary.opacity(0.08), in: Capsule())
            }
            .padding(.leading, 4)

            // Sketch Me Undo / Redo (⌘Z / ⇧⌘Z)
            HStack(spacing: 2) {
                Button {
                    viewModel.undoSketchMe()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 24)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canUndoSketch)
                .opacity(viewModel.canUndoSketch ? 1.0 : 0.35)
                .help("Undo Sketch Edit (⌘Z)")

                Button {
                    viewModel.redoSketchMe()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 24)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canRedoSketch)
                .opacity(viewModel.canRedoSketch ? 1.0 : 0.35)
                .help("Redo Sketch Edit (⇧⌘Z)")
            }

            Spacer(minLength: 8)

            // View Mode Tabs: Top | Front | Right | Left | Back | Bottom | 3D Angled | Board
            HStack(spacing: 2) {
                ForEach(SketchViewPlane.allCases) { plane in
                    let tab = SketchStudioTab.ortho(plane)
                    let isSelected = activeTab == tab
                    let hasItems = !activeSketch.items(on: plane).isEmpty
                    let hasImg = activeSketch.referenceImage(for: plane) != nil

                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            activeTab = tab
                            selectedItemID = nil
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(plane.displayName)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            if hasImg {
                                Image(systemName: "photo.fill")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(isSelected ? .white.opacity(0.9) : .cyan)
                            } else if hasItems {
                                Circle()
                                    .fill(isSelected ? Color.white : Color.blue)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            isSelected ? Color.accentColor : Color.clear,
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }

                Divider().frame(height: 15).padding(.horizontal, 4)

                // 3D Angled View Tab
                let isAngled = activeTab == .angled3D
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) { activeTab = .angled3D }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "cube.transparent")
                            .font(.system(size: 11, weight: .semibold))
                        Text("3D Angled")
                            .font(.system(size: 11.5, weight: isAngled ? .semibold : .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(isAngled ? Color.indigo : Color.indigo.opacity(0.12), in: Capsule())
                    .foregroundStyle(isAngled ? Color.white : Color.indigo)
                }
                .buttonStyle(.plain)
                .help("Orbit your multi-side 2.5D sketches together in 3D space")

                // Multi-Sketch Board Tab
                let isBoard = activeTab == .board
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) { activeTab = .board }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.3.group")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Board")
                            .font(.system(size: 11.5, weight: isBoard ? .semibold : .medium))
                        if sketchDoc.sketches.count > 1 || !sketchDoc.connections.isEmpty {
                            Text("\(sketchDoc.sketches.count)")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background((isBoard ? Color.white : Color.purple).opacity(0.22), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(isBoard ? Color.purple : Color.purple.opacity(0.12), in: Capsule())
                    .foregroundStyle(isBoard ? Color.white : Color.purple)
                }
                .buttonStyle(.plain)
                .help("Visual assembly board to see all sketches & connect them with arrows")
            }
            .padding(3)
            .background(Color.primary.opacity(0.06), in: Capsule())

            Spacer(minLength: 8)

            // Primary Output Actions
            HStack(spacing: 7) {
                Button {
                    viewModel.buildSketchMeTo3D(closeAfterBuild: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "cube.fill")
                            .font(.system(size: 11))
                        Text("Build 2.5D")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("BETA")
                            .font(.system(size: 8, weight: .heavy, design: .rounded))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.white.opacity(0.24), in: Capsule())
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.blue, in: Capsule())
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .help("Offline 2.5D Builder (Beta) — convert sketches, screw fits, gears & hinges straight into 3D parts")

                Button {
                    viewModel.sendSketchMeToAI()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11))
                        Text("Send to AI")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.purple.opacity(0.18), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.purple.opacity(0.45), lineWidth: 1))
                    .foregroundStyle(Color.purple)
                }
                .buttonStyle(.plain)
                .help("Send annotated sketch images, reference photos & mm JSON blueprint to ezy3D AI")

                Menu {
                    Button {
                        viewModel.saveSketchMeForMCP(copyPromptToClipboard: false)
                    } label: {
                        Label("Save Sketch Live for MCP", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    Button {
                        viewModel.saveSketchMeForMCP(copyPromptToClipboard: true)
                    } label: {
                        Label("Save for MCP & Copy AI Prompt", systemImage: "doc.on.doc")
                    }
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(sketchDoc.savedForMCPAt != nil ? Color.green : Color.secondary.opacity(0.5))
                            .frame(width: 6, height: 6)
                        Text(sketchDoc.savedForMCPAt != nil ? "MCP Ready" : "Save for MCP")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.green.opacity(0.15), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.green.opacity(0.4), lineWidth: 1))
                    .foregroundStyle(Color.green)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Expose all sketches, photos & arrows to Antigravity / Cursor / Claude via get_sketch MCP tool")

                Button {
                    viewModel.closeSketchMe()
                } label: {
                    Text("Done")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.09), in: Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Left Sidebar: Multi-Sketch List & Connections

    private var leftSketchesSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Sketches Header
            HStack {
                Text("SKETCHES (\(sketchDoc.sketches.count))")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    addNewSketch()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                        Text("Add")
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.16), in: Capsule())
                    .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .help("Add another sketch part to design & connect multi-part assemblies")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            ScrollView {
                VStack(spacing: 5) {
                    ForEach(sketchDoc.sketches) { sketch in
                        sketchRow(sketch)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)

                Divider().padding(.vertical, 6)

                // Connections Header
                HStack {
                    Text("CONNECTIONS (\(sketchDoc.connections.count))")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.purple)
                    Spacer()
                    Button {
                        quickConnFromSketchID = activeSketch.id
                        quickConnToSketchID = sketchDoc.sketches.first(where: { $0.id != activeSketch.id })?.id ?? activeSketch.id
                        quickConnKind = .screwFit
                        quickConnLabel = ""
                        showQuickConnectPopover = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.right")
                            Text("Link")
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.purple.opacity(0.16), in: Capsule())
                        .foregroundStyle(.purple)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showQuickConnectPopover, arrowEdge: .trailing) {
                        quickConnectPopoverView
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)

                if sketchDoc.connections.isEmpty {
                    Text("Draw an arrow with Connect (→) or click Link to join screws, gears, hinges & sketches.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                } else {
                    VStack(spacing: 5) {
                        ForEach(Array(sketchDoc.connections.enumerated()), id: \.element.id) { idx, conn in
                            connectionRow(conn, index: idx + 1)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 10)
                }
            }

            Divider()

            // Global Design Goal Note (sent to AI / MCP!)
            VStack(alignment: .leading, spacing: 5) {
                Label("Goal Note for AI / MCP", systemImage: "text.bubble")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField(
                    "e.g. Heavy phone stand, 1 print, zero supports…",
                    text: Binding(
                        get: { sketchDoc.globalPrompt },
                        set: { newVal in viewModel.updateSketchStudio { $0.globalPrompt = newVal } }
                    ),
                    axis: .vertical
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
                .lineLimit(2...4)
            }
            .padding(10)
        }
        .frame(width: 222)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    private func sketchRow(_ sketch: SketchLayer) -> some View {
        let isSelected = sketch.id == activeSketch.id
        let rgba = sketch.color.rgba
        let tint = Color(red: Double(rgba.x), green: Double(rgba.y), blue: Double(rgba.z))

        return HStack(spacing: 7) {
            Circle()
                .fill(tint)
                .frame(width: 10, height: 10)

            VStack(alignment: .leading, spacing: 1) {
                Text(sketch.name)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text("\(sketch.items.count) items")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    if sketch.imageCount > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "photo.fill")
                            Text("\(sketch.imageCount)")
                        }
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.cyan)
                    }
                }
            }

            Spacer()

            Button {
                viewModel.updateSketchStudio { doc in
                    if let i = doc.sketches.firstIndex(where: { $0.id == sketch.id }) {
                        doc.sketches[i].isVisible.toggle()
                    }
                }
            } label: {
                Image(systemName: sketch.isVisible ? "eye" : "eye.slash")
                    .font(.system(size: 10.5))
                    .foregroundStyle(sketch.isVisible ? Color.secondary : Color.secondary.opacity(0.35))
            }
            .buttonStyle(.plain)

            Button {
                deleteSketch(id: sketch.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10))
                    .foregroundStyle(.red.opacity(0.78))
            }
            .buttonStyle(.plain)
            .help(sketchDoc.sketches.count > 1 ? "Delete \"\(sketch.name)\" (⌘Z to undo)" : "Clear \"\(sketch.name)\" (⌘Z to undo)")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            isSelected ? tint.opacity(0.18) : Color.primary.opacity(0.03),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isSelected ? tint.opacity(0.6) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            activeSketchID = sketch.id
            selectedItemID = nil
            selectedConnectionID = nil
        }
        .contextMenu {
            Button {
                duplicateSketch(sketch)
            } label: {
                Label("Duplicate Sketch", systemImage: "plus.square.on.square")
            }
            Button {
                clearSketchItems(id: sketch.id)
            } label: {
                Label("Clear Drawings", systemImage: "eraser")
            }
            Divider()
            Button(role: .destructive) {
                deleteSketch(id: sketch.id)
            } label: {
                Label(sketchDoc.sketches.count > 1 ? "Delete Sketch" : "Delete & Reset Sketch", systemImage: "trash")
            }
        }
    }

    private func connectionRow(_ conn: SketchConnection, index: Int) -> some View {
        let isSelected = selectedConnectionID == conn.id
        let fromName = sketchDoc.sketch(id: conn.fromSketchID)?.name ?? "?"
        let toName = sketchDoc.sketch(id: conn.toSketchID)?.name ?? "?"
        let fromItem = sketchDoc.item(sketchID: conn.fromSketchID, itemID: conn.fromItemID)?.resolvedTitle
        let toItem = sketchDoc.item(sketchID: conn.toSketchID, itemID: conn.toItemID)?.resolvedTitle

        return HStack(spacing: 6) {
            Text("\(index)")
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .frame(width: 17, height: 17)
                .background(Color.purple.opacity(0.24), in: Circle())
                .foregroundStyle(.purple)

            VStack(alignment: .leading, spacing: 1) {
                Text(conn.resolvedLabel(in: sketchDoc))
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Text("\(fromItem ?? fromName) → \(toItem ?? toName)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                viewModel.updateSketchStudio { doc in
                    doc.connections.removeAll { $0.id == conn.id }
                }
                if selectedConnectionID == conn.id { selectedConnectionID = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            isSelected ? Color.purple.opacity(0.2) : Color.purple.opacity(0.06),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isSelected ? Color.purple : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectedConnectionID = conn.id
            selectedItemID = nil
        }
    }

    // MARK: - Center Workspace Switcher (Ortho 2.5D | 3D Angled | Board)

    @ViewBuilder
    private var centerWorkspace: some View {
        switch activeTab {
        case .ortho(let plane):
            orthoCanvasWorkspace(plane: plane)
        case .angled3D:
            fullAngled3DWorkspace
        case .board:
            multiSketchBoardWorkspace
        }
    }

    // MARK: - Orthographic 2.5D Drawing Canvas (With Reference Images, Ghost Guides & Floating Mini 3D Angled Card!)

    private func orthoCanvasWorkspace(plane: SketchViewPlane) -> some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                // Interactive Drawing & Preview Canvas
                Canvas { context, canvasSize in
                    drawOrthoCanvas(context: &context, size: canvasSize, plane: plane)
                }
                .background(Color(red: 0.095, green: 0.102, blue: 0.122))
                .gesture(orthoDragGesture(canvasSize: size, plane: plane))
                .onTapGesture { location in
                    handleOrthoTap(at: location, canvasSize: size, plane: plane)
                }
                .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
                    handleDroppedImage(providers: providers, plane: plane)
                }

                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.cyan, style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
                        .background(Color.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(
                            Label("Drop Image onto \(plane.displayName) View", systemImage: "photo.badge.plus")
                                .font(.system(size: 15, weight: .bold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(.regularMaterial, in: Capsule())
                        )
                        .padding(16)
                }

                // Top-left View HUD + Quick Image & Zoom Controls
                VStack {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Text(plane.shortLabel)
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.blue)
                            Text("· \(activeSketch.name)")
                                .font(.system(size: 11, weight: .semibold))
                            Text("(\(plane.axisLabels.u), \(plane.axisLabels.v))")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())

                        // Quick Photo Action Pills right on canvas!
                        Button {
                            viewModel.importReferenceImageForSketch(plane: plane, sketchID: activeSketch.id)
                        } label: {
                            Label("Photo", systemImage: "photo.badge.plus")
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(.regularMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Import a reference photo onto \(plane.displayName) view (or drag & drop / paste ⌘V!)")

                        Button {
                            viewModel.capture3DSnapshotForSketch(plane: plane, sketchID: activeSketch.id)
                        } label: {
                            Label("Trace 3D", systemImage: "camera.viewfinder")
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(.regularMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Snapshot your live 3D model from \(plane.displayName) so you can sketch edits right over it")

                        Spacer()

                        // Zoom Pill
                        HStack(spacing: 4) {
                            Button { pxPerMM = max(1.0, pxPerMM / 1.25) } label: {
                                Image(systemName: "minus").frame(width: 20, height: 20)
                            }.buttonStyle(.plain)
                            Text("\(Int((pxPerMM / 4.2) * 100))%")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .frame(minWidth: 38)
                            Button { pxPerMM = min(20.0, pxPerMM * 1.25) } label: {
                                Image(systemName: "plus").frame(width: 20, height: 20)
                            }.buttonStyle(.plain)
                            Divider().frame(height: 12)
                            Button("Fit") {
                                canvasPan = .zero
                                pxPerMM = 4.2
                            }
                            .font(.system(size: 10, weight: .semibold))
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                    }
                    .padding(12)

                    // Active live drag dimension HUD
                    if let hud = activeDragHUDText {
                        Text(hud)
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(.regularMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(activeTool.accent.opacity(0.6), lineWidth: 1))
                    }

                    Spacer()

                    // Floating Bottom Drawing Tool Dock + Floating Live 3D Angled Corner Card!
                    HStack(alignment: .bottom, spacing: 12) {
                        floatingToolDock
                        Spacer()
                        miniAngledCornerCard
                    }
                    .padding(12)
                }
            }
        }
    }

    private var floatingToolDock: some View {
        HStack(spacing: 3) {
            ForEach(SketchDrawTool.allCases) { tool in
                let isSelected = activeTool == tool
                Button {
                    activeTool = tool
                    connectSourceRef = nil
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tool.icon)
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(tool.label)
                            .font(.system(size: 9, weight: isSelected ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .frame(minWidth: 42, minHeight: 36)
                    .padding(.horizontal, 4)
                    .background(
                        isSelected ? tool.accent.opacity(0.24) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isSelected ? tool.accent : Color.clear, lineWidth: 1.2)
                    )
                    .foregroundStyle(isSelected ? tool.accent : Color.primary.opacity(0.88))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.24), radius: 14, y: 5)
    }

    /// Floating rotatable live 3D Angled preview card in the bottom-right corner of every 2D view!
    private var miniAngledCornerCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "cube.transparent")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.indigo)
                Text("Live 3D Angled")
                    .font(.system(size: 10, weight: .semibold))
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { activeTab = .angled3D }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Expand to full 3D Angled View")
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.05))

            Canvas { ctx, sz in
                drawAngled3DCanvas(
                    context: &ctx,
                    size: sz,
                    azimuth: angledAzimuth,
                    elevation: angledElevation,
                    explodeMM: angledExplodeMM,
                    showExtrusion: true,
                    showImages: true,
                    showConnections: true,
                    highlightPlane: activeTab.orthoPlane,
                    highlightSketchID: activeSketch.id
                )
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        if let last = angledDragLast {
                            angledAzimuth += Double(value.location.x - last.x) * 0.012
                            angledElevation = min(1.38, max(-1.25, angledElevation + Double(value.location.y - last.y) * 0.012))
                        }
                        angledDragLast = value.location
                    }
                    .onEnded { _ in angledDragLast = nil }
            )
        }
        .frame(width: 218, height: 168)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.indigo.opacity(0.40), lineWidth: 1.1)
        )
        .shadow(color: .black.opacity(0.28), radius: 14, y: 5)
    }

    // MARK: - Full Interactive 3D Angled Multi-Side View (Orbit + Direct 3D Face Drawing!)

    private var fullAngled3DWorkspace: some View {
        GeometryReader { geo in
            let canvasSize = geo.size
            ZStack {
                Canvas { ctx, sz in
                    drawAngled3DCanvas(
                        context: &ctx,
                        size: sz,
                        azimuth: angledAzimuth,
                        elevation: angledElevation,
                        explodeMM: angledExplodeMM,
                        showExtrusion: angledShowExtrusion,
                        showImages: angledShowImages,
                        showConnections: angledShowConnections,
                        highlightPlane: angledDrawPlane,
                        highlightSketchID: activeSketch.id,
                        showActiveFaceGrid: !angledOrbitMode,
                        includeLivePreview: true,
                        cameraOverride: frozenAngledCam
                    )
                }
                .background(Color(red: 0.09, green: 0.098, blue: 0.12))
                .gesture(angled3DDragGesture(canvasSize: canvasSize))
                .onTapGesture { location in
                    handleAngled3DTap(at: location, canvasSize: canvasSize)
                }
                .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
                    handleDroppedImage(providers: providers, plane: angledDrawPlane)
                }

                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.cyan, style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
                        .background(Color.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(
                            Label("Drop Image onto \(angledDrawPlane.displayName) Face", systemImage: "photo.badge.plus")
                                .font(.system(size: 15, weight: .bold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(.regularMaterial, in: Capsule())
                        )
                        .padding(16)
                }

                VStack(spacing: 8) {
                    // Top Bar: Draw Face Selector + Angle Presets + View Toggles
                    HStack(spacing: 8) {
                        HStack(spacing: 3) {
                            Image(systemName: "square.on.square.dashed")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(.cyan)
                                .padding(.leading, 4)
                            Text("Draw Face:")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            ForEach(SketchViewPlane.allCases) { p in
                                let active = angledDrawPlane == p
                                Button(p.displayName) {
                                    angledDrawPlane = p
                                    if angledOrbitMode { angledOrbitMode = false }
                                }
                                .font(.system(size: 10.5, weight: active ? .bold : .medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(active ? Color.cyan : Color.clear, in: Capsule())
                                .foregroundStyle(active ? Color.black : Color.primary)
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())

                        Spacer()

                        HStack(spacing: 8) {
                            HStack(spacing: 3) {
                                angledPresetBtn("Iso", az: -0.66, el: 0.48)
                                angledPresetBtn("Back", az: 2.48, el: 0.48)
                                angledPresetBtn("Right", az: -1.18, el: 0.30)
                                angledPresetBtn("Top", az: -0.52, el: 1.05)
                            }
                            Divider().frame(height: 14)
                            Toggle("Vol", isOn: $angledShowExtrusion)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 10.5))
                            Toggle("Img", isOn: $angledShowImages)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 10.5))
                            Toggle("→", isOn: $angledShowConnections)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 10.5))
                            if sketchDoc.sketches.count > 1 {
                                Divider().frame(height: 14)
                                HStack(spacing: 4) {
                                    Text("Explode")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    Slider(value: $angledExplodeMM, in: 0...45)
                                        .frame(width: 68)
                                        .controlSize(.small)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)

                    // Live Drag Dimension HUD or Mode Hint
                    if let hud = activeDragHUDText {
                        Text("\(angledDrawPlane.shortLabel) · \(hud)")
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(.regularMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(activeTool.accent.opacity(0.65), lineWidth: 1))
                    } else {
                        Text(
                            angledOrbitMode
                                ? "Orbit Mode — drag anywhere to rotate · pick a tool below to draw directly on \(angledDrawPlane.displayName)"
                                : "Drawing on \(angledDrawPlane.displayName) face (\(activeSketch.name)) · hold ⌥ Option or tap Orbit to rotate"
                        )
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                    }

                    Spacer()

                    // Bottom Floating 3D Angled Tool Dock (Orbit + Full Drawing Tools!)
                    angled3DToolDock
                        .padding(.bottom, 12)
                }
            }
        }
    }

    private var angled3DToolDock: some View {
        HStack(spacing: 3) {
            Button {
                angledOrbitMode = true
                connectSourceRef = nil
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "rotate.3d")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Orbit")
                        .font(.system(size: 9, weight: angledOrbitMode ? .bold : .medium))
                }
                .frame(minWidth: 44, minHeight: 36)
                .padding(.horizontal, 4)
                .background(
                    angledOrbitMode ? Color.indigo.opacity(0.28) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(angledOrbitMode ? Color.indigo : Color.clear, lineWidth: 1.2)
                )
                .foregroundStyle(angledOrbitMode ? Color.indigo : Color.primary.opacity(0.88))
            }
            .buttonStyle(.plain)
            .help("Drag anywhere to rotate the 3D Angled view (or hold ⌥ Option while using any draw tool)")

            Divider().frame(height: 24).padding(.horizontal, 2)

            ForEach(SketchDrawTool.allCases.filter { $0 != .ruler }) { tool in
                let isSelected = !angledOrbitMode && activeTool == tool
                Button {
                    angledOrbitMode = false
                    activeTool = tool
                    connectSourceRef = nil
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tool.icon)
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(tool.label)
                            .font(.system(size: 9, weight: isSelected ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .frame(minWidth: 42, minHeight: 36)
                    .padding(.horizontal, 4)
                    .background(
                        isSelected ? tool.accent.opacity(0.24) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isSelected ? tool.accent : Color.clear, lineWidth: 1.2)
                    )
                    .foregroundStyle(isSelected ? tool.accent : Color.primary.opacity(0.88))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.26), radius: 14, y: 5)
    }

    private func angledPresetBtn(_ title: String, az: Double, el: Double) -> some View {
        Button(title) {
            withAnimation(.easeInOut(duration: 0.2)) {
                angledAzimuth = az
                angledElevation = el
            }
        }
        .font(.system(size: 10.5, weight: .semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.08), in: Capsule())
        .buttonStyle(.plain)
    }

    // MARK: - Multi-Sketch Visual Connection Board

    private var multiSketchBoardWorkspace: some View {
        GeometryReader { geo in
            ZStack {
                Color(red: 0.095, green: 0.102, blue: 0.122)

                // Subtle dot grid + curved connection arrows between Sketch Cards
                Canvas { ctx, sz in
                    let step: CGFloat = 24
                    ctx.fill(Path { p in
                        var x: CGFloat = 12
                        while x < sz.width {
                            var y: CGFloat = 12
                            while y < sz.height {
                                p.addEllipse(in: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6))
                                y += step
                            }
                            x += step
                        }
                    }, with: .color(.white.opacity(0.08)))

                    for (idx, conn) in sketchDoc.connections.enumerated() {
                        guard let fromS = sketchDoc.sketch(id: conn.fromSketchID),
                              let toS = sketchDoc.sketch(id: conn.toSketchID) else { continue }
                        let a = CGPoint(x: fromS.boardCardPosition.x, y: fromS.boardCardPosition.y)
                        let b = CGPoint(x: toS.boardCardPosition.x, y: toS.boardCardPosition.y)
                        drawSwiftUIArrow(
                            ctx: &ctx,
                            from: a,
                            to: b,
                            color: selectedConnectionID == conn.id ? .pink : .purple,
                            label: "[\(idx + 1)] \(conn.resolvedLabel(in: sketchDoc))"
                        )
                    }

                    if let srcID = boardArrowFromSketchID,
                       let srcS = sketchDoc.sketch(id: srcID),
                       let endPt = boardArrowCurrentPt {
                        let a = CGPoint(x: srcS.boardCardPosition.x, y: srcS.boardCardPosition.y)
                        drawSwiftUIArrow(ctx: &ctx, from: a, to: endPt, color: .cyan, label: "Drop on Sketch")
                    }
                }

                // Draggable Sketch Cards
                ForEach(sketchDoc.sketches) { sketch in
                    boardSketchCard(sketch)
                        .position(x: sketch.boardCardPosition.x, y: sketch.boardCardPosition.y)
                }

                // Top instruction bar
                VStack {
                    HStack {
                        Label("Drag cards to arrange · Drag the purple Link dot from one Sketch to another to connect them!", systemImage: "rectangle.3.group")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.regularMaterial, in: Capsule())
                        Spacer()
                        Button {
                            addNewSketch()
                        } label: {
                            Label("Add Sketch Card", systemImage: "plus")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Color.accentColor, in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    Spacer()
                }
            }
            .coordinateSpace(name: "boardSpace")
            .clipped()
        }
    }

    private func boardSketchCard(_ sketch: SketchLayer) -> some View {
        let isSelected = sketch.id == activeSketch.id
        let rgba = sketch.color.rgba
        let tint = Color(red: Double(rgba.x), green: Double(rgba.y), blue: Double(rgba.z))

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 10, height: 10)
                Text(sketch.name)
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(1)
                Spacer()
                Button {
                    deleteSketch(id: sketch.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red.opacity(0.8))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help(sketchDoc.sketches.count > 1 ? "Delete Sketch (⌘Z to undo)" : "Clear Sketch (⌘Z to undo)")

                // Drag-to-connect purple handle
                Circle()
                    .fill(Color.purple)
                    .frame(width: 18, height: 18)
                    .overlay(
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                    )
                    .help("Drag onto another sketch card to connect them")
                    .gesture(
                        DragGesture(coordinateSpace: .named("boardSpace"))
                            .onChanged { val in
                                boardArrowFromSketchID = sketch.id
                                let worldPt = CGPoint(
                                    x: sketch.boardCardPosition.x + val.translation.width + 82,
                                    y: sketch.boardCardPosition.y + val.translation.height - 54
                                )
                                boardArrowCurrentPt = worldPt
                            }
                            .onEnded { val in
                                let dropPt = CGPoint(
                                    x: sketch.boardCardPosition.x + val.translation.width + 82,
                                    y: sketch.boardCardPosition.y + val.translation.height - 54
                                )
                                if let target = sketchDoc.sketches.first(where: { other in
                                    other.id != sketch.id &&
                                    hypot(Double(dropPt.x) - other.boardCardPosition.x, Double(dropPt.y) - other.boardCardPosition.y) < 115
                                }) {
                                    createSmartCrossSketchConnection(from: sketch, to: target)
                                }
                                boardArrowFromSketchID = nil
                                boardArrowCurrentPt = nil
                            }
                    )
            }

            // Active Views & Reference Photo Thumbnail Strip
            HStack(spacing: 6) {
                if let firstImg = sketch.referenceImages.values.first,
                   let nsImg = decodedImageCache[firstImg.id] {
                    Image(nsImage: nsImg)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 48, height: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.cyan.opacity(0.6), lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 3) {
                    let views = sketch.activePlanes
                    Text(views.isEmpty ? "No drawings yet" : views.map(\.shortLabel).joined(separator: " · "))
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Text("\(sketch.items.count) shapes · \(sketch.imageCount) photo\(sketch.imageCount == 1 ? "" : "s")")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            // Quick Semantic Items Summary
            if !sketch.items.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(sketch.items.prefix(4)) { it in
                        let c = it.kind.colorRGBA
                        HStack(spacing: 5) {
                            Image(systemName: it.kind.symbolName)
                                .font(.system(size: 9.5))
                                .foregroundStyle(Color(red: c.r, green: c.g, blue: c.b))
                            Text(it.resolvedTitle)
                                .font(.system(size: 10.5))
                                .lineLimit(1)
                            Spacer()
                            Text(it.plane.shortLabel)
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if sketch.items.count > 4 {
                        Text("+ \(sketch.items.count - 4) more…")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Quick Jump-to-Edit button
            Button {
                activeSketchID = sketch.id
                let firstPlane = sketch.activePlanes.first ?? .top
                withAnimation(.easeInOut(duration: 0.14)) { activeTab = .ortho(firstPlane) }
            } label: {
                Text("Edit Sketch Views")
                    .font(.system(size: 10.5, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
                    .foregroundStyle(tint)
            }
            .buttonStyle(.plain)
        }
        .padding(11)
        .frame(width: 204)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(isSelected ? tint : Color.primary.opacity(0.14), lineWidth: isSelected ? 1.8 : 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        .onTapGesture { activeSketchID = sketch.id }
        .gesture(
            DragGesture()
                .onChanged { val in
                    if boardDragSketchID != sketch.id {
                        boardDragSketchID = sketch.id
                        boardDragStartPos = sketch.boardCardPosition
                        viewModel.recordSketchUndo()
                    }
                    let nx = max(115, boardDragStartPos.x + Double(val.translation.width))
                    let ny = max(90, boardDragStartPos.y + Double(val.translation.height))
                    viewModel.updateSketchStudio(recordUndo: false) { doc in
                        if let i = doc.sketches.firstIndex(where: { $0.id == sketch.id }) {
                            doc.sketches[i].boardCardPosition = SIMD2(nx, ny)
                        }
                    }
                }
                .onEnded { _ in boardDragSketchID = nil }
        )
    }

    // MARK: - Right Inspector Panel (Reference Image + Selected Item/Connection + Active Sketch Settings)

    private var rightInspectorPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 1. REFERENCE IMAGE SECTION (Always accessible on Ortho & 3D Angled views!)
                if let plane = activeDrawingPlane {
                    referenceImageInspectorSection(plane: plane)
                    Divider()
                }

                // 2. SELECTED CONNECTION INSPECTOR
                if let connID = selectedConnectionID,
                   let connIdx = sketchDoc.connections.firstIndex(where: { $0.id == connID }) {
                    connectionInspectorSection(index: connIdx)
                    Divider()
                }

                // 3. SELECTED ITEM INSPECTOR
                if let itemID = selectedItemID,
                   let itemIdx = activeSketch.items.firstIndex(where: { $0.id == itemID }) {
                    itemInspectorSection(itemIndex: itemIdx)
                    Divider()
                }

                // 4. ACTIVE SKETCH SETTINGS & CANVAS OPTIONS
                activeSketchSettingsSection
            }
            .padding(12)
        }
        .frame(width: 266)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    private func referenceImageInspectorSection(plane: SketchViewPlane) -> some View {
        let refImg = activeSketch.referenceImage(for: plane)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Reference Image (\(plane.displayName))", systemImage: "photo.on.rectangle")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.cyan)
                Spacer()
                if refImg != nil {
                    Button {
                        viewModel.updateSketchStudio { doc in
                            doc.sketches[activeSketchIndex].setReferenceImage(nil, for: plane)
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .help("Remove reference image from \(plane.displayName) view")
                }
            }

            HStack(spacing: 5) {
                Button {
                    viewModel.importReferenceImageForSketch(plane: plane, sketchID: activeSketch.id)
                } label: {
                    Label("Import", systemImage: "folder")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Color.cyan.opacity(0.18), in: RoundedRectangle(cornerRadius: 7))
                        .foregroundStyle(.cyan)
                }
                .buttonStyle(.plain)

                Button {
                    _ = viewModel.pasteReferenceImageForSketch(plane: plane, sketchID: activeSketch.id)
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("v", modifiers: .command)

                Button {
                    viewModel.capture3DSnapshotForSketch(plane: plane, sketchID: activeSketch.id)
                } label: {
                    Label("3D Snap", systemImage: "camera")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Color.indigo.opacity(0.18), in: RoundedRectangle(cornerRadius: 7))
                        .foregroundStyle(.indigo)
                }
                .buttonStyle(.plain)
            }

            if let img = refImg {
                HStack(spacing: 8) {
                    if let nsImg = decodedImageCache[img.id] {
                        Image(nsImage: nsImg)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 44, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(img.fileName)
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                        Text(String(format: "%.1f × %.1f mm", img.widthMM, img.heightMM))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                // 1-Line Real-World Scale Calibrator!
                Button {
                    activeTool = .ruler
                    viewModel.showToast("Drag a line across any known edge on the photo to calibrate 1:1 mm scale")
                } label: {
                    Label("Calibrate 1:1 Scale (Ruler)", systemImage: "ruler")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(activeTool == .ruler ? Color.cyan : Color.cyan.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                        .foregroundStyle(activeTool == .ruler ? .white : .cyan)
                }
                .buttonStyle(.plain)

                // Opacity Slider
                HStack(spacing: 6) {
                    Text("Opacity")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { img.opacity },
                            set: { val in mutateRefImage(plane: plane) { $0.opacity = val } }
                        ),
                        in: 0.1...1.0
                    )
                    .controlSize(.small)
                    Text("\(Int(img.opacity * 100))%")
                        .font(.system(size: 10, design: .monospaced))
                        .frame(width: 32, alignment: .trailing)
                }

                // Size & Transform Controls
                HStack(spacing: 6) {
                    Text("Width")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { img.widthMM },
                            set: { newW in
                                mutateRefImage(plane: plane) {
                                    let ratio = $0.heightMM / max(1.0, $0.widthMM)
                                    $0.widthMM = newW
                                    $0.heightMM = newW * ratio
                                }
                            }
                        ),
                        in: 15...240
                    )
                    .controlSize(.small)
                    Text(String(format: "%.0fmm", img.widthMM))
                        .font(.system(size: 10, design: .monospaced))
                        .frame(width: 38, alignment: .trailing)
                }

                HStack(spacing: 5) {
                    Button {
                        mutateRefImage(plane: plane) { $0.rotationDeg = ($0.rotationDeg + 90).truncatingRemainder(dividingBy: 360) }
                    } label: {
                        Label("Rot 90°", systemImage: "rotate.right")
                            .font(.system(size: 10, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain)

                    Button {
                        mutateRefImage(plane: plane) { $0.flipHorizontal.toggle() }
                    } label: {
                        Label("Flip", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                            .font(.system(size: 10, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain)

                    Button {
                        mutateRefImage(plane: plane) { $0.isVisible.toggle() }
                    } label: {
                        Image(systemName: img.isVisible ? "eye" : "eye.slash")
                            .font(.system(size: 10.5))
                            .frame(width: 28, height: 22)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain)
                }
            } else {
                Text("Drop a photo onto the canvas, paste ⌘V, or tap 3D Snap to trace over your model.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func connectionInspectorSection(index: Int) -> some View {
        let conn = sketchDoc.connections[index]
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Connection Arrow", systemImage: "arrow.up.right.circle.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.purple)
                Spacer()
                Button {
                    viewModel.updateSketchStudio { $0.connections.remove(at: index) }
                    selectedConnectionID = nil
                } label: {
                    Image(systemName: "trash").font(.system(size: 10.5)).foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }

            Picker("Type", selection: Binding(
                get: { conn.kind },
                set: { k in viewModel.updateSketchStudio { $0.connections[index].kind = k } }
            )) {
                ForEach(SketchConnectionKind.allCases) { k in
                    Text(k.displayName).tag(k)
                }
            }
            .pickerStyle(.menu)
            .font(.system(size: 11))

            TextField(
                "Note label (e.g. M4 screw fits clamp hole)",
                text: Binding(
                    get: { conn.label },
                    set: { s in viewModel.updateSketchStudio { $0.connections[index].label = s } }
                )
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11))
        }
    }

    private func itemInspectorSection(itemIndex: Int) -> some View {
        let item = activeSketch.items[itemIndex]
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(item.kind.displayName, systemImage: item.kind.symbolName)
                    .font(.system(size: 11, weight: .bold))
                Spacer()
                Button {
                    viewModel.updateSketchStudio { doc in
                        doc.sketches[activeSketchIndex].items.remove(at: itemIndex)
                        doc.connections.removeAll { $0.fromItemID == item.id || $0.toItemID == item.id }
                    }
                    selectedItemID = nil
                } label: {
                    Image(systemName: "trash").font(.system(size: 10.5)).foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }

            TextField(
                "Label",
                text: Binding(
                    get: { item.label },
                    set: { v in mutateItem(itemIndex) { $0.label = v } }
                )
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11))

            // Solid controls
            if item.kind == .solid {
                Picker("2.5D Mode", selection: Binding(
                    get: { item.solidMode },
                    set: { v in mutateItem(itemIndex) { $0.solidMode = v } }
                )) {
                    ForEach(SketchSolidMode.allCases) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)

                mmSliderRow(
                    title: "Depth",
                    value: Binding(get: { item.thicknessMM }, set: { v in mutateItem(itemIndex) { $0.thicknessMM = v } }),
                    range: 2...120
                )
            }

            // Hole controls
            if item.kind == .hole {
                Toggle("Through Hole", isOn: Binding(
                    get: { item.isThrough },
                    set: { v in mutateItem(itemIndex) { $0.isThrough = v } }
                ))
                .font(.system(size: 11))
                if !item.isThrough {
                    mmSliderRow(
                        title: "Depth",
                        value: Binding(get: { item.thicknessMM }, set: { v in mutateItem(itemIndex) { $0.thicknessMM = v } }),
                        range: 1...60
                    )
                }
            }

            // Screw / Screw Hole controls
            if item.kind == .screwHole || item.kind == .screw {
                Picker("Metric Size", selection: Binding(
                    get: { item.metricSize ?? .m4 },
                    set: { m in
                        mutateItem(itemIndex) {
                            $0.metricSize = m
                            $0.customDiameterMM = nil
                            $0.threadPitchMM = max(0.8, m.isoPitchMM)
                            $0.geometry = .circle(center: $0.geometry.center2D, diameter: $0.effectiveDiameterMM)
                        }
                    }
                )) {
                    ForEach(MetricScrewSize.allCases) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                .pickerStyle(.menu)
                .font(.system(size: 11))

                if item.kind == .screwHole {
                    Picker("Style", selection: Binding(
                        get: { item.screwHoleStyle },
                        set: { s in mutateItem(itemIndex) { $0.screwHoleStyle = s } }
                    )) {
                        Text("Clearance").tag(ScrewHoleStyle.clearance)
                        Text("Self-Tap").tag(ScrewHoleStyle.selfTapping)
                        Text("Heat-Set").tag(ScrewHoleStyle.heatSetInsert)
                        Text("Printed Thread").tag(ScrewHoleStyle.printedThread)
                    }
                    .pickerStyle(.menu)
                    .font(.system(size: 11))
                } else {
                    mmSliderRow(
                        title: "Length",
                        value: Binding(get: { item.screwLengthMM }, set: { v in mutateItem(itemIndex) { $0.screwLengthMM = v } }),
                        range: 6...60
                    )
                }
            }

            // Gear controls
            if item.kind == .gear {
                Stepper(
                    "Teeth: \(item.gearTeeth)",
                    value: Binding(
                        get: { item.gearTeeth },
                        set: { t in
                            mutateItem(itemIndex) {
                                $0.gearTeeth = t
                                $0.geometry = .circle(center: $0.geometry.center2D, diameter: Double(t) * $0.gearModuleMM)
                            }
                        }
                    ),
                    in: 8...64
                )
                .font(.system(size: 11))

                mmSliderRow(
                    title: "Module",
                    value: Binding(
                        get: { item.gearModuleMM },
                        set: { m in
                            mutateItem(itemIndex) {
                                $0.gearModuleMM = m
                                $0.geometry = .circle(center: $0.geometry.center2D, diameter: Double($0.gearTeeth) * m)
                            }
                        }
                    ),
                    range: 0.8...3.5
                )

                mmSliderRow(
                    title: "Thick",
                    value: Binding(get: { item.thicknessMM }, set: { v in mutateItem(itemIndex) { $0.thicknessMM = v } }),
                    range: 3...40
                )

                Picker("Style", selection: Binding(
                    get: { item.gearStyle },
                    set: { s in mutateItem(itemIndex) { $0.gearStyle = s } }
                )) {
                    ForEach(GearStyle.allCases) { s in
                        Text(s.displayName).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
            }

            // Hinge controls
            if item.kind == .hinge {
                Stepper(
                    "Knuckles: \(item.hingeKnuckles)",
                    value: Binding(get: { item.hingeKnuckles }, set: { v in mutateItem(itemIndex) { $0.hingeKnuckles = v } }),
                    in: 3...9,
                    step: 2
                )
                .font(.system(size: 11))
                mmSliderRow(
                    title: "Barrel Ø",
                    value: Binding(get: { item.hingeBarrelDiameterMM }, set: { v in mutateItem(itemIndex) { $0.hingeBarrelDiameterMM = v } }),
                    range: 4...14
                )
            }

            // Note text
            if item.kind == .note {
                TextField(
                    "Instruction for AI / MCP…",
                    text: Binding(
                        get: { item.noteText },
                        set: { v in mutateItem(itemIndex) { $0.noteText = v; $0.label = v } }
                    ),
                    axis: .vertical
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
                .lineLimit(2...4)
            }

            Text(item.dimensionSummary)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    private var activeSketchSettingsSection: some View {
        let s = activeSketch
        return VStack(alignment: .leading, spacing: 9) {
            Text("ACTIVE SKETCH")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.secondary)

            TextField(
                "Sketch Name",
                text: Binding(
                    get: { s.name },
                    set: { v in viewModel.updateSketchStudio { $0.sketches[activeSketchIndex].name = v } }
                )
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11.5, weight: .semibold))

            // Color Swatches
            HStack(spacing: 6) {
                ForEach(PartColor.allCases) { col in
                    let rgba = col.rgba
                    let c = Color(red: Double(rgba.x), green: Double(rgba.y), blue: Double(rgba.z))
                    Button {
                        viewModel.updateSketchStudio { $0.sketches[activeSketchIndex].color = col }
                    } label: {
                        Circle()
                            .fill(c)
                            .frame(width: 18, height: 18)
                            .overlay(
                                Circle().strokeBorder(Color.white, lineWidth: s.color == col ? 2 : 0)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            mmSliderRow(
                title: "Thickness",
                value: Binding(
                    get: { s.defaultThicknessMM },
                    set: { v in viewModel.updateSketchStudio { $0.sketches[activeSketchIndex].defaultThicknessMM = v } }
                ),
                range: 2...80
            )

            // 3D Offset of this sketch layer relative to other sketches!
            if sketchDoc.sketches.count > 1 {
                VStack(alignment: .leading, spacing: 4) {
                    Text("3D Offset (mm)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        offsetField("X", val: s.offsetMM.x) { v in viewModel.updateSketchStudio { $0.sketches[activeSketchIndex].offsetMM.x = v } }
                        offsetField("Y", val: s.offsetMM.y) { v in viewModel.updateSketchStudio { $0.sketches[activeSketchIndex].offsetMM.y = v } }
                        offsetField("Z", val: s.offsetMM.z) { v in viewModel.updateSketchStudio { $0.sketches[activeSketchIndex].offsetMM.z = v } }
                    }
                }
            }

            TextField(
                "Part notes (e.g. heavy-duty base…)",
                text: Binding(
                    get: { s.notes },
                    set: { v in viewModel.updateSketchStudio { $0.sketches[activeSketchIndex].notes = v } }
                ),
                axis: .vertical
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 10.5))
            .lineLimit(2...3)

            // Duplicate / Delete Active Sketch Actions
            HStack(spacing: 6) {
                Button {
                    duplicateSketch(s)
                } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)

                Button {
                    deleteSketch(id: s.id)
                } label: {
                    Label(sketchDoc.sketches.count > 1 ? "Delete Sketch" : "Clear Sketch", systemImage: "trash")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Color.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 7))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .help("Delete or reset this sketch (100% undoable with ⌘Z)")
            }

            Divider()

            Text("DRAWING OPTIONS")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)
            Toggle("Snap to \(Int(sketchDoc.canvasGridMM)) mm Grid", isOn: Binding(
                get: { sketchDoc.snapToGrid },
                set: { v in viewModel.updateSketchStudio { $0.snapToGrid = v } }
            ))
            .font(.system(size: 11))
            Toggle("Auto-Snap Freehand Shapes", isOn: Binding(
                get: { sketchDoc.autoSnapFreehand },
                set: { v in viewModel.updateSketchStudio { $0.autoSnapFreehand = v } }
            ))
            .font(.system(size: 11))
        }
    }

    private func mmSliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .leading)
            Slider(value: value, in: range)
                .controlSize(.small)
            Text(String(format: "%.1f", value.wrappedValue))
                .font(.system(size: 10, design: .monospaced))
                .frame(width: 34, alignment: .trailing)
        }
    }

    private func offsetField(_ axis: String, val: Double, onChange: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 3) {
            Text(axis).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.secondary)
            TextField("", value: Binding(get: { val }, set: { onChange($0) }), format: .number)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 10, design: .monospaced))
        }
    }

    // MARK: - Popovers & Sheets (Quick Cross-Sketch Connect, 1-Line Photo Scale Calibrator, Note)

    private var quickConnectPopoverView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect Sketches Together")
                .font(.system(size: 13, weight: .bold))

            Picker("From Sketch", selection: Binding(
                get: { quickConnFromSketchID ?? activeSketch.id },
                set: { quickConnFromSketchID = $0 }
            )) {
                ForEach(sketchDoc.sketches) { s in Text(s.name).tag(s.id) }
            }
            .font(.system(size: 11.5))

            Picker("To Sketch", selection: Binding(
                get: { quickConnToSketchID ?? activeSketch.id },
                set: { quickConnToSketchID = $0 }
            )) {
                ForEach(sketchDoc.sketches) { s in Text(s.name).tag(s.id) }
            }
            .font(.system(size: 11.5))

            Picker("Relationship", selection: $quickConnKind) {
                ForEach(SketchConnectionKind.allCases) { k in Text(k.displayName).tag(k) }
            }
            .font(.system(size: 11.5))

            TextField("Optional note (e.g. M4 bolt threads into clamp)", text: $quickConnLabel)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5))

            HStack {
                Spacer()
                Button("Cancel") { showQuickConnectPopover = false }
                Button("Add Connection") {
                    let fromID = quickConnFromSketchID ?? activeSketch.id
                    let toID = quickConnToSketchID ?? activeSketch.id
                    let conn = SketchConnection(
                        kind: quickConnKind,
                        fromSketchID: fromID,
                        toSketchID: toID,
                        viewPlane: activeTab.orthoPlane,
                        label: quickConnLabel
                    )
                    viewModel.updateSketchStudio { $0.connections.append(conn) }
                    selectedConnectionID = conn.id
                    showQuickConnectPopover = false
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var scaleCalibrationSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Calibrate Reference Photo Scale", systemImage: "ruler")
                .font(.system(size: 14, weight: .bold))
            Text("Enter the real-world millimeter length of the line you just drew on the photo. Your photo will scale immediately to exact 1:1 mm.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            HStack {
                TextField("Length in mm", text: $calibrationInputMM)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                Text("mm").font(.system(size: 12, weight: .semibold))
            }
            HStack {
                Spacer()
                Button("Cancel") { pendingCalibrationDistanceMM = nil }
                Button("Apply 1:1 Scale") {
                    if let drawn = pendingCalibrationDistanceMM,
                       let real = Double(calibrationInputMM.trimmingCharacters(in: .whitespacesAndNewlines)),
                       real > 0.5,
                       let plane = activeTab.orthoPlane {
                        mutateRefImage(plane: plane) { $0.calibrateScale(drawnDistanceMM: drawn, realWorldLengthMM: real) }
                        viewModel.showToast("Calibrated photo scale to \(String(format: "%.1f", real)) mm ✓")
                    }
                    pendingCalibrationDistanceMM = nil
                    activeTool = .solidRect
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 340)
    }

    private var noteCreationSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Add AI / MCP Annotation Note", systemImage: "text.bubble")
                .font(.system(size: 14, weight: .bold))
            TextField("e.g. Keep USB-C cable path open here!", text: $noteDraftText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
            HStack {
                Spacer()
                Button("Cancel") { pendingNoteUV = nil }
                Button("Add Note") {
                    if let uv = pendingNoteUV, let plane = activeDrawingPlane {
                        let txt = noteDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let item = SketchItem(
                            plane: plane,
                            kind: .note,
                            label: txt.isEmpty ? "Note" : txt,
                            geometry: .circle(center: uv, diameter: 6.0),
                            noteText: txt.isEmpty ? "Note" : txt
                        )
                        viewModel.updateSketchStudio { $0.sketches[activeSketchIndex].items.append(item) }
                        selectedItemID = item.id
                    }
                    noteDraftText = ""
                    pendingNoteUV = nil
                }
                .buttonStyle(.borderedProminent)
                .tint(.pink)
            }
        }
        .padding(18)
        .frame(width: 340)
    }

    // MARK: - 2D Orthographic Canvas Drawing Engine

    private func screenToUV(_ pt: CGPoint, canvasSize: CGSize) -> SIMD2<Double> {
        let u = Double((pt.x - canvasSize.width * 0.5 - canvasPan.width) / pxPerMM)
        let v = Double((canvasSize.height * 0.5 + canvasPan.height - pt.y) / pxPerMM)
        return SIMD2(u, v)
    }

    private func uvToScreen(_ uv: SIMD2<Double>, canvasSize: CGSize) -> CGPoint {
        CGPoint(
            x: canvasSize.width * 0.5 + canvasPan.width + CGFloat(uv.x) * pxPerMM,
            y: canvasSize.height * 0.5 + canvasPan.height - CGFloat(uv.y) * pxPerMM
        )
    }

    private func snappedUV(_ uv: SIMD2<Double>) -> SIMD2<Double> {
        guard sketchDoc.snapToGrid else { return uv }
        let g = sketchDoc.canvasGridMM
        return SIMD2((uv.x / g).rounded() * g, (uv.y / g).rounded() * g)
    }

    private var activeDragHUDText: String? {
        guard let a = dragStartUV, let b = dragCurrentUV else { return nil }
        let dx = abs(b.x - a.x)
        let dy = abs(b.y - a.y)
        switch activeTool {
        case .solidRect:
            return String(format: "Box: %.1f × %.1f mm", max(1, dx), max(1, dy))
        case .solidCircle, .hole, .screwHole, .screw, .gear:
            let dia = max(2.0, hypot(dx, dy) * 2.0)
            return String(format: "%@: Ø %.1f mm", activeTool.label, dia)
        case .hinge, .ruler:
            return String(format: "%@: %.1f mm", activeTool.label, hypot(dx, dy))
        case .connect:
            return "Drag arrow onto target shape or sketch"
        case .solidFreehand:
            return "Freehand (\(freehandPointsUV.count) pts · \(sketchDoc.autoSnapFreehand ? "Auto-Snap ON" : "Organic"))"
        default:
            return nil
        }
    }

    private func drawOrthoCanvas(context: inout GraphicsContext, size: CGSize, plane: SketchViewPlane) {
        let gridStep = sketchDoc.canvasGridMM
        let topLeftUV = screenToUV(.zero, canvasSize: size)
        let botRightUV = screenToUV(CGPoint(x: size.width, y: size.height), canvasSize: size)

        // 1. Millimeter Grid
        let uMin = floor(min(topLeftUV.x, botRightUV.x) / gridStep) * gridStep
        let uMax = ceil(max(topLeftUV.x, botRightUV.x) / gridStep) * gridStep
        let vMin = floor(min(topLeftUV.y, botRightUV.y) / gridStep) * gridStep
        let vMax = ceil(max(topLeftUV.y, botRightUV.y) / gridStep) * gridStep

        var minorPath = Path()
        var majorPath = Path()
        let majorStep = gridStep * 4.0
        var u = uMin
        while u <= uMax {
            let x = uvToScreen(SIMD2(u, 0), canvasSize: size).x
            let isMajor = abs(u.truncatingRemainder(dividingBy: majorStep)) < 0.01
            if isMajor { majorPath.move(to: CGPoint(x: x, y: 0)); majorPath.addLine(to: CGPoint(x: x, y: size.height)) }
            else { minorPath.move(to: CGPoint(x: x, y: 0)); minorPath.addLine(to: CGPoint(x: x, y: size.height)) }
            u += gridStep
        }
        var v = vMin
        while v <= vMax {
            let y = uvToScreen(SIMD2(0, v), canvasSize: size).y
            let isMajor = abs(v.truncatingRemainder(dividingBy: majorStep)) < 0.01
            if isMajor { majorPath.move(to: CGPoint(x: 0, y: y)); majorPath.addLine(to: CGPoint(x: size.width, y: y)) }
            else { minorPath.move(to: CGPoint(x: 0, y: y)); minorPath.addLine(to: CGPoint(x: size.width, y: y)) }
            v += gridStep
        }
        context.stroke(minorPath, with: .color(.white.opacity(0.045)), lineWidth: 0.7)
        context.stroke(majorPath, with: .color(.white.opacity(0.11)), lineWidth: 1.0)

        // Origin / Print Bed Reference Lines
        let origin = uvToScreen(.zero, canvasSize: size)
        var xAxis = Path(); xAxis.move(to: CGPoint(x: 0, y: origin.y)); xAxis.addLine(to: CGPoint(x: size.width, y: origin.y))
        var yAxis = Path(); yAxis.move(to: CGPoint(x: origin.x, y: 0)); yAxis.addLine(to: CGPoint(x: origin.x, y: size.height))
        context.stroke(xAxis, with: .color(plane.isSideElevation ? .cyan.opacity(0.45) : .red.opacity(0.35)), lineWidth: 1.4)
        context.stroke(yAxis, with: .color(.green.opacity(0.35)), lineWidth: 1.2)

        // 2. Calibrated Reference Image Underlay!
        if let refImg = activeSketch.referenceImage(for: plane), refImg.isVisible,
           let nsImg = decodedImageCache[refImg.id] {
            let centerPt = uvToScreen(refImg.centerMM, canvasSize: size)
            let drawW = CGFloat(refImg.widthMM) * pxPerMM
            let drawH = CGFloat(refImg.heightMM) * pxPerMM
            context.drawLayer { layerCtx in
                layerCtx.opacity = refImg.opacity
                layerCtx.translateBy(x: centerPt.x, y: centerPt.y)
                layerCtx.rotate(by: .degrees(refImg.rotationDeg))
                if refImg.flipHorizontal {
                    layerCtx.scaleBy(x: -1, y: 1)
                }
                layerCtx.draw(Image(nsImage: nsImg), in: CGRect(x: -drawW * 0.5, y: -drawH * 0.5, width: drawW, height: drawH))
            }
            // Subtle calibrated frame outline
            let frameRect = CGRect(x: centerPt.x - drawW * 0.5, y: centerPt.y - drawH * 0.5, width: drawW, height: drawH)
            context.stroke(
                Path(frameRect),
                with: .color(.cyan.opacity(0.35)),
                style: StrokeStyle(lineWidth: 1, dash: [5, 4])
            )
        }

        // 3. Cross-View Ghost Alignment Guides (projects active sketch's OTHER views onto this view!)
        let localBounds = activeSketch.estimatedLocalBounds3D()
        for otherItem in activeSketch.items where otherItem.plane != plane && otherItem.kind != .note {
            let sampled = otherItem.geometry.sampledOutline(circleSegments: 16)
            guard !sampled.points.isEmpty else { continue }
            let depth = activeSketch.faceDepthAlongNormal(for: otherItem.plane, localBounds: localBounds) + otherItem.planeOffsetMM
            let projectedUVs = sampled.points.map {
                plane.project(point3D: otherItem.plane.point3D(uv: $0, depthAlongNormal: depth))
            }
            var mn = projectedUVs[0], mx = projectedUVs[0]
            for p in projectedUVs { mn = SIMD2(min(mn.x, p.x), min(mn.y, p.y)); mx = SIMD2(max(mx.x, p.x), max(mx.y, p.y)) }
            let pA = uvToScreen(mn, canvasSize: size)
            let pB = uvToScreen(mx, canvasSize: size)
            let ghostRect = CGRect(x: min(pA.x, pB.x), y: min(pA.y, pB.y), width: max(2, abs(pB.x - pA.x)), height: max(2, abs(pB.y - pA.y)))
            context.stroke(
                Path(ghostRect),
                with: .color(.white.opacity(0.18)),
                style: StrokeStyle(lineWidth: 1, dash: [4, 5])
            )
        }

        // 4. Other Visible Sketches (Ghosted so you can align & connect across sketches!)
        for other in sketchDoc.sketches where other.isVisible && other.id != activeSketch.id {
            let offUV = plane.project(point3D: other.offsetMM - activeSketch.offsetMM)
            for item in other.items(on: plane) {
                drawCanvasItem(&context, item: item, offsetUV: offUV, canvasSize: size, isSelected: false, opacity: 0.36)
            }
        }

        // 5. Active Sketch Items
        for item in activeSketch.items(on: plane) {
            drawCanvasItem(&context, item: item, offsetUV: .zero, canvasSize: size, isSelected: selectedItemID == item.id, opacity: 1.0)
        }

        // 6. Connection Arrows on this View
        for (idx, conn) in sketchDoc.connections.enumerated() {
            guard let fromS = sketchDoc.sketch(id: conn.fromSketchID),
                  let toS = sketchDoc.sketch(id: conn.toSketchID) else { continue }
            let fromItem = sketchDoc.item(sketchID: conn.fromSketchID, itemID: conn.fromItemID)
            let toItem = sketchDoc.item(sketchID: conn.toSketchID, itemID: conn.toItemID)
            let showHere = (conn.viewPlane == plane) || (fromItem?.plane == plane) || (toItem?.plane == plane)
            guard showHere else { continue }
            let p1 = uvToScreen(plane.project(point3D: fromS.worldPoint3D(for: conn.fromItemID) - activeSketch.offsetMM), canvasSize: size)
            let p2 = uvToScreen(plane.project(point3D: toS.worldPoint3D(for: conn.toItemID) - activeSketch.offsetMM), canvasSize: size)
            drawSwiftUIArrow(
                ctx: &context,
                from: p1,
                to: p2,
                color: selectedConnectionID == conn.id ? .pink : .purple,
                label: "[\(idx + 1)] \(conn.resolvedLabel(in: sketchDoc))"
            )
        }

        // 7. Live Rubber-Band Preview while Dragging
        if let start = dragStartUV, let curr = dragCurrentUV {
            let pA = uvToScreen(start, canvasSize: size)
            let pB = uvToScreen(curr, canvasSize: size)
            switch activeTool {
            case .solidRect:
                let r = CGRect(x: min(pA.x, pB.x), y: min(pA.y, pB.y), width: abs(pB.x - pA.x), height: abs(pB.y - pA.y))
                context.fill(Path(r), with: .color(.blue.opacity(0.18)))
                context.stroke(Path(r), with: .color(.blue), lineWidth: 2)
            case .solidCircle, .hole, .screwHole, .screw, .gear:
                let rad = hypot(pB.x - pA.x, pB.y - pA.y)
                let r = CGRect(x: pA.x - rad, y: pA.y - rad, width: rad * 2, height: rad * 2)
                context.fill(Path(ellipseIn: r), with: .color(activeTool.accent.opacity(0.18)))
                context.stroke(Path(ellipseIn: r), with: .color(activeTool.accent), lineWidth: 2)
            case .solidFreehand:
                if freehandPointsUV.count >= 2 {
                    var path = Path()
                    path.move(to: uvToScreen(freehandPointsUV[0], canvasSize: size))
                    for pt in freehandPointsUV.dropFirst() { path.addLine(to: uvToScreen(pt, canvasSize: size)) }
                    context.stroke(path, with: .color(.blue), lineWidth: 2.2)
                }
            case .hinge:
                var path = Path(); path.move(to: pA); path.addLine(to: pB)
                context.stroke(path, with: .color(.green), lineWidth: 3)
            case .ruler:
                var path = Path(); path.move(to: pA); path.addLine(to: pB)
                context.stroke(path, with: .color(.cyan), style: StrokeStyle(lineWidth: 2.2, dash: [6, 4]))
            case .connect:
                drawSwiftUIArrow(ctx: &context, from: pA, to: pB, color: .purple, label: "Connect →")
            default:
                break
            }
        }
    }

    private func drawCanvasItem(
        _ ctx: inout GraphicsContext,
        item: SketchItem,
        offsetUV: SIMD2<Double>,
        canvasSize: CGSize,
        isSelected: Bool,
        opacity: Double
    ) {
        let sampled = item.geometry.sampledOutline(circleSegments: 36)
        guard !sampled.points.isEmpty else { return }
        let pts = sampled.points.map { uvToScreen($0 + offsetUV, canvasSize: canvasSize) }
        let c = item.kind.colorRGBA
        let col = Color(red: c.r, green: c.g, blue: c.b)

        var path = Path()
        path.move(to: pts[0])
        for p in pts.dropFirst() { path.addLine(to: p) }
        if sampled.isClosed { path.closeSubpath() }

        if sampled.isClosed {
            ctx.fill(path, with: .color(col.opacity(opacity * (isSelected ? 0.28 : 0.16))))
        }

        let style: StrokeStyle
        if item.kind == .hole {
            style = StrokeStyle(lineWidth: isSelected ? 2.8 : 2.0, dash: [6, 4])
        } else if item.kind == .solid && item.solidMode == .carve {
            style = StrokeStyle(lineWidth: isSelected ? 2.8 : 2.0, dash: [8, 3, 2, 3])
        } else {
            style = StrokeStyle(lineWidth: item.kind == .hinge ? 3.5 : (isSelected ? 2.8 : 2.0))
        }
        ctx.stroke(path, with: .color(col.opacity(opacity)), style: style)

        let centerPt = uvToScreen(item.geometry.center2D + offsetUV, canvasSize: canvasSize)
        if item.kind == .screwHole || item.kind == .screw {
            let r = max(4.0, CGFloat(item.effectiveDiameterMM * 0.5) * pxPerMM)
            let inner = Path(ellipseIn: CGRect(x: centerPt.x - r * 0.72, y: centerPt.y - r * 0.72, width: r * 1.44, height: r * 1.44))
            ctx.stroke(inner, with: .color(col.opacity(opacity * 0.85)), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
        } else if item.kind == .gear {
            let r = max(6.0, CGFloat(Double(item.gearTeeth) * item.gearModuleMM * 0.5) * pxPerMM)
            let ticks = min(36, max(8, item.gearTeeth))
            var gearPath = Path()
            for i in 0..<ticks {
                let a = (Double(i) / Double(ticks)) * .pi * 2.0
                gearPath.move(to: CGPoint(x: centerPt.x + CGFloat(cos(a)) * (r - 3), y: centerPt.y + CGFloat(sin(a)) * (r - 3)))
                gearPath.addLine(to: CGPoint(x: centerPt.x + CGFloat(cos(a)) * (r + 4.5), y: centerPt.y + CGFloat(sin(a)) * (r + 4.5)))
            }
            ctx.stroke(gearPath, with: .color(col.opacity(opacity)), lineWidth: 1.6)
        }

        if opacity > 0.7 {
            let txt = Text(item.resolvedTitle)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isSelected ? Color.white : col)
            ctx.draw(txt, at: CGPoint(x: centerPt.x, y: centerPt.y - 12))
        }
    }

    // MARK: - 3D Angled Multi-Side Projection Renderer (Used by BOTH Mini Corner Card & Full 3D Angled Tab!)

    private func drawAngled3DCanvas(
        context: inout GraphicsContext,
        size: CGSize,
        azimuth: Double,
        elevation: Double,
        explodeMM: Double,
        showExtrusion: Bool,
        showImages: Bool,
        showConnections: Bool,
        highlightPlane: SketchViewPlane?,
        highlightSketchID: UUID,
        showActiveFaceGrid: Bool = false,
        includeLivePreview: Bool = false,
        cameraOverride: SketchAngledCamera? = nil
    ) {
        let cam = cameraOverride ?? SketchAngledCamera.fit(
            document: sketchDoc,
            azimuth: azimuth,
            elevation: elevation,
            explodeMM: explodeMM,
            width: Double(size.width),
            height: Double(size.height)
        )

        func toScreen(_ p3: SIMD3<Double>) -> CGPoint {
            let s = cam.toScreen(p3)
            return CGPoint(x: s.x, y: s.y)
        }

        let visibleSketches = sketchDoc.sketches.filter(\.isVisible)

        // Subtle Z=0 print bed floor grid in 3D!
        var floorGrid = Path()
        for g in stride(from: -60.0, through: 60.0, by: 20.0) {
            floorGrid.move(to: toScreen(SIMD3(g, -60, 0)))
            floorGrid.addLine(to: toScreen(SIMD3(g, 60, 0)))
            floorGrid.move(to: toScreen(SIMD3(-60, g, 0)))
            floorGrid.addLine(to: toScreen(SIMD3(60, g, 0)))
        }
        context.stroke(floorGrid, with: .color(.white.opacity(0.06)), lineWidth: 0.7)

        // Draw each Sketch's 3D bounding faces + projected 2D strokes on every side!
        for (idx, sketch) in visibleSketches.enumerated() {
            let lb = sketch.estimatedLocalBounds3D()
            let off = SketchAngledCamera.explodedOffset(for: sketch, index: idx, visibleSketches: visibleSketches, explodeMM: explodeMM)
            let mn = lb.min + off
            let mx = lb.max + off
            let rgba = sketch.color.rgba
            let tint = Color(red: Double(rgba.x), green: Double(rgba.y), blue: Double(rgba.z))
            let isFocus = sketch.id == highlightSketchID

            let corners = [
                SIMD3(mn.x, mn.y, mn.z), SIMD3(mx.x, mn.y, mn.z),
                SIMD3(mx.x, mx.y, mn.z), SIMD3(mn.x, mx.y, mn.z),
                SIMD3(mn.x, mn.y, mx.z), SIMD3(mx.x, mn.y, mx.z),
                SIMD3(mx.x, mx.y, mx.z), SIMD3(mn.x, mx.y, mx.z)
            ].map(toScreen)

            if showExtrusion {
                let faces = [[0,1,2,3],[4,5,6,7],[0,1,5,4],[1,2,6,5],[2,3,7,6],[3,0,4,7]]
                for f in faces {
                    var fp = Path()
                    fp.move(to: corners[f[0]])
                    fp.addLine(to: corners[f[1]])
                    fp.addLine(to: corners[f[2]])
                    fp.addLine(to: corners[f[3]])
                    fp.closeSubpath()
                    context.fill(fp, with: .color(tint.opacity(isFocus ? 0.065 : 0.03)))
                }
            }

            if isFocus, let hp = highlightPlane {
                let faceQuad: [Int]
                switch hp {
                case .top:    faceQuad = [4,5,6,7]
                case .bottom: faceQuad = [0,1,2,3]
                case .front:  faceQuad = [0,1,5,4]
                case .back:   faceQuad = [2,3,7,6]
                case .right:  faceQuad = [1,2,6,5]
                case .left:   faceQuad = [3,0,4,7]
                }
                var hpPath = Path()
                hpPath.move(to: corners[faceQuad[0]])
                for k in faceQuad.dropFirst() { hpPath.addLine(to: corners[k]) }
                hpPath.closeSubpath()
                context.fill(hpPath, with: .color(.cyan.opacity(showActiveFaceGrid ? 0.14 : 0.10)))
                context.stroke(hpPath, with: .color(.cyan.opacity(0.75)), lineWidth: showActiveFaceGrid ? 1.8 : 1.4)

                if showActiveFaceGrid {
                    let depth = sketch.faceDepthAlongNormal(for: hp, localBounds: lb)
                    let uRange: (Double, Double)
                    let vRange: (Double, Double)
                    switch hp {
                    case .top, .bottom:
                        uRange = (lb.min.x, lb.max.x)
                        vRange = (lb.min.y, lb.max.y)
                    case .front, .back:
                        uRange = (lb.min.x, lb.max.x)
                        vRange = (lb.min.z, lb.max.z)
                    case .right, .left:
                        uRange = (lb.min.y, lb.max.y)
                        vRange = (lb.min.z, lb.max.z)
                    }
                    let step = max(5.0, sketchDoc.canvasGridMM * 2.0)
                    var faceGrid = Path()
                    var gu = ceil(uRange.0 / step) * step
                    while gu < uRange.1 {
                        faceGrid.move(to: toScreen(hp.point3D(uv: SIMD2(gu, vRange.0), depthAlongNormal: depth) + off))
                        faceGrid.addLine(to: toScreen(hp.point3D(uv: SIMD2(gu, vRange.1), depthAlongNormal: depth) + off))
                        gu += step
                    }
                    var gv = ceil(vRange.0 / step) * step
                    while gv < vRange.1 {
                        faceGrid.move(to: toScreen(hp.point3D(uv: SIMD2(uRange.0, gv), depthAlongNormal: depth) + off))
                        faceGrid.addLine(to: toScreen(hp.point3D(uv: SIMD2(uRange.1, gv), depthAlongNormal: depth) + off))
                        gv += step
                    }
                    context.stroke(faceGrid, with: .color(.cyan.opacity(0.24)), lineWidth: 0.75)
                }
            }

            let edges = [(0,1),(1,2),(2,3),(3,0),(4,5),(5,6),(6,7),(7,4),(0,4),(1,5),(2,6),(3,7)]
            var wire = Path()
            for (a, b) in edges { wire.move(to: corners[a]); wire.addLine(to: corners[b]) }
            context.stroke(wire, with: .color(tint.opacity(isFocus ? 0.45 : 0.25)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))

            if showImages {
                for plane in SketchViewPlane.allCases {
                    if let refImg = sketch.referenceImage(for: plane), refImg.isVisible {
                        let hw = refImg.widthMM * 0.5, hh = refImg.heightMM * 0.5
                        let depth = sketch.faceDepthAlongNormal(for: plane, localBounds: lb)
                        let imgCorners = [
                            refImg.centerMM + SIMD2(-hw, -hh),
                            refImg.centerMM + SIMD2(hw, -hh),
                            refImg.centerMM + SIMD2(hw, hh),
                            refImg.centerMM + SIMD2(-hw, hh)
                        ].map { toScreen(plane.point3D(uv: $0, depthAlongNormal: depth) + off) }
                        var ip = Path()
                        ip.move(to: imgCorners[0])
                        for pt in imgCorners.dropFirst() { ip.addLine(to: pt) }
                        ip.closeSubpath()
                        context.fill(ip, with: .color(.cyan.opacity(0.09)))
                        context.stroke(ip, with: .color(.cyan.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
            }

            for item in sketch.items {
                let sampled = item.geometry.sampledOutline(circleSegments: 24)
                guard sampled.points.count >= 2 else { continue }
                let depth = sketch.faceDepthAlongNormal(for: item.plane, localBounds: lb) + item.planeOffsetMM
                let scr = sampled.points.map { toScreen(item.plane.point3D(uv: $0, depthAlongNormal: depth) + off) }
                let c = item.kind.colorRGBA
                let col = Color(red: c.r, green: c.g, blue: c.b)
                let isSel = (selectedItemID == item.id && isFocus)

                var p = Path()
                p.move(to: scr[0])
                for pt in scr.dropFirst() { p.addLine(to: pt) }
                if sampled.isClosed {
                    p.closeSubpath()
                    ctxFill(&context, path: p, color: col.opacity(isSel ? 0.34 : (item.kind == .solid ? 0.22 : 0.14)))
                }
                context.stroke(
                    p,
                    with: .color(isSel ? Color.white : col.opacity(isFocus ? 0.96 : 0.65)),
                    style: item.kind == .hole
                        ? StrokeStyle(lineWidth: isSel ? 2.4 : 1.5, dash: [4, 3])
                        : StrokeStyle(lineWidth: item.kind == .hinge ? 2.8 : (isSel ? 2.5 : 1.7))
                )
            }

            if size.width > 260 {
                let labelPt = toScreen(SIMD3((mn.x + mx.x) * 0.5, (mn.y + mx.y) * 0.5, mx.z + 4.0))
                context.draw(Text(sketch.name).font(.system(size: 10.5, weight: .bold)).foregroundStyle(tint), at: labelPt)
            }
        }

        if showConnections {
            for (idx, conn) in sketchDoc.connections.enumerated() {
                guard let fromIdx = visibleSketches.firstIndex(where: { $0.id == conn.fromSketchID }),
                      let toIdx = visibleSketches.firstIndex(where: { $0.id == conn.toSketchID }) else { continue }
                let fromS = visibleSketches[fromIdx]
                let toS = visibleSketches[toIdx]
                let pA3 = fromS.worldPoint3D(for: conn.fromItemID) - fromS.offsetMM + SketchAngledCamera.explodedOffset(for: fromS, index: fromIdx, visibleSketches: visibleSketches, explodeMM: explodeMM)
                let pB3 = toS.worldPoint3D(for: conn.toItemID) - toS.offsetMM + SketchAngledCamera.explodedOffset(for: toS, index: toIdx, visibleSketches: visibleSketches, explodeMM: explodeMM)
                drawSwiftUIArrow(
                    ctx: &context,
                    from: toScreen(pA3),
                    to: toScreen(pB3),
                    color: selectedConnectionID == conn.id ? .pink : .purple,
                    label: size.width > 260 ? "[\(idx + 1)] \(conn.resolvedLabel(in: sketchDoc))" : nil
                )
            }
        }

        // Live 3D Perspective Rubber-Band Drawing Preview on `angledDrawPlane`!
        if includeLivePreview {
            if activeTool == .connect, let a = angledConnectStartPt, let b = angledConnectEndPt {
                drawSwiftUIArrow(ctx: &context, from: a, to: b, color: .purple, label: "Connect →")
            } else if let sUV = dragStartUV, let cUV = dragCurrentUV,
                      let focusIdx = visibleSketches.firstIndex(where: { $0.id == highlightSketchID }) {
                let sketch = visibleSketches[focusIdx]
                let lb = sketch.estimatedLocalBounds3D()
                let off = SketchAngledCamera.explodedOffset(for: sketch, index: focusIdx, visibleSketches: visibleSketches, explodeMM: explodeMM)
                let depth = sketch.faceDepthAlongNormal(for: angledDrawPlane, localBounds: lb)
                func facePt(_ uv: SIMD2<Double>) -> CGPoint {
                    toScreen(angledDrawPlane.point3D(uv: uv, depthAlongNormal: depth) + off)
                }

                let previewGeom: SketchShapeGeometry? = {
                    switch activeTool {
                    case .solidRect:
                        let w = max(0.5, abs(cUV.x - sUV.x)), h = max(0.5, abs(cUV.y - sUV.y))
                        return .rectangle(center: (sUV + cUV) * 0.5, size: SIMD2(w, h), cornerRadius: 0)
                    case .solidCircle, .hole, .screwHole, .screw, .gear:
                        let d = max(1.0, hypot(cUV.x - sUV.x, cUV.y - sUV.y) * 2.0)
                        return .circle(center: sUV, diameter: d)
                    case .solidFreehand:
                        return freehandPointsUV.count >= 2 ? .polygon(points: freehandPointsUV, isClosed: false) : nil
                    case .hinge:
                        return .line(start: sUV, end: cUV)
                    default:
                        return nil
                    }
                }()

                if let geom = previewGeom {
                    let sampled = geom.sampledOutline(circleSegments: 32)
                    if sampled.points.count >= 2 {
                        let pts = sampled.points.map(facePt)
                        var p = Path()
                        p.move(to: pts[0])
                        for pt in pts.dropFirst() { p.addLine(to: pt) }
                        if sampled.isClosed {
                            p.closeSubpath()
                            context.fill(p, with: .color(activeTool.accent.opacity(0.24)))
                        }
                        context.stroke(p, with: .color(activeTool.accent), lineWidth: 2.3)
                    }
                }
            }
        }
    }

    // MARK: - 3D Angled Direct Drawing & Orbit Gestures

    private func angledActiveWorldOffset() -> SIMD3<Double> {
        let visibleSketches = sketchDoc.sketches.filter(\.isVisible)
        if let idx = visibleSketches.firstIndex(where: { $0.id == activeSketch.id }) {
            return SketchAngledCamera.explodedOffset(for: activeSketch, index: idx, visibleSketches: visibleSketches, explodeMM: angledExplodeMM)
        }
        return activeSketch.offsetMM
    }

    private func angled3DDragGesture(canvasSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { val in
                let isOptionOrbit = NSEvent.modifierFlags.contains(.option)
                if angledOrbitMode || isOptionOrbit {
                    frozenAngledCam = nil
                    if let last = angledDragLast {
                        angledAzimuth += Double(val.location.x - last.x) * 0.009
                        angledElevation = min(1.42, max(-1.32, angledElevation + Double(val.location.y - last.y) * 0.009))
                    }
                    angledDragLast = val.location
                    return
                }

                let cam: SketchAngledCamera
                if let existing = frozenAngledCam {
                    cam = existing
                } else {
                    let fresh = SketchAngledCamera.fit(
                        document: sketchDoc,
                        azimuth: angledAzimuth,
                        elevation: angledElevation,
                        explodeMM: angledExplodeMM,
                        width: Double(canvasSize.width),
                        height: Double(canvasSize.height)
                    )
                    frozenAngledCam = fresh
                    cam = fresh
                }

                if activeTool == .connect {
                    if angledConnectStartPt == nil {
                        angledConnectStartPt = val.startLocation
                        connectSourceRef = hitTest3DAngled(at: val.startLocation, camera: cam)
                    }
                    angledConnectEndPt = val.location
                    return
                }

                let lb = activeSketch.estimatedLocalBounds3D()
                let off = angledActiveWorldOffset()
                let depth = activeSketch.faceDepthAlongNormal(for: angledDrawPlane, localBounds: lb)
                guard let rawStart = cam.rayIntersectPlane(
                    screenPt: SIMD2(Double(val.startLocation.x), Double(val.startLocation.y)),
                    plane: angledDrawPlane,
                    depthAlongNormal: depth,
                    sketchWorldOffset: off
                ), let rawCurr = cam.rayIntersectPlane(
                    screenPt: SIMD2(Double(val.location.x), Double(val.location.y)),
                    plane: angledDrawPlane,
                    depthAlongNormal: depth,
                    sketchWorldOffset: off
                ) else {
                    frozenAngledCam = nil
                    if let last = angledDragLast {
                        angledAzimuth += Double(val.location.x - last.x) * 0.009
                        angledElevation = min(1.42, max(-1.32, angledElevation + Double(val.location.y - last.y) * 0.009))
                    }
                    angledDragLast = val.location
                    return
                }

                let sUV = activeTool == .solidFreehand ? rawStart : snappedUV(rawStart)
                let cUV = activeTool == .solidFreehand ? rawCurr : snappedUV(rawCurr)

                if dragStartUV == nil {
                    dragStartUV = sUV
                    if activeTool == .select {
                        if let hit = hitTestItem(at: rawStart, plane: angledDrawPlane, in: activeSketch) {
                            selectedItemID = hit.id
                            selectedConnectionID = nil
                            movingItemOrigin = hit.geometry
                            viewModel.recordSketchUndo()
                        } else {
                            movingItemOrigin = nil
                        }
                    } else if activeTool == .solidFreehand {
                        freehandPointsUV = [rawStart]
                    }
                }

                dragCurrentUV = cUV

                if activeTool == .select {
                    if let itemID = selectedItemID, let orig = movingItemOrigin {
                        let delta = snappedUV(rawCurr) - snappedUV(rawStart)
                        var moved = orig
                        moved.translate(by: delta)
                        viewModel.updateSketchStudio(recordUndo: false) { doc in
                            if let idx = doc.sketches[activeSketchIndex].items.firstIndex(where: { $0.id == itemID }) {
                                doc.sketches[activeSketchIndex].items[idx].geometry = moved
                            }
                        }
                    } else {
                        if let last = angledDragLast {
                            angledAzimuth += Double(val.location.x - last.x) * 0.009
                            angledElevation = min(1.42, max(-1.32, angledElevation + Double(val.location.y - last.y) * 0.009))
                        }
                        angledDragLast = val.location
                        frozenAngledCam = nil
                    }
                } else if activeTool == .solidFreehand {
                    freehandPointsUV.append(rawCurr)
                }
            }
            .onEnded { val in
                let usedCam = frozenAngledCam
                defer {
                    angledDragLast = nil
                    frozenAngledCam = nil
                    dragStartUV = nil
                    dragCurrentUV = nil
                    freehandPointsUV = []
                    movingItemOrigin = nil
                    connectSourceRef = nil
                    angledConnectStartPt = nil
                    angledConnectEndPt = nil
                }

                if angledOrbitMode || NSEvent.modifierFlags.contains(.option) { return }

                if activeTool == .connect, let cam = usedCam {
                    let src = connectSourceRef ?? (activeSketch.id, nil)
                    let dst = hitTest3DAngled(at: val.location, camera: cam) ?? (activeSketch.id, nil)
                    if src.sketchID == dst.sketchID && src.itemID == dst.itemID { return }
                    let srcItem = sketchDoc.item(sketchID: src.sketchID, itemID: src.itemID)
                    let dstItem = sketchDoc.item(sketchID: dst.sketchID, itemID: dst.itemID)
                    let inferred = SketchConnectionKind.infer(from: srcItem, to: dstItem)
                    let conn = SketchConnection(
                        kind: inferred,
                        fromSketchID: src.sketchID,
                        fromItemID: src.itemID,
                        toSketchID: dst.sketchID,
                        toItemID: dst.itemID,
                        viewPlane: nil
                    )
                    viewModel.updateSketchStudio { $0.connections.append(conn) }
                    selectedConnectionID = conn.id
                    selectedItemID = nil
                    viewModel.showToast("Connected in 3D: \(inferred.displayName) ✓")
                    return
                }

                guard let sUV = dragStartUV, let cUV = dragCurrentUV else { return }
                commitDrawnItem(tool: activeTool, plane: angledDrawPlane, sUV: sUV, cUV: cUV, freehand: freehandPointsUV)
            }
    }

    private func handleAngled3DTap(at pt: CGPoint, canvasSize: CGSize) {
        let cam = SketchAngledCamera.fit(
            document: sketchDoc,
            azimuth: angledAzimuth,
            elevation: angledElevation,
            explodeMM: angledExplodeMM,
            width: Double(canvasSize.width),
            height: Double(canvasSize.height)
        )

        if !angledOrbitMode && activeTool == .note {
            let lb = activeSketch.estimatedLocalBounds3D()
            let depth = activeSketch.faceDepthAlongNormal(for: angledDrawPlane, localBounds: lb)
            if let uv = cam.rayIntersectPlane(
                screenPt: SIMD2(Double(pt.x), Double(pt.y)),
                plane: angledDrawPlane,
                depthAlongNormal: depth,
                sketchWorldOffset: angledActiveWorldOffset()
            ) {
                pendingNoteUV = snappedUV(uv)
            }
            return
        }

        if let hit = hitTest3DAngled(at: pt, camera: cam) {
            activeSketchID = hit.sketchID
            selectedItemID = hit.itemID
            selectedConnectionID = nil
            if let item = sketchDoc.item(sketchID: hit.sketchID, itemID: hit.itemID) {
                angledDrawPlane = item.plane
            }
        } else {
            selectedItemID = nil
            selectedConnectionID = nil
        }
    }

    private func hitTest3DAngled(at pt: CGPoint, camera: SketchAngledCamera) -> (sketchID: UUID, itemID: UUID?)? {
        let visibleSketches = sketchDoc.sketches.filter(\.isVisible)
        var bestDist: Double = 28.0
        var bestMatch: (UUID, UUID?)? = nil

        for (idx, sketch) in visibleSketches.enumerated() {
            let lb = sketch.estimatedLocalBounds3D()
            let off = SketchAngledCamera.explodedOffset(for: sketch, index: idx, visibleSketches: visibleSketches, explodeMM: angledExplodeMM)
            for item in sketch.items {
                let depth = sketch.faceDepthAlongNormal(for: item.plane, localBounds: lb) + item.planeOffsetMM
                let center3 = item.plane.point3D(uv: item.geometry.center2D, depthAlongNormal: depth) + off
                let scr = camera.toScreen(center3)
                let d = hypot(Double(pt.x) - scr.x, Double(pt.y) - scr.y)
                if d < bestDist {
                    bestDist = d
                    bestMatch = (sketch.id, item.id)
                }
            }
            let boxScr = camera.toScreen(lb.center + off)
            let boxD = hypot(Double(pt.x) - boxScr.x, Double(pt.y) - boxScr.y)
            if bestMatch == nil && boxD < 52.0 {
                bestMatch = (sketch.id, nil)
            }
        }
        return bestMatch
    }

    private func commitDrawnItem(
        tool: SketchDrawTool,
        plane: SketchViewPlane,
        sUV: SIMD2<Double>,
        cUV: SIMD2<Double>,
        freehand: [SIMD2<Double>]
    ) {
        switch tool {
        case .solidRect:
            let w = abs(cUV.x - sUV.x), h = abs(cUV.y - sUV.y)
            guard w >= 1.5 && h >= 1.5 else { return }
            appendItem(SketchItem(
                plane: plane,
                kind: .solid,
                geometry: .rectangle(center: (sUV + cUV) * 0.5, size: SIMD2(w, h), cornerRadius: 0),
                thicknessMM: activeSketch.defaultThicknessMM
            ))

        case .solidCircle:
            let d = max(2.0, hypot(cUV.x - sUV.x, cUV.y - sUV.y) * 2.0)
            appendItem(SketchItem(
                plane: plane,
                kind: .solid,
                geometry: .circle(center: sUV, diameter: d),
                thicknessMM: activeSketch.defaultThicknessMM
            ))

        case .solidFreehand:
            guard freehand.count >= 3 else { return }
            let geom = SketchAutoSnap.classify(
                points: freehand,
                preferClosed: true,
                enableShapeSnap: sketchDoc.autoSnapFreehand
            )
            appendItem(SketchItem(
                plane: plane,
                kind: .solid,
                geometry: geom,
                thicknessMM: activeSketch.defaultThicknessMM
            ))

        case .hole:
            let d = max(2.0, hypot(cUV.x - sUV.x, cUV.y - sUV.y) * 2.0)
            appendItem(SketchItem(
                plane: plane,
                kind: .hole,
                geometry: .circle(center: sUV, diameter: d),
                thicknessMM: activeSketch.defaultThicknessMM,
                isThrough: true
            ))

        case .screwHole:
            let d = max(2.5, hypot(cUV.x - sUV.x, cUV.y - sUV.y) * 2.0)
            let nearest = nearestMetricSize(forDiameter: d)
            appendItem(SketchItem(
                plane: plane,
                kind: .screwHole,
                geometry: .circle(center: sUV, diameter: nearest.clearanceDiameterMM),
                thicknessMM: activeSketch.defaultThicknessMM,
                isThrough: true,
                metricSize: nearest,
                screwHoleStyle: nearest.supportsDirectPrintedThread ? .printedThread : .clearance,
                threadPitchMM: max(0.8, nearest.isoPitchMM)
            ))

        case .screw:
            let d = max(2.5, hypot(cUV.x - sUV.x, cUV.y - sUV.y) * 2.0)
            let nearest = nearestMetricSize(forDiameter: d)
            appendItem(SketchItem(
                plane: plane,
                kind: .screw,
                geometry: .circle(center: sUV, diameter: nearest.nominalDiameterMM),
                thicknessMM: 16.0,
                metricSize: nearest,
                threadPitchMM: max(0.8, nearest.isoPitchMM),
                screwLengthMM: max(10.0, activeSketch.defaultThicknessMM + 4.0)
            ))

        case .gear:
            let pitchD = max(12.0, hypot(cUV.x - sUV.x, cUV.y - sUV.y) * 2.0)
            let mod = 1.5
            let teeth = max(10, min(60, Int((pitchD / mod).rounded())))
            appendItem(SketchItem(
                plane: plane,
                kind: .gear,
                geometry: .circle(center: sUV, diameter: Double(teeth) * mod),
                thicknessMM: min(14.0, max(6.0, activeSketch.defaultThicknessMM * 0.6)),
                gearTeeth: teeth,
                gearModuleMM: mod,
                gearStyle: .herringbone,
                gearBoreMM: 5.0
            ))

        case .hinge:
            guard hypot(cUV.x - sUV.x, cUV.y - sUV.y) >= 8.0 else { return }
            appendItem(SketchItem(
                plane: plane,
                kind: .hinge,
                geometry: .line(start: sUV, end: cUV),
                hingeKnuckles: 5,
                hingeBarrelDiameterMM: 6.5,
                hingeClearanceMM: 0.35
            ))

        case .note:
            pendingNoteUV = cUV

        default:
            break
        }
    }

    private func ctxFill(_ ctx: inout GraphicsContext, path: Path, color: Color) {
        ctx.fill(path, with: .color(color))
    }

    private func drawSwiftUIArrow(
        ctx: inout GraphicsContext,
        from a: CGPoint,
        to b: CGPoint,
        color: Color,
        label: String?
    ) {
        let dx = b.x - a.x
        let dy = b.y - a.y
        guard hypot(dx, dy) > 4 else { return }
        let mid = CGPoint(x: (a.x + b.x) * 0.5 - dy * 0.14, y: (a.y + b.y) * 0.5 + dx * 0.14)

        var curve = Path()
        curve.move(to: a)
        curve.addQuadCurve(to: b, control: mid)
        ctx.stroke(curve, with: .color(color), lineWidth: 2.2)

        let ang = atan2(b.y - mid.y, b.x - mid.x)
        let hl: CGFloat = 9.5
        let sp: CGFloat = 0.44
        var head = Path()
        head.move(to: b)
        head.addLine(to: CGPoint(x: b.x - hl * cos(ang - sp), y: b.y - hl * sin(ang - sp)))
        head.addLine(to: CGPoint(x: b.x - hl * cos(ang + sp), y: b.y - hl * sin(ang + sp)))
        head.closeSubpath()
        ctx.fill(head, with: .color(color))

        if let label, !label.isEmpty {
            let txt = Text(label)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(color)
            ctx.draw(txt, at: CGPoint(x: mid.x, y: mid.y - 8))
        }
    }

    // MARK: - Orthographic Interactions (Draw, Move, Connect Arrows, Scale Calibrator, Drop Images!)

    private func orthoDragGesture(canvasSize: CGSize, plane: SketchViewPlane) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { val in
                let rawStart = screenToUV(val.startLocation, canvasSize: canvasSize)
                let rawCurr = screenToUV(val.location, canvasSize: canvasSize)
                let sUV = activeTool == .solidFreehand || activeTool == .ruler ? rawStart : snappedUV(rawStart)
                let cUV = activeTool == .solidFreehand || activeTool == .ruler ? rawCurr : snappedUV(rawCurr)

                if dragStartUV == nil {
                    dragStartUV = sUV
                    if activeTool == .select {
                        if let hit = hitTestItem(at: rawStart, plane: plane, in: activeSketch) {
                            selectedItemID = hit.id
                            selectedConnectionID = nil
                            movingItemOrigin = hit.geometry
                            viewModel.recordSketchUndo()
                        } else {
                            movingItemOrigin = nil
                        }
                    } else if activeTool == .connect {
                        connectSourceRef = hitTestAcrossAllSketches(at: rawStart, plane: plane)
                    } else if activeTool == .solidFreehand {
                        freehandPointsUV = [rawStart]
                    }
                }

                dragCurrentUV = cUV

                if activeTool == .select, let itemID = selectedItemID, let orig = movingItemOrigin {
                    let delta = snappedUV(rawCurr) - snappedUV(rawStart)
                    var moved = orig
                    moved.translate(by: delta)
                    viewModel.updateSketchStudio(recordUndo: false) { doc in
                        if let idx = doc.sketches[activeSketchIndex].items.firstIndex(where: { $0.id == itemID }) {
                            doc.sketches[activeSketchIndex].items[idx].geometry = moved
                        }
                    }
                } else if activeTool == .solidFreehand {
                    freehandPointsUV.append(rawCurr)
                }
            }
            .onEnded { val in
                defer {
                    dragStartUV = nil
                    dragCurrentUV = nil
                    freehandPointsUV = []
                    movingItemOrigin = nil
                    connectSourceRef = nil
                }

                guard let sUV = dragStartUV, let cUV = dragCurrentUV else { return }
                let rawEnd = screenToUV(val.location, canvasSize: canvasSize)

                switch activeTool {
                case .select:
                    if movingItemOrigin == nil {
                        // Pan canvas smoothly when dragging empty space in Select mode!
                        canvasPan = CGSize(width: canvasPan.width + val.translation.width, height: canvasPan.height + val.translation.height)
                    }

                case .solidRect, .solidCircle, .solidFreehand, .hole, .screwHole, .screw, .gear, .hinge:
                    commitDrawnItem(tool: activeTool, plane: plane, sUV: sUV, cUV: cUV, freehand: freehandPointsUV)

                case .connect:
                    let src = connectSourceRef ?? (activeSketch.id, nil)
                    let dst = hitTestAcrossAllSketches(at: rawEnd, plane: plane) ?? (activeSketch.id, nil)
                    if src.sketchID == dst.sketchID && src.itemID == dst.itemID { return }
                    let srcItem = sketchDoc.item(sketchID: src.sketchID, itemID: src.itemID)
                    let dstItem = sketchDoc.item(sketchID: dst.sketchID, itemID: dst.itemID)
                    let inferred = SketchConnectionKind.infer(from: srcItem, to: dstItem)
                    let conn = SketchConnection(
                        kind: inferred,
                        fromSketchID: src.sketchID,
                        fromItemID: src.itemID,
                        toSketchID: dst.sketchID,
                        toItemID: dst.itemID,
                        viewPlane: plane
                    )
                    viewModel.updateSketchStudio { $0.connections.append(conn) }
                    selectedConnectionID = conn.id
                    selectedItemID = nil
                    viewModel.showToast("Connected: \(inferred.displayName) ✓")

                case .ruler:
                    let drawnDist = hypot(rawEnd.x - sUV.x, rawEnd.y - sUV.y)
                    if drawnDist > 1.0, activeSketch.referenceImage(for: plane) != nil {
                        pendingCalibrationDistanceMM = drawnDist
                        calibrationInputMM = String(format: "%.0f", drawnDist)
                    } else if activeSketch.referenceImage(for: plane) == nil {
                        viewModel.showToast("Import a reference photo onto \(plane.displayName) view first", isError: true)
                    }

                case .note:
                    pendingNoteUV = cUV
                }
            }
    }

    private func handleOrthoTap(at pt: CGPoint, canvasSize: CGSize, plane: SketchViewPlane) {
        let uv = screenToUV(pt, canvasSize: canvasSize)
        if activeTool == .note {
            pendingNoteUV = snappedUV(uv)
            return
        }
        if activeTool == .select {
            if let hit = hitTestItem(at: uv, plane: plane, in: activeSketch) {
                selectedItemID = hit.id
                selectedConnectionID = nil
            } else {
                selectedItemID = nil
                selectedConnectionID = nil
            }
        }
    }

    private func hitTestItem(at uv: SIMD2<Double>, plane: SketchViewPlane, in sketch: SketchLayer) -> SketchItem? {
        let tol = max(2.5, Double(8.0 / pxPerMM))
        for item in sketch.items(on: plane).reversed() {
            if item.geometry.hitTest(point: uv, toleranceMM: tol) {
                return item
            }
        }
        return nil
    }

    private func hitTestAcrossAllSketches(at uv: SIMD2<Double>, plane: SketchViewPlane) -> (sketchID: UUID, itemID: UUID?)? {
        if let hit = hitTestItem(at: uv, plane: plane, in: activeSketch) {
            return (activeSketch.id, hit.id)
        }
        for other in sketchDoc.sketches where other.isVisible && other.id != activeSketch.id {
            let offUV = plane.project(point3D: other.offsetMM - activeSketch.offsetMM)
            if let hit = hitTestItem(at: uv - offUV, plane: plane, in: other) {
                return (other.id, hit.id)
            }
        }
        return nil
    }

    // MARK: - Helpers & Mutations

    private func appendItem(_ item: SketchItem) {
        viewModel.updateSketchStudio { doc in
            doc.sketches[activeSketchIndex].items.append(item)
        }
        selectedItemID = item.id
        selectedConnectionID = nil
    }

    private func mutateItem(_ index: Int, _ mutate: (inout SketchItem) -> Void) {
        viewModel.updateSketchStudio { doc in
            guard activeSketchIndex < doc.sketches.count,
                  index < doc.sketches[activeSketchIndex].items.count else { return }
            mutate(&doc.sketches[activeSketchIndex].items[index])
        }
    }

    private func mutateRefImage(plane: SketchViewPlane, _ mutate: (inout SketchReferenceImage) -> Void) {
        viewModel.updateSketchStudio { doc in
            guard activeSketchIndex < doc.sketches.count,
                  var img = doc.sketches[activeSketchIndex].referenceImage(for: plane) else { return }
            mutate(&img)
            doc.sketches[activeSketchIndex].setReferenceImage(img, for: plane)
        }
    }

    private func addNewSketch() {
        let nextNum = sketchDoc.sketches.count + 1
        let color = SketchDocument.defaultPaletteColor(forIndex: nextNum - 1)
        let col = (nextNum - 1) % 3
        let row = (nextNum - 1) / 3
        let newSketch = SketchLayer(
            name: "Sketch \(nextNum)",
            color: color,
            offsetMM: SIMD3(Double(nextNum - 1) * 75.0, 0, 0),
            boardCardPosition: SIMD2(170.0 + Double(col) * 250.0, 190.0 + Double(row) * 220.0)
        )
        viewModel.updateSketchStudio { $0.sketches.append(newSketch) }
        activeSketchID = newSketch.id
        selectedItemID = nil
        selectedConnectionID = nil
    }

    private func deleteSketch(id: UUID) {
        let deletedName = sketchDoc.sketch(id: id)?.name ?? "Sketch"
        var outcome: (wasReset: Bool, nextActiveID: UUID)? = nil
        viewModel.updateSketchStudio { doc in
            outcome = doc.deleteSketch(id: id)
        }
        if let res = outcome {
            activeSketchID = res.nextActiveID
            viewModel.showToast(
                res.wasReset
                    ? "Cleared \"\(deletedName)\" (⌘Z to undo)"
                    : "Deleted \"\(deletedName)\" (⌘Z to undo)"
            )
        }
        selectedItemID = nil
        selectedConnectionID = nil
    }

    private func duplicateSketch(_ sketch: SketchLayer) {
        var copy = sketch
        copy.id = UUID()
        copy.name = "\(sketch.name) Copy"
        copy.offsetMM.x += 55.0
        copy.boardCardPosition.x += 60.0
        copy.boardCardPosition.y += 35.0
        copy.items = sketch.items.map { item in
            var c = item
            c.id = UUID()
            return c
        }
        viewModel.updateSketchStudio { $0.sketches.append(copy) }
        activeSketchID = copy.id
        selectedItemID = nil
        viewModel.showToast("Duplicated \"\(sketch.name)\" ✓")
    }

    private func clearSketchItems(id: UUID) {
        viewModel.updateSketchStudio { doc in
            if let i = doc.sketches.firstIndex(where: { $0.id == id }) {
                doc.sketches[i].items.removeAll()
                doc.connections.removeAll { $0.fromSketchID == id || $0.toSketchID == id }
            }
        }
        selectedItemID = nil
        viewModel.showToast("Cleared drawings (⌘Z to undo)")
    }

    private func createSmartCrossSketchConnection(from a: SketchLayer, to b: SketchLayer) {
        let aScrew = a.items.first(where: { $0.kind == .screw })
        let bHole = b.items.first(where: { $0.kind == .screwHole || $0.kind == .hole })
        let aGear = a.items.first(where: { $0.kind == .gear })
        let bGear = b.items.first(where: { $0.kind == .gear })

        let kind: SketchConnectionKind
        var fromItemID: UUID? = nil
        var toItemID: UUID? = nil
        if let s = aScrew, let h = bHole {
            kind = .screwFit; fromItemID = s.id; toItemID = h.id
        } else if let g1 = aGear, let g2 = bGear {
            kind = .gearMesh; fromItemID = g1.id; toItemID = g2.id
        } else {
            kind = .align
        }

        let conn = SketchConnection(
            kind: kind,
            fromSketchID: a.id,
            fromItemID: fromItemID,
            toSketchID: b.id,
            toItemID: toItemID
        )
        viewModel.updateSketchStudio { $0.connections.append(conn) }
        selectedConnectionID = conn.id
        viewModel.showToast("Connected \(a.name) → \(b.name) (\(kind.shortTag)) ✓")
    }

    private func nearestMetricSize(forDiameter d: Double) -> MetricScrewSize {
        MetricScrewSize.allCases.min(by: { abs($0.nominalDiameterMM - d) < abs($1.nominalDiameterMM - d) }) ?? .m4
    }

    private func handleDroppedImage(providers: [NSItemProvider], plane: SketchViewPlane) -> Bool {
        guard let provider = providers.first else { return false }
        let targetID = activeSketch.id
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil),
                   let imgData = try? Data(contentsOf: url) {
                    Task { @MainActor in
                        viewModel.attachReferenceImageData(imgData, fileName: url.lastPathComponent, plane: plane, sketchID: targetID)
                    }
                } else if let url = item as? URL, let imgData = try? Data(contentsOf: url) {
                    Task { @MainActor in
                        viewModel.attachReferenceImageData(imgData, fileName: url.lastPathComponent, plane: plane, sketchID: targetID)
                    }
                }
            }
            return true
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                if let data {
                    Task { @MainActor in
                        viewModel.attachReferenceImageData(data, fileName: "Dropped Image.png", plane: plane, sketchID: targetID)
                    }
                }
            }
            return true
        }
        return false
    }

    private func refreshImageCache() {
        var next = decodedImageCache
        var activeIDs = Set<UUID>()
        for sketch in sketchDoc.sketches {
            for img in sketch.referenceImages.values {
                activeIDs.insert(img.id)
                if next[img.id] == nil, let data = img.decodedData, let nsImg = NSImage(data: data) {
                    next[img.id] = nsImg
                }
            }
        }
        next = next.filter { activeIDs.contains($0.key) }
        decodedImageCache = next
    }
}
