import Ezy3DCore
import SwiftUI

/// Compact Apple-style macOS Font Picker button + searchable popover supporting:
/// - Classic 3D Print presets (Bold, Rounded, Serif, Tech)
/// - Curated & installed Arabic (العربية) macOS fonts with live Arabic preview
/// - Curated & all installed English / macOS Font Book fonts with live typeface preview
struct FontPickerButton: View {
    let fontStyle: TextFontStyle
    let customFontName: String?
    var sampleText: String = ""
    var compact: Bool = false
    let onSelect: (TextFontStyle, String?) -> Void

    @State private var isPresented: Bool = false

    private var activePostScriptName: String {
        if let custom = customFontName?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            let catalog = SystemFontCatalog.shared
            let key = custom.lowercased()
            if let entry = catalog.allFonts.first(where: {
                $0.familyName.lowercased() == key || $0.postScriptName.lowercased() == key
            }) {
                return entry.postScriptName
            }
            return custom
        }
        return fontStyle.postScriptName
    }

    private var activeDisplayName: String {
        if let custom = customFontName?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return SystemFontCatalog.shared.displayName(for: custom)
        }
        return fontStyle.displayName
    }

    private var isCustomFontActive: Bool {
        if let custom = customFontName?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return true
        }
        return false
    }

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "textformat")
                    .font(.system(size: compact ? 10 : 11, weight: .semibold))
                    .foregroundStyle(isCustomFontActive ? Color.cyan : .secondary)

                Text(activeDisplayName)
                    .font(.custom(activePostScriptName, size: compact ? 11.5 : 12.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(.primary)

                if !compact {
                    Spacer(minLength: 4)
                    if isCustomFontActive,
                       let entry = SystemFontCatalog.shared.allFonts.first(where: { $0.displayName == activeDisplayName }),
                       entry.supportsArabic {
                        Text("ع")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.cyan)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.cyan.opacity(0.14), in: Capsule())
                    }
                }

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: compact ? 8.5 : 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, compact ? 9 : 10)
            .padding(.vertical, compact ? 4 : 6)
            .frame(maxWidth: compact ? nil : .infinity, alignment: .leading)
            .background(
                (isCustomFontActive ? Color.cyan.opacity(0.10) : Color.primary.opacity(0.06)),
                in: RoundedRectangle(cornerRadius: compact ? 999 : 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 999 : 7, style: .continuous)
                    .strokeBorder(isCustomFontActive ? Color.cyan.opacity(0.45) : Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help("Choose any Arabic, English, or installed macOS font")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            FontPickerPopoverContent(
                fontStyle: fontStyle,
                customFontName: customFontName,
                sampleText: sampleText,
                onSelect: { style, custom in
                    onSelect(style, custom)
                    isPresented = false
                }
            )
        }
    }
}

private enum FontBrowserTab: String, CaseIterable, Identifiable {
    case featured
    case arabic
    case allMacOS

    var id: String { rawValue }

    var label: String {
        switch self {
        case .featured: return "Featured"
        case .arabic:   return "العربية"
        case .allMacOS: return "All macOS"
        }
    }
}

private struct FontPickerPopoverContent: View {
    let fontStyle: TextFontStyle
    let customFontName: String?
    let sampleText: String
    let onSelect: (TextFontStyle, String?) -> Void

    @State private var searchText: String = ""
    @State private var tab: FontBrowserTab = .featured
    @State private var didInitTab: Bool = false

    private let catalog = SystemFontCatalog.shared

    private var normalizedCustom: String? {
        let trimmed = customFontName?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty == false) ? trimmed : nil
    }

    private var hasArabicText: Bool {
        SystemFontCatalog.containsArabic(sampleText)
    }

    private var trimmedPreviewSnippet: String {
        let firstLine = sampleText
            .components(separatedBy: .newlines)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if firstLine.isEmpty { return "" }
        return String(firstLine.prefix(12))
    }

    private func previewString(for entry: SystemFontEntry) -> String {
        if !trimmedPreviewSnippet.isEmpty {
            if entry.supportsArabic && hasArabicText {
                return trimmedPreviewSnippet
            }
            if !hasArabicText {
                return trimmedPreviewSnippet
            }
        }
        return entry.supportsArabic ? "أهلاً" : "Abc"
    }

    private func isSelected(_ entry: SystemFontEntry) -> Bool {
        guard let custom = normalizedCustom?.lowercased() else { return false }
        return entry.familyName.lowercased() == custom || entry.postScriptName.lowercased() == custom
    }

    private var searchResults: [SystemFontEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        let pool: [SystemFontEntry] = (tab == .arabic) ? catalog.arabicFonts : catalog.allFonts
        return pool.filter { entry in
            entry.displayName.lowercased().contains(q)
                || entry.postScriptName.lowercased().contains(q)
                || (entry.styleTag?.lowercased().contains(q) ?? false)
                || (entry.supportsArabic && (q.contains("arab") || q.contains("عرب")))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Search & Filter Header
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    TextField("Search \(catalog.allFonts.count) macOS fonts…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                HStack(spacing: 4) {
                    ForEach(FontBrowserTab.allCases) { t in
                        let active = tab == t
                        Button {
                            tab = t
                        } label: {
                            HStack(spacing: 4) {
                                Text(t.label)
                                    .font(.system(size: 11, weight: .semibold))
                                if t == .arabic {
                                    Text("\(catalog.arabicFonts.count)")
                                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                        .foregroundStyle(active ? Color.cyan : .secondary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .background(
                                active ? Color.cyan.opacity(0.18) : Color.primary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .foregroundStyle(active ? Color.cyan : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(10)

            Divider()

            // Font List
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        let matches = searchResults
                        if matches.isEmpty {
                            Text("No matching fonts installed on this Mac")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 24)
                        } else {
                            ForEach(matches) { entry in
                                fontRow(entry)
                            }
                        }
                    } else {
                        switch tab {
                        case .featured:
                            sectionHeader("Quick 3D Presets")
                            HStack(spacing: 5) {
                                ForEach(TextFontStyle.allCases) { preset in
                                    let active = (normalizedCustom == nil && fontStyle == preset)
                                    Button {
                                        onSelect(preset, nil)
                                    } label: {
                                        VStack(spacing: 2) {
                                            Text("Aa")
                                                .font(.custom(preset.postScriptName, size: 13))
                                            Text(preset.displayName)
                                                .font(.system(size: 9.5, weight: .semibold))
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 5)
                                        .background(
                                            active ? Color.cyan.opacity(0.20) : Color.primary.opacity(0.05),
                                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .strokeBorder(active ? Color.cyan : Color.clear, lineWidth: 1)
                                        )
                                        .foregroundStyle(active ? Color.cyan : .primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.bottom, 6)

                            if !catalog.featuredArabic.isEmpty {
                                sectionHeader("Arabic · الخطوط العربية")
                                ForEach(catalog.featuredArabic) { entry in
                                    fontRow(entry)
                                }
                            }

                            if !catalog.featuredEnglish.isEmpty {
                                sectionHeader("English Display & Script")
                                ForEach(catalog.featuredEnglish) { entry in
                                    fontRow(entry)
                                }
                            }

                        case .arabic:
                            sectionHeader("Installed Arabic macOS Fonts (\(catalog.arabicFonts.count))")
                            ForEach(catalog.arabicFonts) { entry in
                                fontRow(entry)
                            }

                        case .allMacOS:
                            sectionHeader("All Installed macOS Fonts (\(catalog.allFonts.count))")
                            ForEach(catalog.allFonts) { entry in
                                fontRow(entry)
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
            }
        }
        .frame(width: 310, height: 390)
        .onAppear {
            guard !didInitTab else { return }
            didInitTab = true
            if hasArabicText {
                tab = .arabic
            } else if let custom = normalizedCustom?.lowercased(),
                      let entry = catalog.allFonts.first(where: {
                          $0.familyName.lowercased() == custom || $0.postScriptName.lowercased() == custom
                      }),
                      entry.supportsArabic {
                tab = .arabic
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 3)
    }

    private func fontRow(_ entry: SystemFontEntry) -> some View {
        let active = isSelected(entry)
        return Button {
            onSelect(fontStyle, entry.familyName)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text(entry.displayName)
                            .font(.system(size: 12, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? Color.cyan : .primary)
                            .lineLimit(1)
                        if let tag = entry.styleTag {
                            Text(tag)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                    }
                }

                Spacer(minLength: 6)

                Text(previewString(for: entry))
                    .font(.custom(entry.postScriptName, size: entry.supportsArabic ? 15 : 13.5))
                    .foregroundStyle(active ? Color.cyan : .secondary)
                    .lineLimit(1)

                if active {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Color.cyan)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                active ? Color.cyan.opacity(0.14) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
