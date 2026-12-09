import Ezy3DCore
import SwiftUI

struct MetricScrewPresetPickerView: View {
    @State private var selectedSize: MetricScrewSize = .m4
    @State private var selectedStyle: ScrewHoleStyle = .clearance
    @State private var includeCounterbore: Bool = false

    let onApply: (MetricScrewSize, ScrewHoleStyle, Bool) -> Void

    private let sizeColumns = [
        GridItem(.flexible(), spacing: 5),
        GridItem(.flexible(), spacing: 5),
        GridItem(.flexible(), spacing: 5)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("Real Metal Screw Preset", systemImage: "wrench.and.screwdriver.fill")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("ISO Metric")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            // 1. Screw Size Grid (M2 - M12)
            VStack(alignment: .leading, spacing: 4) {
                Text("Screw Size")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: sizeColumns, spacing: 5) {
                    ForEach(MetricScrewSize.allCases) { size in
                        let active = selectedSize == size
                        Button(size.displayName) {
                            selectedSize = size
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            active ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(active ? Color.accentColor : Color.clear, lineWidth: 1)
                        )
                        .foregroundStyle(active ? Color.accentColor : Color.primary)
                    }
                }
            }

            // 2. Hole Fit Style
            VStack(alignment: .leading, spacing: 4) {
                Text("Hole Type")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                VStack(spacing: 4) {
                    ForEach(ScrewHoleStyle.allCases) { style in
                        let active = selectedStyle == style
                        Button {
                            selectedStyle = style
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: active ? "largecircle.fill.circle" : "circle")
                                    .font(.system(size: 11))
                                    .foregroundStyle(active ? Color.accentColor : Color.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(style.displayName)
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Text(specSummary(for: selectedSize, style: style))
                                        .font(.system(size: 10, design: .rounded))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                active ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.035),
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Friendly printability warning for M2-M3 direct printed threads
            if selectedStyle == .printedThread && !selectedSize.supportsDirectPrintedThread {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.orange)
                        .font(.system(size: 11))
                    Text("\(selectedSize.displayName) pitch (\(String(format: "%.2f", selectedSize.isoPitchMM)) mm) is finer than a 0.4 mm nozzle — Self-Tapping or Heat-Set Insert usually prints cleaner.")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Optional flush socket-head counterbore (for Clearance / Self-Tapping / Printed Thread)
            if selectedStyle != .heatSetInsert {
                let cb = selectedSize.socketHeadCounterbore
                Toggle(
                    String(format: "Flush Socket Head (CB Ø %.1f × %.1f mm)", cb.diameterMM, cb.depthMM),
                    isOn: $includeCounterbore
                )
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
            }

            Button {
                onApply(selectedSize, selectedStyle, selectedStyle == .heatSetInsert ? false : includeCounterbore)
            } label: {
                Text("Apply \(selectedSize.displayName) \(selectedStyle.displayName)")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .padding(14)
        .frame(width: 268)
    }

    private func specSummary(for size: MetricScrewSize, style: ScrewHoleStyle) -> String {
        switch style {
        case .clearance:
            return String(format: "Ø %.1f mm through · bolt slides through", size.clearanceDiameterMM)
        case .selfTapping:
            return String(format: "Ø %.1f mm pilot · metal screw cuts plastic", size.selfTappingDiameterMM)
        case .heatSetInsert:
            let ins = size.heatSetInsertSpec
            return String(format: "Ø %.1f × %.1f mm blind · brass insert", ins.diameterMM, ins.depthMM)
        case .printedThread:
            return String(format: "Ø %.1f mm × %.2f mm ISO pitch · threaded", size.nominalDiameterMM, size.isoPitchMM)
        }
    }
}

struct MakerCutoutPresetPickerView: View {
    let onSelect: (MakerCutoutPreset) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Maker Hardware Cutouts", systemImage: "cpu")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("Print-Tested")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            ForEach(MakerCutoutCategory.allCases) { cat in
                VStack(alignment: .leading, spacing: 4) {
                    Text(cat.displayName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                        ForEach(MakerCutoutPreset.presets(in: cat)) { preset in
                            Button {
                                onSelect(preset)
                            } label: {
                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(preset.name)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(preset.detail)
                                        .font(.system(size: 9.5, design: .rounded))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 288)
    }
}
