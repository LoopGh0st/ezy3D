import Foundation
import simd

public enum SVGImportError: Error, LocalizedError {
    case invalidXML
    case emptyGeometry

    public var errorDescription: String? {
        switch self {
        case .invalidXML:
            return "Could not parse this SVG file."
        case .emptyGeometry:
            return "No vector shapes or paths were found in this SVG file."
        }
    }
}

/// Editable non-destructive 3D SVG extrusion specification (saved cleanly inside `.ezy3d` projects).
public struct SVG3DSpec: Codable, Equatable, Hashable, Sendable {
    public var sourceFileName: String
    /// Normalized 2D contours centered at `(0, 0)` in XY with maximum width/height scaled to `1.0` (Y-up).
    public var normalizedContours: [[SIMD2<Double>]]
    /// Target maximum dimension (width or depth) in millimeters.
    public var targetSizeMM: Double
    /// Extrusion thickness along +Z in millimeters.
    public var heightMM: Double
    /// When true uses NonZero winding rule; when false uses Even-Odd (often cleaner for icons & logos with cutouts).
    public var useNonZeroFill: Bool
    /// Optional rectangular rounded backing plate underneath for instant keychains, badges, and coasters.
    public var hasBackingPlate: Bool
    public var backingThicknessMM: Double
    public var backingMarginMM: Double

    public init(
        sourceFileName: String,
        normalizedContours: [[SIMD2<Double>]],
        targetSizeMM: Double = 50.0,
        heightMM: Double = 4.0,
        useNonZeroFill: Bool = false,
        hasBackingPlate: Bool = false,
        backingThicknessMM: Double = 2.0,
        backingMarginMM: Double = 3.0
    ) {
        self.sourceFileName = sourceFileName
        self.normalizedContours = normalizedContours
        self.targetSizeMM = targetSizeMM
        self.heightMM = heightMM
        self.useNonZeroFill = useNonZeroFill
        self.hasBackingPlate = hasBackingPlate
        self.backingThicknessMM = backingThicknessMM
        self.backingMarginMM = backingMarginMM
    }

    public var totalHeightMM: Double {
        hasBackingPlate ? (max(0.8, backingThicknessMM) + max(0.6, heightMM)) : max(0.6, heightMM)
    }
}

public struct ImportedSVGResult: Sendable {
    public var part: PartNode
    public var contourCount: Int
    public var boundingBoxSize: SIMD3<Double>
}

public enum SVGImporter {
    public static func importFile(
        at url: URL,
        targetSizeMM: Double = 50.0,
        heightMM: Double = 4.0,
        color: PartColor = .studioBlue,
        spawnXY: SIMD2<Double> = .zero
    ) throws -> ImportedSVGResult {
        let data = try Data(contentsOf: url)
        return try importData(
            data,
            fileName: url.lastPathComponent,
            targetSizeMM: targetSizeMM,
            heightMM: heightMM,
            color: color,
            spawnXY: spawnXY
        )
    }

    public static func importData(
        _ data: Data,
        fileName: String,
        targetSizeMM: Double = 50.0,
        heightMM: Double = 4.0,
        color: PartColor = .studioBlue,
        spawnXY: SIMD2<Double> = .zero
    ) throws -> ImportedSVGResult {
        let delegate = SVGXMLCollector()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw SVGImportError.invalidXML
        }

        let rawContours = delegate.contours.filter { $0.count >= 3 }
        guard !rawContours.isEmpty else {
            throw SVGImportError.emptyGeometry
        }

        // Flip Y (SVG is Y-down, CAD is Y-up), compute bounding box, center at (0,0), normalize max span to 1.0
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        var flipped: [[SIMD2<Double>]] = []
        flipped.reserveCapacity(rawContours.count)
        for ring in rawContours {
            var outRing: [SIMD2<Double>] = []
            outRing.reserveCapacity(ring.count)
            for p in ring {
                let fp = SIMD2<Double>(p.x, -p.y)
                minX = min(minX, fp.x); maxX = max(maxX, fp.x)
                minY = min(minY, fp.y); maxY = max(maxY, fp.y)
                outRing.append(fp)
            }
            flipped.append(outRing)
        }

        let spanX = maxX - minX
        let spanY = maxY - minY
        let maxSpan = max(spanX, spanY)
        guard maxSpan > 1e-6 else { throw SVGImportError.emptyGeometry }
        let cx = (minX + maxX) * 0.5
        let cy = (minY + maxY) * 0.5
        let invScale = 1.0 / maxSpan

        let normalized: [[SIMD2<Double>]] = flipped.map { ring in
            ring.map { SIMD2<Double>(($0.x - cx) * invScale, ($0.y - cy) * invScale) }
        }

        let cleanName = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
        let spec = SVG3DSpec(
            sourceFileName: fileName,
            normalizedContours: normalized,
            targetSizeMM: max(5.0, targetSizeMM),
            heightMM: max(0.8, heightMM),
            useNonZeroFill: false,
            hasBackingPlate: false
        )

        let testSolid = buildSolid(spec: spec)
        guard !testSolid.isEmpty, testSolid.isValid else {
            throw SVGImportError.emptyGeometry
        }
        let sz = testSolid.boundingBox.size
        let node = PartNode(
            name: cleanName.isEmpty ? "SVG Shape" : cleanName,
            color: color,
            transform: Transform3D(position: SIMD3<Double>(spawnXY.x, spawnXY.y, sz.z * 0.5)),
            content: .svg3D(spec)
        )
        return ImportedSVGResult(part: node, contourCount: normalized.count, boundingBoxSize: sz)
    }

    /// Evaluates an editable `SVG3DSpec` into a guaranteed-watertight Manifold solid centered around `(0,0,0)`.
    public static func buildSolid(spec: SVG3DSpec) -> ManifoldSolid {
        let size = max(4.0, spec.targetSizeMM)
        let h = max(0.6, spec.heightMM)
        let scaled: [[SIMD2<Double>]] = spec.normalizedContours.map { ring in
            ring.map { $0 * size }
        }
        guard !scaled.isEmpty else { return .empty() }

        let logoSolid = ManifoldSolid.extrudePolygons(
            contours: scaled,
            height: h,
            useNonZero: spec.useNonZeroFill
        )
        guard !logoSolid.isEmpty else { return .empty() }

        if !spec.hasBackingPlate {
            return logoSolid
        }

        let lb = logoSolid.boundingBox
        let plateW = max(8.0, lb.size.x + max(1.0, spec.backingMarginMM) * 2.0)
        let plateD = max(8.0, lb.size.y + max(1.0, spec.backingMarginMM) * 2.0)
        let plateH = max(0.8, spec.backingThicknessMM)
        let cornerR = min(min(plateW, plateD) * 0.25, 4.0)
        let plate = ManifoldSolid.roundedBox(
            width: plateW,
            depth: plateD,
            height: plateH,
            cornerRadius: cornerR,
            cornerSegments: 10
        )

        let totalH = plateH + h
        let plateZ = -totalH * 0.5 + plateH * 0.5
        let logoZ = -totalH * 0.5 + plateH + h * 0.5 - 0.12
        let placedPlate = plate.transformed(by: .translation(SIMD3(0, 0, plateZ)))
        let placedLogo = logoSolid.transformed(by: .translation(SIMD3(0, 0, logoZ)))
        return placedPlate.union(placedLogo)
    }
}

// MARK: - Lightweight Zero-Dependency SVG XML + Path Parser

private final class SVGXMLCollector: NSObject, XMLParserDelegate {
    var contours: [[SIMD2<Double>]] = []
    private var transformStack: [Affine2D] = [.identity]
    private var skipDepth: Int = 0

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = elementName.lowercased()
        if tag == "defs" || tag == "clippath" || tag == "mask" || tag == "style" || tag == "metadata" || tag == "title" || tag == "desc" {
            skipDepth += 1
            return
        }
        let parentXform = transformStack.last ?? .identity
        let localXform = parseSVGTransform(attributeDict["transform"])
        let currentXform = parentXform.concat(localXform)
        transformStack.append(currentXform)

        guard skipDepth == 0 else { return }
        if let display = attributeDict["display"]?.lowercased(), display == "none" { return }

        var localRings: [[SIMD2<Double>]] = []
        switch tag {
        case "path":
            if let d = attributeDict["d"] {
                localRings = SVGPathParser.parse(d: d)
            }
        case "rect":
            let x = parseNum(attributeDict["x"]) ?? 0
            let y = parseNum(attributeDict["y"]) ?? 0
            let w = parseNum(attributeDict["width"]) ?? 0
            let h = parseNum(attributeDict["height"]) ?? 0
            let rx = parseNum(attributeDict["rx"]) ?? parseNum(attributeDict["ry"]) ?? 0
            let ry = parseNum(attributeDict["ry"]) ?? rx
            if w > 1e-4 && h > 1e-4 {
                localRings = [sampleRoundedRect(x: x, y: y, w: w, h: h, rx: rx, ry: ry)]
            }
        case "circle":
            let cx = parseNum(attributeDict["cx"]) ?? 0
            let cy = parseNum(attributeDict["cy"]) ?? 0
            let r = parseNum(attributeDict["r"]) ?? 0
            if r > 1e-4 {
                localRings = [sampleEllipse(cx: cx, cy: cy, rx: r, ry: r, segs: 40)]
            }
        case "ellipse":
            let cx = parseNum(attributeDict["cx"]) ?? 0
            let cy = parseNum(attributeDict["cy"]) ?? 0
            let rx = parseNum(attributeDict["rx"]) ?? 0
            let ry = parseNum(attributeDict["ry"]) ?? 0
            if rx > 1e-4 && ry > 1e-4 {
                localRings = [sampleEllipse(cx: cx, cy: cy, rx: rx, ry: ry, segs: 40)]
            }
        case "polygon", "polyline":
            if let ptsStr = attributeDict["points"] {
                let pts = parsePointList(ptsStr)
                if pts.count >= 3 {
                    localRings = [pts]
                }
            }
        default:
            break
        }

        for ring in localRings where ring.count >= 3 {
            contours.append(ring.map { currentXform.apply($0) })
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let tag = elementName.lowercased()
        if tag == "defs" || tag == "clippath" || tag == "mask" || tag == "style" || tag == "metadata" || tag == "title" || tag == "desc" {
            skipDepth = max(0, skipDepth - 1)
            return
        }
        if transformStack.count > 1 {
            transformStack.removeLast()
        }
    }

    private func parseNum(_ s: String?) -> Double? {
        guard let raw = s else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "px", with: "")
            .replacingOccurrences(of: "mm", with: "")
            .replacingOccurrences(of: "pt", with: "")
        return Double(cleaned)
    }

    private func sampleEllipse(cx: Double, cy: Double, rx: Double, ry: Double, segs: Int) -> [SIMD2<Double>] {
        (0..<segs).map { i in
            let a = (Double(i) / Double(segs)) * 2.0 * .pi
            return SIMD2<Double>(cx + rx * cos(a), cy + ry * sin(a))
        }
    }

    private func sampleRoundedRect(x: Double, y: Double, w: Double, h: Double, rx: Double, ry: Double) -> [SIMD2<Double>] {
        let crx = min(max(0, rx), w * 0.5)
        let cry = min(max(0, ry), h * 0.5)
        if crx < 1e-4 || cry < 1e-4 {
            return [
                SIMD2(x, y), SIMD2(x + w, y), SIMD2(x + w, y + h), SIMD2(x, y + h)
            ]
        }
        let segs = 8
        var pts: [SIMD2<Double>] = []
        let corners: [(cx: Double, cy: Double, start: Double)] = [
            (x + w - crx, y + cry, -.pi * 0.5),
            (x + w - crx, y + h - cry, 0.0),
            (x + crx, y + h - cry, .pi * 0.5),
            (x + crx, y + cry, .pi)
        ]
        for c in corners {
            for i in 0...segs {
                let a = c.start + (.pi * 0.5) * (Double(i) / Double(segs))
                pts.append(SIMD2(c.cx + crx * cos(a), c.cy + cry * sin(a)))
            }
        }
        return pts
    }

    private func parsePointList(_ s: String) -> [SIMD2<Double>] {
        let nums = SVGPathParser.extractNumbers(from: s)
        var pts: [SIMD2<Double>] = []
        var i = 0
        while i + 1 < nums.count {
            pts.append(SIMD2(nums[i], nums[i + 1]))
            i += 2
        }
        return pts
    }
}

private struct Affine2D {
    // [a c e; b d f; 0 0 1]
    var a: Double, b: Double, c: Double, d: Double, e: Double, f: Double

    static let identity = Affine2D(a: 1, b: 0, c: 0, d: 1, e: 0, f: 0)

    func concat(_ m: Affine2D) -> Affine2D {
        Affine2D(
            a: a * m.a + c * m.b,
            b: b * m.a + d * m.b,
            c: a * m.c + c * m.d,
            d: b * m.c + d * m.d,
            e: a * m.e + c * m.f + e,
            f: b * m.e + d * m.f + f
        )
    }

    func apply(_ p: SIMD2<Double>) -> SIMD2<Double> {
        SIMD2<Double>(a * p.x + c * p.y + e, b * p.x + d * p.y + f)
    }
}

private func parseSVGTransform(_ raw: String?) -> Affine2D {
    guard let s = raw, !s.isEmpty else { return .identity }
    var result = Affine2D.identity
    let pattern = try? NSRegularExpression(pattern: "([a-zA-Z]+)\\s*\\(([^)]*)\\)")
    let ns = s as NSString
    let matches = pattern?.matches(in: s, range: NSRange(location: 0, length: ns.length)) ?? []
    for m in matches {
        let name = ns.substring(with: m.range(at: 1)).lowercased()
        let args = SVGPathParser.extractNumbers(from: ns.substring(with: m.range(at: 2)))
        switch name {
        case "translate":
            let tx = args.first ?? 0
            let ty = args.count > 1 ? args[1] : 0
            result = result.concat(Affine2D(a: 1, b: 0, c: 0, d: 1, e: tx, f: ty))
        case "scale":
            let sx = args.first ?? 1
            let sy = args.count > 1 ? args[1] : sx
            result = result.concat(Affine2D(a: sx, b: 0, c: 0, d: sy, e: 0, f: 0))
        case "rotate":
            let rad = (args.first ?? 0) * .pi / 180.0
            let c = cos(rad), sn = sin(rad)
            if args.count >= 3 {
                let cx = args[1], cy = args[2]
                result = result.concat(Affine2D(a: 1, b: 0, c: 0, d: 1, e: cx, f: cy))
                    .concat(Affine2D(a: c, b: sn, c: -sn, d: c, e: 0, f: 0))
                    .concat(Affine2D(a: 1, b: 0, c: 0, d: 1, e: -cx, f: -cy))
            } else {
                result = result.concat(Affine2D(a: c, b: sn, c: -sn, d: c, e: 0, f: 0))
            }
        case "matrix":
            if args.count >= 6 {
                result = result.concat(Affine2D(a: args[0], b: args[1], c: args[2], d: args[3], e: args[4], f: args[5]))
            }
        default:
            break
        }
    }
    return result
}

private enum SVGPathParser {
    static func extractNumbers(from s: String) -> [Double] {
        var nums: [Double] = []
        let chars = Array(s.utf8)
        var i = 0
        let n = chars.count
        while i < n {
            let ch = chars[i]
            if (ch >= 48 && ch <= 57) || ch == 43 || ch == 45 || ch == 46 {
                let start = i
                if ch == 43 || ch == 45 { i += 1 }
                var hasDot = (ch == 46)
                while i < n {
                    let c = chars[i]
                    if c >= 48 && c <= 57 {
                        i += 1
                    } else if c == 46 && !hasDot {
                        hasDot = true
                        i += 1
                    } else if c == 101 || c == 69 { // e/E scientific notation
                        i += 1
                        if i < n && (chars[i] == 43 || chars[i] == 45) { i += 1 }
                    } else {
                        break
                    }
                }
                if let str = String(bytes: chars[start..<i], encoding: .utf8), let v = Double(str) {
                    nums.append(v)
                }
            } else {
                i += 1
            }
        }
        return nums
    }

    static func parse(d: String) -> [[SIMD2<Double>]] {
        var rings: [[SIMD2<Double>]] = []
        var currentRing: [SIMD2<Double>] = []

        func finishRing() {
            if currentRing.count >= 3 {
                // Remove duplicate closing point if identical to start
                if simd_length(currentRing.last! - currentRing.first!) < 1e-6 {
                    currentRing.removeLast()
                }
                if currentRing.count >= 3 {
                    rings.append(currentRing)
                }
            }
            currentRing.removeAll(keepingCapacity: true)
        }

        func appendPoint(_ p: SIMD2<Double>) {
            if let last = currentRing.last, simd_length(p - last) < 1e-5 { return }
            currentRing.append(p)
        }

        let bytes = Array(d.utf8)
        let n = bytes.count
        var i = 0

        func skipSep() {
            while i < n {
                let c = bytes[i]
                if c == 32 || c == 9 || c == 10 || c == 13 || c == 44 { i += 1 } else { break }
            }
        }

        func readNumber() -> Double? {
            skipSep()
            guard i < n else { return nil }
            let start = i
            let first = bytes[i]
            guard (first >= 48 && first <= 57) || first == 43 || first == 45 || first == 46 else { return nil }
            if first == 43 || first == 45 { i += 1 }
            var hasDot = (first == 46)
            while i < n {
                let c = bytes[i]
                if c >= 48 && c <= 57 {
                    i += 1
                } else if c == 46 && !hasDot {
                    hasDot = true
                    i += 1
                } else if c == 101 || c == 69 {
                    i += 1
                    if i < n && (bytes[i] == 43 || bytes[i] == 45) { i += 1 }
                } else {
                    break
                }
            }
            guard let str = String(bytes: bytes[start..<i], encoding: .utf8) else { return nil }
            return Double(str)
        }

        func readFlag() -> Double? {
            skipSep()
            guard i < n else { return nil }
            let c = bytes[i]
            if c == 48 || c == 49 {
                i += 1
                return c == 49 ? 1.0 : 0.0
            }
            return readNumber()
        }

        var cur = SIMD2<Double>.zero
        var startPt = SIMD2<Double>.zero
        var lastCtrl: SIMD2<Double>? = nil
        var lastCmd: UInt8 = 0
        var activeCmd: UInt8 = 0

        while i < n {
            skipSep()
            guard i < n else { break }
            let c = bytes[i]
            if (c >= 65 && c <= 90) || (c >= 97 && c <= 122) {
                activeCmd = c
                i += 1
            } else if activeCmd == 0 {
                break
            }

            let rel = (activeCmd >= 97)
            let upper = rel ? (activeCmd - 32) : activeCmd

            switch upper {
            case 77: // M/m
                guard let x = readNumber(), let y = readNumber() else { activeCmd = 0; break }
                finishRing()
                cur = rel ? (cur + SIMD2(x, y)) : SIMD2(x, y)
                startPt = cur
                appendPoint(cur)
                lastCtrl = nil
                lastCmd = activeCmd
                // Subsequent coordinate pairs after M/m are implicit L/l
                activeCmd = rel ? 108 : 76

            case 76: // L/l
                guard let x = readNumber(), let y = readNumber() else { activeCmd = 0; break }
                cur = rel ? (cur + SIMD2(x, y)) : SIMD2(x, y)
                appendPoint(cur)
                lastCtrl = nil
                lastCmd = activeCmd

            case 72: // H/h
                guard let x = readNumber() else { activeCmd = 0; break }
                cur.x = rel ? (cur.x + x) : x
                appendPoint(cur)
                lastCtrl = nil
                lastCmd = activeCmd

            case 86: // V/v
                guard let y = readNumber() else { activeCmd = 0; break }
                cur.y = rel ? (cur.y + y) : y
                appendPoint(cur)
                lastCtrl = nil
                lastCmd = activeCmd

            case 67: // C/c cubic bezier
                guard let x1 = readNumber(), let y1 = readNumber(),
                      let x2 = readNumber(), let y2 = readNumber(),
                      let x3 = readNumber(), let y3 = readNumber() else { activeCmd = 0; break }
                let p0 = cur
                let p1 = rel ? (p0 + SIMD2(x1, y1)) : SIMD2(x1, y1)
                let p2 = rel ? (p0 + SIMD2(x2, y2)) : SIMD2(x2, y2)
                let p3 = rel ? (p0 + SIMD2(x3, y3)) : SIMD2(x3, y3)
                sampleCubic(p0, p1, p2, p3, into: appendPoint)
                cur = p3
                lastCtrl = p2
                lastCmd = activeCmd

            case 83: // S/s smooth cubic
                guard let x2 = readNumber(), let y2 = readNumber(),
                      let x3 = readNumber(), let y3 = readNumber() else { activeCmd = 0; break }
                let p0 = cur
                let prevUpper = lastCmd >= 97 ? lastCmd - 32 : lastCmd
                let p1 = (prevUpper == 67 || prevUpper == 83), lc = lastCtrl
                let ctrl1 = (p1 && lc != nil) ? (p0 * 2.0 - lc!) : p0
                let p2 = rel ? (p0 + SIMD2(x2, y2)) : SIMD2(x2, y2)
                let p3 = rel ? (p0 + SIMD2(x3, y3)) : SIMD2(x3, y3)
                sampleCubic(p0, ctrl1, p2, p3, into: appendPoint)
                cur = p3
                lastCtrl = p2
                lastCmd = activeCmd

            case 81: // Q/q quadratic bezier
                guard let x1 = readNumber(), let y1 = readNumber(),
                      let x2 = readNumber(), let y2 = readNumber() else { activeCmd = 0; break }
                let p0 = cur
                let p1 = rel ? (p0 + SIMD2(x1, y1)) : SIMD2(x1, y1)
                let p2 = rel ? (p0 + SIMD2(x2, y2)) : SIMD2(x2, y2)
                sampleQuad(p0, p1, p2, into: appendPoint)
                cur = p2
                lastCtrl = p1
                lastCmd = activeCmd

            case 84: // T/t smooth quadratic
                guard let x2 = readNumber(), let y2 = readNumber() else { activeCmd = 0; break }
                let p0 = cur
                let prevUpper = lastCmd >= 97 ? lastCmd - 32 : lastCmd
                let ctrl1 = ((prevUpper == 81 || prevUpper == 84) && lastCtrl != nil) ? (p0 * 2.0 - lastCtrl!) : p0
                let p2 = rel ? (p0 + SIMD2(x2, y2)) : SIMD2(x2, y2)
                sampleQuad(p0, ctrl1, p2, into: appendPoint)
                cur = p2
                lastCtrl = ctrl1
                lastCmd = activeCmd

            case 65: // A/a elliptical arc
                guard let rx = readNumber(), let ry = readNumber(),
                      let rotDeg = readNumber(),
                      let largeArc = readFlag(), let sweep = readFlag(),
                      let x = readNumber(), let y = readNumber() else { activeCmd = 0; break }
                let p0 = cur
                let p1 = rel ? (p0 + SIMD2(x, y)) : SIMD2(x, y)
                sampleArc(from: p0, to: p1, rx: abs(rx), ry: abs(ry), xAxisRotDeg: rotDeg, largeArc: largeArc > 0.5, sweep: sweep > 0.5, into: appendPoint)
                cur = p1
                lastCtrl = nil
                lastCmd = activeCmd

            case 90: // Z/z close
                cur = startPt
                finishRing()
                lastCtrl = nil
                lastCmd = activeCmd
                activeCmd = 0

            default:
                activeCmd = 0
            }
        }

        finishRing()
        return rings
    }

    private static func sampleCubic(_ p0: SIMD2<Double>, _ p1: SIMD2<Double>, _ p2: SIMD2<Double>, _ p3: SIMD2<Double>, into emit: (SIMD2<Double>) -> Void) {
        let steps = 10
        for s in 1...steps {
            let t = Double(s) / Double(steps)
            let mt = 1.0 - t
            let pt = p0 * (mt * mt * mt)
                + p1 * (3.0 * mt * mt * t)
                + p2 * (3.0 * mt * t * t)
                + p3 * (t * t * t)
            emit(pt)
        }
    }

    private static func sampleQuad(_ p0: SIMD2<Double>, _ p1: SIMD2<Double>, _ p2: SIMD2<Double>, into emit: (SIMD2<Double>) -> Void) {
        let steps = 8
        for s in 1...steps {
            let t = Double(s) / Double(steps)
            let mt = 1.0 - t
            let pt = p0 * (mt * mt) + p1 * (2.0 * mt * t) + p2 * (t * t)
            emit(pt)
        }
    }

    private static func sampleArc(
        from p0: SIMD2<Double>,
        to p1: SIMD2<Double>,
        rx rxIn: Double,
        ry ryIn: Double,
        xAxisRotDeg: Double,
        largeArc: Bool,
        sweep: Bool,
        into emit: (SIMD2<Double>) -> Void
    ) {
        guard rxIn > 1e-6, ryIn > 1e-6, simd_length(p1 - p0) > 1e-6 else {
            emit(p1)
            return
        }
        let phi = xAxisRotDeg * .pi / 180.0
        let cPhi = cos(phi), sPhi = sin(phi)
        let dx2 = (p0.x - p1.x) * 0.5
        let dy2 = (p0.y - p1.y) * 0.5
        let x1p = cPhi * dx2 + sPhi * dy2
        let y1p = -sPhi * dx2 + cPhi * dy2

        var rx = rxIn, ry = ryIn
        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1.0 {
            let s = sqrt(lambda)
            rx *= s; ry *= s
        }

        let rx2 = rx * rx, ry2 = ry * ry
        let num = max(0.0, rx2 * ry2 - rx2 * y1p * y1p - ry2 * x1p * x1p)
        let den = max(1e-12, rx2 * y1p * y1p + ry2 * x1p * x1p)
        let coef = sqrt(num / den) * (largeArc == sweep ? -1.0 : 1.0)
        let cxp = coef * (rx * y1p / ry)
        let cyp = coef * (-ry * x1p / rx)

        let cx = cPhi * cxp - sPhi * cyp + (p0.x + p1.x) * 0.5
        let cy = sPhi * cxp + cPhi * cyp + (p0.y + p1.y) * 0.5

        func vecAngle(_ u: SIMD2<Double>, _ v: SIMD2<Double>) -> Double {
            let dotVal = max(-1.0, min(1.0, simd_dot(u, v) / max(1e-12, simd_length(u) * simd_length(v))))
            let sign = (u.x * v.y - u.y * v.x) < 0 ? -1.0 : 1.0
            return sign * acos(dotVal)
        }

        let vStart = SIMD2((x1p - cxp) / rx, (y1p - cyp) / ry)
        let vEnd = SIMD2((-x1p - cxp) / rx, (-y1p - cyp) / ry)
        let theta1 = vecAngle(SIMD2(1, 0), vStart)
        var dTheta = vecAngle(vStart, vEnd)
        if !sweep && dTheta > 0 { dTheta -= 2.0 * .pi }
        if sweep && dTheta < 0 { dTheta += 2.0 * .pi }

        let steps = max(6, Int(ceil(abs(dTheta) / (.pi / 12.0))))
        for s in 1...steps {
            let th = theta1 + dTheta * (Double(s) / Double(steps))
            let ex = rx * cos(th)
            let ey = ry * sin(th)
            let x = cPhi * ex - sPhi * ey + cx
            let y = sPhi * ex + cPhi * ey + cy
            emit(SIMD2(x, y))
        }
    }
}
