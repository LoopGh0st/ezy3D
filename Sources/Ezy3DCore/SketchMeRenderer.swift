import CoreGraphics
import CoreText
import Foundation
import ImageIO
import simd
import UniformTypeIdentifiers

// MARK: - Reference Image Importer (PNG / JPEG / HEIC / WebP -> Compact Self-Contained SketchReferenceImage)

public enum SketchImageCodec {
    /// Decodes any macOS-supported image format (`PNG`, `JPEG`, `HEIC`, `TIFF`, `WebP`, `GIF`),
    /// optionally downscales so the longest edge is `<= maxEdgePx`, and packages it as a `SketchReferenceImage`.
    public static func makeReferenceImage(
        from rawData: Data,
        fileName: String,
        targetWidthMM: Double = 80.0,
        maxEdgePx: Int = 1400,
        isSnapshotFrom3D: Bool = false
    ) -> SketchReferenceImage? {
        guard let source = CGImageSourceCreateWithData(rawData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        let origW = cgImage.width
        let origH = cgImage.height
        guard origW > 0, origH > 0 else { return nil }

        let finalImage: CGImage
        let finalW: Int
        let finalH: Int
        let longest = max(origW, origH)
        if longest > maxEdgePx {
            let scale = Double(maxEdgePx) / Double(longest)
            finalW = max(1, Int((Double(origW) * scale).rounded()))
            finalH = max(1, Int((Double(origH) * scale).rounded()))
            if let resized = resizeCGImage(cgImage, width: finalW, height: finalH) {
                finalImage = resized
            } else {
                finalImage = cgImage
            }
        } else {
            finalImage = cgImage
            finalW = origW
            finalH = origH
        }

        // Encode as compact JPEG (or PNG if 3D snapshot / alpha transparency)
        let hasAlpha = finalImage.alphaInfo != .none && finalImage.alphaInfo != .noneSkipFirst && finalImage.alphaInfo != .noneSkipLast
        let encodedData: Data
        let mimeType: String
        if isSnapshotFrom3D || hasAlpha, let png = encodePNG(finalImage) {
            encodedData = png
            mimeType = "image/png"
        } else if let jpg = encodeJPEG(finalImage, quality: 0.84) {
            encodedData = jpg
            mimeType = "image/jpeg"
        } else if let png = encodePNG(finalImage) {
            encodedData = png
            mimeType = "image/png"
        } else {
            return nil
        }

        let aspect = Double(finalH) / Double(finalW)
        let widthMM = max(10.0, targetWidthMM)
        let heightMM = max(10.0, widthMM * aspect)

        return SketchReferenceImage(
            fileName: fileName.isEmpty ? "Reference Image" : fileName,
            mimeType: mimeType,
            imageDataBase64: encodedData.base64EncodedString(),
            pixelWidth: finalW,
            pixelHeight: finalH,
            centerMM: .zero,
            widthMM: widthMM,
            heightMM: heightMM,
            opacity: isSnapshotFrom3D ? 0.65 : 0.55,
            isSnapshotFrom3D: isSnapshotFrom3D
        )
    }

    public static func decodeCGImage(from ref: SketchReferenceImage) -> CGImage? {
        guard let data = ref.decodedData,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    public static func encodePNG(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    public static func encodeJPEG(_ image: CGImage, quality: Double = 0.85) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let opts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, image, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    private static func resizeCGImage(_ img: CGImage, width: Int, height: Int) -> CGImage? {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }
}

// MARK: - Rendered Export Package (Shared by MCP `get_sketch` & Multimodal ezy3D AI!)

public struct SketchRenderedSheet: Sendable {
    public var title: String
    public var viewTag: String
    public var pngData: Data
    public var width: Int
    public var height: Int

    public init(title: String, viewTag: String, pngData: Data, width: Int, height: Int) {
        self.title = title
        self.viewTag = viewTag
        self.pngData = pngData
        self.width = width
        self.height = height
    }
}

public struct SketchExportPackage: Sendable {
    public var blueprintJSON: String
    public var sheets: [SketchRenderedSheet]

    public init(blueprintJSON: String, sheets: [SketchRenderedSheet]) {
        self.blueprintJSON = blueprintJSON
        self.sheets = sheets
    }
}

// MARK: - Headless CoreGraphics Studio Renderer (Assembly Overview + 3D Angled + Per-View Orthographic Sheets)

public enum SketchMeRenderer {
    /// Generates the complete multimodal export package (exact mm JSON blueprint + Assembly 3D Angled Overview PNG
    /// + annotated per-view PNGs including calibrated reference photos!).
    public static func buildExportPackage(
        document: SketchDocument,
        sketchNameFilter: String? = nil,
        viewMode: String = "all",
        includeImages: Bool = true,
        width: Int = 960,
        height: Int = 640
    ) -> SketchExportPackage {
        let blueprintJSON = SketchBlueprintSerializer.serializeJSON(document: document)
        guard includeImages else {
            return SketchExportPackage(blueprintJSON: blueprintJSON, sheets: [])
        }

        if document.studioMode == .free2D {
            return buildFree2DExportPackage(
                document: document,
                blueprintJSON: blueprintJSON,
                viewMode: viewMode,
                width: width,
                height: height
            )
        }

        let lowerMode = viewMode.lowercased()
        var sheets: [SketchRenderedSheet] = []

        let filteredSketches: [SketchLayer]
        if let filter = sketchNameFilter?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !filter.isEmpty {
            let matches = document.sketches.filter { $0.name.lowercased().contains(filter) }
            filteredSketches = matches.isEmpty ? document.sketches : matches
        } else {
            filteredSketches = document.sketches
        }

        // 1. Always render the Assembly & 3D Angled Overview Sheet when requested ("overview" or "all")
        if lowerMode == "overview" || lowerMode == "all" || lowerMode == "angled" {
            if let png = renderAssemblyOverviewPNG(document: document, width: width, height: height) {
                sheets.append(SketchRenderedSheet(
                    title: "Assembly 3D Angled & Connections Overview",
                    viewTag: "overview",
                    pngData: png,
                    width: width,
                    height: height
                ))
            }
        }

        // 2. Render per-view annotated sheets (including reference photos!)
        if lowerMode != "overview" && lowerMode != "angled" {
            let specificPlane = SketchViewPlane(rawValue: lowerMode)
            var renderedCount = 0
            let maxViewSheets = 6
            for sketch in filteredSketches where sketch.isVisible {
                let planesToRender: [SketchViewPlane]
                if let p = specificPlane {
                    planesToRender = [p]
                } else {
                    planesToRender = sketch.activePlanes
                }
                for plane in planesToRender {
                    guard renderedCount < maxViewSheets else { break }
                    if let png = renderViewPNG(
                        sketch: sketch,
                        plane: plane,
                        document: document,
                        width: max(640, width * 4 / 5),
                        height: max(480, height * 4 / 5)
                    ) {
                        sheets.append(SketchRenderedSheet(
                            title: "\(sketch.name) · \(plane.displayName) View",
                            viewTag: "\(sketch.name)_\(plane.rawValue)",
                            pngData: png,
                            width: max(640, width * 4 / 5),
                            height: max(480, height * 4 / 5)
                        ))
                        renderedCount += 1
                    }
                }
            }
        }

        return SketchExportPackage(blueprintJSON: blueprintJSON, sheets: sheets)
    }

    // MARK: - 1. Assembly Overview Sheet (Left: 3D Angled Multi-Sketch View · Right: Sketch Cards & Connection Legend)

    public static func renderAssemblyOverviewPNG(
        document: SketchDocument,
        width: Int = 960,
        height: Int = 640
    ) -> Data? {
        let w = max(320, width)
        let h = max(240, height)
        guard let ctx = makeContext(width: w, height: h) else { return nil }

        // Dark studio canvas background
        ctx.setFillColor(CGColor(red: 0.095, green: 0.102, blue: 0.122, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        // Header bar
        let headerH: CGFloat = 44
        ctx.setFillColor(CGColor(red: 0.13, green: 0.14, blue: 0.17, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: CGFloat(h) - headerH, width: CGFloat(w), height: headerH))
        drawText(
            ctx,
            "ezy3D Sketch Me · 2.5D (Beta) Multi-Sketch Assembly Blueprint",
            at: CGPoint(x: 18, y: CGFloat(h) - 29),
            size: 15,
            bold: true,
            color: CGColor(red: 0.96, green: 0.97, blue: 1.0, alpha: 1.0)
        )
        let statsStr = "\(document.sketches.count) sketch\(document.sketches.count == 1 ? "" : "es") · \(document.totalItemCount) items · \(document.connections.count) connections · \(document.totalReferenceImageCount) images"
        drawText(
            ctx,
            statsStr,
            at: CGPoint(x: CGFloat(w) - 340, y: CGFloat(h) - 28),
            size: 11.5,
            bold: false,
            color: CGColor(red: 0.65, green: 0.72, blue: 0.85, alpha: 1.0)
        )

        // Split: Left 62% = 3D Angled Multi-Sketch Projection, Right 38% = Sketch Cards + Connections Legend
        let splitX = CGFloat(w) * 0.62
        let leftRect = CGRect(x: 14, y: 14, width: splitX - 24, height: CGFloat(h) - headerH - 28)
        let rightRect = CGRect(x: splitX + 4, y: 14, width: CGFloat(w) - splitX - 18, height: CGFloat(h) - headerH - 28)

        drawRoundedPanel(ctx, rect: leftRect, fill: CGColor(red: 0.115, green: 0.124, blue: 0.148, alpha: 1.0))
        drawRoundedPanel(ctx, rect: rightRect, fill: CGColor(red: 0.115, green: 0.124, blue: 0.148, alpha: 1.0))

        // --- LEFT PANEL: 3D Isometric Angled Multi-Sketch Projection ---
        drawText(
            ctx,
            "3D ANGLED MULTI-VIEW PROJECTION",
            at: CGPoint(x: leftRect.minX + 14, y: leftRect.maxY - 22),
            size: 10.5,
            bold: true,
            color: CGColor(red: 0.58, green: 0.68, blue: 0.88, alpha: 1.0)
        )
        drawAngled3DProjection(ctx, document: document, in: leftRect.insetBy(dx: 16, dy: 28))

        // --- RIGHT PANEL: Sketch Cards + Numbered Connection Legend ---
        var cursorY = rightRect.maxY - 24
        drawText(
            ctx,
            "SKETCHES & IMAGES",
            at: CGPoint(x: rightRect.minX + 14, y: cursorY),
            size: 10.5,
            bold: true,
            color: CGColor(red: 0.58, green: 0.68, blue: 0.88, alpha: 1.0)
        )
        cursorY -= 14

        for (idx, sketch) in document.sketches.prefix(5).enumerated() {
            let cardH: CGFloat = 56
            let cardRect = CGRect(x: rightRect.minX + 12, y: cursorY - cardH, width: rightRect.width - 24, height: cardH)
            guard cardRect.minY > rightRect.minY + 120 else { break }
            drawRoundedPanel(ctx, rect: cardRect, fill: CGColor(red: 0.155, green: 0.168, blue: 0.20, alpha: 1.0), corner: 8)

            let rgba = sketch.color.rgba
            ctx.setFillColor(CGColor(red: CGFloat(rgba.x), green: CGFloat(rgba.y), blue: CGFloat(rgba.z), alpha: 1.0))
            ctx.fillEllipse(in: CGRect(x: cardRect.minX + 10, y: cardRect.maxY - 22, width: 10, height: 10))

            drawText(
                ctx,
                "\(idx + 1). \(sketch.name)",
                at: CGPoint(x: cardRect.minX + 26, y: cardRect.maxY - 21),
                size: 12,
                bold: true,
                color: CGColor(red: 0.95, green: 0.96, blue: 1.0, alpha: 1.0)
            )
            let viewsStr = sketch.activePlanes.isEmpty ? "Empty" : sketch.activePlanes.map(\.shortLabel).joined(separator: " · ")
            let imgTag = sketch.imageCount > 0 ? "  [\(sketch.imageCount) img]" : ""
            drawText(
                ctx,
                "\(sketch.items.count) items · \(viewsStr)\(imgTag)",
                at: CGPoint(x: cardRect.minX + 12, y: cardRect.minY + 10),
                size: 10,
                bold: false,
                color: CGColor(red: 0.68, green: 0.74, blue: 0.84, alpha: 1.0)
            )

            // Draw tiny reference image thumbnail if present on this sketch!
            if let firstImg = sketch.referenceImages.values.first, let cg = SketchImageCodec.decodeCGImage(from: firstImg) {
                let thumbRect = CGRect(x: cardRect.maxX - 48, y: cardRect.minY + 8, width: 40, height: 40)
                ctx.saveGState()
                ctx.clip(to: thumbRect)
                ctx.draw(cg, in: thumbRect)
                ctx.restoreGState()
                ctx.setStrokeColor(CGColor(red: 0.45, green: 0.55, blue: 0.75, alpha: 0.8))
                ctx.setLineWidth(1)
                ctx.stroke(thumbRect)
            }
            cursorY -= (cardH + 8)
        }

        cursorY -= 8
        drawText(
            ctx,
            "CONNECTIONS (→)",
            at: CGPoint(x: rightRect.minX + 14, y: cursorY),
            size: 10.5,
            bold: true,
            color: CGColor(red: 0.78, green: 0.52, blue: 0.98, alpha: 1.0)
        )
        cursorY -= 16

        if document.connections.isEmpty {
            drawText(
                ctx,
                "No arrows yet — use Connect (→) to link parts.",
                at: CGPoint(x: rightRect.minX + 14, y: cursorY - 4),
                size: 10,
                bold: false,
                color: CGColor(red: 0.55, green: 0.60, blue: 0.70, alpha: 1.0)
            )
        } else {
            for (i, conn) in document.connections.prefix(7).enumerated() {
                guard cursorY > rightRect.minY + 34 else { break }
                let fromS = document.sketch(id: conn.fromSketchID)?.name ?? "Sketch"
                let toS = document.sketch(id: conn.toSketchID)?.name ?? "Sketch"
                let fromI = document.item(sketchID: conn.fromSketchID, itemID: conn.fromItemID)?.resolvedTitle
                let toI = document.item(sketchID: conn.toSketchID, itemID: conn.toItemID)?.resolvedTitle
                let src = fromI != nil ? "\(fromS):\(fromI!)" : fromS
                let dst = toI != nil ? "\(toS):\(toI!)" : toS
                let line = "[\(i + 1)] \(conn.resolvedLabel(in: document)): \(src) → \(dst)"
                drawText(
                    ctx,
                    String(line.prefix(54)),
                    at: CGPoint(x: rightRect.minX + 14, y: cursorY - 4),
                    size: 10,
                    bold: false,
                    color: CGColor(red: 0.90, green: 0.80, blue: 1.0, alpha: 1.0)
                )
                cursorY -= 16
            }
        }

        let promptTrim = document.globalPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !promptTrim.isEmpty {
            drawText(
                ctx,
                "GOAL: \(String(promptTrim.prefix(52)))",
                at: CGPoint(x: rightRect.minX + 14, y: rightRect.minY + 12),
                size: 10,
                bold: true,
                color: CGColor(red: 0.45, green: 0.88, blue: 0.66, alpha: 1.0)
            )
        }

        guard let outImg = ctx.makeImage() else { return nil }
        return SketchImageCodec.encodePNG(outImg)
    }

    // MARK: - 2. Per-View Annotated Orthographic PNG (Includes Calibrated Reference Image!)

    public static func renderViewPNG(
        sketch: SketchLayer,
        plane: SketchViewPlane,
        document: SketchDocument,
        width: Int = 800,
        height: Int = 560
    ) -> Data? {
        let w = max(320, width)
        let h = max(240, height)
        guard let ctx = makeContext(width: w, height: h) else { return nil }

        ctx.setFillColor(CGColor(red: 0.095, green: 0.102, blue: 0.122, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        let headerH: CGFloat = 38
        ctx.setFillColor(CGColor(red: 0.13, green: 0.14, blue: 0.17, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: CGFloat(h) - headerH, width: CGFloat(w), height: headerH))

        let axes = plane.axisLabels
        drawText(
            ctx,
            "\(sketch.name) · \(plane.displayName.uppercased()) VIEW (U=\(axes.u), V=\(axes.v))",
            at: CGPoint(x: 16, y: CGFloat(h) - 25),
            size: 13.5,
            bold: true,
            color: CGColor(red: 0.96, green: 0.97, blue: 1.0, alpha: 1.0)
        )

        let plotRect = CGRect(x: 16, y: 16, width: CGFloat(w) - 32, height: CGFloat(h) - headerH - 32)

        // Compute 2D millimeter bounds across this sketch's items, reference image, and visible sibling sketches
        var minU = -45.0, maxU = 45.0
        var minV = plane.isSideElevation ? -5.0 : -35.0
        var maxV = plane.isSideElevation ? 65.0 : 35.0
        var hasData = false

        func includeUV(_ a: SIMD2<Double>, _ b: SIMD2<Double>) {
            if !hasData {
                minU = a.x; maxU = b.x; minV = a.y; maxV = b.y
                hasData = true
            } else {
                minU = min(minU, a.x); maxU = max(maxU, b.x)
                minV = min(minV, a.y); maxV = max(maxV, b.y)
            }
        }

        if let refImg = sketch.referenceImage(for: plane), refImg.isVisible {
            let half = SIMD2(refImg.widthMM * 0.5, refImg.heightMM * 0.5)
            includeUV(refImg.centerMM - half, refImg.centerMM + half)
        }
        for s in document.sketches where s.isVisible {
            let offUV = plane.project(point3D: s.offsetMM - sketch.offsetMM)
            for it in s.items(on: plane) {
                let b = it.geometry.bounds2D
                includeUV(b.min + offUV, b.max + offUV)
            }
        }

        let spanU = max(24.0, (maxU - minU) * 1.28)
        let spanV = max(24.0, (maxV - minV) * 1.28)
        let midU = (minU + maxU) * 0.5
        let midV = (minV + maxV) * 0.5
        let pxPerMM = min(Double(plotRect.width) / spanU, Double(plotRect.height) / spanV)

        func toCanvas(_ uv: SIMD2<Double>) -> CGPoint {
            CGPoint(
                x: plotRect.midX + CGFloat((uv.x - midU) * pxPerMM),
                y: plotRect.midY + CGFloat((uv.y - midV) * pxPerMM)
            )
        }

        ctx.saveGState()
        ctx.clip(to: plotRect)

        // 1. Subtle 10 mm grid + origin axes
        let gridStep = pxPerMM < 3.5 ? 20.0 : (pxPerMM < 7.0 ? 10.0 : 5.0)
        let gStartU = floor((midU - Double(plotRect.width) * 0.5 / pxPerMM) / gridStep) * gridStep
        let gEndU = ceil((midU + Double(plotRect.width) * 0.5 / pxPerMM) / gridStep) * gridStep
        let gStartV = floor((midV - Double(plotRect.height) * 0.5 / pxPerMM) / gridStep) * gridStep
        let gEndV = ceil((midV + Double(plotRect.height) * 0.5 / pxPerMM) / gridStep) * gridStep

        ctx.setLineWidth(0.75)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))
        var u = gStartU
        while u <= gEndU {
            let x = toCanvas(SIMD2(u, 0)).x
            ctx.move(to: CGPoint(x: x, y: plotRect.minY))
            ctx.addLine(to: CGPoint(x: x, y: plotRect.maxY))
            u += gridStep
        }
        var v = gStartV
        while v <= gEndV {
            let y = toCanvas(SIMD2(0, v)).y
            ctx.move(to: CGPoint(x: plotRect.minX, y: y))
            ctx.addLine(to: CGPoint(x: plotRect.maxX, y: y))
            v += gridStep
        }
        ctx.strokePath()

        // Bed / Origin axis lines
        let origin = toCanvas(.zero)
        ctx.setLineWidth(1.2)
        ctx.setStrokeColor(CGColor(red: 0.90, green: 0.35, blue: 0.35, alpha: 0.35))
        ctx.move(to: CGPoint(x: plotRect.minX, y: origin.y))
        ctx.addLine(to: CGPoint(x: plotRect.maxX, y: origin.y))
        ctx.strokePath()
        ctx.setStrokeColor(CGColor(red: 0.35, green: 0.82, blue: 0.48, alpha: 0.35))
        ctx.move(to: CGPoint(x: origin.x, y: plotRect.minY))
        ctx.addLine(to: CGPoint(x: origin.x, y: plotRect.maxY))
        ctx.strokePath()

        // 2. Reference Image Underlay (calibrated to exact real-world millimeters!)
        if let refImg = sketch.referenceImage(for: plane), refImg.isVisible,
           let cgImg = SketchImageCodec.decodeCGImage(from: refImg) {
            let cPt = toCanvas(refImg.centerMM)
            let drawW = CGFloat(refImg.widthMM * pxPerMM)
            let drawH = CGFloat(refImg.heightMM * pxPerMM)
            ctx.saveGState()
            ctx.setAlpha(CGFloat(refImg.opacity))
            ctx.translateBy(x: cPt.x, y: cPt.y)
            ctx.rotate(by: CGFloat(-refImg.rotationDeg * .pi / 180.0))
            if refImg.flipHorizontal {
                ctx.scaleBy(x: -1, y: 1)
            }
            ctx.draw(cgImg, in: CGRect(x: -drawW * 0.5, y: -drawH * 0.5, width: drawW, height: drawH))
            ctx.restoreGState()
        }

        // 3. Draw Other Visible Sketches (Ghosted)
        for other in document.sketches where other.isVisible && other.id != sketch.id {
            let offUV = plane.project(point3D: other.offsetMM - sketch.offsetMM)
            for item in other.items(on: plane) {
                drawSketchItem2D(ctx, item: item, offsetUV: offUV, toCanvas: toCanvas, pxPerMM: pxPerMM, alpha: 0.32, showLabel: false)
            }
        }

        // 4. Draw Active Sketch Items (Crisp & Labeled)
        for item in sketch.items(on: plane) {
            drawSketchItem2D(ctx, item: item, offsetUV: .zero, toCanvas: toCanvas, pxPerMM: pxPerMM, alpha: 1.0, showLabel: true)
        }

        // 5. Draw Connection Arrows relevant to this view
        for (idx, conn) in document.connections.enumerated() {
            guard let fromS = document.sketch(id: conn.fromSketchID),
                  let toS = document.sketch(id: conn.toSketchID) else { continue }
            let fromItem = document.item(sketchID: conn.fromSketchID, itemID: conn.fromItemID)
            let toItem = document.item(sketchID: conn.toSketchID, itemID: conn.toItemID)
            let relevant = (conn.viewPlane == plane)
                || (fromItem?.plane == plane)
                || (toItem?.plane == plane)
            guard relevant else { continue }

            let p1World = fromS.worldPoint3D(for: conn.fromItemID) - sketch.offsetMM
            let p2World = toS.worldPoint3D(for: conn.toItemID) - sketch.offsetMM
            let ptA = toCanvas(plane.project(point3D: p1World))
            let ptB = toCanvas(plane.project(point3D: p2World))
            drawArrow(
                ctx,
                from: ptA,
                to: ptB,
                label: "[\(idx + 1)] \(conn.resolvedLabel(in: document))",
                color: CGColor(red: 0.78, green: 0.44, blue: 1.0, alpha: 0.95)
            )
        }

        ctx.restoreGState()

        // Scale bar bottom-left
        let barMM: Double = gridStep * 2.0
        let barPx = CGFloat(barMM * pxPerMM)
        let bx = plotRect.minX + 14
        let by = plotRect.minY + 14
        ctx.setStrokeColor(CGColor(red: 0.9, green: 0.94, blue: 1.0, alpha: 0.85))
        ctx.setLineWidth(2.0)
        ctx.move(to: CGPoint(x: bx, y: by))
        ctx.addLine(to: CGPoint(x: bx + barPx, y: by))
        ctx.strokePath()
        drawText(
            ctx,
            String(format: "%.0f mm", barMM),
            at: CGPoint(x: bx + barPx + 6, y: by - 4),
            size: 10.5,
            bold: true,
            color: CGColor(red: 0.9, green: 0.94, blue: 1.0, alpha: 0.85)
        )

        guard let outImg = ctx.makeImage() else { return nil }
        return SketchImageCodec.encodePNG(outImg)
    }

    // MARK: - Isometric 3D Angled Drawing Helper

    private static func drawAngled3DProjection(
        _ ctx: CGContext,
        document: SketchDocument,
        in rect: CGRect
    ) {
        let az = -0.64
        let el = 0.46
        let cosA = cos(az), sinA = sin(az)
        let cosE = cos(el), sinE = sin(el)

        func projectRaw(_ p: SIMD3<Double>) -> SIMD2<Double> {
            let x1 = p.x * cosA - p.y * sinA
            let y1 = p.x * sinA + p.y * cosA
            let sx = x1
            let sy = p.z * cosE - y1 * sinE
            return SIMD2(sx, sy)
        }

        // Gather all 3D corners to fit cleanly inside `rect`
        var allPts: [SIMD2<Double>] = []
        for sketch in document.sketches where sketch.isVisible {
            let lb = sketch.estimatedLocalBounds3D()
            let mn = lb.min + sketch.offsetMM
            let mx = lb.max + sketch.offsetMM
            for x in [mn.x, mx.x] {
                for y in [mn.y, mx.y] {
                    for z in [mn.z, mx.z] {
                        allPts.append(projectRaw(SIMD3(x, y, z)))
                    }
                }
            }
        }
        if allPts.isEmpty {
            allPts = [SIMD2(-40, -30), SIMD2(40, 30)]
        }

        var mn2 = allPts[0], mx2 = allPts[0]
        for p in allPts {
            mn2 = SIMD2(min(mn2.x, p.x), min(mn2.y, p.y))
            mx2 = SIMD2(max(mx2.x, p.x), max(mx2.y, p.y))
        }
        let spanX = max(20.0, (mx2.x - mn2.x) * 1.28)
        let spanY = max(20.0, (mx2.y - mn2.y) * 1.28)
        let mid2 = (mn2 + mx2) * 0.5
        let scale = min(Double(rect.width) / spanX, Double(rect.height) / spanY)

        func toScreen(_ p3: SIMD3<Double>) -> CGPoint {
            let p2 = projectRaw(p3)
            return CGPoint(
                x: rect.midX + CGFloat((p2.x - mid2.x) * scale),
                y: rect.midY + CGFloat((p2.y - mid2.y) * scale)
            )
        }

        // Draw each sketch's 3D bounding wireframe & projected 2D items on every face!
        for sketch in document.sketches where sketch.isVisible {
            let lb = sketch.estimatedLocalBounds3D()
            let off = sketch.offsetMM
            let mn = lb.min + off
            let mx = lb.max + off
            let rgba = sketch.color.rgba

            // Bounding box wireframe
            let corners = [
                SIMD3(mn.x, mn.y, mn.z), SIMD3(mx.x, mn.y, mn.z),
                SIMD3(mx.x, mx.y, mn.z), SIMD3(mn.x, mx.y, mn.z),
                SIMD3(mn.x, mn.y, mx.z), SIMD3(mx.x, mn.y, mx.z),
                SIMD3(mx.x, mx.y, mx.z), SIMD3(mn.x, mx.y, mx.z)
            ].map(toScreen)
            let edges = [(0,1),(1,2),(2,3),(3,0),(4,5),(5,6),(6,7),(7,4),(0,4),(1,5),(2,6),(3,7)]
            ctx.setStrokeColor(CGColor(red: CGFloat(rgba.x), green: CGFloat(rgba.y), blue: CGFloat(rgba.z), alpha: 0.34))
            ctx.setLineWidth(1.0)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            for (a, b) in edges {
                ctx.move(to: corners[a])
                ctx.addLine(to: corners[b])
            }
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])

            // Sketch name tag above box
            let topAnchor = toScreen(SIMD3((mn.x + mx.x) * 0.5, (mn.y + mx.y) * 0.5, mx.z + 3.0))
            drawText(
                ctx,
                sketch.name,
                at: CGPoint(x: topAnchor.x - 24, y: topAnchor.y + 4),
                size: 10.5,
                bold: true,
                color: CGColor(red: CGFloat(rgba.x), green: CGFloat(rgba.y), blue: CGFloat(rgba.z), alpha: 0.95)
            )

            // Project each 2D item onto its 3D face plane!
            for item in sketch.items {
                let sampled = item.geometry.sampledOutline(circleSegments: 28)
                guard sampled.points.count >= 2 else { continue }
                let depth = sketch.faceDepthAlongNormal(for: item.plane, localBounds: lb) + item.planeOffsetMM
                let pts3 = sampled.points.map { item.plane.point3D(uv: $0, depthAlongNormal: depth) + off }
                let scr = pts3.map(toScreen)

                let c = item.kind.colorRGBA
                ctx.setStrokeColor(CGColor(red: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: 0.95))
                ctx.setFillColor(CGColor(red: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: item.kind == .solid ? 0.16 : 0.12))
                ctx.setLineWidth(item.kind == .hinge ? 2.6 : 1.7)
                if item.kind == .hole { ctx.setLineDash(phase: 0, lengths: [4, 3]) }

                ctx.beginPath()
                ctx.move(to: scr[0])
                for p in scr.dropFirst() { ctx.addLine(to: p) }
                if sampled.isClosed {
                    ctx.closePath()
                    ctx.drawPath(using: .fillStroke)
                } else {
                    ctx.strokePath()
                }
                ctx.setLineDash(phase: 0, lengths: [])
            }
        }

        // Draw 3D Cross-Sketch Connection Arrows!
        for (idx, conn) in document.connections.enumerated() {
            guard let fromS = document.sketch(id: conn.fromSketchID),
                  let toS = document.sketch(id: conn.toSketchID) else { continue }
            let pA = toScreen(fromS.worldPoint3D(for: conn.fromItemID))
            let pB = toScreen(toS.worldPoint3D(for: conn.toItemID))
            drawArrow(
                ctx,
                from: pA,
                to: pB,
                label: "[\(idx + 1)] \(conn.resolvedLabel(in: document))",
                color: CGColor(red: 0.80, green: 0.45, blue: 1.0, alpha: 0.98)
            )
        }
    }

    // MARK: - 2D Item & Arrow Drawing Primitives

    private static func drawSketchItem2D(
        _ ctx: CGContext,
        item: SketchItem,
        offsetUV: SIMD2<Double>,
        toCanvas: (SIMD2<Double>) -> CGPoint,
        pxPerMM: Double,
        alpha: CGFloat,
        showLabel: Bool
    ) {
        let sampled = item.geometry.sampledOutline(circleSegments: 36)
        guard !sampled.points.isEmpty else { return }
        let pts = sampled.points.map { toCanvas($0 + offsetUV) }
        let c = item.kind.colorRGBA
        let strokeCol = CGColor(red: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: alpha)
        let fillCol = CGColor(red: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: alpha * 0.16)

        ctx.saveGState()
        ctx.setStrokeColor(strokeCol)
        ctx.setFillColor(fillCol)
        ctx.setLineWidth(item.kind == .hinge ? 3.0 : 2.0)

        if item.kind == .hole {
            ctx.setLineDash(phase: 0, lengths: [6, 4])
        } else if item.kind == .solid && item.solidMode == .carve {
            ctx.setLineDash(phase: 0, lengths: [8, 3, 2, 3])
        }

        ctx.beginPath()
        ctx.move(to: pts[0])
        for p in pts.dropFirst() { ctx.addLine(to: p) }
        if sampled.isClosed {
            ctx.closePath()
            ctx.drawPath(using: .fillStroke)
        } else {
            ctx.strokePath()
        }
        ctx.setLineDash(phase: 0, lengths: [])

        // Semantic icon accents (screw thread rings, gear teeth indicator, center crosshair)
        let centerPt = toCanvas(item.geometry.center2D + offsetUV)
        if item.kind == .screwHole || item.kind == .screw {
            let rPx = max(4.0, CGFloat(item.effectiveDiameterMM * 0.5 * pxPerMM))
            ctx.setLineWidth(1.2)
            ctx.setLineDash(phase: 0, lengths: [3, 2])
            ctx.strokeEllipse(in: CGRect(x: centerPt.x - rPx * 0.72, y: centerPt.y - rPx * 0.72, width: rPx * 1.44, height: rPx * 1.44))
            ctx.setLineDash(phase: 0, lengths: [])
            // Crosshair
            ctx.move(to: CGPoint(x: centerPt.x - 5, y: centerPt.y))
            ctx.addLine(to: CGPoint(x: centerPt.x + 5, y: centerPt.y))
            ctx.move(to: CGPoint(x: centerPt.x, y: centerPt.y - 5))
            ctx.addLine(to: CGPoint(x: centerPt.x, y: centerPt.y + 5))
            ctx.strokePath()
        } else if item.kind == .gear {
            let rPx = max(6.0, CGFloat(Double(item.gearTeeth) * item.gearModuleMM * 0.5 * pxPerMM))
            let ticks = min(36, max(8, item.gearTeeth))
            ctx.setLineWidth(1.5)
            for i in 0..<ticks {
                let a = (Double(i) / Double(ticks)) * .pi * 2.0
                ctx.move(to: CGPoint(x: centerPt.x + CGFloat(cos(a)) * (rPx - 3), y: centerPt.y + CGFloat(sin(a)) * (rPx - 3)))
                ctx.addLine(to: CGPoint(x: centerPt.x + CGFloat(cos(a)) * (rPx + 4), y: centerPt.y + CGFloat(sin(a)) * (rPx + 4)))
            }
            ctx.strokePath()
        }

        if showLabel {
            drawText(
                ctx,
                item.resolvedTitle,
                at: CGPoint(x: centerPt.x + 6, y: centerPt.y + 6),
                size: 10.5,
                bold: true,
                color: strokeCol
            )
        }
        ctx.restoreGState()
    }

    private static func drawArrow(
        _ ctx: CGContext,
        from a: CGPoint,
        to b: CGPoint,
        label: String,
        color: CGColor
    ) {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let len = hypot(dx, dy)
        guard len > 4 else { return }

        ctx.saveGState()
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(2.2)

        // Slight quadratic curve so overlapping arrows remain readable
        let mid = CGPoint(x: (a.x + b.x) * 0.5 - dy * 0.12, y: (a.y + b.y) * 0.5 + dx * 0.12)
        ctx.move(to: a)
        ctx.addQuadCurve(to: b, control: mid)
        ctx.strokePath()

        // Arrowhead at `b`
        let ang = atan2(b.y - mid.y, b.x - mid.x)
        let headLen: CGFloat = 10.0
        let spread: CGFloat = 0.44
        let p1 = CGPoint(x: b.x - headLen * cos(ang - spread), y: b.y - headLen * sin(ang - spread))
        let p2 = CGPoint(x: b.x - headLen * cos(ang + spread), y: b.y - headLen * sin(ang + spread))
        ctx.beginPath()
        ctx.move(to: b)
        ctx.addLine(to: p1)
        ctx.addLine(to: p2)
        ctx.closePath()
        ctx.fillPath()

        // Label badge near curve midpoint
        drawText(ctx, label, at: CGPoint(x: mid.x + 4, y: mid.y + 4), size: 10, bold: true, color: color)
        ctx.restoreGState()
    }

    private static func drawRoundedPanel(
        _ ctx: CGContext,
        rect: CGRect,
        fill: CGColor,
        corner: CGFloat = 12
    ) {
        let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(fill)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))
        ctx.setLineWidth(1)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawText(
        _ ctx: CGContext,
        _ text: String,
        at point: CGPoint,
        size: CGFloat,
        bold: Bool,
        color: CGColor
    ) {
        let fontName = (bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString
        let font = CTFontCreateWithName(fontName, size, nil)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color
        ]
        guard let attrStr = CFAttributedStringCreate(nil, text as CFString, attrs as CFDictionary) else { return }
        let line = CTLineCreateWithAttributedString(attrStr)
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = point
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: - 2D Free Sketch Multi-Side Storyboard & Side Sheet Renderer

    private static func buildFree2DExportPackage(
        document: SketchDocument,
        blueprintJSON: String,
        viewMode: String,
        width: Int,
        height: Int
    ) -> SketchExportPackage {
        let lowerMode = viewMode.lowercased()
        let pad = document.free2D
        var sheets: [SketchRenderedSheet] = []

        if lowerMode == "overview" || lowerMode == "all" || lowerMode == "angled" {
            if let png = renderFree2DStoryboardPNG(document: document, width: width, height: height) {
                sheets.append(SketchRenderedSheet(
                    title: "2D Free Sketch · All Sides Overview",
                    viewTag: "2d_overview",
                    pngData: png,
                    width: width,
                    height: height
                ))
            }
        }

        if lowerMode != "overview" && lowerMode != "angled" {
            let specificPlane = SketchViewPlane(rawValue: lowerMode)
            let planes: [SketchViewPlane]
            if let p = specificPlane {
                planes = [p]
            } else {
                planes = pad.drawnSides
            }
            for plane in planes.prefix(6) {
                let sheet = pad.sheet(for: plane)
                let sideW = max(640, width * 4 / 5)
                let sideH = max(480, height * 4 / 5)
                if let png = renderFree2DSidePNG(sheet: sheet, document: document, width: sideW, height: sideH) {
                    sheets.append(SketchRenderedSheet(
                        title: "2D Sketch · \(plane.displayName) Side",
                        viewTag: "2d_\(plane.rawValue)",
                        pngData: png,
                        width: sideW,
                        height: sideH
                    ))
                }
            }
        }

        return SketchExportPackage(blueprintJSON: blueprintJSON, sheets: sheets)
    }

    public static func renderFree2DStoryboardPNG(
        document: SketchDocument,
        width: Int = 960,
        height: Int = 640
    ) -> Data? {
        let w = max(360, width)
        let h = max(260, height)
        guard let ctx = makeContext(width: w, height: h) else { return nil }
        let pad = document.free2D

        ctx.setFillColor(CGColor(red: 0.088, green: 0.095, blue: 0.115, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        // Header bar
        let headerH: CGFloat = 54
        ctx.setFillColor(CGColor(red: 0.125, green: 0.135, blue: 0.165, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: CGFloat(h) - headerH, width: CGFloat(w), height: headerH))
        drawText(
            ctx,
            "ezy3D Sketch Me · 2D Multi-Side Concept Sheet",
            at: CGPoint(x: 18, y: CGFloat(h) - 24),
            size: 15,
            bold: true,
            color: CGColor(red: 0.96, green: 0.97, blue: 1.0, alpha: 1.0)
        )
        let ideaTrim = pad.overallIdea.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle = ideaTrim.isEmpty
            ? "Sizing: \(pad.sizePolicy.displayName) · \(pad.drawnSides.count) side\(pad.drawnSides.count == 1 ? "" : "s") drawn"
            : "\"\(ideaTrim.prefix(85))\" · Sizing: \(pad.sizePolicy.displayName)"
        drawText(
            ctx,
            subtitle,
            at: CGPoint(x: 18, y: CGFloat(h) - 43),
            size: 11,
            bold: false,
            color: CGColor(red: 0.56, green: 0.80, blue: 0.98, alpha: 1.0)
        )

        let activeSides = pad.drawnSides.isEmpty ? [SketchViewPlane.top, .front, .right] : pad.drawnSides
        let cols = activeSides.count <= 1 ? 1 : (activeSides.count <= 2 ? 2 : 3)
        let rows = activeSides.count <= 3 ? 1 : 2

        let margin: CGFloat = 14
        let gap: CGFloat = 12
        let footerH: CGFloat = 26
        let availW = CGFloat(w) - margin * 2 - gap * CGFloat(cols - 1)
        let availH = CGFloat(h) - headerH - footerH - margin * 2 - gap * CGFloat(rows - 1)
        let cellW = availW / CGFloat(cols)
        let cellH = availH / CGFloat(rows)

        for (idx, plane) in activeSides.prefix(6).enumerated() {
            let col = idx % cols
            let row = idx / cols
            let x = margin + CGFloat(col) * (cellW + gap)
            let y = CGFloat(h) - headerH - margin - CGFloat(row + 1) * cellH - CGFloat(row) * gap
            let cardRect = CGRect(x: x, y: y, width: cellW, height: cellH)
            drawRoundedPanel(ctx, rect: cardRect, fill: CGColor(red: 0.115, green: 0.123, blue: 0.148, alpha: 1.0), corner: 10)

            let sheet = pad.sheet(for: plane)
            let titleH: CGFloat = 24
            drawText(
                ctx,
                "\(plane.shortLabel) VIEW",
                at: CGPoint(x: cardRect.minX + 10, y: cardRect.maxY - 17),
                size: 11,
                bold: true,
                color: CGColor(red: 0.36, green: 0.78, blue: 1.0, alpha: 1.0)
            )
            let countStr = "\(sheet.strokes.count) stroke\(sheet.strokes.count == 1 ? "" : "s") · \(sheet.notes.count) note\(sheet.notes.count == 1 ? "" : "s")"
            drawText(
                ctx,
                countStr,
                at: CGPoint(x: cardRect.maxX - 118, y: cardRect.maxY - 17),
                size: 9.5,
                bold: false,
                color: CGColor(red: 0.62, green: 0.67, blue: 0.78, alpha: 1.0)
            )

            let drawRect = CGRect(
                x: cardRect.minX + 8,
                y: cardRect.minY + 8,
                width: cardRect.width - 16,
                height: cardRect.height - titleH - 12
            )
            drawFree2DSheetContent(ctx, sheet: sheet, in: drawRect, compact: true)
        }

        drawFree2DColorLegendBar(ctx, width: CGFloat(w), footerHeight: footerH)

        guard let cg = ctx.makeImage() else { return nil }
        return SketchImageCodec.encodePNG(cg)
    }

    public static func renderFree2DSidePNG(
        sheet: Free2DSideSheet,
        document: SketchDocument,
        width: Int = 768,
        height: Int = 512
    ) -> Data? {
        let w = max(320, width)
        let h = max(240, height)
        guard let ctx = makeContext(width: w, height: h) else { return nil }

        ctx.setFillColor(CGColor(red: 0.088, green: 0.095, blue: 0.115, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        let headerH: CGFloat = 46
        let footerH: CGFloat = 26
        ctx.setFillColor(CGColor(red: 0.125, green: 0.135, blue: 0.165, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: CGFloat(h) - headerH, width: CGFloat(w), height: headerH))
        drawText(
            ctx,
            "2D Free Sketch · \(sheet.plane.shortLabel) SIDE",
            at: CGPoint(x: 16, y: CGFloat(h) - 29),
            size: 14.5,
            bold: true,
            color: CGColor(red: 0.96, green: 0.97, blue: 1.0, alpha: 1.0)
        )
        let cap = sheet.sideCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        let rightBadge = cap.isEmpty ? "Sizing: \(document.free2D.sizePolicy.displayName)" : cap
        drawText(
            ctx,
            String(rightBadge.prefix(60)),
            at: CGPoint(x: CGFloat(w) * 0.45, y: CGFloat(h) - 28),
            size: 11,
            bold: false,
            color: CGColor(red: 0.56, green: 0.80, blue: 0.98, alpha: 1.0)
        )

        let canvasRect = CGRect(x: 16, y: footerH + 10, width: CGFloat(w) - 32, height: CGFloat(h) - headerH - footerH - 24)
        drawRoundedPanel(ctx, rect: canvasRect, fill: CGColor(red: 0.105, green: 0.113, blue: 0.136, alpha: 1.0), corner: 10)
        drawFree2DSheetContent(ctx, sheet: sheet, in: canvasRect.insetBy(dx: 8, dy: 8), compact: false)
        drawFree2DColorLegendBar(ctx, width: CGFloat(w), footerHeight: footerH)

        guard let cg = ctx.makeImage() else { return nil }
        return SketchImageCodec.encodePNG(cg)
    }

    private static func drawFree2DColorLegendBar(_ ctx: CGContext, width: CGFloat, footerHeight: CGFloat) {
        ctx.saveGState()
        ctx.setFillColor(CGColor(red: 0.118, green: 0.126, blue: 0.155, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: footerHeight))
        var cursorX: CGFloat = 16
        let midY = footerHeight * 0.5
        let items = Free2DStrokeColor.allCases
        let slotW = max(78, (width - 32) / CGFloat(items.count))
        for c in items {
            let rgb = c.rgb
            let col = CGColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
            ctx.setFillColor(col)
            ctx.fillEllipse(in: CGRect(x: cursorX, y: midY - 4, width: 8, height: 8))
            drawText(
                ctx,
                c.cadRoleShort,
                at: CGPoint(x: cursorX + 12, y: midY - 4),
                size: 10,
                bold: true,
                color: col
            )
            cursorX += slotW
        }
        ctx.restoreGState()
    }

    private static func drawFree2DSheetContent(
        _ ctx: CGContext,
        sheet: Free2DSideSheet,
        in rect: CGRect,
        compact: Bool
    ) {
        ctx.saveGState()
        ctx.clip(to: rect)

        // Subtle dot paper grid
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))
        let step: CGFloat = compact ? 18 : 26
        var gx = rect.minX + step * 0.5
        while gx < rect.maxX {
            var gy = rect.minY + step * 0.5
            while gy < rect.maxY {
                ctx.fillEllipse(in: CGRect(x: gx - 0.8, y: gy - 0.8, width: 1.6, height: 1.6))
                gy += step
            }
            gx += step
        }

        // Optional reference photo underlay (aspect-fit centered inside the sheet)
        if let ref = sheet.referenceImage, ref.isVisible, let cgImg = SketchImageCodec.decodeCGImage(from: ref) {
            let imgAspect = CGFloat(max(1, cgImg.width)) / CGFloat(max(1, cgImg.height))
            let rectAspect = rect.width / max(1, rect.height)
            let fitRect: CGRect
            if imgAspect > rectAspect {
                let drawW = rect.width * 0.92
                let drawH = drawW / imgAspect
                fitRect = CGRect(x: rect.midX - drawW * 0.5, y: rect.midY - drawH * 0.5, width: drawW, height: drawH)
            } else {
                let drawH = rect.height * 0.92
                let drawW = drawH * imgAspect
                fitRect = CGRect(x: rect.midX - drawW * 0.5, y: rect.midY - drawH * 0.5, width: drawW, height: drawH)
            }
            ctx.saveGState()
            ctx.setAlpha(CGFloat(ref.opacity))
            ctx.draw(cgImg, in: fitRect)
            ctx.restoreGState()
        }

        func pt(_ p: SIMD2<Double>) -> CGPoint {
            CGPoint(x: rect.minX + CGFloat(p.x) * rect.width, y: rect.maxY - CGFloat(p.y) * rect.height)
        }

        let widthScale: CGFloat = compact ? 0.62 : 1.0

        // Draw every stroke
        for stroke in sheet.strokes {
            guard !stroke.points.isEmpty else { continue }
            let rgb = stroke.color.rgb
            let col = CGColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 0.96)
            ctx.saveGState()
            ctx.setStrokeColor(col)
            ctx.setFillColor(col)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.setLineWidth(max(1.2, CGFloat(stroke.lineWidth) * widthScale))

            switch stroke.kind {
            case .freehand:
                if stroke.points.count == 1 {
                    let c = pt(stroke.points[0])
                    let r = max(1.5, CGFloat(stroke.lineWidth) * widthScale * 0.5)
                    ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                } else {
                    ctx.move(to: pt(stroke.points[0]))
                    for p in stroke.points.dropFirst() { ctx.addLine(to: pt(p)) }
                    ctx.strokePath()
                }
            case .line:
                if let a = stroke.points.first, let b = stroke.points.last {
                    ctx.move(to: pt(a))
                    ctx.addLine(to: pt(b))
                    ctx.strokePath()
                }
            case .rectangle:
                if let a = stroke.points.first, let b = stroke.points.last {
                    let pa = pt(a), pb = pt(b)
                    let r = CGRect(x: min(pa.x, pb.x), y: min(pa.y, pb.y), width: abs(pb.x - pa.x), height: abs(pb.y - pa.y))
                    ctx.stroke(r)
                }
            case .circle:
                if let a = stroke.points.first, let b = stroke.points.last {
                    let pa = pt(a), pb = pt(b)
                    let r = CGRect(x: min(pa.x, pb.x), y: min(pa.y, pb.y), width: abs(pb.x - pa.x), height: abs(pb.y - pa.y))
                    ctx.strokeEllipse(in: r)
                }
            case .arrow:
                if let a = stroke.points.first, let b = stroke.points.last {
                    drawArrow(ctx, from: pt(a), to: pt(b), label: stroke.label, color: col)
                }
            }
            ctx.restoreGState()
        }

        // Draw every size tag / text note clearly
        for note in sheet.notes {
            let p = pt(note.position)
            let accent = note.isDimension
                ? CGColor(red: 1.0, green: 0.78, blue: 0.25, alpha: 1.0)
                : CGColor(red: 1.0, green: 0.44, blue: 0.72, alpha: 1.0)
            let pillFill = note.isDimension
                ? CGColor(red: 0.26, green: 0.21, blue: 0.08, alpha: 0.92)
                : CGColor(red: 0.27, green: 0.11, blue: 0.20, alpha: 0.92)
            let display = note.isDimension ? "📏 \(note.text)" : note.text
            let fontSize: CGFloat = compact ? 9.5 : 12.0
            let estW = min(rect.width * 0.72, max(44, CGFloat(display.count) * (fontSize * 0.60) + 14))
            let pillH: CGFloat = compact ? 17 : 22
            let pillX = min(max(rect.minX + 4, p.x + 6), rect.maxX - estW - 4)
            let pillY = min(max(rect.minY + 4, p.y - pillH * 0.5), rect.maxY - pillH - 4)
            let pillRect = CGRect(x: pillX, y: pillY, width: estW, height: pillH)

            // Anchor dot
            ctx.setFillColor(accent)
            ctx.fillEllipse(in: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7))

            // Pill background + border
            let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
            ctx.setFillColor(pillFill)
            ctx.addPath(pillPath)
            ctx.fillPath()
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1.2)
            ctx.addPath(pillPath)
            ctx.strokePath()

            drawText(
                ctx,
                display,
                at: CGPoint(x: pillRect.minX + 6, y: pillRect.minY + (compact ? 4.5 : 6.0)),
                size: fontSize,
                bold: true,
                color: accent
            )
        }

        ctx.restoreGState()
    }

    private static func makeContext(width: Int, height: Int) -> CGContext? {
        let cs = CGColorSpaceCreateDeviceRGB()
        return CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }
}
