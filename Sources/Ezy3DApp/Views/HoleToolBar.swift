import AppKit
import Ezy3DCore
import SwiftUI

struct BottomFloatingActionBar: View {
    @ObservedObject var viewModel: StudioViewModel
    @State private var showHoleScrewPopover = false
    @State private var showHoleCutoutPopover = false
    @State private var showSelectedHoleScrewPopover = false
    @State private var showBoltBuilderPopover = false
    private let quickDiameters: [Double] = [3.2, 4.2, 5.2, 6.0, 8.0, 10.0]

    var body: some View {
        VStack(spacing: 8) {
            if viewModel.showResizeHandles {
                controlResizeLegendBar
            } else if viewModel.showHoleResizeHandles {
                holeControlResizeLegendBar
            } else if viewModel.toolMode == .hole {
                holeToolBar
            } else if viewModel.toolMode == .rotate {
                rotateToolBar
            } else if viewModel.toolMode == .orientFace {
                orientFaceToolBar
            } else if viewModel.toolMode == .stick {
                stickToolBar
            } else if viewModel.toolMode == .hinge {
                hingeToolBar
            } else if viewModel.toolMode == .slide {
                slideToolBar
            } else if viewModel.toolMode == .cut {
                cutToolBar
            } else if viewModel.toolMode == .text {
                textToolBar
            } else if viewModel.toolMode == .honeycomb {
                honeycombToolBar
            } else if viewModel.toolMode == .measure {
                measureToolBar
            } else if viewModel.toolMode == .morpho {
                morphoToolBar
            } else if viewModel.toolMode == .sweetTeeth {
                sweetTeethToolBar
            } else if viewModel.toolMode == .assemblo {
                assembloToolBar
            } else if viewModel.toolMode == .testModelo {
                testModeloToolBar
            } else if viewModel.toolMode == .fitHole {
                fitHoleToolBar
            } else if let holeInfo = viewModel.selectedHoleInfo {
                selectedHoleQuickBar(hole: holeInfo.hole)
            } else if viewModel.selectedPartIDs.count >= 2 {
                multiSelectionBar
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: viewModel.toolMode)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: viewModel.showResizeHandles)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: viewModel.showHoleResizeHandles)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: viewModel.selectedHoleID)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: viewModel.selectedPartIDs.count)
    }

    private var controlResizeLegendBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(Color.blue, lineWidth: 2))
                Text("Corner dot = Scale (keep shape)")
                    .font(.system(size: 11.5, weight: .semibold))
            }

            Divider().frame(height: 14)

            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Color.white)
                    .frame(width: 9, height: 9)
                    .overlay(RoundedRectangle(cornerRadius: 2.5, style: .continuous).strokeBorder(Color.orange, lineWidth: 2))
                Text("Edge dot = Stretch that side")
                    .font(.system(size: 11.5, weight: .semibold))
            }

            Divider().frame(height: 14)

            Text("Hold ⌥ for 0.1 mm")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule().strokeBorder(Color.blue.opacity(0.32), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 10, y: 3)
    }

    private var holeControlResizeLegendBar: some View {
        let isBlind = viewModel.selectedHoleInfo?.hole.isThrough == false
        return HStack(spacing: 12) {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(Color.orange, lineWidth: 2))
                Text("Hole Resize — drag any perimeter dot")
                    .font(.system(size: 11.5, weight: .semibold))
            }

            if isBlind {
                Divider().frame(height: 14)

                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(Color.white)
                        .frame(width: 9, height: 9)
                        .overlay(RoundedRectangle(cornerRadius: 2.5, style: .continuous).strokeBorder(Color.purple, lineWidth: 2))
                    Text("Purple dot = Depth")
                        .font(.system(size: 11.5, weight: .semibold))
                }
            }

            Divider().frame(height: 14)

            Text("Hold ⌥ for 0.1 mm")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .fixedSize(horizontal: true, vertical: true)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule().strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 10, y: 3)
    }

    private var measureToolBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "ruler.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.orange)
                if let r = viewModel.activeMeasureReading {
                    Text(r.primaryLabel)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.orange)
                    Text(r.breakdownLabel)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else if viewModel.measureStart != nil {
                    Text("Click second point, face, or hole center…")
                        .font(.system(size: 11.5, weight: .medium))
                } else {
                    Text("Click first point, face, or hole center to measure (⌥ disables snap)")
                        .font(.system(size: 11.5, weight: .medium))
                }
            }

            if viewModel.measureStart != nil {
                Button("Clear") {
                    viewModel.clearMeasurement()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Button("Done") {
                viewModel.exitToSelectMode()
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .fixedSize(horizontal: true, vertical: true)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule().strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }

    private var holeToolBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                // Hole shape selector
                HStack(spacing: 3) {
                    ForEach(HoleShape.allCases) { shape in
                        Button {
                            viewModel.holeDraft.shape = shape
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: shape.symbolName)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(shape.displayName)
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                viewModel.holeDraft.shape == shape
                                    ? Color.orange.opacity(0.22)
                                    : Color.clear,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                            .foregroundStyle(viewModel.holeDraft.shape == shape ? Color.orange : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Divider().frame(height: 20)

                // Live diameter / primary size
                HStack(spacing: 5) {
                    Text(viewModel.holeDraft.shape == .circle ? "Ø" : "Size")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.orange)
                    TextField(
                        "mm",
                        value: $viewModel.holeDraft.diameter,
                        format: .number.precision(.fractionLength(0...2))
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 56)
                    .monospacedDigit()
                    Text("mm")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                // Secondary length for Square / Slot
                if viewModel.holeDraft.shape == .square || viewModel.holeDraft.shape == .slot {
                    HStack(spacing: 4) {
                        Text("×")
                            .foregroundStyle(.secondary)
                        TextField(
                            "len",
                            value: $viewModel.holeDraft.secondarySize,
                            format: .number.precision(.fractionLength(0...2))
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 52)
                        .monospacedDigit()
                        Text("mm")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Divider().frame(height: 20)

                // Through vs Blind depth + Through All Objects toggle
                Toggle("Through", isOn: Binding(
                    get: { viewModel.holeDraft.isThrough },
                    set: { enabled in
                        viewModel.holeDraft.isThrough = enabled
                        if !enabled { viewModel.holeThroughAllObjects = false }
                    }
                ))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12, weight: .medium))

                if viewModel.document.parts.count >= 2 {
                    Toggle("All Objects", isOn: Binding(
                        get: { viewModel.holeThroughAllObjects },
                        set: { enabled in
                            viewModel.holeThroughAllObjects = enabled
                            if enabled { viewModel.holeDraft.isThrough = true }
                        }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(viewModel.holeThroughAllObjects ? Color.accentColor : Color.primary)
                    .help("Punch one aligned, synced hole (with continuous Screwify threads) straight through every object in its path")
                }

                if !viewModel.holeDraft.isThrough && !viewModel.holeThroughAllObjects {
                    HStack(spacing: 4) {
                        Text("Depth")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField(
                            "mm",
                            value: $viewModel.holeDraft.depth,
                            format: .number.precision(.fractionLength(0...2))
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 50)
                        .monospacedDigit()
                    }
                }

                Divider().frame(height: 20)

                // Optional Counterbore toggle
                Toggle("Counterbore", isOn: $viewModel.holeDraft.counterboreEnabled)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12, weight: .medium))

                // Optional Screwify internal thread toggle for round holes
                if viewModel.holeDraft.shape == .circle {
                    Toggle("Threaded", isOn: $viewModel.holeDraft.isThreaded)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12, weight: .medium))
                        .help("Carve internal 3D-printable screw threads inside this hole")
                }

                Button("Done") {
                    viewModel.toggleHoleTool()
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
            }

            // Quick diameter chips + Metal Screw Presets + hint row
            HStack(spacing: 6) {
                Button {
                    showHoleScrewPopover.toggle()
                } label: {
                    Label("Metal Screw ▾", systemImage: "wrench.and.screwdriver")
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showHoleScrewPopover, arrowEdge: .top) {
                    MetricScrewPresetPickerView { size, style, withCB in
                        viewModel.holeDraft.applyMetricScrewPreset(
                            size: size,
                            style: style,
                            withCounterbore: withCB
                        )
                        showHoleScrewPopover = false
                        viewModel.showToast("Hole Tool set to \(size.displayName) \(style.displayName) (\(viewModel.holeDraft.measurementLabel))")
                    }
                }
                .help("Pick a real ISO M2–M12 metal screw preset (Clearance, Self-Tapping, Heat-Set Insert, or Printed Thread)")

                Button {
                    showHoleCutoutPopover.toggle()
                } label: {
                    Label("Cutouts ▾", systemImage: "cpu")
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.purple.opacity(0.16), in: Capsule())
                        .foregroundStyle(Color.purple)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showHoleCutoutPopover, arrowEdge: .top) {
                    MakerCutoutPresetPickerView { preset in
                        viewModel.applyMakerCutoutPresetToDraft(preset)
                        showHoleCutoutPopover = false
                    }
                }
                .help("Pick a press-fit magnet, brass heat-set insert, USB-C, microSD, or keychain cutout preset")

                Divider().frame(height: 12).padding(.horizontal, 2)

                Text("Quick Ø:")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                ForEach(quickDiameters, id: \.self) { dia in
                    Button(String(format: "%.1f", dia)) {
                        viewModel.holeDraft.diameter = dia
                        if viewModel.holeDraft.counterboreDiameter <= dia + 1.0 {
                            viewModel.holeDraft.counterboreDiameter = dia + 3.4
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        abs(viewModel.holeDraft.diameter - dia) < 0.05
                            ? Color.orange.opacity(0.25)
                            : Color.primary.opacity(0.06),
                        in: Capsule()
                    )
                    .foregroundStyle(abs(viewModel.holeDraft.diameter - dia) < 0.05 ? Color.orange : Color.primary)
                }

                if viewModel.holeDraft.counterboreEnabled {
                    Divider().frame(height: 12).padding(.horizontal, 4)
                    Text("CB Ø:")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("", value: $viewModel.holeDraft.counterboreDiameter, format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.mini)
                        .frame(width: 44)
                    Text("Depth:")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("", value: $viewModel.holeDraft.counterboreDepth, format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.mini)
                        .frame(width: 40)
                }

                Spacer(minLength: 10)

                // Edge reference toggle: measure from Object Edge to Hole Center vs Hole Wall
                HStack(spacing: 3) {
                    Text("Edge→")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    ForEach(HoleEdgeReferenceMode.allCases) { mode in
                        Button(mode.shortName) {
                            viewModel.holeEdgeReferenceMode = mode
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            viewModel.holeEdgeReferenceMode == mode ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06),
                            in: Capsule()
                        )
                        .foregroundStyle(viewModel.holeEdgeReferenceMode == mode ? Color.accentColor : Color.secondary)
                    }
                }

                if let guides = viewModel.hoverHoleCandidate?.edgeGuides,
                   let uMin = guides.segment(for: .uMin),
                   let uMax = guides.segment(for: .uMax),
                   let vMin = guides.segment(for: .vMin),
                   let vMax = guides.segment(for: .vMax) {
                    let m = viewModel.holeEdgeReferenceMode
                    Divider().frame(height: 12).padding(.horizontal, 2)
                    Text(String(
                        format: "%@ %.1f · %@ %.1f | %@ %.1f · %@ %.1f mm",
                        uMin.edgeLabel, uMin.displayedDistance(mode: m),
                        uMax.edgeLabel, uMax.displayedDistance(mode: m),
                        vMin.edgeLabel, vMin.displayedDistance(mode: m),
                        vMax.edgeLabel, vMax.displayedDistance(mode: m)
                    ))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                } else {
                    Text("Hover any face to see edge-to-edge mm · ⇧ for multiple")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    private var rotateToolBar: some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                // Axis selector
                HStack(spacing: 3) {
                    ForEach(RotationAxis.allCases) { axis in
                        let axisColor: Color = axis == .x ? .red : (axis == .y ? .green : .blue)
                        Button {
                            viewModel.selectedRotationAxis = axis
                        } label: {
                            Text(axis.label)
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .frame(width: 26, height: 24)
                                .background(
                                    viewModel.selectedRotationAxis == axis
                                        ? axisColor.opacity(0.24)
                                        : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .foregroundStyle(viewModel.selectedRotationAxis == axis ? axisColor : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Divider().frame(height: 18)

                // Quick 3D-printing angle steps
                HStack(spacing: 5) {
                    ForEach([-90.0, -45.0, 45.0, 90.0], id: \.self) { step in
                        Button(step > 0 ? "+\(Int(step))°" : "\(Int(step))°") {
                            viewModel.rotateSelected(axis: viewModel.selectedRotationAxis, byDegrees: step)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(viewModel.activeInspectedNodeID == nil)
                    }
                }

                Divider().frame(height: 18)

                Button("Reset 0°") {
                    viewModel.resetSelectedRotation()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.activeInspectedNodeID == nil)

                Toggle("Keep on Bed", isOn: $viewModel.autoDropToBedOnRotate)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5, weight: .medium))

                Button("Done") {
                    viewModel.toggleRotateTool()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            HStack {
                Text("Drag any colored ring in 3D to rotate (15° snap · hold ⌥ for 1°) · Click another shape to switch")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    private var orientFaceToolBar: some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.cyan)
                    Text("Click any side →")
                        .font(.system(size: 12, weight: .semibold))
                }

                // Target direction selector (default: Flat on Bed ↓)
                HStack(spacing: 3) {
                    ForEach(OrientFaceTarget.allCases) { target in
                        let active = viewModel.orientFaceTarget == target
                        Button(target.label) {
                            viewModel.orientFaceTarget = target
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: active ? .bold : .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            active ? Color.cyan.opacity(0.24) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .foregroundStyle(active ? Color.cyan : Color.primary)
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Divider().frame(height: 18)

                Button {
                    viewModel.spinSelected90Deg()
                } label: {
                    Label("Spin 90°", systemImage: "rotate.right")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Rotate selected object 90° flat on the print bed")

                Toggle("Multi", isOn: $viewModel.orientStayInTool)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11, weight: .medium))
                    .help("Keep Orient-by-Side active after clicking so you can flip multiple objects in a row")

                Button("Done") {
                    viewModel.exitOrientFaceMode()
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
                .controlSize(.small)
            }

            Text("Click any flat or sloped side on any object to snap its orientation cleanly · Press Space or Esc to finish")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.cyan.opacity(0.45), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    private var stickToolBar: some View {
        VStack(spacing: 7) {
            HStack(spacing: 12) {
                // Clear 2-step guided pills
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: viewModel.stickAnchorFace != nil ? "checkmark.circle.fill" : "1.circle.fill")
                            .foregroundStyle(viewModel.stickAnchorFace != nil ? .green : .accentColor)
                        Text("Pick side on Object 1")
                            .font(.system(size: 12, weight: viewModel.stickAnchorFace == nil ? .semibold : .medium))
                            .foregroundStyle(viewModel.stickAnchorFace != nil ? .secondary : .primary)
                    }

                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.tertiary)

                    HStack(spacing: 5) {
                        Image(systemName: "2.circle.fill")
                            .foregroundStyle(viewModel.stickAnchorFace != nil ? .green : .secondary)
                        Text("Pick side on Object 2 to stick")
                            .font(.system(size: 12, weight: viewModel.stickAnchorFace != nil ? .semibold : .regular))
                            .foregroundStyle(viewModel.stickAnchorFace != nil ? .primary : .secondary)
                    }
                }

                Divider().frame(height: 18)

                Toggle("Center Faces", isOn: $viewModel.stickAlignFaceCenters)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5, weight: .medium))
                    .help("Align the centers of both chosen faces flush together")

                Toggle("Fuse Solid", isOn: $viewModel.stickAutoMerge)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5, weight: .medium))
                    .help("Automatically merge both shapes into one watertight solid after sticking")

                if viewModel.stickAnchorFace != nil {
                    Button("Re-pick Side 1") {
                        viewModel.stickAnchorFace = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button("Cancel") {
                    viewModel.exitStickMode()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Text("Object 2 will automatically rotate & snap flush onto Object 1 on the exact sides you choose.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.green.opacity(0.42), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    private var hingeToolBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                // Explicit Vertical vs Horizontal Orientation Toggle (never guesses wrong!)
                HStack(spacing: 3) {
                    ForEach(HingeOrientation.allCases) { orient in
                        let active = viewModel.hingeOrientation == orient
                        Button(orient.label) {
                            viewModel.hingeOrientation = orient
                            viewModel.refreshHingeHoverIfActive()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: active ? .bold : .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            active ? Color.indigo.opacity(0.24) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .foregroundStyle(active ? Color.indigo : Color.primary)
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .help("Choose exact hinge direction (or press R while hovering to flip 90°)")

                Divider().frame(height: 18)

                // Print-in-Place vs Removable Pin switcher
                HStack(spacing: 3) {
                    ForEach(HingeMode.allCases) { mode in
                        let active = viewModel.hingeDraftMode == mode
                        Button(mode.shortName) {
                            viewModel.hingeDraftMode = mode
                            if mode == .printInPlace && viewModel.hingeDraftClearance < 0.30 {
                                viewModel.hingeDraftClearance = 0.35
                            }
                            viewModel.refreshHingeHoverIfActive()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            active ? Color.indigo.opacity(0.22) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .foregroundStyle(active ? Color.indigo : Color.primary)
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Toggle("Multi-Place", isOn: $viewModel.hingeStayInTool)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11, weight: .medium))
                    .help("Keep placing multiple hinges one by one until you click Done")

                Button("Done") {
                    viewModel.exitHingeMode()
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                .controlSize(.small)
            }

            // Second row: Length, Barrel Ø, Knuckles, Clearance, and (for Pin mode) Pin size
            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    Text("Len:")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    ForEach([16.0, 24.0, 36.0], id: \.self) { len in
                        let active = !viewModel.hingeDraftFullLength && abs(viewModel.hingeDraftLengthMM - len) < 0.5
                        Button("\(Int(len))") {
                            viewModel.hingeDraftFullLength = false
                            viewModel.hingeDraftLengthMM = len
                            viewModel.refreshHingeHoverIfActive()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(active ? Color.indigo.opacity(0.24) : Color.primary.opacity(0.06), in: Capsule())
                        .foregroundStyle(active ? Color.indigo : Color.primary)
                    }
                    Button("Full") {
                        viewModel.hingeDraftFullLength = true
                        viewModel.refreshHingeHoverIfActive()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(viewModel.hingeDraftFullLength ? Color.indigo.opacity(0.24) : Color.primary.opacity(0.06), in: Capsule())
                    .foregroundStyle(viewModel.hingeDraftFullLength ? Color.indigo : Color.primary)
                }

                Divider().frame(height: 12)

                Toggle("Auto Ø", isOn: Binding(
                    get: { viewModel.hingeAutoBarrelDiameter },
                    set: { viewModel.hingeAutoBarrelDiameter = $0; viewModel.refreshHingeHoverIfActive() }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 10.5, weight: .medium))

                if !viewModel.hingeAutoBarrelDiameter {
                    TextField(
                        "mm",
                        value: $viewModel.hingeDraftBarrelDiameter,
                        format: .number.precision(.fractionLength(0...1))
                    )
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.mini)
                    .frame(width: 44)
                    .monospacedDigit()
                }

                Divider().frame(height: 12)

                HStack(spacing: 3) {
                    Text("Knuckles:")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    ForEach([3, 5, 7], id: \.self) { count in
                        let active = viewModel.hingeDraftKnuckleCount == count
                        Button("\(count)") {
                            viewModel.hingeDraftKnuckleCount = count
                            viewModel.refreshHingeHoverIfActive()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(active ? Color.indigo.opacity(0.24) : Color.primary.opacity(0.06), in: Capsule())
                        .foregroundStyle(active ? Color.indigo : Color.primary)
                    }
                }

                Divider().frame(height: 12)

                HStack(spacing: 3) {
                    Text("Gap:")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    ForEach(HingeClearancePreset.allCases) { preset in
                        let active = abs(viewModel.hingeDraftClearance - preset.rawValue) < 0.02
                        Button(String(format: "%.2f", preset.rawValue)) {
                            viewModel.hingeDraftClearance = preset.rawValue
                            viewModel.refreshHingeHoverIfActive()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(active ? Color.indigo.opacity(0.24) : Color.primary.opacity(0.06), in: Capsule())
                        .foregroundStyle(active ? Color.indigo : Color.primary)
                    }
                }

                if viewModel.hingeDraftMode == .removablePin {
                    Divider().frame(height: 12)

                    HStack(spacing: 3) {
                        Text("Pin:")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        ForEach(HingePinPreset.allCases) { preset in
                            let active = abs(viewModel.hingeDraftPinDiameter - preset.rawValue) < 0.05
                            Button(preset.label) {
                                viewModel.hingeDraftPinDiameter = preset.rawValue
                                viewModel.refreshHingeHoverIfActive()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(active ? Color.indigo.opacity(0.24) : Color.primary.opacity(0.06), in: Capsule())
                            .foregroundStyle(active ? Color.indigo : Color.primary)
                        }
                    }

                    Toggle("Make Pin", isOn: $viewModel.hingeDraftSpawnPin)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 10.5, weight: .medium))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.indigo.opacity(0.45), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    private var slideToolBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                // Dovetail vs T-Slot Profile Switcher
                HStack(spacing: 3) {
                    ForEach(SlideProfile.allCases) { profile in
                        let active = viewModel.slideDraftProfile == profile
                        Button(profile.displayName) {
                            viewModel.slideDraftProfile = profile
                            viewModel.refreshSlideHoverIfActive()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: active ? .bold : .medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            active ? Color.mint.opacity(0.26) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .foregroundStyle(active ? Color.teal : Color.primary)
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Divider().frame(height: 18)

                // Drop-In vs Along Seam Direction Switcher (R flips live!)
                HStack(spacing: 3) {
                    ForEach(SlideAxisMode.allCases) { axis in
                        let active = viewModel.slideDraftAxisMode == axis
                        Button(axis.label) {
                            viewModel.slideDraftAxisMode = axis
                            viewModel.refreshSlideHoverIfActive()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            active ? Color.mint.opacity(0.24) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .foregroundStyle(active ? Color.teal : Color.primary)
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .help("Drop-In slides perpendicular to face (zero overhangs on bed); Along Seam slides lengthwise like a lid or drawer (R to flip)")

                Button {
                    viewModel.toggleSlideSwapSides()
                } label: {
                    Label("Swap Rail↔Groove", systemImage: "arrow.left.arrow.right")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Swap which object gets the protruding Rail vs the carved Groove (X)")

                Toggle("End-Stop", isOn: Binding(
                    get: { viewModel.slideDraftHasEndStop },
                    set: { viewModel.slideDraftHasEndStop = $0; viewModel.refreshSlideHoverIfActive() }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 11, weight: .medium))
                .help("Close the bottom/back end of the groove so the sliding part stops flush and can't slide out")

                Button("Done") {
                    viewModel.exitSlideMode()
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .controlSize(.small)
            }

            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Text("Depth")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField(
                        "mm",
                        value: $viewModel.slideDraftDepthMM,
                        format: .number.precision(.fractionLength(0...1))
                    )
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.mini)
                    .frame(width: 44)
                    .monospacedDigit()
                }

                HStack(spacing: 4) {
                    Text("Width")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField(
                        "mm",
                        value: $viewModel.slideDraftWidthMM,
                        format: .number.precision(.fractionLength(0...1))
                    )
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.mini)
                    .frame(width: 44)
                    .monospacedDigit()
                }

                Divider().frame(height: 12)

                HStack(spacing: 3) {
                    Text("Gap:")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    ForEach(SlideClearancePreset.allCases) { preset in
                        let active = abs(viewModel.slideDraftClearanceMM - preset.rawValue) < 0.02
                        Button(String(format: "%.2f", preset.rawValue)) {
                            viewModel.slideDraftClearanceMM = preset.rawValue
                            viewModel.refreshSlideHoverIfActive()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(active ? Color.mint.opacity(0.26) : Color.primary.opacity(0.06), in: Capsule())
                        .foregroundStyle(active ? Color.teal : Color.primary)
                    }
                }

                Divider().frame(height: 12)

                Toggle("Multi-Place", isOn: $viewModel.slideStayInTool)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 10.5, weight: .medium))

                Spacer(minLength: 6)

                Text("Teal = Rail · Orange = Groove · R flip · X swap")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.teal.opacity(0.45), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    private var cutToolBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Image(systemName: "scissors")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.red)
                    Text("Pull a straight line to cut")
                        .font(.system(size: 12, weight: .semibold))
                }

                Divider().frame(height: 18)

                // Split Both vs Trim Smaller
                HStack(spacing: 3) {
                    ForEach(CutMode.allCases) { mode in
                        let active = viewModel.cutMode == mode
                        Button(mode.label) {
                            viewModel.cutMode = mode
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            active ? Color.red.opacity(0.20) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .foregroundStyle(active ? Color.red : Color.primary)
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Divider().frame(height: 18)

                // Screen Cut (auto-snaps cardinal views) vs Vertical (Z) Cut
                HStack(spacing: 3) {
                    ForEach(CutDirectionMode.allCases) { dir in
                        let active = viewModel.cutDirectionMode == dir
                        Button(dir.label) {
                            viewModel.cutDirectionMode = dir
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            active ? Color.red.opacity(0.18) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .foregroundStyle(active ? Color.red : Color.primary)
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Button("Done") {
                    viewModel.exitCutMode()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.small)
            }

            HStack(spacing: 10) {
                if viewModel.cutMode == .splitBoth {
                    HStack(spacing: 4) {
                        Text("Separate:")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        ForEach([0.0, 2.0, 6.0], id: \.self) { gap in
                            let active = abs(viewModel.cutSeparationGapMM - gap) < 0.05
                            Button(gap == 0 ? "Flush" : "\(Int(gap)) mm") {
                                viewModel.cutSeparationGapMM = gap
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(active ? Color.red.opacity(0.22) : Color.primary.opacity(0.06), in: Capsule())
                            .foregroundStyle(active ? Color.red : Color.primary)
                        }
                    }

                    Divider().frame(height: 12)
                }

                Toggle("Multi-Cut", isOn: $viewModel.cutStayInTool)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 10.5, weight: .medium))
                    .help("Stay in Cut tool after releasing so you can make multiple cuts in a row")

                Spacer(minLength: 8)

                Text("Tip: Click Top / Front / Right on the ViewCube for exact 90° cuts · Hold ⌥ for free angle")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.red.opacity(0.42), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    private var fitHoleToolBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                // 2-Step Guided Indicator
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: viewModel.fitTargetHoleID != nil ? "checkmark.circle.fill" : "1.circle.fill")
                            .foregroundStyle(viewModel.fitTargetHoleID != nil ? .purple : .orange)
                        Text(viewModel.fitTargetHolePreview.map { "Hole (\($0.hole.spec.measurementLabel))" } ?? "Select a Hole")
                            .font(.system(size: 12, weight: viewModel.fitTargetHoleID == nil ? .semibold : .medium))
                            .foregroundStyle(viewModel.fitTargetHoleID != nil ? .secondary : .primary)
                    }

                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.tertiary)

                    HStack(spacing: 5) {
                        Image(systemName: "2.circle.fill")
                            .foregroundStyle(viewModel.fitTargetHoleID != nil ? .purple : .secondary)
                        Text("Click Object to Fit")
                            .font(.system(size: 12, weight: viewModel.fitTargetHoleID != nil ? .semibold : .regular))
                            .foregroundStyle(viewModel.fitTargetHoleID != nil ? .primary : .secondary)
                    }
                }

                Divider().frame(height: 18)

                Toggle("Match Depth", isOn: $viewModel.fitMatchDepth)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5, weight: .medium))
                    .help("Resize the object's height to match the hole depth or plate thickness")

                Toggle("Insert into Hole", isOn: $viewModel.fitInsertIntoHole)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5, weight: .medium))
                    .help("Align and slide the object directly into the hole")

                if viewModel.fitTargetHoleID != nil {
                    Button("Change Hole") {
                        viewModel.fitTargetHoleID = nil
                        viewModel.fitHoveredPartID = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button("Cancel") {
                    viewModel.exitFitHoleMode()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            // 3D-printer Clearance Tolerance Preset Row
            HStack(spacing: 6) {
                Text("Print Clearance:")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                ForEach(FitClearancePreset.allCases) { preset in
                    let isSelected = viewModel.fitClearancePreset == preset
                    Button(preset.label) {
                        viewModel.fitClearancePreset = preset
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        isSelected ? Color.purple.opacity(0.22) : Color.primary.opacity(0.06),
                        in: Capsule()
                    )
                    .foregroundStyle(isSelected ? Color.purple : Color.primary)
                }
                Spacer(minLength: 8)
                Text("Resizes object to fit cleanly into the chosen hole")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.purple.opacity(0.45), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    @ViewBuilder
    private func selectedHoleQuickBar(hole: HoleSpec) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: (hole.shape == .circle && hole.isThreaded) ? "cylinder.split.1x2.fill" : hole.shape.symbolName)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(hole.isThreaded ? .teal : .orange)
                Text(hole.measurementLabel)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }

            Divider().frame(height: 18)

            // 1-click Screwify Hole (internal threads) + quick pitch chips!
            if hole.shape == .circle {
                Button {
                    viewModel.toggleScrewifySelection()
                } label: {
                    Label(
                        hole.isThreaded ? "Threaded ✓" : "Screwify Hole",
                        systemImage: "cylinder.split.1x2"
                    )
                    .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(hole.isThreaded ? .teal : .accentColor)
                .controlSize(.regular)
                .help("Carve matching 3D-printable internal screw threads inside this hole")

                if hole.isThreaded {
                    HStack(spacing: 3) {
                        ForEach(ThreadPitchPreset.allCases) { preset in
                            let active = abs(hole.threadPitch - preset.rawValue) < 0.05
                            Button(String(format: "%.1f", preset.rawValue)) {
                                viewModel.updateHole(holeID: hole.id) { $0.threadPitch = preset.rawValue }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(active ? Color.teal.opacity(0.24) : Color.primary.opacity(0.06), in: Capsule())
                            .foregroundStyle(active ? Color.teal : Color.primary)
                        }
                    }
                    .help("Internal thread pitch (mm)")
                }
            }

            // Multi-Object Hole Link indicator or 1-click "Through All" extension
            let linkedCount = viewModel.linkedHoleCount(for: hole.id)
            if linkedCount >= 2 {
                Label("Across \(linkedCount) objects", systemImage: "link")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.16), in: Capsule())
                    .foregroundStyle(Color.accentColor)
                    .help("Diameter, position, and Screwify threads stay synced across all \(linkedCount) objects")
            } else if viewModel.document.parts.count >= 2 {
                Button {
                    viewModel.extendHoleThroughAllObjects(holeID: hole.id)
                } label: {
                    Label("Through All", systemImage: "square.stack.3d.down.right")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .help("Extend this hole (with continuous Screwify threads) through all aligned objects")
            }

            // Real Metal Screw Presets (M2-M12) right on the selected hole!
            Button {
                showSelectedHoleScrewPopover.toggle()
            } label: {
                Label("Metal Screw", systemImage: "wrench.and.screwdriver")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .popover(isPresented: $showSelectedHoleScrewPopover, arrowEdge: .top) {
                MetricScrewPresetPickerView { size, style, withCB in
                    viewModel.updateHole(holeID: hole.id) { h in
                        h.applyMetricScrewPreset(size: size, style: style, withCounterbore: withCB)
                    }
                    showSelectedHoleScrewPopover = false
                    viewModel.showToast("Applied \(size.displayName) \(style.displayName)")
                }
            }
            .help("Apply real ISO M2–M12 metal screw size (Clearance, Self-Tapping, Heat-Set Insert, or Printed Thread)")

            // 1-click Fit existing object into this hole
            Button {
                viewModel.enterFitHoleMode(preselectedHoleID: hole.id)
            } label: {
                Label("Fit Object", systemImage: "arrow.down.to.line.circle")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .disabled(viewModel.document.parts.count < 2)
            .help(viewModel.document.parts.count < 2 ? "Add another object to fit into this hole" : "Pick another shape to automatically fit (and match threads) into this hole")

            // Build a matching bolt / peg (+ optional locking nut) with custom head & shaft length!
            Button {
                showBoltBuilderPopover.toggle()
            } label: {
                Label(
                    hole.shape == .circle
                        ? (hole.isThreaded ? "Make Bolt" : "Make Bolt / Peg")
                        : "Make Peg",
                    systemImage: "plus.circle"
                )
                .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .popover(isPresented: $showBoltBuilderPopover, arrowEdge: .top) {
                if let defaults = viewModel.defaultBoltOptions(for: hole.id) {
                    BoltBuilderPopoverView(
                        holeName: hole.name,
                        isThreaded: hole.shape == .circle && hole.isThreaded,
                        allowNut: hole.shape == .circle,
                        initialOptions: defaults.options
                    ) { chosenOptions, stretchHint in
                        showBoltBuilderPopover = false
                        viewModel.createMatchingPartForHole(
                            holeID: hole.id,
                            options: chosenOptions,
                            stretchHint: stretchHint
                        )
                    }
                }
            }
            .help("Choose head style, optional locking nut & shaft length (enter mm or stretch live with ⌃ Control)")

            Button(role: .destructive) {
                viewModel.deleteHole(holeID: hole.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .help("Delete Hole")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule().strokeBorder((hole.isThreaded ? Color.teal : Color.orange).opacity(0.40), lineWidth: 1.1)
        )
        .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
    }

    private var multiSelectionBar: some View {
        HStack(spacing: 10) {
            Label("\(viewModel.selectedPartIDs.count) shapes selected", systemImage: "square.on.square")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            Divider().frame(height: 18)

            Button {
                viewModel.enterStickMode()
            } label: {
                Label("Stick Sides & Merge", systemImage: "arrow.right.and.line.vertical.and.arrow.left")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .controlSize(.regular)
            .help("Pick one side on each shape to snap them flush together and merge")

            if viewModel.selectedPartIDs.count == 2 {
                Button {
                    viewModel.enterHingeMode()
                } label: {
                    Label("Hinge", systemImage: "rectangle.split.2x1")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                .controlSize(.regular)

                Button {
                    viewModel.enterSlideMode()
                } label: {
                    Label("Slide", systemImage: "puzzlepiece.extension")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .controlSize(.regular)
                .help("Connect these two objects with an interlocking Dovetail or T-Slot slide")
            }

            Menu {
                Section("Align X (Left / Right)") {
                    Button { viewModel.alignSelected(axis: .x, mode: .min) } label: {
                        Label("Align Left", systemImage: "align.horizontal.left")
                    }
                    Button { viewModel.alignSelected(axis: .x, mode: .center) } label: {
                        Label("Center X", systemImage: "align.horizontal.center")
                    }
                    Button { viewModel.alignSelected(axis: .x, mode: .max) } label: {
                        Label("Align Right", systemImage: "align.horizontal.right")
                    }
                }
                Section("Align Y (Front / Back)") {
                    Button { viewModel.alignSelected(axis: .y, mode: .min) } label: {
                        Label("Align Front", systemImage: "align.vertical.bottom")
                    }
                    Button { viewModel.alignSelected(axis: .y, mode: .center) } label: {
                        Label("Center Y", systemImage: "align.vertical.center")
                    }
                    Button { viewModel.alignSelected(axis: .y, mode: .max) } label: {
                        Label("Align Back", systemImage: "align.vertical.top")
                    }
                }
                Section("Align Z (Height)") {
                    Button { viewModel.alignSelected(axis: .z, mode: .min) } label: {
                        Label("Align Bottom", systemImage: "align.vertical.bottom")
                    }
                    Button { viewModel.alignSelected(axis: .z, mode: .center) } label: {
                        Label("Center Z", systemImage: "align.vertical.center")
                    }
                    Button { viewModel.alignSelected(axis: .z, mode: .max) } label: {
                        Label("Align Top", systemImage: "align.vertical.top")
                    }
                }
                if viewModel.selectedPartIDs.count >= 3 {
                    Section("Distribute Evenly") {
                        Button("Even Spacing X") { viewModel.distributeSelected(axis: .x) }
                        Button("Even Spacing Y") { viewModel.distributeSelected(axis: .y) }
                        Button("Even Spacing Z") { viewModel.distributeSelected(axis: .z) }
                    }
                }
            } label: {
                Label("Align", systemImage: "align.horizontal.center")
                    .font(.system(size: 12, weight: .medium))
            }
            .menuStyle(.borderedButton)
            .fixedSize()
            .help("Align or evenly distribute selected objects on X, Y, or Z")

            Button {
                viewModel.mergeSelectedInPlace()
            } label: {
                Label("Merge Here", systemImage: "square.on.square.intersection.dashed")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)

            Button {
                viewModel.subtractSelected()
            } label: {
                Label("Subtract", systemImage: "square.on.square.squareshape.controlhandles")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .help("Carves the second shape out of the first selected shape")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule().strokeBorder(Color.accentColor.opacity(0.32), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
    }

    // MARK: - 3D Text Tool Floating Bar

    private var textToolBar: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "textformat")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.cyan)
                    TextField("Type text…", text: $viewModel.textDraft.text)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 118)
                        .onSubmit {
                            NSApp.keyWindow?.makeFirstResponder(nil)
                        }
                }

                // Emboss / Engrave / Cut-Through mode selector
                HStack(spacing: 2) {
                    ForEach(TextStampMode.allCases) { mode in
                        let active = viewModel.textDraft.mode == mode
                        let shortTitle = mode == .cutThrough ? "Cut" : mode.displayName
                        Button(shortTitle) {
                            viewModel.textDraft.mode = mode
                            viewModel.refreshTextHoverIfActive()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(
                            active ? (mode == .emboss ? Color.cyan : Color.orange).opacity(0.22) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .foregroundStyle(active ? (mode == .emboss ? Color.cyan : Color.orange) : Color.primary)
                    }
                }
                .padding(2.5)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Divider().frame(height: 16)

                // Size (cap height mm)
                HStack(spacing: 3) {
                    Text("Size")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("mm", value: $viewModel.textDraft.sizeMM, format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 44)
                        .monospacedDigit()
                }

                if viewModel.textDraft.mode != .cutThrough {
                    HStack(spacing: 3) {
                        Text(viewModel.textDraft.mode == .emboss ? "H" : "D")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        TextField("mm", value: $viewModel.textDraft.depthMM, format: .number.precision(.fractionLength(0...1)))
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 40)
                            .monospacedDigit()
                    }
                }

                Button("Done") {
                    viewModel.exitToSelectMode()
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                FontPickerButton(
                    fontStyle: viewModel.textDraft.fontStyle,
                    customFontName: viewModel.textDraft.customFontName,
                    sampleText: viewModel.textDraft.text,
                    compact: true
                ) { style, custom in
                    viewModel.textDraft.fontStyle = style
                    viewModel.textDraft.customFontName = custom
                    viewModel.refreshTextHoverIfActive()
                }

                ForEach(TextFontStyle.allCases) { style in
                    let active = (viewModel.textDraft.customFontName == nil && viewModel.textDraft.fontStyle == style)
                    Button(style.displayName) {
                        viewModel.textDraft.fontStyle = style
                        viewModel.textDraft.customFontName = nil
                        viewModel.refreshTextHoverIfActive()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(active ? Color.cyan.opacity(0.22) : Color.primary.opacity(0.06), in: Capsule())
                    .foregroundStyle(active ? Color.cyan : Color.primary)
                }

                Divider().frame(height: 12)

                Button {
                    viewModel.rotateTextDraft(by: 90.0)
                } label: {
                    Label("\(Int(viewModel.textDraft.rotationDeg))°", systemImage: "rotate.right")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Rotate text 90° (or press R for 15° steps)")

                Button {
                    viewModel.spawnStandaloneText()
                } label: {
                    Label("+ On Bed", systemImage: "plus.square")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Spawn this text as its own 3D-printable plaque flat on Z = 0")

                Divider().frame(height: 12)

                Text("Click face to stamp · R rotate")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.cyan.opacity(0.36), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
        .onChange(of: viewModel.textDraft) { _, _ in
            viewModel.refreshTextHoverIfActive()
        }
    }

    // MARK: - Honeycomb Plastic-Saver Floating Bar

    private var honeycombToolBar: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "circle.hexagongrid.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text("Cell")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("mm", value: $viewModel.honeycombDraft.cellSizeMM, format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 44)
                        .monospacedDigit()
                }

                HStack(spacing: 3) {
                    Text("Wall")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("mm", value: $viewModel.honeycombDraft.wallThicknessMM, format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 42)
                        .monospacedDigit()
                }

                HStack(spacing: 3) {
                    Text("Border")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("mm", value: $viewModel.honeycombDraft.outerBorderMM, format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 42)
                        .monospacedDigit()
                }

                Divider().frame(height: 16)

                Toggle("Through", isOn: $viewModel.honeycombDraft.isThrough)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11, weight: .medium))

                if !viewModel.honeycombDraft.isThrough {
                    HStack(spacing: 3) {
                        Text("D")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        TextField("mm", value: $viewModel.honeycombDraft.depthMM, format: .number.precision(.fractionLength(0...1)))
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 40)
                            .monospacedDigit()
                    }
                }

                Button("Done") {
                    viewModel.exitToSelectMode()
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                honeycombPresetChip(title: "Light", cell: 10.0, wall: 1.5, border: 3.0)
                honeycombPresetChip(title: "Balanced", cell: 8.0, wall: 1.8, border: 3.5)
                honeycombPresetChip(title: "Strong", cell: 6.0, wall: 2.2, border: 4.5)

                Divider().frame(height: 12)

                Button {
                    viewModel.toggleHoneycombOrientation()
                } label: {
                    Label(abs(viewModel.honeycombDraft.rotationDeg) < 1.0 ? "0° Flat" : "30° Pointy", systemImage: "hexagon")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Flip hexagon orientation 0° ↔ 30° (press R)")

                Button {
                    viewModel.spawnHoneycombPlate()
                } label: {
                    Label("+ Plate", systemImage: "plus.square")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Spawn a ready-to-print Honeycomb Plate on the bed")

                Divider().frame(height: 12)

                Text("Click face · Keeps border & holes solid")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.40), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
        .onChange(of: viewModel.honeycombDraft) { _, _ in
            viewModel.refreshHoneycombHoverIfActive()
        }
    }

    private func honeycombPresetChip(title: String, cell: Double, wall: Double, border: Double) -> some View {
        let active = abs(viewModel.honeycombDraft.cellSizeMM - cell) < 0.1
            && abs(viewModel.honeycombDraft.wallThicknessMM - wall) < 0.1
        return Button(title) {
            viewModel.honeycombDraft.cellSizeMM = cell
            viewModel.honeycombDraft.wallThicknessMM = wall
            viewModel.honeycombDraft.outerBorderMM = border
            viewModel.refreshHoneycombHoverIfActive()
        }
        .buttonStyle(.plain)
        .font(.system(size: 10.5, weight: .semibold))
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(active ? Color.orange.opacity(0.24) : Color.primary.opacity(0.06), in: Capsule())
        .foregroundStyle(active ? Color.orange : Color.primary)
    }

    // MARK: - Morpho Organic Shape & 3D Clay Sculpt Brush Floating Bar

    private var morphoToolBar: some View {
        let strokeCount = viewModel.activeInspectedNode?.morpho?.sculptStrokes.count ?? 0
        let hasMorpho = (viewModel.activeInspectedNode?.morpho?.isIdentity == false)
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.purple)
                    Text("Morpho")
                        .font(.system(size: 11.5, weight: .bold))
                }

                Divider().frame(height: 16)

                HStack(spacing: 3) {
                    ForEach(MorphoBrushMode.allCases) { mode in
                        let active = viewModel.morphoBrushMode == mode
                        let col: Color = mode == .pushOut ? .purple : .cyan
                        Button {
                            viewModel.morphoBrushMode = mode
                        } label: {
                            Label(mode.displayName, systemImage: mode.symbolName)
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(active ? col : Color.primary.opacity(0.06), in: Capsule())
                                .foregroundStyle(active ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().frame(height: 16)

                HStack(spacing: 3) {
                    Text("Radius")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    ForEach([8.0, 14.0, 22.0], id: \.self) { r in
                        let active = abs(viewModel.morphoBrushRadiusMM - r) < 1.0
                        Button("\(Int(r))") {
                            viewModel.morphoBrushRadiusMM = r
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(active ? Color.purple.opacity(0.24) : Color.primary.opacity(0.06), in: Capsule())
                        .foregroundStyle(active ? Color.purple : Color.primary)
                    }
                }

                HStack(spacing: 3) {
                    Text("Depth")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    ForEach([2.0, 3.5, 6.0], id: \.self) { s in
                        let active = abs(viewModel.morphoBrushStrengthMM - s) < 0.4
                        Button(String(format: "%.1f", s)) {
                            viewModel.morphoBrushStrengthMM = s
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(active ? Color.purple.opacity(0.24) : Color.primary.opacity(0.06), in: Capsule())
                        .foregroundStyle(active ? Color.purple : Color.primary)
                    }
                }

                Divider().frame(height: 16)

                Menu {
                    ForEach(MorphoPreset.allCases) { preset in
                        Button(preset.displayName) {
                            viewModel.applyMorphoPresetToSelected(preset)
                        }
                    }
                } label: {
                    Label("Presets", systemImage: "wand.and.rays")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)

                if strokeCount > 0 {
                    Button {
                        viewModel.undoLastMorphoStroke()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Undo last sculpt stroke (\(strokeCount) total)")
                }

                if hasMorpho {
                    Button("Reset") {
                        viewModel.resetSelectedMorpho()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button("Done") {
                    viewModel.exitToSelectMode()
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                Text("Click or drag any surface to sculpt clay · Hold ⌥ to invert Push ↔ Pull · [ / ] Brush size · X Flip · Edit Twist / Taper / Bulge / Bend in Inspector")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.purple.opacity(0.42), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    // MARK: - v1.4.0 Assemblo Smart Magnetic Assembly Floating Bar (Compact 2-Row Layout)

    private var assembloToolBar: some View {
        let rep = viewModel.assembloCollisionReport
        let hasCollision = rep.hasCollisions
        let accent: Color = hasCollision ? .red : .teal

        return VStack(spacing: 6) {
            // Row 1: Compact Primary Actions (always fits cleanly even on narrow viewports!)
            HStack(spacing: 7) {
                HStack(spacing: 4) {
                    Image(systemName: "link.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("Assemblo")
                        .font(.system(size: 11.5, weight: .bold))
                }

                Divider().frame(height: 15)

                // Compact Sub-Mode Switch: Snap vs Pin/Magnet
                HStack(spacing: 3) {
                    ForEach(AssembloSubMode.allCases) { mode in
                        let active = viewModel.assembloSubMode == mode
                        Button {
                            viewModel.setAssembloSubMode(mode)
                        } label: {
                            Label(mode == .smartMate ? "Snap" : "Pin / Mag", systemImage: mode.iconName)
                                .font(.system(size: 10.5, weight: active ? .bold : .medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(active ? Color.teal.opacity(0.22) : Color.clear, in: Capsule())
                                .overlay(Capsule().strokeBorder(active ? Color.teal.opacity(0.6) : Color.primary.opacity(0.12), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().frame(height: 15)

                // 1-Click Magic Auto-Assemble
                Button {
                    viewModel.applyMagicAssembleAll()
                } label: {
                    let count = viewModel.assembloMagicSuggestions.count
                    Label(count > 0 ? "Magic (\(count))" : "Magic", systemImage: "wand.and.stars")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(viewModel.assembloMagicSuggestions.isEmpty ? .gray.opacity(0.55) : .teal)
                .controlSize(.small)
                .help("Automatically snap compatible gears, racks, shafts & holes together in 1 click!")

                // Exact Check Fit / Auto-Clear Collision Button
                if hasCollision {
                    Button {
                        viewModel.runAssembloAutoClear()
                    } label: {
                        Label(String(format: "Auto-Clear (%.1f)", rep.totalCollisionVolumeMM3), systemImage: "sparkles")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
                    .help("Automatically back overlapping parts apart to 0.00 mm³ clearance!")
                } else {
                    Button {
                        viewModel.runAssembloCheckFit()
                    } label: {
                        Label("Fit", systemImage: "checkmark.shield")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Verify 0.00 mm³ exact 3D clearance across all assembled parts")
                }

                // 1-Click Assembled ↔ Print Bed Toggle
                Button {
                    viewModel.toggleAssembledPrintLayout()
                } label: {
                    Label(
                        viewModel.isPrintLayoutActive ? "Assembled" : "Print Bed",
                        systemImage: viewModel.isPrintLayoutActive ? "cube.fill" : "square.grid.2x2"
                    )
                    .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .tint(viewModel.isPrintLayoutActive ? .orange : nil)
                .controlSize(.small)
                .help(viewModel.isPrintLayoutActive
                      ? "Snap every part right back into its saved 3D assembled pose!"
                      : "Save current assembled pose and lay every part flat on Z = 0 for 3D printing!")

                Button {
                    viewModel.enterTestModelo()
                } label: {
                    Label("Test", systemImage: "play.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .tint(.green)
                .controlSize(.small)
                .help("Test your assembled mechanism in Test-Modelo (V)")

                Button("Done") {
                    viewModel.exitToSelectMode()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            // Row 2: Contextual Options + Live Snap Guidance
            HStack(spacing: 8) {
                if viewModel.assembloSubMode == .smartMate {
                    HStack(spacing: 3) {
                        Text("Gap")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach([0.0, 0.2, 0.3], id: \.self) { g in
                            let selected = abs(viewModel.assembloClearanceMM - g) < 0.03
                            Button(String(format: "%.1f", g)) {
                                viewModel.setAssembloClearance(g)
                            }
                            .font(.system(size: 10, weight: selected ? .bold : .medium, design: .rounded))
                            .monospacedDigit()
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(selected ? Color.teal.opacity(0.24) : Color.clear, in: Capsule())
                            .overlay(Capsule().strokeBorder(selected ? Color.teal.opacity(0.6) : Color.primary.opacity(0.12), lineWidth: 1))
                            .buttonStyle(.plain)
                        }
                    }

                    if viewModel.assembloPickedAnchor != nil {
                        Button {
                            viewModel.spinAssembloMate(by: 90.0)
                        } label: {
                            Label("90°", systemImage: "rotate.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help("Rotate snapped part 90° around mate axis (R)")

                        Button {
                            viewModel.flipAssembloMate()
                        } label: {
                            Label("Flip", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(viewModel.assembloFlipped ? .teal : nil)
                        .help("Flip mate orientation (F)")
                    }

                    Divider().frame(height: 12)

                    if let snap = viewModel.assembloSnapPreview {
                        Image(systemName: "magnet")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.teal)
                        Text("\(snap.summary) · \(snap.detail)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                    } else if let picked = viewModel.assembloPickedAnchor {
                        Text("Moving: \(picked.partName) (\(picked.label)) — click Target Part to snap!")
                            .font(.system(size: 10.5, weight: .medium))
                            .lineLimit(1)
                    } else if let hov = viewModel.assembloHoveredAnchor {
                        Text("Pick \(hov.partName) → \(hov.label) (Step 1 of 2)")
                            .font(.system(size: 10.5, weight: .medium))
                            .lineLimit(1)
                    } else {
                        Text("Click Moving Part → Click Target Part to snap magnetically")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack(spacing: 3) {
                        ForEach(AssembloConnectorKind.allCases) { kind in
                            let active = viewModel.assembloConnectorSpec.kind == kind
                            Button(kind.displayName) {
                                viewModel.setAssembloConnectorKind(kind)
                            }
                            .font(.system(size: 10, weight: active ? .bold : .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(active ? Color.teal.opacity(0.24) : Color.clear, in: Capsule())
                            .overlay(Capsule().strokeBorder(active ? Color.teal.opacity(0.6) : Color.primary.opacity(0.12), lineWidth: 1))
                            .buttonStyle(.plain)
                            .help(kind.shortDescription)
                        }
                    }

                    HStack(spacing: 2) {
                        ForEach([3.0, 4.0, 6.0, 8.0], id: \.self) { d in
                            let sel = abs(viewModel.assembloConnectorSpec.diameterMM - d) < 0.25
                            Button("Ø\(Int(d))") {
                                viewModel.assembloConnectorSpec.diameterMM = d
                                viewModel.assembloConnectorPreview = nil
                            }
                            .font(.system(size: 10, weight: sel ? .bold : .medium, design: .rounded))
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 2)
                            .background(sel ? Color.teal.opacity(0.22) : Color.clear, in: Capsule())
                            .buttonStyle(.plain)
                        }
                    }

                    Divider().frame(height: 12)

                    if let conn = viewModel.assembloConnectorPreview {
                        Text("\(conn.detail) — Click!")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.teal)
                            .lineLimit(1)
                    } else {
                        Text("Hover any touching seam between 2 parts & click")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(accent.opacity(0.45), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    // MARK: - Test-Modelo Assembly Motion, Exploded View & Collision Floating Bar

    private var testModeloToolBar: some View {
        let rep = viewModel.testCollisionReport
        let hasCollision = rep.hasCollisions
        let accent: Color = hasCollision ? .red : .green

        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("Test-Modelo")
                        .font(.system(size: 11.5, weight: .bold))
                }

                Divider().frame(height: 16)

                Button {
                    viewModel.toggleTestPlayPause()
                } label: {
                    Label(viewModel.testIsPlaying ? "Pause" : "Play", systemImage: viewModel.testIsPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(viewModel.testIsPlaying ? .orange : .green)
                .controlSize(.small)
                .help("Play or Pause assembly motion (Space)")

                Button {
                    viewModel.resetTestPose()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Reload / Reset assembly back to 0%")

                Slider(
                    value: Binding(
                        get: { viewModel.testPhase },
                        set: { viewModel.setTestPhase($0) }
                    ),
                    in: 0.0...1.0
                )
                .frame(width: 148)
                .controlSize(.small)
                .tint(accent)

                Text(String(format: "%.0f%%", viewModel.testPhase * 100.0))
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .frame(width: 34, alignment: .trailing)

                Button {
                    viewModel.testBounceMode.toggle()
                } label: {
                    Image(systemName: viewModel.testBounceMode ? "arrow.left.and.right" : "repeat")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(viewModel.testBounceMode ? "Mode: Ping-Pong Bounce (click for continuous Loop)" : "Mode: Continuous Loop (click for Ping-Pong Bounce)")

                HStack(spacing: 2) {
                    ForEach([0.5, 1.0, 2.0], id: \.self) { spd in
                        let active = abs(viewModel.testSpeed - spd) < 0.05
                        Button(spd == 0.5 ? "½×" : "\(Int(spd))×") {
                            viewModel.testSpeed = spd
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2.5)
                        .background(active ? Color.green.opacity(0.22) : Color.primary.opacity(0.06), in: Capsule())
                        .foregroundStyle(active ? Color.green : Color.primary)
                    }
                }

                Divider().frame(height: 16)

                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { viewModel.testExplodeFactor },
                            set: { viewModel.setTestExplode($0) }
                        ),
                        in: 0.0...1.0
                    )
                    .frame(width: 68)
                    .controlSize(.small)
                    .help("Exploded Assembly View (pull parts apart to inspect fits)")
                }

                Divider().frame(height: 16)

                Button {
                    viewModel.runTestCollisionCheckAtCurrentFrame()
                } label: {
                    Label("Check Fit", systemImage: "checkmark.shield")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Check exact 3D Manifold interference at the current pose")

                Button {
                    viewModel.runTestFullMotionSweep()
                } label: {
                    Label("Sweep", systemImage: "waveform.path.ecg")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Sweep across the full motion cycle (7 poses) to verify zero collisions")

                Button("Done") {
                    viewModel.exitToSelectMode()
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentColor)
                .controlSize(.small)
                .help("Exit Test-Modelo and snap all parts cleanly back to Z = 0 (Esc)")
            }

            HStack(spacing: 10) {
                if hasCollision {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.red)
                        Text(String(format: "Collision: %.2f mm³ (%@)",
                                    rep.totalCollisionVolumeMM3,
                                    rep.collisions.prefix(2).map { "\($0.partAName) ↔ \($0.partBName)" }.joined(separator: ", ")))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.red)
                    }
                } else if let sweep = viewModel.testLastSweepReport, sweep.isCleanAcrossFullMotion {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.green)
                        Text("100% Collision-Free Across Full Motion (\(sweep.samplesTested) poses verified ✓)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.green)
                        Text("0.0 mm³ — Clean Clearance ✓")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                }

                Divider().frame(height: 11)

                if let activeReadout = viewModel.testActiveDragReadout {
                    Text(activeReadout)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.purple)
                        .lineLimit(1)
                } else if let hoverHint = viewModel.testHoveredHandleHint {
                    Text(hoverHint)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else {
                    Text("Grab & drag Pull-Tab, Gears, Hinges, or Slides in 3D · Yank fast to launch! · Space Auto-Play")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(accent.opacity(0.45), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }

    // MARK: - Sweet Teeth Floating Bar (Zip-Tie Ratchet, Gear Rack, Grip & Square Teeth)

    private var sweetTeethToolBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "comb.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.pink)
                    Text("Sweet Teeth")
                        .font(.system(size: 11.5, weight: .bold))
                }

                Divider().frame(height: 16)

                // Profile Selector Pills
                HStack(spacing: 3) {
                    ForEach(SweetTeethProfile.allCases) { prof in
                        let active = viewModel.sweetTeethDraft.profile == prof
                        Button(prof.displayName) {
                            viewModel.selectSweetTeethProfile(prof)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3.5)
                        .background(active ? Color.pink : Color.primary.opacity(0.06), in: Capsule())
                        .foregroundStyle(active ? Color.white : Color.primary)
                        .help(prof.subtitle)
                    }
                }

                Divider().frame(height: 16)

                // Raised vs Cut-In
                HStack(spacing: 3) {
                    ForEach(SweetTeethMode.allCases) { mode in
                        let active = viewModel.sweetTeethDraft.mode == mode
                        let col: Color = mode == .raised ? .pink : .orange
                        Button(mode.displayName) {
                            viewModel.sweetTeethDraft.mode = mode
                            viewModel.refreshSweetTeethHoverIfActive()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(active ? col.opacity(0.24) : Color.primary.opacity(0.06), in: Capsule())
                        .foregroundStyle(active ? col : Color.primary)
                    }
                }

                Divider().frame(height: 16)

                HStack(spacing: 3) {
                    Text("Pitch")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("mm", value: $viewModel.sweetTeethDraft.pitchMM, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 44)
                        .monospacedDigit()
                }

                HStack(spacing: 3) {
                    Text("H")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("mm", value: $viewModel.sweetTeethDraft.toothHeightMM, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 42)
                        .monospacedDigit()
                }

                Toggle("Fit Face", isOn: $viewModel.sweetTeethAutoFitFace)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 10.5, weight: .medium))

                if !viewModel.sweetTeethAutoFitFace {
                    HStack(spacing: 3) {
                        Text("L")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        TextField("mm", value: $viewModel.sweetTeethDraft.lengthMM, format: .number.precision(.fractionLength(0...1)))
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 44)
                            .monospacedDigit()
                        Text("W")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        TextField("mm", value: $viewModel.sweetTeethDraft.stripWidthMM, format: .number.precision(.fractionLength(0...1)))
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 40)
                            .monospacedDigit()
                    }
                }

                Button("Done") {
                    viewModel.exitToSelectMode()
                }
                .buttonStyle(.borderedProminent)
                .tint(.pink)
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                Button {
                    viewModel.rotateSweetTeethDraft(by: 90.0)
                } label: {
                    Label("\(Int(viewModel.sweetTeethDraft.rotationDeg))°", systemImage: "rotate.right")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Rotate tooth strip 90° (press R)")

                if viewModel.sweetTeethDraft.profile == .ratchet {
                    Button {
                        viewModel.flipSweetTeethDraftDirection()
                    } label: {
                        Label(viewModel.sweetTeethDraft.flipDirection ? "Lock ←" : "Lock →", systemImage: "arrow.left.arrow.right")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help("Flip one-way Zip-Tie ratchet lock direction (press X)")
                }

                Divider().frame(height: 12)

                Button {
                    _ = viewModel.spawnZipTie()
                } label: {
                    Label("+ Zip-Tie", systemImage: "plus.square")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Spawn a ready-to-print Zip-Tie Strap with Ratchet Sweet Teeth & Locking Head")

                Button {
                    _ = viewModel.spawnGearRack()
                } label: {
                    Label("+ Gear Rack", systemImage: "plus.square")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Spawn a Linear Gear Rack M2.0 that meshes with ezy3D Involute Gears")

                Divider().frame(height: 12)

                Text("Hover any face & click · R rotate · X flip · ⇧ multi-stamp")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.pink.opacity(0.42), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
        .onChange(of: viewModel.sweetTeethDraft) { _, _ in
            viewModel.refreshSweetTeethHoverIfActive()
        }
        .onChange(of: viewModel.sweetTeethAutoFitFace) { _, _ in
            viewModel.refreshSweetTeethHoverIfActive()
        }
    }
}
