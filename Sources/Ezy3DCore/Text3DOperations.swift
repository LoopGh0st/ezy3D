import CoreGraphics
import CoreText
import Foundation
import simd

/// Represents an installed macOS font family resolved to its best 3D-printable face (Bold / SemiBold / Medium / Regular).
public struct SystemFontEntry: Identifiable, Hashable, Sendable {
    public var id: String { familyName }
    public let familyName: String
    public let postScriptName: String
    public let displayName: String
    public let supportsArabic: Bool
    public let styleTag: String?

    public init(
        familyName: String,
        postScriptName: String,
        displayName: String,
        supportsArabic: Bool,
        styleTag: String? = nil
    ) {
        self.familyName = familyName
        self.postScriptName = postScriptName
        self.displayName = displayName
        self.supportsArabic = supportsArabic
        self.styleTag = styleTag
    }
}

/// Discovers and caches all installed macOS system fonts (including Font Book user fonts),
/// automatically tagging Arabic-capable fonts and curating 3D-print-friendly Arabic & English picks.
public final class SystemFontCatalog: @unchecked Sendable {
    public static let shared = SystemFontCatalog()

    public let allFonts: [SystemFontEntry]
    public let arabicFonts: [SystemFontEntry]
    public let englishFonts: [SystemFontEntry]
    public let featuredArabic: [SystemFontEntry]
    public let featuredEnglish: [SystemFontEntry]

    private let byLowerFamily: [String: SystemFontEntry]
    private let byLowerPostScript: [String: SystemFontEntry]

    private static let curatedArabicOrder: [(family: String, tag: String)] = [
        ("Geeza Pro", "Modern Bold"),
        ("Damascus", "Editorial"),
        ("Baghdad", "Display Bold"),
        ("Beirut", "Geometric"),
        ("Diwan Thuluth", "Calligraphy"),
        ("Diwan Kufi", "Modern Kufi"),
        ("KufiStandardGK", "Bold Kufi"),
        ("Al Bayan", "Classic Naskh"),
        ("Farah", "Rounded"),
        ("Muna", "Bold Modern"),
        ("Waseem", "Handwritten"),
        ("DecoType Naskh", "Traditional"),
        ("Sana", "Stylized"),
        ("Al Nile", "Clean")
    ]

    private static let curatedEnglishOrder: [(family: String, tag: String)] = [
        ("Avenir Next", "Modern Sans"),
        ("Futura", "Geometric"),
        ("Baskerville", "Classic Serif"),
        ("Didot", "Luxury Serif"),
        ("Snell Roundhand", "Gift Script"),
        ("Zapfino", "Calligraphy"),
        ("Copperplate", "Engraved"),
        ("Marker Felt", "Handwritten"),
        ("American Typewriter", "Slab Serif"),
        ("Chalkboard SE", "Playful"),
        ("Impact", "Ultra Bold"),
        ("Gill Sans", "Humanist")
    ]

    private init() {
        let rawFamilies = (CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

        let arabicTags = Dictionary(uniqueKeysWithValues: Self.curatedArabicOrder.map { ($0.family.lowercased(), $0.tag) })
        let englishTags = Dictionary(uniqueKeysWithValues: Self.curatedEnglishOrder.map { ($0.family.lowercased(), $0.tag) })

        var built: [SystemFontEntry] = []
        built.reserveCapacity(rawFamilies.count)

        for family in rawFamilies {
            let psName = Self.pickBestPrintablePostScriptName(forFamily: family)
            let supportsAr = Self.fontSupportsArabic(postScriptName: psName)
            let tag = arabicTags[family.lowercased()] ?? englishTags[family.lowercased()]
            built.append(SystemFontEntry(
                familyName: family,
                postScriptName: psName,
                displayName: family,
                supportsArabic: supportsAr,
                styleTag: tag
            ))
        }

        self.allFonts = built
        self.arabicFonts = built.filter { $0.supportsArabic }
        self.englishFonts = built.filter { !$0.supportsArabic }

        var famMap: [String: SystemFontEntry] = [:]
        var psMap: [String: SystemFontEntry] = [:]
        for entry in built {
            famMap[entry.familyName.lowercased()] = entry
            psMap[entry.postScriptName.lowercased()] = entry
        }
        self.byLowerFamily = famMap
        self.byLowerPostScript = psMap

        self.featuredArabic = Self.curatedArabicOrder.compactMap { famMap[$0.family.lowercased()] }
        self.featuredEnglish = Self.curatedEnglishOrder.compactMap { famMap[$0.family.lowercased()] }
    }

    /// Returns a clean human-readable display name for any stored family or PostScript name.
    public func displayName(for customFontName: String) -> String {
        let key = customFontName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let entry = byLowerFamily[key] ?? byLowerPostScript[key] {
            return entry.displayName
        }
        return customFontName
    }

    /// Resolves `fontStyle` + optional `customFontName` (family or PostScript name) into a `CTFont`.
    public func resolveCTFont(
        fontStyle: TextFontStyle,
        customFontName: String?,
        pointSize: CGFloat
    ) -> CTFont {
        if let raw = customFontName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            let key = raw.lowercased()
            if let entry = byLowerFamily[key] ?? byLowerPostScript[key] {
                return CTFontCreateWithName(entry.postScriptName as CFString, pointSize, nil)
            }
            // Allow arbitrary exact PostScript or family names installed on the machine
            return CTFontCreateWithName(raw as CFString, pointSize, nil)
        }
        return CTFontCreateWithName(fontStyle.postScriptName as CFString, pointSize, nil)
    }

    /// Picks the strongest non-italic face in a font family (Bold -> SemiBold -> Medium -> Wide -> Regular)
    /// so 3D-printed letters have durable, cleanly sliceable stroke walls.
    private static func pickBestPrintablePostScriptName(forFamily family: String) -> String {
        let desc = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family] as CFDictionary)
        guard let matches = CTFontDescriptorCreateMatchingFontDescriptors(desc, nil) as? [CTFontDescriptor],
              !matches.isEmpty else {
            return family
        }

        func score(_ style: String, _ ps: String) -> Int {
            let s = (style + " " + ps).lowercased()
            var pts = 0
            if s.contains("italic") || s.contains("oblique") || s.contains("slant") { pts -= 60 }
            if s.contains("condensed") || s.contains("narrow") || s.contains("compressed") { pts -= 25 }
            if s.contains("ultralight") || s.contains("thin") || s.contains("hairline") || s.contains("extralight") { pts -= 50 }
            if s.contains("light") && !s.contains("ultralight") && !s.contains("extralight") { pts -= 20 }

            if s.contains("bold") && !s.contains("semibold") && !s.contains("demibold") && !s.contains("extrabold") && !s.contains("ultrabold") {
                pts += 100
            } else if s.contains("semibold") || s.contains("demibold") {
                pts += 88
            } else if s.contains("wide") || s.contains("heavy") || s.contains("black") {
                pts += 82
            } else if s.contains("medium") {
                pts += 70
            } else if s.contains("regular") || s.contains("plain") || s.contains("roman") || s.contains("book") {
                pts += 55
            } else {
                pts += 45
            }
            return pts
        }

        var bestPS = family
        var bestScore = Int.min
        for m in matches {
            guard let ps = CTFontDescriptorCopyAttribute(m, kCTFontNameAttribute) as? String else { continue }
            let st = (CTFontDescriptorCopyAttribute(m, kCTFontStyleNameAttribute) as? String) ?? ""
            let sc = score(st, ps)
            if sc > bestScore {
                bestScore = sc
                bestPS = ps
            }
        }
        return bestPS
    }

    private static func fontSupportsArabic(postScriptName: String) -> Bool {
        let font = CTFontCreateWithName(postScriptName as CFString, 24.0, nil)
        // Check core Arabic letters: Alef (ا), Seen (س), Meem (م), Baa (ب)
        var chars: [UniChar] = [0x0627, 0x0633, 0x0645, 0x0628]
        var glyphs: [CGGlyph] = [0, 0, 0, 0]
        guard CTFontGetGlyphsForCharacters(font, &chars, &glyphs, chars.count) else { return false }
        return glyphs.allSatisfy { $0 != 0 }
    }

    /// Detects whether a string contains any Arabic script characters (for RTL layout and smart UI filtering).
    public static func containsArabic(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x0600...0x06FF).contains(v)
                || (0x0750...0x077F).contains(v)
                || (0x08A0...0x08FF).contains(v)
                || (0xFB50...0xFDFF).contains(v)
                || (0xFE70...0xFEFF).contains(v) {
                return true
            }
        }
        return false
    }
}

public enum Text3DBuilder {
    /// Extracts crisp 2D closed contours (in mm, centered at `(0, 0)`) from any multi-line Arabic, English,
    /// or mixed Unicode string using macOS CoreText + any installed system font.
    public static func extractContours(
        text: String,
        fontStyle: TextFontStyle,
        customFontName: String? = nil,
        sizeMM: Double
    ) -> (contours: [[SIMD2<Double>]], widthMM: Double, heightMM: Double) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], 0, 0) }

        let targetCapHeight = max(2.0, sizeMM)
        // Use a large reference font point size for high-precision glyph curves, then scale cleanly to exact mm!
        let refPtSize: CGFloat = 100.0
        let font = SystemFontCatalog.shared.resolveCTFont(
            fontStyle: fontStyle,
            customFontName: customFontName,
            pointSize: refPtSize
        )

        // Normalize visual height cleanly: some Arabic display fonts (e.g. Baghdad, KufiStandardGK) report
        // unusually small capHeight (~34pt) relative to their ascent (~92pt), so clamp to a balanced reference!
        let rawCapH = Double(CTFontGetCapHeight(font))
        let rawAsc = Double(CTFontGetAscent(font))
        let refHeight: Double
        if rawAsc > 10.0 && (rawCapH < rawAsc * 0.55 || rawCapH > rawAsc * 1.15) {
            refHeight = max(10.0, rawAsc * 0.72)
        } else {
            refHeight = max(10.0, rawCapH)
        }
        let scale = targetCapHeight / refHeight
        let lineSpacing = targetCapHeight * 1.28

        let lines = trimmed.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !lines.isEmpty else { return ([], 0, 0) }

        var allContours: [[SIMD2<Double>]] = []
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity

        for (lineIdx, lineStr) in lines.enumerated() {
            var attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font
            ]
            // Enable true RTL paragraph direction whenever the line contains Arabic script so mixed text & punctuation lay out naturally!
            if SystemFontCatalog.containsArabic(lineStr) {
                var dir = CTWritingDirection.rightToLeft
                let setting = withUnsafeBytes(of: &dir) { buf in
                    CTParagraphStyleSetting(
                        spec: .baseWritingDirection,
                        valueSize: MemoryLayout<CTWritingDirection>.size,
                        value: buf.baseAddress!
                    )
                }
                let pStyle = CTParagraphStyleCreate([setting], 1)
                attrs[NSAttributedString.Key(kCTParagraphStyleAttributeName as String)] = pStyle
            }

            let attrStr = CFAttributedStringCreate(nil, lineStr as CFString, attrs as CFDictionary)!
            let ctLine = CTLineCreateWithAttributedString(attrStr)
            let runs = CTLineGetGlyphRuns(ctLine) as? [CTRun] ?? []

            // Extract line contours first so multi-line text can be center-aligned horizontally per line
            var lineContours: [[SIMD2<Double>]] = []
            var lineMinX = Double.infinity, lineMaxX = -Double.infinity

            for run in runs {
                let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String]
                    .map { $0 as! CTFont } ?? font
                let glyphCount = CTRunGetGlyphCount(run)
                guard glyphCount > 0 else { continue }

                var glyphs = [CGGlyph](repeating: 0, count: glyphCount)
                var positions = [CGPoint](repeating: .zero, count: glyphCount)
                CTRunGetGlyphs(run, CFRangeMake(0, glyphCount), &glyphs)
                CTRunGetPositions(run, CFRangeMake(0, glyphCount), &positions)

                for i in 0..<glyphCount {
                    var transform = CGAffineTransform(translationX: positions[i].x, y: positions[i].y)
                    guard let path = CTFontCreatePathForGlyph(runFont, glyphs[i], &transform) else { continue }
                    let glyphPolys = normalizeGlyphWindingToCCW(flattenCGPath(path, scale: scale))
                    for poly in glyphPolys where poly.count >= 3 {
                        for p in poly {
                            lineMinX = min(lineMinX, p.x)
                            lineMaxX = max(lineMaxX, p.x)
                        }
                        lineContours.append(poly)
                    }
                }
            }

            guard !lineContours.isEmpty, lineMinX.isFinite, lineMaxX.isFinite else { continue }
            let lineCenterX = (lineMinX + lineMaxX) * 0.5
            let lineOffsetY = -Double(lineIdx) * lineSpacing

            for poly in lineContours {
                let shifted = poly.map { p -> SIMD2<Double> in
                    let sp = SIMD2<Double>(p.x - lineCenterX, p.y + lineOffsetY)
                    minX = min(minX, sp.x)
                    maxX = max(maxX, sp.x)
                    minY = min(minY, sp.y)
                    maxY = max(maxY, sp.y)
                    return sp
                }
                allContours.append(shifted)
            }
        }

        guard !allContours.isEmpty, minX.isFinite, maxX.isFinite, minY.isFinite, maxY.isFinite else {
            return ([], 0, 0)
        }

        let cx = (minX + maxX) * 0.5
        let cy = (minY + maxY) * 0.5
        let centered = allContours.map { poly in
            poly.map { SIMD2<Double>($0.x - cx, $0.y - cy) }
        }
        return (centered, max(1.0, maxX - minX), max(1.0, maxY - minY))
    }

    /// Normalizes a single glyph's subpaths so outer contours are ALWAYS CCW (+area) and holes are CW (-area).
    /// This ensures connected Arabic letters, cursive English scripts (Snell Roundhand / Zapfino), and mixed
    /// TTF + OTF fallback runs fuse cleanly with NonZero union and zero pinholes at overlapping joins!
    private static func normalizeGlyphWindingToCCW(_ polys: [[SIMD2<Double>]]) -> [[SIMD2<Double>]] {
        guard !polys.isEmpty else { return polys }
        var totalSignedArea2 = 0.0
        for poly in polys where poly.count >= 3 {
            var a2 = 0.0
            for i in 0..<poly.count {
                let p1 = poly[i]
                let p2 = poly[(i + 1) % poly.count]
                a2 += p1.x * p2.y - p2.x * p1.y
            }
            totalSignedArea2 += a2
        }
        if totalSignedArea2 < 0.0 {
            return polys.map { Array($0.reversed()) }
        }
        return polys
    }

    /// Builds a guaranteed-watertight standalone 3D text solid centered at `(0, 0, 0)` along Z (with optional base plaque).
    public static func buildStandaloneSolid(spec: Text3DSpec) -> ManifoldSolid {
        let extracted = extractContours(
            text: spec.text,
            fontStyle: spec.fontStyle,
            customFontName: spec.customFontName,
            sizeMM: spec.sizeMM
        )
        guard !extracted.contours.isEmpty else {
            // Keep a clean visible base plaque while the user clears the text field to type a new label!
            if spec.hasBackingPlate {
                let plateH = max(0.8, spec.backingThicknessMM)
                return ManifoldSolid.roundedBox(width: 28, depth: max(12, spec.sizeMM + 6), height: plateH, cornerRadius: 3.0, cornerSegments: 8)
            }
            return .empty()
        }

        let textH = max(0.6, spec.heightMM)
        let letters = ManifoldSolid.extrudePolygons(contours: extracted.contours, height: textH, useNonZero: true)
        guard !letters.isEmpty else { return .empty() }

        guard spec.hasBackingPlate else { return letters }

        let plateH = max(0.8, spec.backingThicknessMM)
        let pad = max(1.5, spec.backingPaddingMM)
        let totalH = plateH + textH
        let weld = 0.25

        let plateW = extracted.widthMM + pad * 2.0
        let plateD = extracted.heightMM + pad * 2.0
        let cornerR = min(4.0, min(plateW, plateD) * 0.22)

        let plate = ManifoldSolid.roundedBox(
            width: plateW,
            depth: plateD,
            height: plateH,
            cornerRadius: cornerR,
            cornerSegments: 8
        ).transformed(by: .translation(SIMD3<Double>(0, 0, -totalH * 0.5 + plateH * 0.5)))

        let lettersTall = ManifoldSolid.extrudePolygons(
            contours: extracted.contours,
            height: textH + weld,
            useNonZero: true
        ).transformed(by: .translation(SIMD3<Double>(0, 0, totalH * 0.5 - (textH + weld) * 0.5)))

        return plate.union(lettersTall)
    }

    /// Builds a right-handed reading frame `(uRight, vUp, nOut)` on any surface so text is ALWAYS right-side-up!
    public static func surfaceReadingFrame(for outwardNormal: SIMD3<Double>) -> simd_double4x4 {
        let n = simd_length(outwardNormal) > 1e-6 ? simd_normalize(outwardNormal) : SIMD3<Double>(0, 0, 1)
        let upHint: SIMD3<Double>
        if abs(n.z) < 0.85 {
            upHint = SIMD3<Double>(0, 0, 1)
        } else if n.z >= 0 {
            upHint = SIMD3<Double>(0, 1, 0)
        } else {
            upHint = SIMD3<Double>(0, -1, 0)
        }
        let uRight = simd_normalize(simd_cross(upHint, n))
        let vUp = simd_normalize(simd_cross(n, uRight))
        return simd_double4x4(columns: (
            SIMD4<Double>(uRight.x, uRight.y, uRight.z, 0),
            SIMD4<Double>(vUp.x, vUp.y, vUp.z, 0),
            SIMD4<Double>(n.x, n.y, n.z, 0),
            SIMD4<Double>(0, 0, 0, 1)
        ))
    }

    /// Builds the local-space text solid (for embossing, engraving, or cut-through) positioned on the host's face.
    public static func buildFaceTextSolid(
        attachment: TextAttachment,
        hostLocalBBox: BoundingBox3D
    ) -> ManifoldSolid {
        let extracted = extractContours(
            text: attachment.text,
            fontStyle: attachment.fontStyle,
            customFontName: attachment.customFontName,
            sizeMM: attachment.sizeMM
        )
        guard !extracted.contours.isEmpty else { return .empty() }

        let n = simd_length(attachment.surfaceNormal) > 1e-6
            ? simd_normalize(attachment.surfaceNormal)
            : SIMD3<Double>(0, 0, 1)
        let d = max(0.3, attachment.depthMM)
        let weldOvershoot: Double = 0.45

        let extrudeHeight: Double
        let centerOffsetAlongN: Double

        switch attachment.mode {
        case .emboss:
            // Embed `weldOvershoot` inside host so Manifold union fuses with zero coplanar artifacts!
            extrudeHeight = d + weldOvershoot
            centerOffsetAlongN = (d - weldOvershoot) * 0.5
        case .engrave:
            // Overshoot outward by `weldOvershoot` so Manifold difference cuts a razor-sharp recess!
            extrudeHeight = d + weldOvershoot
            centerOffsetAlongN = (weldOvershoot - d) * 0.5
        case .cutThrough:
            let diag = max(10.0, simd_length(hostLocalBBox.size))
            extrudeHeight = diag * 2.0 + 4.0
            centerOffsetAlongN = simd_dot(hostLocalBBox.center - attachment.surfacePoint, n)
        }

        let solid = ManifoldSolid.extrudePolygons(
            contours: extracted.contours,
            height: extrudeHeight,
            useNonZero: true
        )
        guard !solid.isEmpty else { return .empty() }

        let frame = surfaceReadingFrame(for: n)
        let twist = simd_double4x4.rotationZ(attachment.rotationDeg * .pi / 180.0)
        let center = attachment.surfacePoint + n * centerOffsetAlongN
        return solid.transformed(by: simd_double4x4.translation(center) * frame * twist)
    }

    /// Applies an editable `TextAttachment` (Raised union, Engraved subtract, or Cut-Through subtract) onto `localSolid`.
    public static func apply(attachment: TextAttachment, to localSolid: ManifoldSolid) -> ManifoldSolid {
        guard !localSolid.isEmpty else { return localSolid }
        let textSolid = buildFaceTextSolid(attachment: attachment, hostLocalBBox: localSolid.boundingBox)
        guard !textSolid.isEmpty else { return localSolid }

        switch attachment.mode {
        case .emboss:
            return localSolid.union(textSolid)
        case .engrave, .cutThrough:
            return localSolid.subtracting(textSolid)
        }
    }

    /// Builds a live world-space ghost preview mesh while hovering a face with the 3D Text Tool.
    public static func buildHoverPreview(
        attachment: TextAttachment,
        hostPart: EvaluatedPart
    ) -> RenderMesh {
        let localBBox = hostPart.hostLocalBoundingBox.isEmpty ? hostPart.boundingBox : hostPart.hostLocalBoundingBox
        let localSolid = buildFaceTextSolid(attachment: attachment, hostLocalBBox: localBBox)
        guard !localSolid.isEmpty else { return .empty }
        let worldSolid = localSolid.transformed(by: hostPart.node.transform.matrix)
        return worldSolid.extractRenderMesh(sharpAngleDeg: 42.0, creaseAngleDeg: 28.0)
    }

    // MARK: - Bezier Curve Flattening

    private static func flattenCGPath(_ path: CGPath, scale: Double) -> [[SIMD2<Double>]] {
        var contours: [[SIMD2<Double>]] = []
        var current: [SIMD2<Double>] = []
        var currentPt = SIMD2<Double>.zero
        var startPt = SIMD2<Double>.zero

        func appendPoint(_ p: SIMD2<Double>) {
            if let last = current.last, simd_length(p - last) < 1e-4 { return }
            current.append(p)
        }

        path.applyWithBlock { elemPtr in
            let elem = elemPtr.pointee
            switch elem.type {
            case .moveToPoint:
                if current.count >= 3 {
                    if let first = current.first, let last = current.last, simd_length(first - last) < 1e-4 {
                        current.removeLast()
                    }
                    if current.count >= 3 { contours.append(current) }
                }
                current = []
                let p = SIMD2<Double>(Double(elem.points[0].x) * scale, Double(elem.points[0].y) * scale)
                currentPt = p
                startPt = p
                current.append(p)

            case .addLineToPoint:
                let p = SIMD2<Double>(Double(elem.points[0].x) * scale, Double(elem.points[0].y) * scale)
                appendPoint(p)
                currentPt = p

            case .addQuadCurveToPoint:
                let c = SIMD2<Double>(Double(elem.points[0].x) * scale, Double(elem.points[0].y) * scale)
                let end = SIMD2<Double>(Double(elem.points[1].x) * scale, Double(elem.points[1].y) * scale)
                let chord = simd_length(end - currentPt) + simd_length(c - currentPt)
                let steps = max(4, min(14, Int(ceil(chord * 2.5))))
                for s in 1...steps {
                    let t = Double(s) / Double(steps)
                    let u = 1.0 - t
                    let pt = u * u * currentPt + 2.0 * u * t * c + t * t * end
                    appendPoint(pt)
                }
                currentPt = end

            case .addCurveToPoint:
                let c1 = SIMD2<Double>(Double(elem.points[0].x) * scale, Double(elem.points[0].y) * scale)
                let c2 = SIMD2<Double>(Double(elem.points[1].x) * scale, Double(elem.points[1].y) * scale)
                let end = SIMD2<Double>(Double(elem.points[2].x) * scale, Double(elem.points[2].y) * scale)
                let chord = simd_length(c1 - currentPt) + simd_length(c2 - c1) + simd_length(end - c2)
                let steps = max(5, min(16, Int(ceil(chord * 2.5))))
                for s in 1...steps {
                    let t = Double(s) / Double(steps)
                    let u = 1.0 - t
                    let pt = (u * u * u) * currentPt + (3.0 * u * u * t) * c1 + (3.0 * u * t * t) * c2 + (t * t * t) * end
                    appendPoint(pt)
                }
                currentPt = end

            case .closeSubpath:
                if current.count >= 3 {
                    if let first = current.first, let last = current.last, simd_length(first - last) < 1e-4 {
                        current.removeLast()
                    }
                    if current.count >= 3 { contours.append(current) }
                }
                current = []
                currentPt = startPt

            @unknown default:
                break
            }
        }

        if current.count >= 3 {
            if let first = current.first, let last = current.last, simd_length(first - last) < 1e-4 {
                current.removeLast()
            }
            if current.count >= 3 { contours.append(current) }
        }

        return contours
    }
}
