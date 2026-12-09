import CoreGraphics
import CoreText
import Foundation
import simd

public enum Text3DBuilder {
    /// Extracts crisp 2D closed contours (in mm, centered at `(0, 0)`) from any multi-line string using macOS CoreText.
    public static func extractContours(
        text: String,
        fontStyle: TextFontStyle,
        sizeMM: Double
    ) -> (contours: [[SIMD2<Double>]], widthMM: Double, heightMM: Double) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], 0, 0) }

        let targetCapHeight = max(2.0, sizeMM)
        // Use a large reference font point size for high-precision glyph curves, then scale cleanly to exact mm!
        let refPtSize: CGFloat = 100.0
        let font = CTFontCreateWithName(fontStyle.postScriptName as CFString, refPtSize, nil)
        let capH = max(10.0, Double(CTFontGetCapHeight(font)))
        let scale = targetCapHeight / capH
        let lineSpacing = targetCapHeight * 1.28

        let lines = trimmed.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !lines.isEmpty else { return ([], 0, 0) }

        var allContours: [[SIMD2<Double>]] = []
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity

        for (lineIdx, lineStr) in lines.enumerated() {
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font
            ]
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
                    let glyphPolys = flattenCGPath(path, scale: scale)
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

    /// Builds a guaranteed-watertight standalone 3D text solid centered at `(0, 0, 0)` along Z (with optional base plaque).
    public static func buildStandaloneSolid(spec: Text3DSpec) -> ManifoldSolid {
        let extracted = extractContours(text: spec.text, fontStyle: spec.fontStyle, sizeMM: spec.sizeMM)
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
