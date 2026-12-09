import Ezy3DCore
import SwiftUI

struct BoltBuilderPopoverView: View {
    let holeName: String
    let isThreaded: Bool
    let allowNut: Bool
    let flushLengthMM: Double
    @State private var options: BoltBuildOptions
    @State private var shaftAutoExtendedForNut: Bool = false
    let onCreate: (BoltBuildOptions, Bool) -> Void

    init(
        holeName: String,
        isThreaded: Bool,
        allowNut: Bool = true,
        initialOptions: BoltBuildOptions,
        onCreate: @escaping (BoltBuildOptions, Bool) -> Void
    ) {
        self.holeName = holeName
        self.isThreaded = isThreaded
        self.allowNut = allowNut
        self.flushLengthMM = initialOptions.shaftLengthMM
        self._options = State(initialValue: initialOptions)
        self.onCreate = onCreate
    }

    private var effectiveThreaded: Bool {
        isThreaded || (allowNut && options.includeNut)
    }

    private var noun: String { effectiveThreaded ? "Bolt" : "Peg" }

    private var throughPlusNutMM: Double {
        ((flushLengthMM + options.recommendedNutExtensionMM) * 10.0).rounded() / 10.0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label(effectiveThreaded ? "Build Matching Bolt" : "Build Matching Peg",
                      systemImage: effectiveThreaded ? "cylinder.split.1x2.fill" : "cylinder.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text(holeName)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            // 1. Add a Head?
            VStack(alignment: .leading, spacing: 5) {
                Text("Bolt Head")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 5) {
                    ForEach(BoltHeadStyle.allCases) { style in
                        let active = options.headStyle == style
                        Button {
                            options.headStyle = style
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: style.symbolName)
                                    .font(.system(size: 13))
                                Text(style.displayName)
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                active ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(active ? Color.accentColor : Color.clear, lineWidth: 1.2)
                            )
                            .foregroundStyle(active ? Color.accentColor : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if options.headStyle != .none {
                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            Text("Head Ø")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            TextField("", value: $options.headDiameterMM, format: .number.precision(.fractionLength(0...1)))
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .frame(width: 52)
                                .monospacedDigit()
                        }
                        HStack(spacing: 4) {
                            Text("Height")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            TextField("", value: $options.headHeightMM, format: .number.precision(.fractionLength(0...1)))
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .frame(width: 48)
                                .monospacedDigit()
                            Text("mm")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.top, 2)
                }
            }

            // 2. Optional Locking Nut (screws onto the back so the bolt won't loosen!)
            if allowNut {
                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: Binding(
                        get: { options.includeNut },
                        set: { enabled in
                            options.includeNut = enabled
                            if enabled {
                                // Smooth clearance hole? Default to a Hex head so user gets a full Bolt + Nut immediately
                                if !isThreaded && options.headStyle == .none {
                                    options.headStyle = .hex
                                }
                                // Auto-extend shaft so threads poke cleanly through the part(s) & engage the entire nut!
                                if options.shaftLengthMM <= flushLengthMM + 0.5 {
                                    options.shaftLengthMM = throughPlusNutMM
                                    shaftAutoExtendedForNut = true
                                }
                            } else if shaftAutoExtendedForNut {
                                options.shaftLengthMM = flushLengthMM
                                shaftAutoExtendedForNut = false
                            }
                        }
                    )) {
                        HStack(spacing: 5) {
                            Image(systemName: "lock.circle.fill")
                                .foregroundStyle(options.includeNut ? Color.teal : Color.secondary)
                            Text("Add Locking Nut (screws on back)")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    if options.includeNut {
                        HStack(spacing: 5) {
                            ForEach(NutStyle.allCases) { style in
                                let active = options.nutStyle == style
                                Button {
                                    options.nutStyle = style
                                } label: {
                                    VStack(spacing: 3) {
                                        Image(systemName: style.symbolName)
                                            .font(.system(size: 12.5))
                                        Text(style.displayName)
                                            .font(.system(size: 10, weight: .semibold))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(
                                        active ? Color.teal.opacity(0.22) : Color.primary.opacity(0.05),
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(active ? Color.teal : Color.clear, lineWidth: 1.2)
                                    )
                                    .foregroundStyle(active ? Color.teal : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Text("Nut Ø")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                TextField("", value: $options.nutDiameterMM, format: .number.precision(.fractionLength(0...1)))
                                    .textFieldStyle(.roundedBorder)
                                    .controlSize(.small)
                                    .frame(width: 52)
                                    .monospacedDigit()
                            }
                            HStack(spacing: 4) {
                                Text("Thick")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                TextField("", value: Binding(
                                    get: { options.nutHeightMM },
                                    set: { newVal in
                                        let clamped = max(3.5, newVal)
                                        let delta = clamped - options.nutHeightMM
                                        options.nutHeightMM = clamped
                                        if shaftAutoExtendedForNut {
                                            options.shaftLengthMM = max(2.0, ((options.shaftLengthMM + delta) * 10.0).rounded() / 10.0)
                                        }
                                    }
                                ), format: .number.precision(.fractionLength(0...1)))
                                    .textFieldStyle(.roundedBorder)
                                    .controlSize(.small)
                                    .frame(width: 48)
                                    .monospacedDigit()
                                Text("mm")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        // If the hole itself wasn't threaded, let user pick the Bolt + Nut thread pitch
                        if !isThreaded {
                            HStack(spacing: 4) {
                                Text("Thread Pitch:")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                ForEach([1.25, 1.5, 2.0, 2.5], id: \.self) { p in
                                    let active = abs(options.customThreadPitchMM - p) < 0.05
                                    Button(String(format: "%.2g", p)) {
                                        options.customThreadPitchMM = p
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(active ? Color.teal.opacity(0.22) : Color.primary.opacity(0.06), in: Capsule())
                                    .foregroundStyle(active ? Color.teal : Color.primary)
                                }
                                Text("mm")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            }

            Divider()

            // 3. Bolt Shaft Length (auto-extended when Nut is enabled, or enter mm / stretch with Control)
            VStack(alignment: .leading, spacing: 6) {
                Text("\(noun) Shaft Length (mm)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    TextField(
                        "mm",
                        value: Binding(
                            get: { options.shaftLengthMM },
                            set: {
                                options.shaftLengthMM = max(2.0, $0)
                                shaftAutoExtendedForNut = false
                            }
                        ),
                        format: .number.precision(.fractionLength(0...1))
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 74)
                    .monospacedDigit()

                    Text("mm")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    Stepper("", value: Binding(
                        get: { options.shaftLengthMM },
                        set: {
                            options.shaftLengthMM = max(2.0, ($0 * 10.0).rounded() / 10.0)
                            shaftAutoExtendedForNut = false
                        }
                    ), step: 2.0)
                    .labelsHidden()
                    .controlSize(.small)

                    Spacer()

                    if options.headStyle != .none {
                        Text(String(format: "Total %.1f mm", options.shaftLengthMM + options.headHeightMM))
                            .font(.system(size: 10, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }

                // Quick extra-length chips relative to hole depth
                HStack(spacing: 5) {
                    if allowNut && options.includeNut {
                        lengthChip(title: String(format: "+Nut (%.0f)", throughPlusNutMM), target: throughPlusNutMM, tint: .teal)
                    }
                    lengthChip(title: String(format: "Flush (%.0f)", flushLengthMM), target: flushLengthMM)
                    lengthChip(title: "+5 mm", target: flushLengthMM + 5)
                    lengthChip(title: "+10 mm", target: flushLengthMM + 10)
                    if !(allowNut && options.includeNut) {
                        lengthChip(title: "+20 mm", target: flushLengthMM + 20)
                    }
                }
            }

            // Clearance quick row
            HStack(spacing: 5) {
                Text("Clearance:")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                ForEach(FitClearancePreset.allCases) { preset in
                    let active = abs(options.clearanceMM - preset.rawValue) < 0.01
                    Button(preset.shortLabel) {
                        options.clearanceMM = preset.rawValue
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(active ? Color.purple.opacity(0.22) : Color.primary.opacity(0.06), in: Capsule())
                    .foregroundStyle(active ? Color.purple : Color.primary)
                }
            }

            // Stretch tip
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "arrow.up.and.down.circle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 12))
                Text(
                    (allowNut && options.includeNut)
                        ? "Both pieces print flat on Z = 0 with zero supports. Hold ⌃ Control on the bolt to stretch its shaft live."
                        : "Tip: Hold ⌃ Control after creating and drag the top orange dot to stretch the shaft length live (head & thread pitch stay exact)."
                )
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            // Create buttons
            HStack(spacing: 8) {
                Button {
                    onCreate(options, false)
                } label: {
                    Text((allowNut && options.includeNut) ? "Create Bolt + Nut" : "Create \(noun)")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(effectiveThreaded ? .teal : .accentColor)

                Button {
                    onCreate(options, true)
                } label: {
                    Text("Create & Stretch (⌃)")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .help("Creates the \(noun.lowercased()) and reminds you to hold ⌃ Control to drag its length in 3D")
            }
        }
        .padding(14)
        .frame(width: 312)
    }

    private func lengthChip(title: String, target: Double, tint: Color = .accentColor) -> some View {
        let active = abs(options.shaftLengthMM - target) < 0.1
        return Button(title) {
            options.shaftLengthMM = (target * 10.0).rounded() / 10.0
            shaftAutoExtendedForNut = (abs(target - throughPlusNutMM) < 0.1)
        }
        .buttonStyle(.plain)
        .font(.system(size: 10, weight: .semibold, design: .rounded))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(active ? tint.opacity(0.22) : Color.primary.opacity(0.06), in: Capsule())
        .foregroundStyle(active ? tint : Color.primary)
    }
}
