import Ezy3DCore
import SwiftUI

struct PartsTreeSidebar: View {
    @ObservedObject var viewModel: StudioViewModel

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Parts & Holes")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    ForEach(ShapeKind.allCases) { kind in
                        Button {
                            viewModel.spawnShape(kind)
                        } label: {
                            Label(kind.displayName, systemImage: kind.symbolName)
                        }
                    }
                    Divider()
                    Button {
                        viewModel.spawnGear()
                    } label: {
                        Label("Involute Gear", systemImage: "gearshape.2")
                    }
                    Button {
                        _ = viewModel.spawnZipTie()
                    } label: {
                        Label("Zip-Tie Strap (Sweet Teeth)", systemImage: "comb.fill")
                    }
                    Button {
                        _ = viewModel.spawnGearRack()
                    } label: {
                        Label("Linear Gear Rack", systemImage: "comb")
                    }
                    Button {
                        viewModel.importSTL()
                    } label: {
                        Label("Import .STL Mesh…", systemImage: "tray.and.arrow.down")
                    }
                    Button {
                        viewModel.importSVG()
                    } label: {
                        Label("Import .SVG Outline…", systemImage: "scribble.variable")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 22)
                .help("Add Shape")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            if viewModel.document.parts.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 26))
                        .foregroundStyle(.tertiary)
                    Text("No shapes on bed")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Button("Choose Starter Shape") {
                        viewModel.showStarterPrompt = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(viewModel.document.parts) { part in
                            PartTreeNodeRow(
                                node: part,
                                depth: 0,
                                isTopLevel: true,
                                roleTag: nil,
                                viewModel: viewModel
                            )
                        }
                    }
                    .padding(8)
                }
            }

            Divider()

            // Helpful tip at bottom of Parts Tree
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Text("⇧ Click parts to Merge or Subtract")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 224)
        .background(.ultraThinMaterial)
    }
}

private struct PartTreeNodeRow: View {
    let node: PartNode
    let depth: Int
    let isTopLevel: Bool
    let roleTag: String?
    @ObservedObject var viewModel: StudioViewModel
    @State private var isExpanded: Bool = true

    private var isSelected: Bool {
        if isTopLevel {
            return viewModel.selectedPartIDs.contains(node.id)
                && viewModel.selectedSubNodeID == nil
                && viewModel.selectedHoleID == nil
        } else {
            return viewModel.selectedSubNodeID == node.id
        }
    }

    private var hasChildrenOrHoles: Bool {
        if !node.holes.isEmpty { return true }
        if case .boolean(_, let children) = node.content, !children.isEmpty { return true }
        return false
    }

    private var iconName: String {
        switch node.content {
        case .primitive(let spec):
            return spec.kind.symbolName
        case .boolean(let op, _):
            switch op {
            case .union:     return "square.on.square.intersection.dashed"
            case .subtract:  return "square.on.square.squareshape.controlhandles"
            case .intersect: return "square.on.square.dashed"
            }
        case .importedMesh:
            return "cube.fill"
        case .slice:
            return "scissors"
        case .mirror:
            return "arrow.left.and.right.righttriangle.left.righttriangle.right"
        case .text3D:
            return "textformat"
        case .svg3D:
            return "scribble.variable"
        case .gear:
            return "gearshape.2"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                if hasChildrenOrHoles {
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 14, height: 14)
                    }
                    .buttonStyle(.plain)
                } else {
                    Spacer().frame(width: 14)
                }

                // Color swatch / role indicator
                if roleTag == "Cut" {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.red.opacity(0.85))
                } else {
                    Circle()
                        .fill(Color(
                            red: Double(node.color.rgba.x),
                            green: Double(node.color.rgba.y),
                            blue: Double(node.color.rgba.z)
                        ))
                        .frame(width: 9, height: 9)
                }

                Image(systemName: iconName)
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? Color.white : Color.secondary)

                Text(node.name)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                if !node.sweetTeeth.isEmpty {
                    Image(systemName: "comb.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.pink)
                        .help("\(node.sweetTeeth.count) Sweet Teeth strip(s)")
                }

                if let mo = node.morpho, !mo.isIdentity {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 9.5))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.purple)
                        .help("Morpho: \(mo.summaryLabel)")
                }

                if node.shell != nil {
                    Image(systemName: "square.inset.filled")
                        .font(.system(size: 9.5))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.purple)
                        .help("Hollowed / Shelled enclosure")
                }

                if node.bevel != nil {
                    Image(systemName: "octagon")
                        .font(.system(size: 9.5))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.blue)
                        .help("45° Edge Chamfer")
                }

                if node.thread != nil {
                    Image(systemName: "cylinder.split.1x2.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.teal)
                        .help("Screwified (threaded)")
                }

                if !node.hinges.isEmpty {
                    Image(systemName: "rectangle.split.2x1.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.indigo)
                        .help("\(node.hinges.count) hinge attachment(s)")
                }

                if !node.slides.isEmpty {
                    Image(systemName: "puzzlepiece.extension.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.mint)
                        .help("\(node.slides.count) interlocking slide(s)")
                }

                if !node.holes.isEmpty {
                    Text("\(node.holes.count)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            isSelected ? Color.white.opacity(0.25) : Color.orange.opacity(0.18),
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? Color.white : Color.orange)
                        .help("\(node.holes.count) editable hole(s)")
                }
            }
            .padding(.leading, CGFloat(depth) * 14)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.clear)
            )
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .contentShape(Rectangle())
            .onTapGesture {
                if viewModel.toolMode == .fitHole && isTopLevel && viewModel.fitTargetHoleID != nil {
                    viewModel.commitFitObjectToHole(partID: node.id)
                    return
                }
                let shiftDown = NSEvent.modifierFlags.contains(.shift)
                if isTopLevel {
                    if shiftDown {
                        viewModel.toggleSelection(partID: node.id)
                    } else {
                        viewModel.selectOnly(partID: node.id)
                    }
                } else {
                    viewModel.selectSubNode(nodeID: node.id)
                }
            }

            if isExpanded {
                // Editable holes directly attached to this node
                ForEach(node.holes) { hole in
                    HoleTreeRow(hole: hole, depth: depth + 1, viewModel: viewModel)
                }

                // Children inside Merged (Union) or Subtracted (Cut) nodes
                if case .boolean(let op, let children) = node.content {
                    ForEach(Array(children.enumerated()), id: \.element.id) { idx, child in
                        PartTreeNodeRow(
                            node: child,
                            depth: depth + 1,
                            isTopLevel: false,
                            roleTag: (op == .subtract && idx > 0) ? "Cut" : nil,
                            viewModel: viewModel
                        )
                    }
                }
            }
        }
    }
}

private struct HoleTreeRow: View {
    let hole: HoleSpec
    let depth: Int
    @ObservedObject var viewModel: StudioViewModel
    @State private var isHovered = false

    private var isSelected: Bool {
        viewModel.selectedHoleID == hole.id
    }

    var body: some View {
        HStack(spacing: 6) {
            Spacer().frame(width: 14)
            let isThreaded = (hole.shape == .circle && hole.isThreaded)
            Image(systemName: isThreaded ? "cylinder.split.1x2.fill" : hole.shape.symbolName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isSelected ? Color.white : (isThreaded ? Color.teal : Color.orange))

            VStack(alignment: .leading, spacing: 0) {
                Text(hole.name)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Text("\(hole.measurementLabel) · \(hole.depthLabel)")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
            }

            Spacer()

            if isHovered || isSelected {
                Button {
                    viewModel.deleteHole(holeID: hole.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                }
                .buttonStyle(.plain)
                .help("Delete Hole")
            }
        }
        .padding(.leading, CGFloat(depth) * 14)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Color.orange : (isHovered ? Color.orange.opacity(0.10) : Color.clear))
        )
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            if viewModel.toolMode == .fitHole {
                viewModel.pickFitTargetHole(holeID: hole.id)
            } else {
                viewModel.selectHole(holeID: hole.id)
            }
        }
    }
}
