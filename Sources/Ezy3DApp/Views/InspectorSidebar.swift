import Ezy3DCore
import SwiftUI

struct InspectorSidebar: View {
    @ObservedObject var viewModel: StudioViewModel
    @State private var showInspectorScrewPopover = false
    @State private var showInspectorCutoutPopover = false
    @State private var showInspectorBoltBuilderPopover = false
    @State private var inspectorNutStyle: NutStyle = .hex

    // Matching Lid draft options
    @State private var lidClearanceMM: Double = 0.25
    @State private var lidThicknessMM: Double = 2.4
    @State private var lidLipDepthMM: Double = 3.5

    // Gear Mate & Morpho live UI state
    @State private var gearMateTeeth: Int = 12
    @State private var showMorphoControls: Bool = true

    // Pattern / Array controls (for Shapes & Holes)
    @State private var showPartPatternSection: Bool = false
    @State private var partPatternKind: PatternKind = .linear
    @State private var partPatternCountX: Int = 2
    @State private var partPatternCountY: Int = 2
    @State private var partPatternSpacingX: Double = 40.0
    @State private var partPatternSpacingY: Double = 40.0
    @State private var partPatternRingCount: Int = 6
    @State private var partPatternRingRadius: Double = 32.0
    @State private var partPatternRotateCopies: Bool = true

    @State private var showHolePatternSection: Bool = false
    @State private var holePatternKind: PatternKind = .circular
    @State private var holePatternCountU: Int = 2
    @State private var holePatternCountV: Int = 2
    @State private var holePatternSpacingU: Double = 16.0
    @State private var holePatternSpacingV: Double = 16.0
    @State private var holePatternRingCount: Int = 4
    @State private var holePatternRingRadius: Double = 12.0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(inspectorTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if viewModel.toolMode == .testModelo {
                    let hit = viewModel.testCollisionReport.hasCollisions
                    Label(hit ? "Collision" : "Live Test", systemImage: hit ? "exclamationmark.triangle.fill" : "play.circle.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((hit ? Color.red : Color.green).opacity(0.18), in: Capsule())
                        .foregroundStyle(hit ? .red : .green)
                } else if viewModel.selectedHoleID != nil {
                    Text("Editable Hole")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.18), in: Capsule())
                        .foregroundStyle(.orange)
                } else if let eval = viewModel.primarySelectedEvaluatedPart, eval.isWatertight {
                    Label("Watertight", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.green)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if viewModel.toolMode == .testModelo {
                        testModeloInspector
                    } else if let holeInfo = viewModel.selectedHoleInfo {
                        holeInspector(hole: holeInfo.hole)
                    } else if viewModel.selectedPartIDs.count >= 2 {
                        multiSelectionInspector
                    } else if let node = viewModel.activeInspectedNode {
                        partInspector(node: node)
                    } else {
                        emptySelectionInspector
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 268)
        .background(.ultraThinMaterial)
    }

    private var inspectorTitle: String {
        if viewModel.toolMode == .testModelo { return "Test-Modelo" }
        if viewModel.selectedHoleID != nil { return "Hole Properties" }
        if viewModel.selectedPartIDs.count >= 2 { return "Multiple Shapes" }
        if viewModel.selectedSubNodeID != nil { return "Sub-Part Properties" }
        if viewModel.primarySelectedPartID != nil { return "Shape Properties" }
        return "Print Bed"
    }

    // MARK: - 1. Editable Hole Inspector

    @ViewBuilder
    private func holeInspector(hole: HoleSpec) -> some View {
        let holeID = hole.id
        let quickDiameters: [Double] = [3.2, 4.2, 5.2, 6.0, 8.0, 10.0]

        // Name + Delete
        HStack(spacing: 8) {
            TextField("Hole Name", text: Binding(
                get: { hole.name },
                set: { val in viewModel.updateHole(holeID: holeID) { $0.name = val } }
            ))
            .textFieldStyle(.roundedBorder)

            Button(role: .destructive) {
                viewModel.deleteHole(holeID: holeID)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.bordered)
            .help("Remove this hole")
        }

        // Quick 1-click Fit-the-Hole & Real Metal Screw Preset buttons right on the selected hole!
        HStack(spacing: 6) {
            Button {
                viewModel.enterFitHoleMode(preselectedHoleID: holeID)
            } label: {
                Label("Fit Object", systemImage: "arrow.down.to.line.circle.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
            .disabled(viewModel.document.parts.count < 2)
            .help(viewModel.document.parts.count < 2 ? "Add a second shape to fit into this hole" : "Pick another shape and automatically resize & align it to fit this hole")

            Button {
                showInspectorScrewPopover.toggle()
            } label: {
                Label("M2–M12", systemImage: "wrench.and.screwdriver")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .popover(isPresented: $showInspectorScrewPopover, arrowEdge: .leading) {
                MetricScrewPresetPickerView { size, style, withCB in
                    viewModel.updateHole(holeID: holeID) { h in
                        h.applyMetricScrewPreset(size: size, style: style, withCounterbore: withCB)
                    }
                    showInspectorScrewPopover = false
                    viewModel.showToast("Applied \(size.displayName) \(style.displayName)")
                }
            }
            .help("Apply real ISO M2–M12 metal screw preset")

            Button {
                showInspectorCutoutPopover.toggle()
            } label: {
                Label("Cutouts", systemImage: "cpu")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .popover(isPresented: $showInspectorCutoutPopover, arrowEdge: .leading) {
                MakerCutoutPresetPickerView { preset in
                    viewModel.applyMakerCutoutPreset(preset, toHoleID: holeID)
                    showInspectorCutoutPopover = false
                }
            }
            .help("Apply press-fit magnet, brass heat-set insert, USB-C, or microSD cutout preset")
        }

        // Make Matching Bolt / Peg (+ optional Locking Nut!)
        Button {
            showInspectorBoltBuilderPopover.toggle()
        } label: {
            Label(
                hole.shape == .circle
                    ? (hole.isThreaded ? "Make Matching Bolt & Nut…" : "Make Matching Bolt / Peg…")
                    : "Make Matching Peg…",
                systemImage: "plus.circle.fill"
            )
            .font(.system(size: 11.5, weight: .semibold))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(hole.isThreaded ? .teal : .accentColor)
        .popover(isPresented: $showInspectorBoltBuilderPopover, arrowEdge: .leading) {
            if let defaults = viewModel.defaultBoltOptions(for: holeID) {
                BoltBuilderPopoverView(
                    holeName: hole.name,
                    isThreaded: hole.shape == .circle && hole.isThreaded,
                    allowNut: hole.shape == .circle,
                    initialOptions: defaults.options
                ) { chosenOptions, stretchHint in
                    showInspectorBoltBuilderPopover = false
                    viewModel.createMatchingPartForHole(
                        holeID: holeID,
                        options: chosenOptions,
                        stretchHint: stretchHint
                    )
                }
            }
        }

        // Multi-Object Hole Link status / extension
        let linkedCount = viewModel.linkedHoleCount(for: holeID)
        if linkedCount >= 2 || viewModel.document.parts.count >= 2 {
            InspectorSection(title: "Multi-Object Hole") {
                if linkedCount >= 2 {
                    HStack(spacing: 6) {
                        Image(systemName: "link.circle.fill")
                            .foregroundStyle(Color.accentColor)
                        Text("Synced across \(linkedCount) objects (size, position & Screwify threads stay aligned).")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Button("Unlink This Hole") {
                        viewModel.unlinkHole(holeID: holeID)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button {
                        viewModel.extendHoleThroughAllObjects(holeID: holeID)
                    } label: {
                        Label("Punch Through All Aligned Objects", systemImage: "square.stack.3d.down.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }

        // Hole Shape Picker
        InspectorSection(title: "Hole Shape") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(HoleShape.allCases) { shape in
                    Button {
                        viewModel.updateHole(holeID: holeID) { $0.shape = shape }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: shape.symbolName)
                                .font(.system(size: 11, weight: .semibold))
                            Text(shape.displayName)
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            hole.shape == shape ? Color.orange.opacity(0.22) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(hole.shape == shape ? Color.orange : Color.clear, lineWidth: 1)
                        )
                        .foregroundStyle(hole.shape == shape ? Color.orange : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        // Exact Size & Quick Diameter Chips
        InspectorSection(title: "Hole Size (mm)") {
            MetricFieldRow(
                label: hole.shape == .circle ? "Diameter (Ø)" : (hole.shape == .hex ? "Across Flats" : "Width"),
                value: Binding(
                    get: { hole.diameter },
                    set: { val in
                        viewModel.updateHole(holeID: holeID) { h in
                            h.diameter = max(0.5, val)
                        }
                    }
                ),
                step: 0.5,
                minVal: 0.5
            )

            if hole.shape == .square || hole.shape == .slot {
                MetricFieldRow(
                    label: hole.shape == .slot ? "Total Length" : "Length",
                    value: Binding(
                        get: { hole.secondarySize },
                        set: { val in
                            viewModel.updateHole(holeID: holeID) { h in
                                h.secondarySize = max(0.5, val)
                            }
                        }
                    ),
                    step: 0.5,
                    minVal: 0.5
                )
            }

            if hole.shape != .circle {
                MetricFieldRow(
                    label: "Rotation",
                    suffix: "°",
                    value: Binding(
                        get: { hole.rotationDeg },
                        set: { val in viewModel.updateHole(holeID: holeID) { $0.rotationDeg = val } }
                    ),
                    step: 15.0,
                    minVal: -360
                )
            }

            // Quick standard 3D-printing hole diameters
            VStack(alignment: .leading, spacing: 5) {
                Text("Quick Sizes (mm)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                    ForEach(quickDiameters, id: \.self) { dia in
                        Button(String(format: "Ø %.1f", dia)) {
                            viewModel.updateHole(holeID: holeID) { h in
                                h.diameter = dia
                                if h.counterboreDiameter <= dia + 1.0 {
                                    h.counterboreDiameter = dia + 3.4
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(abs(hole.diameter - dia) < 0.05 ? .orange : nil)
                    }
                }
            }
            .padding(.top, 2)
        }

        // Depth (Through vs Blind)
        InspectorSection(title: "Depth") {
            Toggle("Through-Hole (all the way)", isOn: Binding(
                get: { hole.isThrough },
                set: { val in viewModel.updateHole(holeID: holeID) { $0.isThrough = val } }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)

            if !hole.isThrough {
                MetricFieldRow(
                    label: "Hole Depth",
                    value: Binding(
                        get: { hole.depth },
                        set: { val in viewModel.updateHole(holeID: holeID) { $0.depth = max(0.2, val) } }
                    ),
                    step: 0.5,
                    minVal: 0.2
                )
            }
        }

        // Optional Counterbore (Recessed Screw Head Pocket)
        InspectorSection(title: "Counterbore (Optional)") {
            Toggle("Add Counterbore Pocket", isOn: Binding(
                get: { hole.counterboreEnabled },
                set: { val in
                    viewModel.updateHole(holeID: holeID) { h in
                        h.counterboreEnabled = val
                        if val && h.counterboreDiameter <= h.diameter + 1.0 {
                            h.counterboreDiameter = h.diameter + 3.4
                        }
                    }
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)

            if hole.counterboreEnabled {
                MetricFieldRow(
                    label: "Head Ø",
                    value: Binding(
                        get: { hole.counterboreDiameter },
                        set: { val in
                            viewModel.updateHole(holeID: holeID) { h in
                                h.counterboreDiameter = max(h.diameter + 0.5, val)
                            }
                        }
                    ),
                    step: 0.5,
                    minVal: 1.0
                )
                MetricFieldRow(
                    label: "Head Depth",
                    value: Binding(
                        get: { hole.counterboreDepth },
                        set: { val in
                            viewModel.updateHole(holeID: holeID) { h in
                                h.counterboreDepth = max(0.2, val)
                            }
                        }
                    ),
                    step: 0.5,
                    minVal: 0.2
                )
            }
        }

        // Screwify Internal Threads (Round Holes)
        if hole.shape == .circle {
            InspectorSection(title: "Screwify Hole (Internal Threads)") {
                Toggle("Threaded Hole", isOn: Binding(
                    get: { hole.isThreaded },
                    set: { val in viewModel.updateHole(holeID: holeID) { $0.isThreaded = val } }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                if hole.isThreaded {
                    HStack(spacing: 4) {
                        ForEach(ThreadPitchPreset.allCases) { preset in
                            Button(preset.label) {
                                viewModel.updateHole(holeID: holeID) { $0.threadPitch = preset.rawValue }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .tint(abs(hole.threadPitch - preset.rawValue) < 0.05 ? .teal : nil)
                        }
                    }

                    MetricFieldRow(
                        label: "Pitch",
                        value: Binding(
                            get: { hole.threadPitch },
                            set: { val in viewModel.updateHole(holeID: holeID) { $0.threadPitch = max(0.5, val) } }
                        ),
                        step: 0.25,
                        minVal: 0.5
                    )

                    Toggle("Left-Hand Thread", isOn: Binding(
                        get: { hole.threadLeftHanded },
                        set: { val in viewModel.updateHole(holeID: holeID) { $0.threadLeftHanded = val } }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))

                    Text("Includes +0.3 mm print clearance. Using Fit Hole will auto-match these threads!")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }

        // Pattern / Repeat Hole (Grid or Circular Bolt Circle!)
        InspectorSection(title: "Pattern / Repeat Hole") {
            DisclosureGroup(isExpanded: $showHolePatternSection) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 4) {
                        ForEach(PatternKind.allCases) { kind in
                            let active = holePatternKind == kind
                            Button(kind == .circular ? "Bolt Circle" : "Linear Grid") {
                                holePatternKind = kind
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .background(
                                active ? Color.orange.opacity(0.22) : Color.primary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .foregroundStyle(active ? Color.orange : Color.primary)
                        }
                    }

                    if holePatternKind == .linear {
                        Stepper("Columns: \(holePatternCountU)", value: $holePatternCountU, in: 1...10)
                            .font(.system(size: 11))
                        Stepper("Rows: \(holePatternCountV)", value: $holePatternCountV, in: 1...10)
                            .font(.system(size: 11))
                        MetricFieldRow(label: "Space U", value: $holePatternSpacingU, step: 2.0, minVal: 2.0)
                        MetricFieldRow(label: "Space V", value: $holePatternSpacingV, step: 2.0, minVal: 2.0)
                        Button {
                            viewModel.applyLinearHolePattern(
                                holeID: holeID,
                                countU: holePatternCountU,
                                countV: holePatternCountV,
                                spacingUMM: holePatternSpacingU,
                                spacingVMM: holePatternSpacingV
                            )
                        } label: {
                            Label("Create \(holePatternCountU) × \(holePatternCountV) Grid", systemImage: "square.grid.2x2")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.small)
                        .disabled(holePatternCountU * holePatternCountV < 2)
                    } else {
                        Stepper("Hole Count: \(holePatternRingCount)", value: $holePatternRingCount, in: 2...16)
                            .font(.system(size: 11))
                        MetricFieldRow(label: "Radius", value: $holePatternRingRadius, step: 2.0, minVal: 2.0)
                        Button {
                            viewModel.applyCircularHolePattern(
                                holeID: holeID,
                                count: holePatternRingCount,
                                radiusMM: holePatternRingRadius
                            )
                        } label: {
                            Label("Create \(holePatternRingCount)-Hole Bolt Circle", systemImage: "circle.dotted")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.small)
                    }
                }
                .padding(.top, 4)
            } label: {
                Label("Grid or Bolt Circle Repeat", systemImage: "square.grid.2x2")
                    .font(.system(size: 11, weight: .medium))
            }
        }

        // Exact Distance from Object Edges (Edge-to-Edge Precision Placement)
        if let guides = viewModel.selectedHolePreview?.edgeGuides, guides.holeID == holeID {
            let mode = viewModel.holeEdgeReferenceMode
            InspectorSection(title: "Distance from Edges (mm)") {
                Picker("Measure To", selection: $viewModel.holeEdgeReferenceMode) {
                    ForEach(HoleEdgeReferenceMode.allCases) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)

                ForEach(guides.segments, id: \.slot) { seg in
                    MetricFieldRow(
                        label: "From \(seg.edgeLabel)",
                        value: Binding(
                            get: { (seg.displayedDistance(mode: mode) * 100).rounded() / 100 },
                            set: { newVal in
                                viewModel.setHoleEdgeDistance(
                                    holeID: holeID,
                                    slot: seg.slot,
                                    distanceMM: max(0, newVal)
                                )
                            }
                        ),
                        step: 0.5,
                        minVal: 0
                    )
                }

                // Quick 1-click centering buttons on this face
                HStack(spacing: 6) {
                    Button("Center ↔") {
                        viewModel.centerHoleOnFace(holeID: holeID, centerU: true, centerV: false)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Center ↕") {
                        viewModel.centerHoleOnFace(holeID: holeID, centerU: false, centerV: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Center All") {
                        viewModel.centerHoleOnFace(holeID: holeID, centerU: true, centerV: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 2)

                if guides.minimumWallThicknessMM < 1.2 {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(String(format: "Thin wall: %.1f mm (recommend ≥ 1.2 mm for printing)", max(0, guides.minimumWallThicknessMM)))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.orange)
                    }
                    .padding(.top, 2)
                }
            }
        }

        // Raw Local Position fallback
        InspectorSection(title: "Local Coordinates (mm)") {
            MetricFieldRow(
                label: "Local X",
                value: Binding(
                    get: { hole.surfacePoint.x },
                    set: { val in viewModel.updateHole(holeID: holeID) { $0.surfacePoint.x = val } }
                ),
                step: 1.0,
                minVal: -500
            )
            MetricFieldRow(
                label: "Local Y",
                value: Binding(
                    get: { hole.surfacePoint.y },
                    set: { val in viewModel.updateHole(holeID: holeID) { $0.surfacePoint.y = val } }
                ),
                step: 1.0,
                minVal: -500
            )
            MetricFieldRow(
                label: "Local Z",
                value: Binding(
                    get: { hole.surfacePoint.z },
                    set: { val in viewModel.updateHole(holeID: holeID) { $0.surfacePoint.z = val } }
                ),
                step: 1.0,
                minVal: -500
            )
            Text("Tip: Click any edge pill on the 3D surface or drag the hole to adjust.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 2. Single Part / Sub-Part Inspector

    @ViewBuilder
    private func partInspector(node: PartNode) -> some View {
        let nodeID = node.id

        // Name + Color Swatches
        VStack(alignment: .leading, spacing: 10) {
            TextField("Name", text: Binding(
                get: { node.name },
                set: { viewModel.updateNodeMetadata(nodeID: nodeID, name: $0) }
            ))
            .textFieldStyle(.roundedBorder)

            HStack(spacing: 6) {
                ForEach(PartColor.allCases) { color in
                    Button {
                        viewModel.updateNodeMetadata(nodeID: nodeID, color: color)
                    } label: {
                        Circle()
                            .fill(Color(
                                red: Double(color.rgba.x),
                                green: Double(color.rgba.y),
                                blue: Double(color.rgba.z)
                            ))
                            .frame(width: 20, height: 20)
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        node.color == color ? Color.primary : Color.primary.opacity(0.15),
                                        lineWidth: node.color == color ? 2 : 1
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .help(color.displayName)
                }
            }
        }

        // Unified Merged Sub-Part Properties (edit EVERY merged child's dimensions, text, gear, threads, bevel & shell right here!)
        let mergedLeaves = (viewModel.selectedSubNodeID == nil) ? DocumentOperations.collectMergedLeafParts(in: node) : []
        if !mergedLeaves.isEmpty {
            InspectorSection(title: "Merged Parts (\(mergedLeaves.count))") {
                VStack(spacing: 8) {
                    ForEach(mergedLeaves) { entry in
                        MergedSubPartCard(
                            viewModel: viewModel,
                            topLevelPartID: node.id,
                            entry: entry,
                            defaultExpanded: mergedLeaves.count <= 3
                        )
                    }
                }
            }
        }

        // Exact Primitive Dimensions
        if case .primitive(let spec) = node.content {
            InspectorSection(title: "Dimensions (mm)") {
                switch spec.kind {
                case .box, .wedge:
                    MetricFieldRow(label: "Width (X)", value: dimBinding(nodeID, axis: 0, current: spec.width), step: 1, minVal: 0.5)
                    MetricFieldRow(label: "Depth (Y)", value: dimBinding(nodeID, axis: 1, current: spec.depth), step: 1, minVal: 0.5)
                    MetricFieldRow(label: "Height (Z)", value: dimBinding(nodeID, axis: 2, current: spec.height), step: 1, minVal: 0.5)

                case .roundedBox:
                    MetricFieldRow(label: "Width (X)", value: dimBinding(nodeID, axis: 0, current: spec.width), step: 1, minVal: 0.5)
                    MetricFieldRow(label: "Depth (Y)", value: dimBinding(nodeID, axis: 1, current: spec.depth), step: 1, minVal: 0.5)
                    MetricFieldRow(label: "Height (Z)", value: dimBinding(nodeID, axis: 2, current: spec.height), step: 1, minVal: 0.5)
                    MetricFieldRow(
                        label: "Corner R",
                        value: Binding(
                            get: { spec.cornerRadius },
                            set: { val in
                                viewModel.updatePrimitive(nodeID: nodeID) { p in
                                    p.cornerRadius = min(max(0, val), min(p.width, p.depth) * 0.49)
                                }
                            }
                        ),
                        step: 0.5,
                        minVal: 0
                    )

                case .cylinder:
                    MetricFieldRow(label: "Diameter (Ø)", value: dimBinding(nodeID, axis: 0, current: spec.diameter), step: 1, minVal: 0.5)
                    MetricFieldRow(label: "Height (Z)", value: dimBinding(nodeID, axis: 2, current: spec.height), step: 1, minVal: 0.5)

                case .sphere:
                    MetricFieldRow(label: "Diameter (Ø)", value: dimBinding(nodeID, axis: 0, current: spec.diameter), step: 1, minVal: 0.5)

                case .cone:
                    MetricFieldRow(label: "Base Ø", value: dimBinding(nodeID, axis: 0, current: spec.diameter), step: 1, minVal: 0.5)
                    MetricFieldRow(
                        label: "Top Ø",
                        value: Binding(
                            get: { spec.topDiameter },
                            set: { val in viewModel.updatePrimitive(nodeID: nodeID) { $0.topDiameter = max(0, val) } }
                        ),
                        step: 1,
                        minVal: 0
                    )
                    MetricFieldRow(label: "Height (Z)", value: dimBinding(nodeID, axis: 2, current: spec.height), step: 1, minVal: 0.5)

                case .hexPrism:
                    MetricFieldRow(label: "Across Flats", value: dimBinding(nodeID, axis: 0, current: spec.diameter), step: 1, minVal: 0.5)
                    MetricFieldRow(label: "Height (Z)", value: dimBinding(nodeID, axis: 2, current: spec.height), step: 1, minVal: 0.5)

                case .tube:
                    MetricFieldRow(label: "Outer Ø", value: dimBinding(nodeID, axis: 0, current: spec.diameter), step: 1, minVal: 1.0)
                    MetricFieldRow(
                        label: "Inner Ø",
                        value: Binding(
                            get: { spec.innerDiameter },
                            set: { val in
                                viewModel.updatePrimitive(nodeID: nodeID) { p in
                                    p.innerDiameter = min(max(0.5, val), p.diameter - 0.5)
                                }
                            }
                        ),
                        step: 1,
                        minVal: 0.5
                    )
                    MetricFieldRow(label: "Height (Z)", value: dimBinding(nodeID, axis: 2, current: spec.height), step: 1, minVal: 0.5)
                }
            }
        } else if case .text3D(let textSpec) = node.content {
            InspectorSection(title: "3D Text") {
                TextField("Text", text: Binding(
                    get: { textSpec.text },
                    set: { val in viewModel.updateStandaloneText(nodeID: nodeID, recordHistory: false) { $0.text = val } }
                ))
                .textFieldStyle(.roundedBorder)
                .id("standalone-text-\(nodeID.uuidString)")

                FontPickerButton(
                    fontStyle: textSpec.fontStyle,
                    customFontName: textSpec.customFontName,
                    sampleText: textSpec.text
                ) { style, custom in
                    viewModel.updateStandaloneText(nodeID: nodeID) {
                        $0.fontStyle = style
                        $0.customFontName = custom
                    }
                }

                // Clean full-width quick font pills (never clip or truncate in the 268pt Inspector!)
                HStack(spacing: 4) {
                    ForEach(TextFontStyle.allCases) { f in
                        let active = (textSpec.customFontName == nil && textSpec.fontStyle == f)
                        Button(f.displayName) {
                            viewModel.updateStandaloneText(nodeID: nodeID) {
                                $0.fontStyle = f
                                $0.customFontName = nil
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            active ? Color.cyan.opacity(0.22) : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(active ? Color.cyan : Color.clear, lineWidth: 1)
                        )
                        .foregroundStyle(active ? Color.cyan : Color.primary)
                    }
                }

                MetricFieldRow(
                    label: "Letter Size",
                    value: Binding(
                        get: { textSpec.sizeMM },
                        set: { val in viewModel.updateStandaloneText(nodeID: nodeID) { $0.sizeMM = max(3.0, val) } }
                    ),
                    step: 1.0,
                    minVal: 3.0
                )

                MetricFieldRow(
                    label: "Letter Height",
                    value: Binding(
                        get: { textSpec.heightMM },
                        set: { val in viewModel.updateStandaloneText(nodeID: nodeID) { $0.heightMM = max(0.6, val) } }
                    ),
                    step: 0.5,
                    minVal: 0.6
                )

                Toggle("Base Backing Plate", isOn: Binding(
                    get: { textSpec.hasBackingPlate },
                    set: { on in viewModel.updateStandaloneText(nodeID: nodeID) { $0.hasBackingPlate = on } }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                if textSpec.hasBackingPlate {
                    MetricFieldRow(
                        label: "Plate Thick",
                        value: Binding(
                            get: { textSpec.backingThicknessMM },
                            set: { val in viewModel.updateStandaloneText(nodeID: nodeID) { $0.backingThicknessMM = max(0.8, val) } }
                        ),
                        step: 0.5,
                        minVal: 0.8
                    )
                    MetricFieldRow(
                        label: "Padding",
                        value: Binding(
                            get: { textSpec.backingPaddingMM },
                            set: { val in viewModel.updateStandaloneText(nodeID: nodeID) { $0.backingPaddingMM = max(1.5, val) } }
                        ),
                        step: 0.5,
                        minVal: 1.5
                    )
                }
            }
        } else if case .svg3D(let svgSpec) = node.content {
            InspectorSection(title: "Editable 3D SVG Outline") {
                MetricFieldRow(
                    label: "Size (Max)",
                    value: Binding(
                        get: { svgSpec.targetSizeMM },
                        set: { val in viewModel.updateStandaloneSVG(nodeID: nodeID) { $0.targetSizeMM = max(5.0, val) } }
                    ),
                    step: 5.0,
                    minVal: 5.0
                )
                MetricFieldRow(
                    label: "Height",
                    value: Binding(
                        get: { svgSpec.heightMM },
                        set: { val in viewModel.updateStandaloneSVG(nodeID: nodeID) { $0.heightMM = max(0.6, val) } }
                    ),
                    step: 0.5,
                    minVal: 0.6
                )

                HStack(spacing: 4) {
                    ForEach([false, true], id: \.self) { nonZero in
                        let active = svgSpec.useNonZeroFill == nonZero
                        Button(nonZero ? "Non-Zero Fill" : "Even-Odd Fill") {
                            viewModel.updateStandaloneSVG(nodeID: nodeID) { $0.useNonZeroFill = nonZero }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4.5)
                        .background(
                            active ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .foregroundStyle(active ? Color.accentColor : Color.primary)
                    }
                }

                Toggle("Base Backing Plate (Keychain / Badge)", isOn: Binding(
                    get: { svgSpec.hasBackingPlate },
                    set: { on in viewModel.updateStandaloneSVG(nodeID: nodeID) { $0.hasBackingPlate = on } }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                if svgSpec.hasBackingPlate {
                    MetricFieldRow(
                        label: "Plate Thick",
                        value: Binding(
                            get: { svgSpec.backingThicknessMM },
                            set: { val in viewModel.updateStandaloneSVG(nodeID: nodeID) { $0.backingThicknessMM = max(0.8, val) } }
                        ),
                        step: 0.5,
                        minVal: 0.8
                    )
                    MetricFieldRow(
                        label: "Margin",
                        value: Binding(
                            get: { svgSpec.backingMarginMM },
                            set: { val in viewModel.updateStandaloneSVG(nodeID: nodeID) { $0.backingMarginMM = max(1.0, val) } }
                        ),
                        step: 0.5,
                        minVal: 1.0
                    )
                }
            }
        } else if case .gear(let gearSpec) = node.content {
            InspectorSection(title: "Editable Involute Gear") {
                // Gear Style selector (Spur / Helical / Herringbone)
                HStack(spacing: 4) {
                    ForEach(GearStyle.allCases) { style in
                        let active = gearSpec.style == style
                        Button(style.displayName) {
                            viewModel.updateGearSpec(nodeID: nodeID) { $0.style = style }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            active ? Color.orange.opacity(0.24) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(active ? Color.orange : Color.clear, lineWidth: 1)
                        )
                        .foregroundStyle(active ? Color.orange : Color.primary)
                    }
                }

                // Live Mechanical Dimensions readout
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Pitch Ø")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.1f mm", gearSpec.pitchDiameterMM))
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("Outer Ø")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.1f mm", gearSpec.outerDiameterMM))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                // Teeth count stepper + quick chips
                Stepper("Teeth: \(gearSpec.teeth)", value: Binding(
                    get: { gearSpec.teeth },
                    set: { v in viewModel.updateGearSpec(nodeID: nodeID) { $0.teeth = v } }
                ), in: 6...120)
                .font(.system(size: 11.5, weight: .medium))

                HStack(spacing: 4) {
                    ForEach([10, 12, 16, 20, 24, 32], id: \.self) { t in
                        let active = gearSpec.teeth == t
                        Button("\(t)T") {
                            viewModel.updateGearSpec(nodeID: nodeID) { $0.teeth = t }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3.5)
                        .background(
                            active ? Color.orange.opacity(0.22) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                        )
                        .foregroundStyle(active ? Color.orange : Color.primary)
                    }
                }

                MetricFieldRow(
                    label: "Module",
                    value: Binding(
                        get: { gearSpec.moduleMM },
                        set: { v in viewModel.updateGearSpec(nodeID: nodeID) { $0.moduleMM = v } }
                    ),
                    step: 0.5,
                    minVal: 0.5
                )
                MetricFieldRow(
                    label: "Thickness",
                    value: Binding(
                        get: { gearSpec.thicknessMM },
                        set: { v in viewModel.updateGearSpec(nodeID: nodeID) { $0.thicknessMM = v } }
                    ),
                    step: 1.0,
                    minVal: 1.0
                )
                if gearSpec.style != .spur {
                    MetricFieldRow(
                        label: "Helix Angle",
                        suffix: "°",
                        value: Binding(
                            get: { gearSpec.helixAngleDeg },
                            set: { v in viewModel.updateGearSpec(nodeID: nodeID) { $0.helixAngleDeg = v } }
                        ),
                        step: 2.0,
                        minVal: -45.0
                    )
                }
                MetricFieldRow(
                    label: "Backlash",
                    value: Binding(
                        get: { gearSpec.backlashMM },
                        set: { v in viewModel.updateGearSpec(nodeID: nodeID) { $0.backlashMM = v } }
                    ),
                    step: 0.05,
                    minVal: 0.0
                )

                Divider().padding(.vertical, 2)

                Text("Center Motor Shaft Bore")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 4) {
                    ForEach(GearBoreStyle.allCases) { bStyle in
                        let active = gearSpec.boreStyle == bStyle
                        Button(bStyle.displayName) {
                            viewModel.updateGearSpec(nodeID: nodeID) { $0.boreStyle = bStyle }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(
                            active ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .foregroundStyle(active ? Color.accentColor : Color.primary)
                    }
                }

                if gearSpec.boreStyle != .none {
                    MetricFieldRow(
                        label: "Bore Ø",
                        value: Binding(
                            get: { gearSpec.boreDiameterMM },
                            set: { v in viewModel.updateGearSpec(nodeID: nodeID) { $0.boreDiameterMM = v } }
                        ),
                        step: 0.2,
                        minVal: 1.0
                    )
                }

                Toggle("Weight-Relief Spoke Holes", isOn: Binding(
                    get: { gearSpec.lightenHoles },
                    set: { on in viewModel.updateGearSpec(nodeID: nodeID) { $0.lightenHoles = on } }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                Divider().padding(.vertical, 2)

                // 1-Click Meshing Mate Gear Generator!
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Stepper("Mate: \(gearMateTeeth)T", value: $gearMateTeeth, in: 6...80)
                            .font(.system(size: 11, weight: .medium))
                        Text(String(format: "%.2f:1", Double(gearSpec.teeth) / Double(max(1, gearMateTeeth))))
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                            .foregroundStyle(.orange)
                    }

                    Button {
                        viewModel.createMeshingMateGear(forPartID: nodeID, mateTeeth: gearMateTeeth)
                    } label: {
                        Label("Make Meshing Mate Gear", systemImage: "gearshape.2.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.small)
                    .help("Auto-computes exact center-to-center pitch distance, opposite helix direction, and tooth-valley alignment for zero collision")
                }
            }
        } else if let boltInfo = BoltBuilder.inspectHeadedBolt(node) {
            InspectorSection(title: "Bolt Length (mm)") {
                MetricFieldRow(
                    label: "Shaft Length",
                    value: Binding(
                        get: { (boltInfo.shaftLength * 10.0).rounded() / 10.0 },
                        set: { newVal in
                            viewModel.setHeadedBoltShaftLength(nodeID: nodeID, newLengthMM: max(2.0, newVal))
                        }
                    ),
                    step: 2.0,
                    minVal: 2.0
                )
                HStack {
                    Text("Head Height")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f mm (Total %.1f mm)", boltInfo.headHeight, boltInfo.headHeight + boltInfo.shaftLength))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                }
                Text("Hold ⌃ Control and drag the top orange dot to stretch the shaft length live while keeping the head & thread pitch exact.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        } else if case .importedMesh(let mesh) = node.content,
                  let eval = viewModel.primarySelectedEvaluatedPart, eval.partID == nodeID {
            let sz = eval.boundingBox.size
            InspectorSection(title: "Imported STL Mesh") {
                HStack {
                    Text(String(format: "%.1f × %.1f × %.1f mm", sz.x, sz.y, sz.z))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Spacer()
                    Text("\(mesh.indices.count / 3) tris")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Text("Remix ready — punch editable holes, cut, hollow out, stamp 3D text, or add honeycomb directly on this STL.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        } else if let eval = viewModel.primarySelectedEvaluatedPart, eval.partID == nodeID {
            let sz = eval.boundingBox.size
            InspectorSection(title: "Overall Bounding Size") {
                HStack {
                    Text(String(format: "%.1f × %.1f × %.1f mm", sz.x, sz.y, sz.z))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Spacer()
                }
                Text("Select any child shape in the Parts Tree on the left to resize it individually.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }

        // Matching Locking Nut generator for any Bolt or Screwified rod!
        if let boltThread = BoltBuilder.inspectBoltThread(node) {
            InspectorSection(title: "Locking Nut") {
                HStack(spacing: 4) {
                    ForEach(NutStyle.allCases) { style in
                        let active = inspectorNutStyle == style
                        Button {
                            inspectorNutStyle = style
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: style.symbolName)
                                    .font(.system(size: 11))
                                Text(style.displayName)
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                active ? Color.teal.opacity(0.22) : Color.primary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(active ? Color.teal : Color.clear, lineWidth: 1)
                            )
                            .foregroundStyle(active ? Color.teal : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button {
                    viewModel.createMatchingNutForPart(nodeID: nodeID, style: inspectorNutStyle)
                } label: {
                    Label(
                        String(format: "Make Matching %@ Nut (%.1f mm pitch)", inspectorNutStyle.displayName, boltThread.pitchMM),
                        systemImage: "lock.circle.fill"
                    )
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .controlSize(.small)
                .help("Creates an internally threaded nut flat on Z = 0 that screws onto this bolt so it won't loosen")
            }
        }

        // Position & Rotation
        InspectorSection(title: "Position & Rotation") {
            MetricFieldRow(
                label: "Pos X",
                value: Binding(
                    get: { node.transform.position.x },
                    set: { v in viewModel.updateNodeTransform(nodeID: nodeID) { $0.position.x = v } }
                ),
                step: 1,
                minVal: -500
            )
            MetricFieldRow(
                label: "Pos Y",
                value: Binding(
                    get: { node.transform.position.y },
                    set: { v in viewModel.updateNodeTransform(nodeID: nodeID) { $0.position.y = v } }
                ),
                step: 1,
                minVal: -500
            )
            MetricFieldRow(
                label: "Pos Z",
                value: Binding(
                    get: { node.transform.position.z },
                    set: { v in viewModel.updateNodeTransform(nodeID: nodeID) { $0.position.z = v } }
                ),
                step: 1,
                minVal: -500
            )

            Divider().padding(.vertical, 2)

            MetricFieldRow(
                label: "Rot X",
                suffix: "°",
                value: Binding(
                    get: { node.transform.rotationDeg.x },
                    set: { v in viewModel.updateNodeTransform(nodeID: nodeID) { $0.rotationDeg.x = v } }
                ),
                step: 15,
                minVal: -360
            )
            MetricFieldRow(
                label: "Rot Y",
                suffix: "°",
                value: Binding(
                    get: { node.transform.rotationDeg.y },
                    set: { v in viewModel.updateNodeTransform(nodeID: nodeID) { $0.rotationDeg.y = v } }
                ),
                step: 15,
                minVal: -360
            )
            MetricFieldRow(
                label: "Rot Z",
                suffix: "°",
                value: Binding(
                    get: { node.transform.rotationDeg.z },
                    set: { v in viewModel.updateNodeTransform(nodeID: nodeID) { $0.rotationDeg.z = v } }
                ),
                step: 15,
                minVal: -360
            )

            Button {
                viewModel.toggleRotateTool()
            } label: {
                Label(
                    viewModel.toolMode == .rotate ? "Exit 3D Rotate Rings" : "Rotate in 3D (R)",
                    systemImage: "rotate.3d"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            if viewModel.selectedSubNodeID == nil {
                Button {
                    viewModel.enterOrientFaceMode()
                } label: {
                    Label("Orient by Clicking a Side (Space)", systemImage: "cube.transparent")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    viewModel.dropSelectedToBed()
                } label: {
                    Label("Drop Flat to Print Bed (Z = 0)", systemImage: "arrow.down.to.line")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, 2)
            }
        }

        // Mirror (Flip in Place or Spawn Symmetrical Twin)
        if viewModel.selectedSubNodeID == nil {
            InspectorSection(title: "Mirror (Flip / Twin Copy)") {
                VStack(spacing: 6) {
                    HStack(spacing: 5) {
                        ForEach(MirrorAxis.allCases) { axis in
                            Button("Flip \(axis.label)") {
                                viewModel.mirrorSelectedInPlace(axis: axis)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .help("Mirror this shape in place across \(axis.label)")
                        }
                    }
                    HStack(spacing: 5) {
                        ForEach(MirrorAxis.allCases) { axis in
                            Button {
                                viewModel.mirrorCopySelected(axis: axis)
                            } label: {
                                Label("Copy \(axis.label)", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Keep original and spawn a mirrored \(axis.label) twin right beside it")
                        }
                    }
                }
            }
        }

        // Editable Sweet Teeth Strips (on this part AND all merged children!)
        let allSweetTeeth = DocumentOperations.collectSweetTeeth(in: node)
        if !allSweetTeeth.isEmpty {
            InspectorSection(title: "Sweet Teeth (\(allSweetTeeth.count))") {
                ForEach(allSweetTeeth) { owned in
                    let st = owned.item
                    let ownerID = owned.ownerNodeID
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Label("\(st.profile.displayName) · \(st.toothCount)T", systemImage: "comb.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.pink)
                                .lineLimit(1)
                            if ownerID != nodeID {
                                Text(owned.ownerName)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.primary.opacity(0.07), in: Capsule())
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                viewModel.removeSweetTeethAttachment(partID: ownerID, teethID: st.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10.5))
                            }
                            .buttonStyle(.borderless)
                            .help("Remove this Sweet Teeth strip")
                        }

                        // Profile pills
                        HStack(spacing: 3) {
                            ForEach(SweetTeethProfile.allCases) { prof in
                                let active = st.profile == prof
                                Button(prof.displayName) {
                                    viewModel.updateSweetTeethAttachment(partID: ownerID, teethID: st.id) {
                                        $0.profile = prof
                                        $0.pitchMM = prof.defaultPitchMM
                                        $0.toothHeightMM = prof.defaultHeightMM
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 9.5, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(
                                    active ? Color.pink.opacity(0.22) : Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .foregroundStyle(active ? Color.pink : Color.primary)
                            }
                        }

                        // Raised vs Cut-In
                        HStack(spacing: 4) {
                            ForEach(SweetTeethMode.allCases) { m in
                                let active = st.mode == m
                                let col: Color = m == .raised ? .pink : .orange
                                Button(m.displayName) {
                                    viewModel.updateSweetTeethAttachment(partID: ownerID, teethID: st.id) { $0.mode = m }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(
                                    active ? col.opacity(0.22) : Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .foregroundStyle(active ? col : Color.primary)
                            }
                        }

                        MetricFieldRow(
                            label: "Pitch",
                            value: Binding(
                                get: { st.pitchMM },
                                set: { v in viewModel.updateSweetTeethAttachment(partID: ownerID, teethID: st.id) { $0.pitchMM = max(0.8, v) } }
                            ),
                            step: 0.25,
                            minVal: 0.8
                        )
                        MetricFieldRow(
                            label: "Tooth Height",
                            value: Binding(
                                get: { st.toothHeightMM },
                                set: { v in viewModel.updateSweetTeethAttachment(partID: ownerID, teethID: st.id) { $0.toothHeightMM = max(0.35, v) } }
                            ),
                            step: 0.2,
                            minVal: 0.35
                        )
                        MetricFieldRow(
                            label: "Strip Length",
                            value: Binding(
                                get: { st.lengthMM },
                                set: { v in viewModel.updateSweetTeethAttachment(partID: ownerID, teethID: st.id) { $0.lengthMM = max(3.0, v) } }
                            ),
                            step: 2.0,
                            minVal: 3.0
                        )
                        MetricFieldRow(
                            label: "Strip Width",
                            value: Binding(
                                get: { st.stripWidthMM },
                                set: { v in viewModel.updateSweetTeethAttachment(partID: ownerID, teethID: st.id) { $0.stripWidthMM = max(1.0, v) } }
                            ),
                            step: 1.0,
                            minVal: 1.0
                        )

                        HStack(spacing: 6) {
                            Button {
                                viewModel.updateSweetTeethAttachment(partID: ownerID, teethID: st.id) {
                                    $0.rotationDeg = ($0.rotationDeg + 90.0).truncatingRemainder(dividingBy: 360.0)
                                }
                            } label: {
                                Label("Rotate \(Int(st.rotationDeg))°", systemImage: "rotate.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)

                            if st.profile == .ratchet {
                                Button {
                                    viewModel.updateSweetTeethAttachment(partID: ownerID, teethID: st.id) {
                                        $0.flipDirection.toggle()
                                    }
                                } label: {
                                    Label(st.flipDirection ? "Lock ←" : "Lock →", systemImage: "arrow.left.arrow.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }
                    .padding(8)
                    .background(Color.pink.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }

        // Editable Honeycomb Plastic-Saver Grids (on this part AND all merged children!)
        let allHoneycombs = DocumentOperations.collectHoneycombs(in: node)
        if !allHoneycombs.isEmpty {
            InspectorSection(title: "Honeycomb Plastic-Saver (\(allHoneycombs.count))") {
                ForEach(allHoneycombs) { owned in
                    let hc = owned.item
                    let ownerID = owned.ownerNodeID
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Label(hc.name, systemImage: "circle.hexagongrid.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.orange)
                                .lineLimit(1)
                            if ownerID != nodeID {
                                Text(owned.ownerName)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.primary.opacity(0.07), in: Capsule())
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                viewModel.removeHoneycombAttachment(partID: ownerID, honeycombID: hc.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10.5))
                            }
                            .buttonStyle(.borderless)
                            .help("Remove this honeycomb grid")
                        }

                        MetricFieldRow(
                            label: "Cell Size",
                            value: Binding(
                                get: { hc.cellSizeMM },
                                set: { v in viewModel.updateHoneycombAttachment(partID: ownerID, honeycombID: hc.id) { $0.cellSizeMM = max(2.0, v) } }
                            ),
                            step: 0.5,
                            minVal: 2.0
                        )
                        MetricFieldRow(
                            label: "Wall Thick",
                            value: Binding(
                                get: { hc.wallThicknessMM },
                                set: { v in viewModel.updateHoneycombAttachment(partID: ownerID, honeycombID: hc.id) { $0.wallThicknessMM = max(0.8, v) } }
                            ),
                            step: 0.2,
                            minVal: 0.8
                        )
                        MetricFieldRow(
                            label: "Outer Border",
                            value: Binding(
                                get: { hc.outerBorderMM },
                                set: { v in viewModel.updateHoneycombAttachment(partID: ownerID, honeycombID: hc.id) { $0.outerBorderMM = max(0.8, v) } }
                            ),
                            step: 0.5,
                            minVal: 0.8
                        )
                        HStack {
                            Toggle("Through", isOn: Binding(
                                get: { hc.isThrough },
                                set: { on in viewModel.updateHoneycombAttachment(partID: ownerID, honeycombID: hc.id) { $0.isThrough = on } }
                            ))
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11))
                            Spacer()
                            Button(abs(hc.rotationDeg) < 1.0 ? "0° Flat" : "30° Pointy") {
                                viewModel.updateHoneycombAttachment(partID: ownerID, honeycombID: hc.id) {
                                    $0.rotationDeg = abs($0.rotationDeg) < 1.0 ? 30.0 : 0.0
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        if !hc.isThrough {
                            MetricFieldRow(
                                label: "Pocket Depth",
                                value: Binding(
                                    get: { hc.depthMM },
                                    set: { v in viewModel.updateHoneycombAttachment(partID: ownerID, honeycombID: hc.id) { $0.depthMM = max(0.6, v) } }
                                ),
                                step: 0.5,
                                minVal: 0.6
                            )
                        }
                    }
                    .padding(8)
                    .background(Color.orange.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }

        // Editable 3D Text Stamps (on this part AND all merged children!)
        let allTextStamps = DocumentOperations.collectTextStamps(in: node)
        if !allTextStamps.isEmpty {
            InspectorSection(title: "3D Text Stamps (\(allTextStamps.count))") {
                ForEach(allTextStamps) { owned in
                    let stamp = owned.item
                    let ownerID = owned.ownerNodeID
                    VStack(alignment: .leading, spacing: 6) {
                        if ownerID != nodeID {
                            HStack(spacing: 4) {
                                Image(systemName: "cube")
                                    .font(.system(size: 9.5))
                                Text("On \(owned.ownerName)")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 6) {
                            TextField("Text", text: Binding(
                                get: { stamp.text },
                                set: { v in viewModel.updateTextAttachment(partID: ownerID, textID: stamp.id, recordHistory: false) { $0.text = v } }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .id("stamp-text-\(stamp.id.uuidString)")
                            Button(role: .destructive) {
                                viewModel.removeTextAttachment(partID: ownerID, textID: stamp.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10.5))
                            }
                            .buttonStyle(.borderless)
                            .help("Remove this text stamp")
                        }

                        HStack(spacing: 4) {
                            ForEach(TextStampMode.allCases) { m in
                                let active = stamp.mode == m
                                let label = m == .cutThrough ? "Cut" : m.displayName
                                Button(label) {
                                    viewModel.updateTextAttachment(partID: ownerID, textID: stamp.id) { $0.mode = m }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4.5)
                                .background(
                                    active ? (m == .emboss ? Color.cyan : Color.orange).opacity(0.22) : Color.primary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .foregroundStyle(active ? (m == .emboss ? Color.cyan : Color.orange) : Color.primary)
                            }
                        }

                        FontPickerButton(
                            fontStyle: stamp.fontStyle,
                            customFontName: stamp.customFontName,
                            sampleText: stamp.text
                        ) { style, custom in
                            viewModel.updateTextAttachment(partID: ownerID, textID: stamp.id) {
                                $0.fontStyle = style
                                $0.customFontName = custom
                            }
                        }

                        HStack(spacing: 4) {
                            ForEach(TextFontStyle.allCases) { f in
                                let active = (stamp.customFontName == nil && stamp.fontStyle == f)
                                Button(f.displayName) {
                                    viewModel.updateTextAttachment(partID: ownerID, textID: stamp.id) {
                                        $0.fontStyle = f
                                        $0.customFontName = nil
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(
                                    active ? Color.cyan.opacity(0.20) : Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .foregroundStyle(active ? Color.cyan : Color.primary)
                            }
                        }

                        MetricFieldRow(
                            label: "Size",
                            value: Binding(
                                get: { stamp.sizeMM },
                                set: { v in viewModel.updateTextAttachment(partID: ownerID, textID: stamp.id) { $0.sizeMM = max(3.0, v) } }
                            ),
                            step: 1.0,
                            minVal: 3.0
                        )
                        if stamp.mode != .cutThrough {
                            MetricFieldRow(
                                label: stamp.mode == .emboss ? "Height" : "Depth",
                                value: Binding(
                                    get: { stamp.depthMM },
                                    set: { v in viewModel.updateTextAttachment(partID: ownerID, textID: stamp.id) { $0.depthMM = max(0.3, v) } }
                                ),
                                step: 0.4,
                                minVal: 0.3
                            )
                        }
                        MetricFieldRow(
                            label: "Rotation",
                            suffix: "°",
                            value: Binding(
                                get: { stamp.rotationDeg },
                                set: { v in viewModel.updateTextAttachment(partID: ownerID, textID: stamp.id) { $0.rotationDeg = v } }
                            ),
                            step: 15.0,
                            minVal: -360
                        )
                    }
                    .padding(8)
                    .background(Color.cyan.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }

        // Hollow / Shell (Enclosure Maker — Non-Destructive!)
        InspectorSection(title: "Hollow / Shell (Enclosure)") {
            Toggle("Hollow Out Shape", isOn: Binding(
                get: { node.shell != nil },
                set: { enabled in
                    if enabled {
                        viewModel.updateSelectedShell { _ in }
                    } else {
                        viewModel.removeSelectedShell()
                    }
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)

            if let shell = node.shell {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Open Face")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    let row1: [ShellOpenFace] = [.top, .bottom, .front, .back]
                    let row2: [ShellOpenFace] = [.left, .right, .closed]
                    HStack(spacing: 4) {
                        ForEach(row1) { face in
                            let active = shell.openFace == face
                            Button(face.displayName) {
                                viewModel.updateSelectedShell { $0.openFace = face }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .background(
                                active ? Color.purple.opacity(0.22) : Color.primary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(active ? Color.purple : Color.clear, lineWidth: 1)
                            )
                            .foregroundStyle(active ? Color.purple : Color.primary)
                        }
                    }
                    HStack(spacing: 4) {
                        ForEach(row2) { face in
                            let active = shell.openFace == face
                            Button(face.displayName) {
                                viewModel.updateSelectedShell { $0.openFace = face }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .background(
                                active ? Color.purple.opacity(0.22) : Color.primary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(active ? Color.purple : Color.clear, lineWidth: 1)
                            )
                            .foregroundStyle(active ? Color.purple : Color.primary)
                        }
                    }
                }

                MetricFieldRow(
                    label: "Wall Thick",
                    value: Binding(
                        get: { shell.wallThicknessMM },
                        set: { v in viewModel.updateSelectedShell { $0.wallThicknessMM = max(0.8, v) } }
                    ),
                    step: 0.4,
                    minVal: 0.8
                )

                MetricFieldRow(
                    label: shell.openFace == .closed ? "Top / Floor" : "Floor Thick",
                    value: Binding(
                        get: { shell.floorThicknessMM },
                        set: { v in viewModel.updateSelectedShell { $0.floorThicknessMM = max(0.8, v) } }
                    ),
                    step: 0.4,
                    minVal: 0.8
                )

                Text("Holes, hinges, slides & text are still applied cleanly through the walls.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                if shell.openFace != .closed {
                    Divider().padding(.vertical, 2)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Matching Lid Clearance")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.2f mm", lidClearanceMM))
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        HStack(spacing: 4) {
                            ForEach([("Snug", 0.20), ("Easy", 0.28), ("Loose", 0.40)], id: \.0) { label, clr in
                                let active = abs(lidClearanceMM - clr) < 0.03
                                Button(label) {
                                    lidClearanceMM = clr
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(
                                    active ? Color.purple.opacity(0.22) : Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .foregroundStyle(active ? Color.purple : Color.primary)
                            }
                        }

                        Button {
                            viewModel.createMatchingLidForSelected(
                                lidThicknessMM: lidThicknessMM,
                                lipDepthMM: lidLipDepthMM,
                                clearanceMM: lidClearanceMM
                            )
                        } label: {
                            Label("Make Matching Lid (Flat on Bed)", systemImage: "square.3.layers.3d.top.filled")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.purple)
                        .controlSize(.small)
                        .help("Spawns a matching drop-in lid upside-down on Z = 0 with an exact inner lip clearance")
                    }
                }
            }
        }

        // Pattern / Array (Repeat Shape in Grid or Circle!)
        if viewModel.selectedSubNodeID == nil {
            InspectorSection(title: "Pattern / Array") {
                DisclosureGroup(isExpanded: $showPartPatternSection) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 4) {
                            ForEach(PatternKind.allCases) { kind in
                                let active = partPatternKind == kind
                                Button(kind == .linear ? "Linear Grid" : "Circular Ring") {
                                    partPatternKind = kind
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4.5)
                                .background(
                                    active ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .foregroundStyle(active ? Color.accentColor : Color.primary)
                            }
                        }

                        if partPatternKind == .linear {
                            Stepper("X Copies: \(partPatternCountX)", value: $partPatternCountX, in: 1...10)
                                .font(.system(size: 11))
                            Stepper("Y Copies: \(partPatternCountY)", value: $partPatternCountY, in: 1...10)
                                .font(.system(size: 11))
                            MetricFieldRow(label: "Pitch X", value: $partPatternSpacingX, step: 5.0, minVal: 4.0)
                            MetricFieldRow(label: "Pitch Y", value: $partPatternSpacingY, step: 5.0, minVal: 4.0)
                            Button {
                                viewModel.applyLinearPartPattern(
                                    partID: nodeID,
                                    countX: partPatternCountX,
                                    countY: partPatternCountY,
                                    spacingXMM: partPatternSpacingX,
                                    spacingYMM: partPatternSpacingY
                                )
                            } label: {
                                Label("Create \(partPatternCountX) × \(partPatternCountY) Grid", systemImage: "square.grid.2x2")
                                    .font(.system(size: 11, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(partPatternCountX * partPatternCountY < 2)
                        } else {
                            Stepper("Total Copies: \(partPatternRingCount)", value: $partPatternRingCount, in: 2...20)
                                .font(.system(size: 11))
                            MetricFieldRow(label: "Ring Radius", value: $partPatternRingRadius, step: 4.0, minVal: 4.0)
                            Toggle("Rotate Copies Radially", isOn: $partPatternRotateCopies)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 11))
                            Button {
                                viewModel.applyCircularPartPattern(
                                    partID: nodeID,
                                    count: partPatternRingCount,
                                    radiusMM: partPatternRingRadius,
                                    rotateCopies: partPatternRotateCopies
                                )
                            } label: {
                                Label("Create \(partPatternRingCount)-Part Ring", systemImage: "circle.dotted")
                                    .font(.system(size: 11, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    Label("Repeat in Grid or Circle", systemImage: "square.grid.2x2")
                        .font(.system(size: 11, weight: .medium))
                }
            }
        }

        // Morpho (Non-Destructive Organic Shape Morphing & 3D Clay Sculpt!)
        InspectorSection(title: "Morpho (Shape Morph & Sculpt)") {
            let morph = node.morpho ?? MorphoSpec()
            let isMorphed = !morph.isIdentity

            // 1-Click Organic Presets (3x2 grid)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                ForEach(MorphoPreset.allCases) { preset in
                    Button(preset.displayName) {
                        viewModel.applyMorphoPresetToSelected(preset)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4.5)
                    .background(Color.purple.opacity(0.11), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .foregroundStyle(.purple)
                }
            }

            morphoSliderRow(
                label: "Twist",
                valueText: String(format: "%.0f°", morph.twistDeg),
                value: Binding(
                    get: { morph.twistDeg },
                    set: { v in viewModel.updateSelectedMorpho(recordHistory: false) { $0.twistDeg = v } }
                ),
                range: -360...360,
                step: 5
            )
            morphoSliderRow(
                label: "Taper",
                valueText: String(format: "%+.0f%%", morph.taperPercent),
                value: Binding(
                    get: { morph.taperPercent },
                    set: { v in viewModel.updateSelectedMorpho(recordHistory: false) { $0.taperPercent = v } }
                ),
                range: -75...100,
                step: 2
            )
            morphoSliderRow(
                label: "Bulge / Pinch",
                valueText: String(format: "%+.0f%%", morph.bulgePercent),
                value: Binding(
                    get: { morph.bulgePercent },
                    set: { v in viewModel.updateSelectedMorpho(recordHistory: false) { $0.bulgePercent = v } }
                ),
                range: -60...80,
                step: 2
            )
            morphoSliderRow(
                label: "Arch Bend",
                valueText: String(format: "%.0f°", morph.bendDeg),
                value: Binding(
                    get: { morph.bendDeg },
                    set: { v in viewModel.updateSelectedMorpho(recordHistory: false) { $0.bendDeg = v } }
                ),
                range: -180...180,
                step: 5
            )
            morphoSliderRow(
                label: "Wave Depth",
                valueText: String(format: "%.1f mm", morph.waveAmplitudeMM),
                value: Binding(
                    get: { morph.waveAmplitudeMM },
                    set: { v in viewModel.updateSelectedMorpho(recordHistory: false) { $0.waveAmplitudeMM = v } }
                ),
                range: 0...6,
                step: 0.2
            )

            if morph.waveAmplitudeMM > 0.05 {
                HStack(spacing: 4) {
                    ForEach(MorphoWaveMode.allCases) { wm in
                        let active = morph.waveMode == wm
                        Button(wm.displayName) {
                            viewModel.updateSelectedMorpho { $0.waveMode = wm }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(
                            active ? Color.purple.opacity(0.22) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .foregroundStyle(active ? Color.purple : Color.primary)
                    }
                }
                Stepper("Wave Count: \(morph.waveFrequency)", value: Binding(
                    get: { morph.waveFrequency },
                    set: { v in viewModel.updateSelectedMorpho { $0.waveFrequency = v } }
                ), in: 2...18)
                .font(.system(size: 11))
            }

            HStack(spacing: 6) {
                Button {
                    viewModel.toggleMorphoTool()
                } label: {
                    Label(
                        viewModel.toolMode == .morpho ? "Exit Sculpt Brush" : "Clay Sculpt Brush (W)",
                        systemImage: "waveform.path"
                    )
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .controlSize(.small)

                if isMorphed {
                    Button("Reset") {
                        viewModel.resetSelectedMorpho()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if !morph.sculptStrokes.isEmpty {
                HStack {
                    Text("\(morph.sculptStrokes.count) clay sculpt stroke\(morph.sculptStrokes.count == 1 ? "" : "s")")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Undo Stroke") {
                        viewModel.undoLastMorphoStroke()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
        }

        // 45° Edge Chamfer / Bevel (Print-Ready — Zero Overhangs!)
        InspectorSection(title: "45° Edge Chamfer") {
            Toggle("Chamfer Top / Bottom Edges", isOn: Binding(
                get: { node.bevel != nil },
                set: { enabled in
                    if enabled {
                        viewModel.updateSelectedBevel { _ in }
                    } else {
                        viewModel.removeSelectedBevel()
                    }
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)

            if let bevel = node.bevel {
                HStack(spacing: 4) {
                    ForEach([0.8, 1.2, 2.0, 3.0], id: \.self) { preset in
                        Button(String(format: "%.1f", preset)) {
                            viewModel.updateSelectedBevel { $0.sizeMM = preset }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(abs(bevel.sizeMM - preset) < 0.05 ? .blue : nil)
                    }
                }

                MetricFieldRow(
                    label: "Chamfer",
                    value: Binding(
                        get: { bevel.sizeMM },
                        set: { v in viewModel.updateSelectedBevel { $0.sizeMM = max(0.3, v) } }
                    ),
                    step: 0.4,
                    minVal: 0.3
                )

                HStack(spacing: 6) {
                    Button {
                        viewModel.updateSelectedBevel { b in
                            let next = !b.applyTop
                            if next || b.applyBottom { b.applyTop = next }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: bevel.applyTop ? "checkmark.square.fill" : "square")
                                .font(.system(size: 10.5))
                            Text("Top Edges")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            bevel.applyTop ? Color.blue.opacity(0.18) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .foregroundStyle(bevel.applyTop ? Color.blue : Color.secondary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        viewModel.updateSelectedBevel { b in
                            let next = !b.applyBottom
                            if next || b.applyTop { b.applyBottom = next }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: bevel.applyBottom ? "checkmark.square.fill" : "square")
                                .font(.system(size: 10.5))
                            Text("Bottom Edges")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            bevel.applyBottom ? Color.blue.opacity(0.18) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .foregroundStyle(bevel.applyBottom ? Color.blue : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Text("45° chamfers print crisply without supports and prevent bottom elephant's-foot squish.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }

        // Screwify External Helical Threads (Non-Destructive!)
        InspectorSection(title: "Screwify (Screw Threads)") {
            Toggle("Enable Screw Threads", isOn: Binding(
                get: { node.thread != nil },
                set: { enabled in
                    if enabled {
                        viewModel.updateSelectedThread { _ in }
                    } else {
                        viewModel.removeSelectedThread()
                    }
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)

            if let thread = node.thread {
                // Quick print-tested pitch presets
                HStack(spacing: 4) {
                    ForEach(ThreadPitchPreset.allCases) { preset in
                        Button(preset.label) {
                            viewModel.updateSelectedThread { t in
                                t.pitch = preset.rawValue
                                t.depth = ((preset.rawValue * 0.36) * 20.0).rounded() / 20.0
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(abs(thread.pitch - preset.rawValue) < 0.05 ? .teal : nil)
                    }
                }

                MetricFieldRow(
                    label: "Pitch",
                    value: Binding(
                        get: { thread.pitch },
                        set: { val in
                            viewModel.updateSelectedThread { t in
                                t.pitch = max(0.8, val)
                                t.depth = min(t.depth, t.pitch * 0.42)
                            }
                        }
                    ),
                    step: 0.25,
                    minVal: 0.8
                )

                MetricFieldRow(
                    label: "Groove Depth",
                    value: Binding(
                        get: { thread.depth },
                        set: { val in
                            viewModel.updateSelectedThread { t in
                                t.depth = min(max(0.2, val), t.pitch * 0.42)
                            }
                        }
                    ),
                    step: 0.1,
                    minVal: 0.2
                )

                Picker("Region", selection: Binding(
                    get: { thread.region },
                    set: { region in viewModel.updateSelectedThread { $0.region = region } }
                )) {
                    ForEach(ThreadRegion.allCases) { r in
                        Text(r.displayName).tag(r)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)

                if thread.region != .full {
                    HStack(spacing: 6) {
                        Text("Coverage")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { thread.coverageFraction },
                                set: { v in viewModel.updateSelectedThread { $0.coverageFraction = v } }
                            ),
                            in: 0.25...0.95
                        )
                        Text("\(Int((thread.coverageFraction * 100).rounded()))%")
                            .font(.system(size: 10.5, design: .rounded))
                            .monospacedDigit()
                            .frame(width: 32, alignment: .trailing)
                    }
                }

                Toggle("45° Lead-in Chamfer", isOn: Binding(
                    get: { thread.leadInChamfer },
                    set: { v in viewModel.updateSelectedThread { $0.leadInChamfer = v } }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))

                Toggle("Left-Hand Thread", isOn: Binding(
                    get: { thread.leftHanded },
                    set: { v in viewModel.updateSelectedThread { $0.leftHanded = v } }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
            } else {
                Text("Engraves watertight 45° self-supporting screw threads around this shape.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }

        // Attached Hinges (Editable Print-in-Place / Removable Pin + Live Test Swing!)
        if !node.hinges.isEmpty {
            ForEach(node.hinges) { hinge in
                hingeInspectorSection(hinge: hinge)
            }
        }

        // Attached Interlocking Slides (Dovetail / T-Slot + Live Test Slide!)
        if !node.slides.isEmpty {
            ForEach(node.slides) { slide in
                slideInspectorSection(slide: slide)
            }
        }

        // Attached Holes Summary (includes holes inside merged children!)
        let allHoles = DocumentOperations.collectHoles(in: node)
        InspectorSection(title: "Holes (\(allHoles.count))") {
            if allHoles.isEmpty {
                Button {
                    viewModel.toolMode = .hole
                } label: {
                    Label("Punch a Hole in This Shape", systemImage: "circle.dashed")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
            } else {
                ForEach(allHoles, id: \.hole.id) { item in
                    let hole = item.hole
                    Button {
                        if item.ownerNodeID != nodeID {
                            viewModel.selectHoleForEditing(topLevelPartID: nodeID, holeID: hole.id)
                        } else {
                            viewModel.selectHole(holeID: hole.id)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: hole.shape.symbolName)
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(hole.name)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .lineLimit(1)
                                if item.ownerNodeID != nodeID {
                                    Text(item.ownerName)
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Text(hole.measurementLabel)
                                .font(.system(size: 11, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    viewModel.toolMode = .hole
                } label: {
                    Label("Add Another Hole", systemImage: "plus.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }

        // Quick Actions
        InspectorSection(title: "Actions") {
            HStack(spacing: 8) {
                if viewModel.selectedSubNodeID == nil {
                    Button {
                        viewModel.duplicateSelected()
                    } label: {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if viewModel.canUnmergeSelection {
                    Button {
                        viewModel.unmergeSelected()
                    } label: {
                        Label("Unmerge", systemImage: "arrow.triangle.branch")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            Button(role: .destructive) {
                viewModel.deleteSelection()
            } label: {
                Label("Delete", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    // MARK: - 2b. Attached Hinge Inspector

    @ViewBuilder
    private func hingeInspectorSection(hinge: HingeAttachment) -> some View {
        let groupID = hinge.groupID
        InspectorSection(title: "\(hinge.name) (\(hinge.mode.shortName))") {
            // Mode Switcher: Print-in-Place vs Removable Pin
            Picker("Mode", selection: Binding(
                get: { hinge.mode },
                set: { mode in
                    viewModel.updateHinge(groupID: groupID) { h in
                        h.mode = mode
                    }
                }
            )) {
                ForEach(HingeMode.allCases) { mode in
                    Text(mode.shortName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            // Live Test Swing Angle! Watch the hinge fold open & closed in 3D, then flatten to 0° for printing
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Test Swing")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.indigo)
                    Spacer()
                    Text(String(format: "%.0f°", hinge.testAngleDeg))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(abs(hinge.testAngleDeg) < 0.5 ? .green : .indigo)
                }

                Slider(
                    value: Binding(
                        get: { hinge.testAngleDeg },
                        set: { deg in
                            viewModel.setHingeSwingAngle(groupID: groupID, angleDeg: deg.rounded(), recordHistory: false)
                        }
                    ),
                    in: -45...180
                )
                .tint(.indigo)

                HStack(spacing: 5) {
                    Button("Print Flat 0°") {
                        viewModel.setHingeSwingAngle(groupID: groupID, angleDeg: 0, recordHistory: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(abs(hinge.testAngleDeg) < 0.5 ? .green : nil)

                    Button("90°") {
                        viewModel.setHingeSwingAngle(groupID: groupID, angleDeg: 90, recordHistory: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button("180°") {
                        viewModel.setHingeSwingAngle(groupID: groupID, angleDeg: 180, recordHistory: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(7)
            .background(Color.indigo.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            MetricFieldRow(
                label: "Barrel Ø",
                value: Binding(
                    get: { hinge.barrelDiameter },
                    set: { val in
                        viewModel.updateHinge(groupID: groupID) { $0.barrelDiameter = max(5.0, val) }
                    }
                ),
                step: 0.5,
                minVal: 5.0
            )

            MetricFieldRow(
                label: "Length",
                value: Binding(
                    get: { hinge.length },
                    set: { val in
                        viewModel.updateHinge(groupID: groupID) { $0.length = max(8.0, val) }
                    }
                ),
                step: 2.0,
                minVal: 8.0
            )

            // Knuckle count chips
            HStack(spacing: 5) {
                Text("Knuckles")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                ForEach([3, 5, 7, 9], id: \.self) { count in
                    Button("\(count)") {
                        viewModel.updateHinge(groupID: groupID) { $0.knuckleCount = count }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(hinge.knuckleCount == count ? .indigo : nil)
                }
            }

            // Clearance presets
            HStack(spacing: 4) {
                Text("Gap")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                ForEach(HingeClearancePreset.allCases) { preset in
                    Button(String(format: "%.2f", preset.rawValue)) {
                        viewModel.updateHinge(groupID: groupID) { $0.clearance = preset.rawValue }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(abs(hinge.clearance - preset.rawValue) < 0.02 ? .indigo : nil)
                }
            }

            if hinge.mode == .removablePin {
                MetricFieldRow(
                    label: "Pin Ø",
                    value: Binding(
                        get: { hinge.pinDiameter },
                        set: { val in
                            viewModel.updateHinge(groupID: groupID) { $0.pinDiameter = max(1.2, val) }
                        }
                    ),
                    step: 0.25,
                    minVal: 1.2
                )

                HStack(spacing: 4) {
                    ForEach(HingePinPreset.allCases) { preset in
                        Button(preset.label) {
                            viewModel.updateHinge(groupID: groupID) { $0.pinDiameter = preset.rawValue }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(abs(hinge.pinDiameter - preset.rawValue) < 0.05 ? .indigo : nil)
                    }
                }

                Button {
                    viewModel.spawnPinForHinge(groupID: groupID)
                } label: {
                    Label("Make Matching Printable Pin", systemImage: "plus.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.indigo)
                .controlSize(.small)
            } else {
                Text("Captive 45° self-supporting cone pin prints assembled flat at 0° with zero supports.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            // Nudge placed hinge along its seam axis
            HStack(spacing: 6) {
                Text("Slide Position")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("−2 mm") {
                    viewModel.nudgeHingeAlongAxis(groupID: groupID, deltaMM: -2.0)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                Button("+2 mm") {
                    viewModel.nudgeHingeAlongAxis(groupID: groupID, deltaMM: 2.0)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            Button(role: .destructive) {
                viewModel.removeHinge(groupID: groupID)
            } label: {
                Label("Remove Hinge", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    // MARK: - 2c. Attached Interlocking Slide Inspector

    @ViewBuilder
    private func slideInspectorSection(slide: SlideAttachment) -> some View {
        let groupID = slide.groupID
        let roleTag = slide.role == .rail ? "Rail" : "Groove"
        InspectorSection(title: "\(slide.name) (\(roleTag))") {
            Picker("Profile", selection: Binding(
                get: { slide.profile },
                set: { prof in
                    viewModel.updateSlide(groupID: groupID) { $0.profile = prof }
                }
            )) {
                ForEach(SlideProfile.allCases) { p in
                    Text(p.displayName).tag(p)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            // Live Test Slide! Watch the interlocking piece slide cleanly along the rail & lock back to 0 mm!
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Test Slide")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.teal)
                    Spacer()
                    Text(String(format: "%.0f mm", slide.testSlideMM))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(abs(slide.testSlideMM) < 0.5 ? .green : .teal)
                }

                Slider(
                    value: Binding(
                        get: { slide.testSlideMM },
                        set: { mm in
                            viewModel.setTestSlideOffset(groupID: groupID, offsetMM: mm.rounded(), recordHistory: false)
                        }
                    ),
                    in: (slide.hasEndStop ? 0 : -45)...45
                )
                .tint(.teal)

                HStack(spacing: 5) {
                    Button("Locked 0 mm") {
                        viewModel.setTestSlideOffset(groupID: groupID, offsetMM: 0, recordHistory: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(abs(slide.testSlideMM) < 0.5 ? .green : nil)

                    Button("Slide +20 mm") {
                        viewModel.setTestSlideOffset(groupID: groupID, offsetMM: 20, recordHistory: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(7)
            .background(Color.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            MetricFieldRow(
                label: "Depth",
                value: Binding(
                    get: { slide.depth },
                    set: { v in viewModel.updateSlide(groupID: groupID) { $0.depth = max(2.0, v) } }
                ),
                step: 0.5,
                minVal: 2.0
            )

            MetricFieldRow(
                label: "Width",
                value: Binding(
                    get: { slide.headWidth },
                    set: { v in viewModel.updateSlide(groupID: groupID) { $0.headWidth = max(3.0, v) } }
                ),
                step: 1.0,
                minVal: 3.0
            )

            MetricFieldRow(
                label: "Length",
                value: Binding(
                    get: { slide.length },
                    set: { v in viewModel.updateSlide(groupID: groupID) { $0.length = max(3.0, v) } }
                ),
                step: 2.0,
                minVal: 3.0
            )

            HStack(spacing: 4) {
                Text("Gap")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                ForEach(SlideClearancePreset.allCases) { preset in
                    Button(String(format: "%.2f", preset.rawValue)) {
                        viewModel.updateSlide(groupID: groupID) { $0.clearance = preset.rawValue }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(abs(slide.clearance - preset.rawValue) < 0.02 ? .teal : nil)
                }
            }

            Toggle("Closed End-Stop", isOn: Binding(
                get: { slide.hasEndStop },
                set: { v in viewModel.updateSlide(groupID: groupID) { $0.hasEndStop = v } }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 11.5))

            HStack(spacing: 6) {
                Button {
                    viewModel.swapSlideRailAndGroove(groupID: groupID)
                } label: {
                    Label("Swap Rail↔Groove", systemImage: "arrow.left.arrow.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                Text("Nudge")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("−2 mm") {
                    viewModel.nudgeSlidePosition(groupID: groupID, deltaMM: -2.0)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                Button("+2 mm") {
                    viewModel.nudgeSlidePosition(groupID: groupID, deltaMM: 2.0)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            Button(role: .destructive) {
                viewModel.removeSlide(groupID: groupID)
            } label: {
                Label("Remove Slide", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    // MARK: - 3. Multi-Selection Inspector

    private var multiSelectionInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(viewModel.selectedPartIDs.count) parts selected")
                .font(.system(size: 14, weight: .semibold))
            Text("Combine these shapes into a single 3D-printable solid, or carve the second shape out of the first.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            Button {
                viewModel.mergeSelected()
            } label: {
                Label("Merge Together (Union)", systemImage: "square.on.square.intersection.dashed")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            if viewModel.selectedPartIDs.count == 2 {
                Button {
                    viewModel.enterHingeMode()
                } label: {
                    Label("Place Hinge", systemImage: "rectangle.split.2x1")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)

                Button {
                    viewModel.enterSlideMode()
                } label: {
                    Label("Add Interlocking Slide", systemImage: "puzzlepiece.extension")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
            }

            Button {
                viewModel.subtractSelected()
            } label: {
                Label("Subtract Second from First", systemImage: "square.on.square.squareshape.controlhandles")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            // Align & Distribute Controls for 2+ selected parts
            InspectorSection(title: "Align & Distribute") {
                VStack(spacing: 6) {
                    alignAxisRow(axis: .x, minTitle: "Left", centerTitle: "Ctr X", maxTitle: "Right")
                    alignAxisRow(axis: .y, minTitle: "Front", centerTitle: "Ctr Y", maxTitle: "Back")
                    alignAxisRow(axis: .z, minTitle: "Bot", centerTitle: "Ctr Z", maxTitle: "Top")

                    if viewModel.selectedPartIDs.count >= 3 {
                        Divider().padding(.vertical, 2)
                        HStack(spacing: 5) {
                            ForEach(AlignAxis.allCases) { axis in
                                Button("Even \(axis.label)") {
                                    viewModel.distributeSelected(axis: axis)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }

            // Mirror all selected shapes together
            InspectorSection(title: "Mirror Selected") {
                HStack(spacing: 5) {
                    ForEach(MirrorAxis.allCases) { axis in
                        Button("Flip \(axis.label)") {
                            viewModel.mirrorSelectedInPlace(axis: axis)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                    }
                }
                HStack(spacing: 5) {
                    ForEach(MirrorAxis.allCases) { axis in
                        Button("Copy \(axis.label)") {
                            viewModel.mirrorCopySelected(axis: axis)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                    }
                }
            }

            Divider()

            Button(role: .destructive) {
                viewModel.deleteSelection()
            } label: {
                Label("Delete Selected", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: - 4. Empty Selection Inspector

    private var emptySelectionInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            InspectorSection(title: "Print Bed") {
                VStack(alignment: .leading, spacing: 8) {
                    let allSpecs: [PrintBedSpec] = {
                        var list = viewModel.allPrintBeds.map(\.spec)
                        if !list.contains(viewModel.document.printBed) {
                            list.append(viewModel.document.printBed)
                        }
                        return list
                    }()
                    Picker("Bed Size", selection: Binding(
                        get: { viewModel.document.printBed },
                        set: { viewModel.setPrintBed($0) }
                    )) {
                        ForEach(allSpecs, id: \.self) { spec in
                            Text(spec.name).tag(spec)
                        }
                    }
                    .labelsHidden()

                    HStack {
                        Text(String(
                            format: "%.0f × %.0f × %.0f mm",
                            viewModel.document.printBed.width,
                            viewModel.document.printBed.depth,
                            viewModel.document.printBed.height
                        ))
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        Spacer()
                        Button {
                            viewModel.isShowingAddBedSheet = true
                        } label: {
                            Label("Add Bed", systemImage: "plus.circle")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Divider()

                    HStack(spacing: 6) {
                        Text("Beds Side-by-Side")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            viewModel.removeBed()
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 10, weight: .bold))
                                .frame(width: 20, height: 18)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(viewModel.document.bedCount <= 1)

                        Text("\(viewModel.document.bedCount)")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .frame(minWidth: 16)

                        Button {
                            viewModel.addBed()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .frame(width: 20, height: 18)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(viewModel.document.bedCount >= PrintBedSpec.maxBedCount)
                    }

                    if viewModel.document.bedCount > 1 {
                        HStack(spacing: 6) {
                            Button {
                                viewModel.frameAllBeds()
                            } label: {
                                Label("Frame All", systemImage: "rectangle.3.group")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                viewModel.autoPackPartsOnBed()
                            } label: {
                                Label("Pack Beds", systemImage: "square.grid.2x2")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(viewModel.evaluatedParts.isEmpty)
                        }
                    }
                }
            }

            InspectorSection(title: "Quick Controls") {
                VStack(alignment: .leading, spacing: 6) {
                    controlRow(key: "Click shape", desc: "Select & drag on bed")
                    controlRow(key: "Space", desc: "Click any side to orient flat on bed")
                    controlRow(key: "H", desc: "Toggle Hole Tool")
                    controlRow(key: "G", desc: "Place Hinge Tool")
                    controlRow(key: "S", desc: "Interlocking Slide Tool")
                    controlRow(key: "C", desc: "Straight-Line Cut Tool")
                    controlRow(key: "T", desc: "3D Text Stamp Tool")
                    controlRow(key: "Y", desc: "Honeycomb Plastic-Saver")
                    controlRow(key: "⇧ + Click", desc: "Select multiple to Merge")
                    controlRow(key: "Two-finger / Right-drag", desc: "Orbit camera")
                    controlRow(key: "Pinch / Scroll", desc: "Zoom in & out")
                    controlRow(key: "⇧ + Two-finger", desc: "Pan camera")
                    controlRow(key: "⌥ + Drag", desc: "0.1 mm fine placement")
                }
            }
        }
    }

    private func controlRow(key: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(key)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            Text(desc)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func dimBinding(_ nodeID: UUID, axis: Int, current: Double) -> Binding<Double> {
        Binding(
            get: { current },
            set: { val in
                viewModel.resizeNode(nodeID: nodeID, axis: axis, value: val)
            }
        )
    }

    private func morphoSliderRow(
        label: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(abs(value.wrappedValue) > 0.05 ? Color.purple : Color.secondary)
            }
            Slider(value: value, in: range, step: step) { editing in
                if editing {
                    viewModel.beginContinuousEdit()
                }
            }
            .controlSize(.small)
            .tint(.purple)
        }
    }

    private func alignAxisRow(axis: AlignAxis, minTitle: String, centerTitle: String, maxTitle: String) -> some View {
        HStack(spacing: 4) {
            Button(minTitle) { viewModel.alignSelected(axis: axis, mode: .min) }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .frame(maxWidth: .infinity)
            Button(centerTitle) { viewModel.alignSelected(axis: axis, mode: .center) }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .frame(maxWidth: .infinity)
            Button(maxTitle) { viewModel.alignSelected(axis: axis, mode: .max) }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Test-Modelo Motion & Interference Studio Inspector

    @ViewBuilder
    private var testModeloInspector: some View {
        let rep = viewModel.testCollisionReport

        // 1. 3D Interference / Collision Check Card
        InspectorSection(title: "3D Interference & Fit Check") {
            if rep.hasCollisions {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(String(format: "Collision: %.2f mm³", rep.totalCollisionVolumeMM3))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(.red)
                    }
                    ForEach(rep.collisions) { pair in
                        HStack {
                            Text("\(pair.partAName) ↔ \(pair.partBName)")
                                .font(.system(size: 10.5, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            Text(String(format: "%.2f mm³", pair.volumeMM3))
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.red)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    Text("Red 3D glow inside viewport marks the exact colliding volume.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("0.0 mm³ — Clean Clearance")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.green)
                        if let sweep = viewModel.testLastSweepReport, sweep.isCleanAcrossFullMotion {
                            Text("Verified across \(sweep.samplesTested) full-motion poses ✓")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("No overlapping geometry at current pose")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                Button {
                    viewModel.runTestCollisionCheckAtCurrentFrame()
                } label: {
                    Label("Check Now", systemImage: "checkmark.shield")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    viewModel.runTestFullMotionSweep()
                } label: {
                    Label("Sweep Motion", systemImage: "waveform.path.ecg")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(rep.hasCollisions ? .red : .green)
                .controlSize(.small)
            }
        }

        // 2. Auto-Detected & Custom Mechanisms
        InspectorSection(title: "Mechanisms (\(viewModel.testMechanisms.count))") {
            if viewModel.testMechanisms.isEmpty {
                Text("No meshing gears, hinges, slides, or threaded bolts detected yet. Add a Custom Spin or Slide below to test any part!")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.testMechanisms) { mech in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: mech.kind.symbolName)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(mech.isEnabled ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(mech.title)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .lineLimit(1)
                                Text(mech.subtitle)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if mech.kind == .customSpin || mech.kind == .customSlide {
                                Button(role: .destructive) {
                                    viewModel.removeTestMechanism(id: mech.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10))
                                }
                                .buttonStyle(.borderless)
                            }
                            Toggle("", isOn: Binding(
                                get: { mech.isEnabled },
                                set: { _ in viewModel.toggleTestMechanismEnabled(id: mech.id) }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .controlSize(.mini)
                        }

                        if mech.isEnabled {
                            let activePhase = mech.manualPhaseOverride ?? viewModel.testPhase
                            let currentReadout: String = {
                                switch mech.kind {
                                case .gearTrain, .hinge, .customSpin:
                                    return String(format: "%.0f°", mech.rangeMax * activePhase)
                                case .slide, .customSlide:
                                    return String(format: "%.1f mm", mech.rangeMax * activePhase)
                                case .screw:
                                    return String(format: "%.1f turns", mech.rangeMax * activePhase)
                                }
                            }()
                            HStack(spacing: 6) {
                                Slider(
                                    value: Binding(
                                        get: { activePhase },
                                        set: { viewModel.setTestMechanismManualPhase(id: mech.id, phase: $0) }
                                    ),
                                    in: 0.0...1.0
                                )
                                .controlSize(.mini)
                                Text(currentReadout)
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .frame(width: 48, alignment: .trailing)
                            }

                            if mech.kind == .hinge || mech.kind == .slide || mech.kind == .customSpin || mech.kind == .customSlide {
                                let unit = (mech.kind == .slide || mech.kind == .customSlide) ? "mm" : "°"
                                let step: Double = (mech.kind == .slide || mech.kind == .customSlide) ? 4.0 : 15.0
                                HStack {
                                    Text("Max Range:")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(String(format: "%.0f%@", mech.rangeMax, unit))
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                    Stepper("", value: Binding(
                                        get: { mech.rangeMax },
                                        set: { viewModel.updateTestMechanismRange(id: mech.id, rangeMax: max(5.0, min(720.0, $0))) }
                                    ), step: step)
                                    .labelsHidden()
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }
                    .padding(8)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }

        // 3. Exploded Assembly View
        InspectorSection(title: "Exploded Assembly View") {
            HStack {
                Text("Explode")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(
                        get: { viewModel.testExplodeFactor },
                        set: { viewModel.setTestExplode($0) }
                    ),
                    in: 0.0...1.0
                )
                .controlSize(.small)
                Text("\(Int((viewModel.testExplodeFactor * 100.0).rounded()))%")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .frame(width: 34, alignment: .trailing)
            }
            Button {
                viewModel.resetTestPose()
            } label: {
                Label("Reset Pose & Explode to 0%", systemImage: "arrow.counterclockwise")
                    .font(.system(size: 10.5, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }

        // 4. Add Custom Test Motion on Any Part
        InspectorSection(title: "Add Custom Test Motion") {
            let targetName = viewModel.primarySelectedEvaluatedPart?.node.name
                ?? viewModel.evaluatedParts.first?.node.name
                ?? "Part"
            Text("Target: \(targetName) (click any part in 3D to switch)")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)

            HStack(spacing: 4) {
                ForEach(MirrorAxis.allCases) { axis in
                    Button("Spin \(axis.label)") {
                        viewModel.addCustomTestMotion(isSpin: true, axis: axis)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 4) {
                ForEach(MirrorAxis.allCases) { axis in
                    Button("Slide \(axis.label)") {
                        viewModel.addCustomTestMotion(isSpin: false, axis: axis)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .frame(maxWidth: .infinity)
                }
            }
        }

        Text("Non-destructive preview — press Done or Esc anytime to snap every part right back to your Z = 0 print bed.")
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
    }
}

private struct InspectorSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)
                .tracking(0.5)
            VStack(alignment: .leading, spacing: 7) {
                content
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct MetricFieldRow: View {
    let label: String
    var suffix: String = "mm"
    @Binding var value: Double
    var step: Double = 1.0
    var minVal: Double = 0.0

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
            TextField(
                "",
                value: $value,
                format: .number.precision(.fractionLength(0...2))
            )
            .textFieldStyle(.roundedBorder)
            .frame(width: 68)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()

            Text(suffix)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .frame(width: 20, alignment: .leading)

            Stepper("", value: Binding(
                get: { value },
                set: { value = max(minVal, ($0 * 100).rounded() / 100) }
            ), step: step)
            .labelsHidden()
            .controlSize(.small)
        }
    }
}

// MARK: - Unified Merged Sub-Part Card (Shows All Merged Children's Properties Inline in One Inspector!)

private struct MergedSubPartCard: View {
    @ObservedObject var viewModel: StudioViewModel
    let topLevelPartID: UUID
    let entry: DocumentOperations.MergedLeafPart
    let defaultExpanded: Bool

    @State private var isExpanded: Bool = true
    @State private var showPositionOffset: Bool = false
    @State private var didInitExpand: Bool = false

    private var node: PartNode { entry.node }
    private var nodeID: UUID { entry.node.id }

    private var kindSymbol: String {
        if entry.isCutter { return "minus.circle.fill" }
        switch node.content {
        case .text3D: return "textformat"
        case .gear: return "gearshape.fill"
        case .svg3D: return "scribble.variable"
        default: return "cube.fill"
        }
    }

    private var accentColor: Color {
        if entry.isCutter { return .orange }
        switch node.content {
        case .text3D: return .cyan
        case .gear: return .teal
        default: return .accentColor
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Card Header
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 10)
                        Image(systemName: kindSymbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accentColor)
                        Text(node.name)
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                        if entry.isCutter {
                            Text("Cut")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(Color.orange.opacity(0.15), in: Capsule())
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.selectSubNodeForEditing(topLevelPartID: topLevelPartID, subNodeID: nodeID)
                } label: {
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Open full solo Inspector for \"\(node.name)\"")
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    subPartGeometryControls

                    // Inline Screw Thread controls if this merged child is Screwified (e.g. Bolt Shaft!)
                    if let thread = node.thread {
                        Divider().padding(.vertical, 1)
                        HStack {
                            Label("Screw Threads", systemImage: "cylinder.split.1x2")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Off") {
                                viewModel.removeThread(nodeID: nodeID)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        MetricFieldRow(
                            label: "Pitch",
                            value: Binding(
                                get: { thread.pitch },
                                set: { v in
                                    viewModel.updateThread(nodeID: nodeID) { t in
                                        t.pitch = max(0.8, v)
                                        t.depth = min(t.depth, t.pitch * 0.42)
                                    }
                                }
                            ),
                            step: 0.25,
                            minVal: 0.8
                        )
                        MetricFieldRow(
                            label: "Depth",
                            value: Binding(
                                get: { thread.depth },
                                set: { v in
                                    viewModel.updateThread(nodeID: nodeID) { t in
                                        t.depth = min(max(0.2, v), t.pitch * 0.42)
                                    }
                                }
                            ),
                            step: 0.1,
                            minVal: 0.2
                        )
                    }

                    // Inline Shell / Hollow controls if active on this merged child
                    if let shell = node.shell {
                        Divider().padding(.vertical, 1)
                        HStack {
                            Label("Hollow Shell", systemImage: "cube.transparent")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.blue)
                            Spacer()
                            Button("Solid") {
                                viewModel.removeShell(nodeID: nodeID)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        MetricFieldRow(
                            label: "Wall Thick",
                            value: Binding(
                                get: { shell.wallThicknessMM },
                                set: { v in viewModel.updateShell(nodeID: nodeID) { $0.wallThicknessMM = max(0.8, v) } }
                            ),
                            step: 0.4,
                            minVal: 0.8
                        )
                    }

                    // Inline 45° Chamfer controls if active on this merged child
                    if let bevel = node.bevel {
                        Divider().padding(.vertical, 1)
                        HStack {
                            Label("45° Chamfer", systemImage: "square.on.square.squareshade")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.indigo)
                            Spacer()
                            Button("Off") {
                                viewModel.removeBevel(nodeID: nodeID)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        MetricFieldRow(
                            label: "Chamfer",
                            value: Binding(
                                get: { bevel.sizeMM },
                                set: { v in viewModel.updateBevel(nodeID: nodeID) { $0.sizeMM = max(0.3, v) } }
                            ),
                            step: 0.4,
                            minVal: 0.3
                        )
                    }

                    // Collapsible Local Offset so you can nudge this merged child directly!
                    DisclosureGroup("Offset Position (X, Y, Z)", isExpanded: $showPositionOffset) {
                        VStack(spacing: 4) {
                            MetricFieldRow(
                                label: "X",
                                value: Binding(
                                    get: { node.transform.position.x },
                                    set: { v in viewModel.updateNodeTransform(nodeID: nodeID) { $0.position.x = v } }
                                ),
                                step: 1.0,
                                minVal: -500
                            )
                            MetricFieldRow(
                                label: "Y",
                                value: Binding(
                                    get: { node.transform.position.y },
                                    set: { v in viewModel.updateNodeTransform(nodeID: nodeID) { $0.position.y = v } }
                                ),
                                step: 1.0,
                                minVal: -500
                            )
                            MetricFieldRow(
                                label: "Z",
                                value: Binding(
                                    get: { node.transform.position.z },
                                    set: { v in viewModel.updateNodeTransform(nodeID: nodeID) { $0.position.z = v } }
                                ),
                                step: 1.0,
                                minVal: -500
                            )
                        }
                        .padding(.top, 4)
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                }
                .padding(.top, 2)
            }
        }
        .padding(8)
        .background(accentColor.opacity(0.055), in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .strokeBorder(accentColor.opacity(0.16), lineWidth: 0.8)
        )
        .onAppear {
            if !didInitExpand {
                isExpanded = defaultExpanded
                didInitExpand = true
            }
        }
    }

    @ViewBuilder
    private var subPartGeometryControls: some View {
        switch node.content {
        case .primitive(let spec):
            switch spec.kind {
            case .box, .wedge:
                MetricFieldRow(label: "Width (X)", value: primDim(0, spec.width), step: 1, minVal: 0.5)
                MetricFieldRow(label: "Depth (Y)", value: primDim(1, spec.depth), step: 1, minVal: 0.5)
                MetricFieldRow(label: "Height (Z)", value: primDim(2, spec.height), step: 1, minVal: 0.5)
            case .roundedBox:
                MetricFieldRow(label: "Width (X)", value: primDim(0, spec.width), step: 1, minVal: 0.5)
                MetricFieldRow(label: "Depth (Y)", value: primDim(1, spec.depth), step: 1, minVal: 0.5)
                MetricFieldRow(label: "Height (Z)", value: primDim(2, spec.height), step: 1, minVal: 0.5)
                MetricFieldRow(
                    label: "Corner R",
                    value: Binding(
                        get: { spec.cornerRadius },
                        set: { val in
                            viewModel.updatePrimitive(nodeID: nodeID) { p in
                                p.cornerRadius = min(max(0, val), min(p.width, p.depth) * 0.49)
                            }
                        }
                    ),
                    step: 0.5,
                    minVal: 0
                )
            case .cylinder:
                MetricFieldRow(label: "Diameter (Ø)", value: primDim(0, spec.diameter), step: 1, minVal: 0.5)
                MetricFieldRow(label: "Height (Z)", value: primDim(2, spec.height), step: 1, minVal: 0.5)
            case .sphere:
                MetricFieldRow(label: "Diameter (Ø)", value: primDim(0, spec.diameter), step: 1, minVal: 0.5)
            case .cone:
                MetricFieldRow(label: "Base Ø", value: primDim(0, spec.diameter), step: 1, minVal: 0.5)
                MetricFieldRow(
                    label: "Top Ø",
                    value: Binding(
                        get: { spec.topDiameter },
                        set: { v in viewModel.updatePrimitive(nodeID: nodeID) { $0.topDiameter = max(0, v) } }
                    ),
                    step: 1,
                    minVal: 0
                )
                MetricFieldRow(label: "Height (Z)", value: primDim(2, spec.height), step: 1, minVal: 0.5)
            case .hexPrism:
                MetricFieldRow(label: "Across Flats", value: primDim(0, spec.diameter), step: 1, minVal: 0.5)
                MetricFieldRow(label: "Height (Z)", value: primDim(2, spec.height), step: 1, minVal: 0.5)
            case .tube:
                MetricFieldRow(label: "Outer Ø", value: primDim(0, spec.diameter), step: 1, minVal: 1.0)
                MetricFieldRow(
                    label: "Inner Ø",
                    value: Binding(
                        get: { spec.innerDiameter },
                        set: { v in
                            viewModel.updatePrimitive(nodeID: nodeID) { p in
                                p.innerDiameter = min(max(0.5, v), p.diameter - 0.5)
                            }
                        }
                    ),
                    step: 1,
                    minVal: 0.5
                )
                MetricFieldRow(label: "Height (Z)", value: primDim(2, spec.height), step: 1, minVal: 0.5)
            }

        case .text3D(let textSpec):
            TextField("3D Text", text: Binding(
                get: { textSpec.text },
                set: { v in viewModel.updateStandaloneText(nodeID: nodeID, recordHistory: false) { $0.text = v } }
            ))
            .textFieldStyle(.roundedBorder)
            .id("merged-text-\(nodeID.uuidString)")

            FontPickerButton(
                fontStyle: textSpec.fontStyle,
                customFontName: textSpec.customFontName,
                sampleText: textSpec.text
            ) { style, custom in
                viewModel.updateStandaloneText(nodeID: nodeID) {
                    $0.fontStyle = style
                    $0.customFontName = custom
                }
            }

            HStack(spacing: 4) {
                ForEach(TextFontStyle.allCases) { f in
                    let active = (textSpec.customFontName == nil && textSpec.fontStyle == f)
                    Button(f.displayName) {
                        viewModel.updateStandaloneText(nodeID: nodeID) {
                            $0.fontStyle = f
                            $0.customFontName = nil
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(
                        active ? Color.cyan.opacity(0.22) : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
                    .foregroundStyle(active ? Color.cyan : Color.primary)
                }
            }

            MetricFieldRow(
                label: "Letter Size",
                value: Binding(
                    get: { textSpec.sizeMM },
                    set: { v in viewModel.updateStandaloneText(nodeID: nodeID) { $0.sizeMM = max(3.0, v) } }
                ),
                step: 1.0,
                minVal: 3.0
            )
            MetricFieldRow(
                label: "Height",
                value: Binding(
                    get: { textSpec.heightMM },
                    set: { v in viewModel.updateStandaloneText(nodeID: nodeID) { $0.heightMM = max(0.6, v) } }
                ),
                step: 0.5,
                minVal: 0.6
            )

        case .gear(let gearSpec):
            Stepper("Teeth: \(gearSpec.teeth)", value: Binding(
                get: { gearSpec.teeth },
                set: { v in viewModel.updateGearSpec(nodeID: nodeID) { $0.teeth = max(6, min(120, v)) } }
            ), in: 6...120)
            .font(.system(size: 11))
            MetricFieldRow(
                label: "Module",
                value: Binding(
                    get: { gearSpec.moduleMM },
                    set: { v in viewModel.updateGearSpec(nodeID: nodeID) { $0.moduleMM = max(0.6, min(8.0, v)) } }
                ),
                step: 0.25,
                minVal: 0.6
            )
            MetricFieldRow(
                label: "Thickness",
                value: Binding(
                    get: { gearSpec.thicknessMM },
                    set: { v in viewModel.updateGearSpec(nodeID: nodeID) { $0.thicknessMM = max(1.5, v) } }
                ),
                step: 1.0,
                minVal: 1.5
            )

        default:
            Text("Sub-part geometry (click ↗ for full options)")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
    }

    private func primDim(_ axis: Int, _ current: Double) -> Binding<Double> {
        Binding(
            get: { (current * 100).rounded() / 100 },
            set: { newVal in
                viewModel.resizeNode(nodeID: nodeID, axis: axis, value: max(0.5, newVal))
            }
        )
    }
}
