import Ezy3DCore
import SwiftUI
import UniformTypeIdentifiers

struct StarterShapeSheet: View {
    @ObservedObject var viewModel: StudioViewModel
    @State private var hoveredKind: ShapeKind? = nil

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .transition(.opacity)

            VStack(spacing: 22) {
                // Header
                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
                           let nsIcon = NSImage(contentsOf: iconURL) {
                            Image(nsImage: nsIcon)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 38, height: 38)
                        } else {
                            Image(systemName: "cube.transparent.fill")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        Text("ezy3D")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                    }
                    Text("Choose your starter shape")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Everything starts in exact millimeters on your 3D print bed. You can resize, punch editable holes, and merge shapes anytime.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }

                // 4x2 Shape Picker Grid
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(ShapeKind.allCases) { kind in
                        StarterShapeCard(
                            kind: kind,
                            isHovered: hoveredKind == kind
                        ) {
                            withAnimation(.easeOut(duration: 0.18)) {
                                viewModel.pickStarterShape(kind)
                            }
                        }
                        .onHover { hovering in
                            hoveredKind = hovering ? kind : (hoveredKind == kind ? nil : hoveredKind)
                        }
                    }
                }

                // Quick Maker Starters (Involute Gear, Honeycomb Plate & Standalone 3D Text)
                HStack(spacing: 10) {
                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            _ = viewModel.spawnGear(centered: true)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "gearshape.2.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.yellow)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Involute Gear")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("Spur, Helical, Herringbone & Mate")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(Color.yellow.opacity(0.11), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.yellow.opacity(0.32), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            _ = viewModel.spawnHoneycombPlate(centered: true)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "circle.hexagongrid.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Honeycomb Plate")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("Saves ~45% plastic · Editable")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.orange.opacity(0.28), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            _ = viewModel.spawnStandaloneText(centered: true)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "textformat")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.cyan)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("3D Text Plaque")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("Editable font & backing plate")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(Color.cyan.opacity(0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.cyan.opacity(0.28), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                // Sketch Me 2.5D & Photo Studio Banner
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        viewModel.openSketchMe()
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "pencil.and.outline")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.pink)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("Sketch Me — 2.5D Multi-Sketch & Photo Studio")
                                    .font(.system(size: 12.5, weight: .bold))
                                Text("2.5D BETA")
                                    .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.orange.opacity(0.22), in: Capsule())
                                    .overlay(Capsule().strokeBorder(Color.orange.opacity(0.55), lineWidth: 0.8))
                                    .foregroundStyle(.orange)
                            }
                            Text("Draw on Top/Front/Side views or trace photos · Connect screws, hinges & gears · Build in 3D or send to AI / MCP")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Text("Open Studio →")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.pink)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(Color.pink.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.pink.opacity(0.32), lineWidth: 1))
                }
                .buttonStyle(.plain)

                // Footer
                HStack(spacing: 8) {
                    Button {
                        viewModel.openProject()
                    } label: {
                        Label("Open .ezy3d…", systemImage: "folder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                    Button {
                        viewModel.importSTL()
                    } label: {
                        Label("Import .STL…", systemImage: "tray.and.arrow.down")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                    Button {
                        viewModel.importSVG()
                    } label: {
                        Label("Import .SVG…", systemImage: "scribble.variable")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                    Spacer()

                    Button("Start with Empty Bed") {
                        withAnimation(.easeOut(duration: 0.18)) {
                            viewModel.startBlank()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }
            }
            .padding(28)
            .frame(width: 680)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.24), radius: 32, y: 12)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        viewModel.handleDroppedFiles([url])
                    }
                }
            }
            return true
        }
    }
}

private struct StarterShapeCard: View {
    let kind: ShapeKind
    let isHovered: Bool
    let action: () -> Void

    private var defaultDimLabel: String {
        let spec = PrimitiveSpec.defaultSpec(for: kind)
        switch kind {
        case .box, .roundedBox, .wedge:
            return String(format: "%.0f × %.0f × %.0f mm", spec.width, spec.depth, spec.height)
        case .cylinder, .cone:
            return String(format: "Ø %.0f × %.0f mm", spec.diameter, spec.height)
        case .sphere:
            return String(format: "Ø %.0f mm", spec.diameter)
        case .hexPrism:
            return String(format: "Hex %.0f × %.0f mm", spec.diameter, spec.height)
        case .tube:
            return String(format: "Ø %.0f / %.0f × %.0f mm", spec.diameter, spec.innerDiameter, spec.height)
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isHovered ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                        .frame(height: 58)
                    Image(systemName: kind.symbolName)
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(isHovered ? Color.accentColor : Color.primary)
                }

                VStack(spacing: 2) {
                    Text(kind.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(defaultDimLabel)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Text(kind.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isHovered ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isHovered ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.08),
                        lineWidth: isHovered ? 1.5 : 1
                    )
            )
            .scaleEffect(isHovered ? 1.02 : 1.0)
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
    }
}
