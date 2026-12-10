import CoreGraphics
import Ezy3DCore
import Foundation
import ImageIO
import Metal
import MetalKit
import UniformTypeIdentifiers
import simd

struct FrameUniforms {
    var viewProjection: simd_float4x4
    var cameraPosAndDark: SIMD4<Float>
    var bedSizeAndViewport: SIMD4<Float>
    var overhangParams: SIMD4<Float>
    var sectionPlane: SIMD4<Float>
}

struct GridPlateUniforms {
    var offsetAndActive: SIMD4<Float>
}

struct ThickLineVertex {
    var posA: SIMD4<Float>
    var posB: SIMD4<Float>
    var cornerData: SIMD4<Float> // x = end(0/1), y = side(-1/+1), z = halfWidthPx
}

struct ObjectUniforms {
    var baseColor: SIMD4<Float>
    var selected: Float
    var hovered: Float
    var depthBias: Float
    var _pad: Float = 0
    var modelMatrix: simd_float4x4 = matrix_identity_float4x4
}

struct GPUMeshBuffers {
    var vertexBuffer: MTLBuffer
    var indexBuffer: MTLBuffer
    var indexCount: Int
    var creaseBuffer: MTLBuffer?
    var creaseVertexCount: Int
}

struct RenderSceneSnapshot {
    var evaluatedParts: [EvaluatedPart] = []
    var selectedPartIDs: Set<UUID> = []
    var selectedHoleID: UUID?
    var hoveredPartID: UUID?
    var hoveredHoleID: UUID?
    var activeHoverHoleMesh: RenderMesh?
    var activeHoverTextMesh: RenderMesh?
    var activeHoverTextMode: TextStampMode?
    var activeHoverHoneycombMesh: RenderMesh?
    var activeHoverSweetTeethMesh: RenderMesh?
    var activeHoverSweetTeethMode: SweetTeethMode?
    var activeHoleEdgeGuides: HoleEdgeGuides?
    var rotationGizmo: RotationGizmoState?
    var orientHoveredFace: FacePick?
    var stickAnchorFace: FacePick?
    var stickHoveredFace: FacePick?
    var hingeAnchorFace: FacePick?
    var hingeHoveredFace: FacePick?
    var hingeLivePreview: HingePreviewInfo?
    var hoverHingeCandidate: DirectHingeCandidate?
    var activeHingeAxes: [EvaluatedHingeAxis] = []
    var hoverSlideCandidate: DirectSlideCandidate?
    var activeSlideAxes: [EvaluatedSlideAxis] = []
    var activeCutPlane: CutPlaneSpec?
    var cutTargetedPartIDs: Set<UUID> = []
    var isFitHoleMode: Bool = false
    var fitTargetHoleID: UUID?
    var fitHoveredPartID: UUID?
    var bedSize: SIMD2<Double> = SIMD2<Double>(220, 220)
    var bedCount: Int = 1
    var activeBedIndex: Int = 0
    var isDarkMode: Bool = false
    var showOverhangHeatmap: Bool = false
    var overhangAngleDeg: Double = 45.0
    var sectionPlaneEnabled: Bool = false
    var sectionAxis: SectionAxis = .z
    var sectionOffsetMM: Double = 10.0
    var sectionFlipped: Bool = false
    var measureStart: MeasureAnchor?
    var measureEnd: MeasureAnchor?
    var measureHovered: MeasureAnchor?
    var morphoBrushPick: FacePick?
    var morphoBrushRadiusMM: Double = 14.0
    var morphoBrushMode: MorphoBrushMode = .pushOut
    var isTestModeloMode: Bool = false
    var testPartTransforms: [UUID: simd_double4x4] = [:]
    var testMechanisms: [TestMechanism] = []
    var testCollisionMeshes: [RenderMesh] = []
    var testCollidingPartIDs: Set<UUID> = []
    var isAssembloMode: Bool = false
    var assembloPickedAnchor: AssembloAnchor? = nil
    var assembloHoveredAnchor: AssembloAnchor? = nil
    var assembloSnapPreview: AssembloSnapPreview? = nil
    var assembloConnectorPreview: AssembloConnectorPreview? = nil
    var assembloCollisionMeshes: [RenderMesh] = []
    var printPrepBrimMesh: RenderMesh? = nil
    var printPrepSupportMesh: RenderMesh? = nil
    var isPrintPrepMode: Bool = false
    var hoveredSupportAnchor: SupportAnchorInfo? = nil
    var hoveredManualSupportTop: SIMD3<Double>? = nil
    var hoveredManualSupportBaseZ: Double = 0.0
}

final class MetalViewportRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let commandQueue: MTLCommandQueue

    private let solidPipeline: MTLRenderPipelineState
    private let ghostPipeline: MTLRenderPipelineState
    private let linePipeline: MTLRenderPipelineState
    private let thickLinePipeline: MTLRenderPipelineState
    private let gridPipeline: MTLRenderPipelineState

    private let depthWriteState: MTLDepthStencilState
    private let depthReadOnlyState: MTLDepthStencilState
    private let depthAlwaysState: MTLDepthStencilState

    private let bedQuadBuffer: MTLBuffer

    private var partCache: [UUID: (node: PartNode, buffers: GPUMeshBuffers)] = [:]
    private var ghostCache: [UUID: (specHash: Int, buffers: GPUMeshBuffers)] = [:]
    /// Retains temporary per-frame overlay MTLBuffers until command buffer submission.
    private var transientBuffers: [MTLBuffer] = []

    var camera = OrbitCamera()
    var snapshot = RenderSceneSnapshot()
    var onCameraOrViewportChanged: (() -> Void)?

    init?(metalView: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            return nil
        }
        self.device = device
        self.commandQueue = queue

        metalView.device = device
        metalView.colorPixelFormat = .bgra8Unorm
        metalView.depthStencilPixelFormat = .depth32Float
        metalView.sampleCount = 4
        metalView.preferredFramesPerSecond = 60
        metalView.enableSetNeedsDisplay = true
        metalView.isPaused = true

        guard let library = try? device.makeLibrary(source: MetalShaderSource.source, options: nil) else {
            return nil
        }

        // Solid vertex descriptor (interleaved RenderVertex: position + normal)
        let vDesc = MTLVertexDescriptor()
        vDesc.attributes[0].format = .float3
        vDesc.attributes[0].offset = MemoryLayout<RenderVertex>.offset(of: \.position)!
        vDesc.attributes[0].bufferIndex = 0
        vDesc.attributes[1].format = .float3
        vDesc.attributes[1].offset = MemoryLayout<RenderVertex>.offset(of: \.normal)!
        vDesc.attributes[1].bufferIndex = 0
        vDesc.layouts[0].stride = MemoryLayout<RenderVertex>.stride

        // 1. Solid pipeline
        let solidDesc = MTLRenderPipelineDescriptor()
        solidDesc.vertexFunction = library.makeFunction(name: "solidVertex")
        solidDesc.fragmentFunction = library.makeFunction(name: "solidFragment")
        solidDesc.vertexDescriptor = vDesc
        solidDesc.colorAttachments[0].pixelFormat = metalView.colorPixelFormat
        solidDesc.depthAttachmentPixelFormat = metalView.depthStencilPixelFormat
        solidDesc.rasterSampleCount = metalView.sampleCount

        // 2. Translucent ghost pipeline
        let ghostDesc = MTLRenderPipelineDescriptor()
        ghostDesc.vertexFunction = library.makeFunction(name: "solidVertex")
        ghostDesc.fragmentFunction = library.makeFunction(name: "ghostFragment")
        ghostDesc.vertexDescriptor = vDesc
        ghostDesc.colorAttachments[0].pixelFormat = metalView.colorPixelFormat
        ghostDesc.colorAttachments[0].isBlendingEnabled = true
        ghostDesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        ghostDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        ghostDesc.colorAttachments[0].sourceAlphaBlendFactor = .sourceAlpha
        ghostDesc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        ghostDesc.depthAttachmentPixelFormat = metalView.depthStencilPixelFormat
        ghostDesc.rasterSampleCount = metalView.sampleCount

        // 3. Crease & overlay line pipeline
        let lineDesc = MTLRenderPipelineDescriptor()
        lineDesc.vertexFunction = library.makeFunction(name: "lineVertex")
        lineDesc.fragmentFunction = library.makeFunction(name: "lineFragment")
        lineDesc.colorAttachments[0].pixelFormat = metalView.colorPixelFormat
        lineDesc.colorAttachments[0].isBlendingEnabled = true
        lineDesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        lineDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        lineDesc.depthAttachmentPixelFormat = metalView.depthStencilPixelFormat
        lineDesc.rasterSampleCount = metalView.sampleCount

        // 3b. Bold screen-space guide ribbon pipeline
        let thickLineDesc = MTLRenderPipelineDescriptor()
        thickLineDesc.vertexFunction = library.makeFunction(name: "thickLineVertex")
        thickLineDesc.fragmentFunction = library.makeFunction(name: "lineFragment")
        thickLineDesc.colorAttachments[0].pixelFormat = metalView.colorPixelFormat
        thickLineDesc.colorAttachments[0].isBlendingEnabled = true
        thickLineDesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        thickLineDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        thickLineDesc.depthAttachmentPixelFormat = metalView.depthStencilPixelFormat
        thickLineDesc.rasterSampleCount = metalView.sampleCount

        // 4. Procedural print bed grid pipeline
        let gridDesc = MTLRenderPipelineDescriptor()
        gridDesc.vertexFunction = library.makeFunction(name: "gridVertex")
        gridDesc.fragmentFunction = library.makeFunction(name: "gridFragment")
        gridDesc.colorAttachments[0].pixelFormat = metalView.colorPixelFormat
        gridDesc.colorAttachments[0].isBlendingEnabled = true
        gridDesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        gridDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        gridDesc.depthAttachmentPixelFormat = metalView.depthStencilPixelFormat
        gridDesc.rasterSampleCount = metalView.sampleCount

        do {
            self.solidPipeline = try device.makeRenderPipelineState(descriptor: solidDesc)
            self.ghostPipeline = try device.makeRenderPipelineState(descriptor: ghostDesc)
            self.linePipeline = try device.makeRenderPipelineState(descriptor: lineDesc)
            self.thickLinePipeline = try device.makeRenderPipelineState(descriptor: thickLineDesc)
            self.gridPipeline = try device.makeRenderPipelineState(descriptor: gridDesc)
        } catch {
            return nil
        }

        // Depth states
        let dwDesc = MTLDepthStencilDescriptor()
        dwDesc.depthCompareFunction = .lessEqual
        dwDesc.isDepthWriteEnabled = true
        self.depthWriteState = device.makeDepthStencilState(descriptor: dwDesc)!

        let droDesc = MTLDepthStencilDescriptor()
        droDesc.depthCompareFunction = .lessEqual
        droDesc.isDepthWriteEnabled = false
        self.depthReadOnlyState = device.makeDepthStencilState(descriptor: droDesc)!

        let daDesc = MTLDepthStencilDescriptor()
        daDesc.depthCompareFunction = .always
        daDesc.isDepthWriteEnabled = false
        self.depthAlwaysState = device.makeDepthStencilState(descriptor: daDesc)!

        // Unit quad for bed plane
        let bedCorners: [SIMD2<Float>] = [
            SIMD2<Float>(-1, -1), SIMD2<Float>(1, -1), SIMD2<Float>(1, 1),
            SIMD2<Float>(-1, -1), SIMD2<Float>(1, 1), SIMD2<Float>(-1, 1)
        ]
        self.bedQuadBuffer = device.makeBuffer(
            bytes: bedCorners,
            length: MemoryLayout<SIMD2<Float>>.stride * bedCorners.count,
            options: .storageModeShared
        )!

        super.init()
        metalView.delegate = self
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        onCameraOrViewportChanged?()
    }

    func draw(in view: MTKView) {
        guard let passDesc = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cmdBuf = commandQueue.makeCommandBuffer() else {
            return
        }

        if snapshot.isDarkMode {
            passDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0.088, green: 0.095, blue: 0.112, alpha: 1.0)
        } else {
            passDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0.925, green: 0.933, blue: 0.948, alpha: 1.0)
        }

        guard let enc = cmdBuf.makeRenderCommandEncoder(descriptor: passDesc) else { return }
        let scale = Float(view.window?.backingScaleFactor ?? 2.0)
        encodeScene(into: enc, drawableSize: view.drawableSize, backingScale: scale, renderCamera: camera)

        enc.endEncoding()
        cmdBuf.present(drawable)
        cmdBuf.commit()
    }

    /// Renders the live 3D Metal scene offscreen with full 4× MSAA into a crisp PNG Data buffer
    /// (without disturbing the user's active camera or viewport window).
    func renderOffscreenPNG(
        width: Int,
        height: Int,
        overrideCamera: OrbitCamera? = nil,
        snapshotOverride: RenderSceneSnapshot? = nil
    ) -> Data? {
        let w = max(120, min(1920, width))
        let h = max(90, min(1440, height))

        let savedSnapshot = snapshot
        if let overrideSnap = snapshotOverride {
            snapshot = overrideSnap
        }
        defer { snapshot = savedSnapshot }

        let msaaColorDesc = MTLTextureDescriptor()
        msaaColorDesc.textureType = .type2DMultisample
        msaaColorDesc.pixelFormat = .bgra8Unorm
        msaaColorDesc.width = w
        msaaColorDesc.height = h
        msaaColorDesc.sampleCount = 4
        msaaColorDesc.storageMode = .private
        msaaColorDesc.usage = .renderTarget

        let resolveColorDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: w,
            height: h,
            mipmapped: false
        )
        resolveColorDesc.storageMode = device.hasUnifiedMemory ? .shared : .managed
        resolveColorDesc.usage = [.renderTarget, .shaderRead]

        let msaaDepthDesc = MTLTextureDescriptor()
        msaaDepthDesc.textureType = .type2DMultisample
        msaaDepthDesc.pixelFormat = .depth32Float
        msaaDepthDesc.width = w
        msaaDepthDesc.height = h
        msaaDepthDesc.sampleCount = 4
        msaaDepthDesc.storageMode = .private
        msaaDepthDesc.usage = .renderTarget

        guard let msaaColorTex = device.makeTexture(descriptor: msaaColorDesc),
              let resolveColorTex = device.makeTexture(descriptor: resolveColorDesc),
              let msaaDepthTex = device.makeTexture(descriptor: msaaDepthDesc),
              let cmdBuf = commandQueue.makeCommandBuffer() else {
            return nil
        }

        let passDesc = MTLRenderPassDescriptor()
        passDesc.colorAttachments[0].texture = msaaColorTex
        passDesc.colorAttachments[0].resolveTexture = resolveColorTex
        passDesc.colorAttachments[0].loadAction = .clear
        passDesc.colorAttachments[0].storeAction = .multisampleResolve
        if snapshot.isDarkMode {
            passDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0.088, green: 0.095, blue: 0.112, alpha: 1.0)
        } else {
            passDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0.925, green: 0.933, blue: 0.948, alpha: 1.0)
        }
        passDesc.depthAttachment.texture = msaaDepthTex
        passDesc.depthAttachment.loadAction = .clear
        passDesc.depthAttachment.clearDepth = 1.0
        passDesc.depthAttachment.storeAction = .dontCare

        guard let enc = cmdBuf.makeRenderCommandEncoder(descriptor: passDesc) else { return nil }
        let renderCam = overrideCamera ?? camera
        encodeScene(
            into: enc,
            drawableSize: CGSize(width: w, height: h),
            backingScale: 1.0,
            renderCamera: renderCam
        )
        enc.endEncoding()

        if !device.hasUnifiedMemory, let blit = cmdBuf.makeBlitCommandEncoder() {
            blit.synchronize(resource: resolveColorTex)
            blit.endEncoding()
        }

        cmdBuf.commit()
        cmdBuf.waitUntilCompleted()

        let bytesPerRow = w * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * h)
        resolveColorTex.getBytes(
            &pixels,
            bytesPerRow: bytesPerRow,
            from: MTLRegionMake2D(0, 0, w, h),
            mipmapLevel: 0
        )

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        // BGRA8Unorm in little-endian memory; noneSkipFirst produces a crisp opaque PNG with zero alpha bleed from grid blending
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cgImage = CGImage(
                  width: w,
                  height: h,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: bitmapInfo,
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              ) else {
            return nil
        }

        let pngData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(pngData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return pngData as Data
    }

    private func encodeScene(
        into enc: MTLRenderCommandEncoder,
        drawableSize: CGSize,
        backingScale: Float,
        renderCamera: OrbitCamera
    ) {
        transientBuffers.removeAll(keepingCapacity: true)

        let aspect = drawableSize.height > 0 ? Double(drawableSize.width / drawableSize.height) : 1.0
        let vp = renderCamera.viewProjectionMatrix(aspect: aspect).toFloat4x4()
        let eye = renderCamera.eyePosition

        let critRad = Float(max(20.0, min(80.0, snapshot.overhangAngleDeg)) * .pi / 180.0)
        let warnRad = Float(max(10.0, min(70.0, snapshot.overhangAngleDeg - 10.0)) * .pi / 180.0)
        let sectionPlaneVec: SIMD4<Float>
        if snapshot.sectionPlaneEnabled {
            let sign: Float = snapshot.sectionFlipped ? -1.0 : 1.0
            let ax = snapshot.sectionAxis.unitVector
            let nx = Float(ax.x) * sign
            let ny = Float(ax.y) * sign
            let nz = Float(ax.z) * sign
            let w = Float(snapshot.sectionOffsetMM) * sign
            sectionPlaneVec = SIMD4<Float>(nx, ny, nz, w)
        } else {
            sectionPlaneVec = .zero
        }

        var frameUniforms = FrameUniforms(
            viewProjection: vp,
            cameraPosAndDark: SIMD4<Float>(Float(eye.x), Float(eye.y), Float(eye.z), snapshot.isDarkMode ? 1.0 : 0.0),
            bedSizeAndViewport: SIMD4<Float>(
                Float(snapshot.bedSize.x),
                Float(snapshot.bedSize.y),
                Float(max(1.0, drawableSize.width)),
                Float(max(1.0, drawableSize.height))
            ),
            overhangParams: SIMD4<Float>(
                snapshot.showOverhangHeatmap ? 1.0 : 0.0,
                sin(critRad),
                sin(warnRad),
                0.0
            ),
            sectionPlane: sectionPlaneVec
        )

        let lookingFromUnderBed = eye.z < 0.0

        // 1. Draw Print Bed Grid(s) side-by-side FIRST with depth-write when looking from above (eye.z >= 0).
        //    When looking from underneath (eye.z < 0), we defer the bed until after solids + print prep as clear glass!
        if !lookingFromUnderBed {
            drawPrintBeds(encoder: enc, frameUniforms: &frameUniforms, depthState: depthWriteState)
        }

        // Prune GPU mesh cache to active parts
        let activeIDs = Set(snapshot.evaluatedParts.map(\.partID))
        partCache = partCache.filter { activeIDs.contains($0.key) }

        // 2. Draw Solid Parts (slight positive hardware polygon depth bias pushes solid faces ~1.5 ULPs
        //    back so front-facing CAD crease edges never z-fight, while back-facing edges stay 100% occluded!)
        enc.setRenderPipelineState(solidPipeline)
        enc.setDepthStencilState(depthWriteState)
        enc.setCullMode(snapshot.sectionPlaneEnabled ? .none : .back)
        enc.setFrontFacing(.counterClockwise)
        enc.setDepthBias(1.5, slopeScale: 1.5, clamp: 0.0)
        enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

        var renderedBuffers: [(EvaluatedPart, GPUMeshBuffers)] = []
        renderedBuffers.reserveCapacity(snapshot.evaluatedParts.count)

        for part in snapshot.evaluatedParts {
            guard let buffers = gpuBuffers(for: part) else { continue }
            renderedBuffers.append((part, buffers))

            let isSel = snapshot.selectedPartIDs.contains(part.partID)
            let isHov = snapshot.hoveredPartID == part.partID
            let isColliding = snapshot.isTestModeloMode && snapshot.testCollidingPartIDs.contains(part.partID)
            var baseCol = part.node.color.rgba
            if isColliding {
                // Subtle warm crimson highlight on colliding parts so overlap draws immediate attention
                baseCol = SIMD4<Float>(
                    min(1.0, baseCol.x * 0.62 + 0.38),
                    baseCol.y * 0.58,
                    baseCol.z * 0.58,
                    baseCol.w
                )
            }
            let modelMat = float4x4FromDouble(snapshot.testPartTransforms[part.partID] ?? .identity)
            var objUniforms = ObjectUniforms(
                baseColor: baseCol,
                selected: isSel ? 1.0 : 0.0,
                hovered: isHov ? 1.0 : 0.0,
                depthBias: 0.0,
                modelMatrix: modelMat
            )
            enc.setVertexBuffer(buffers.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBytes(&objUniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.setFragmentBytes(&objUniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.drawIndexedPrimitives(
                type: .triangle,
                indexCount: buffers.indexCount,
                indexType: .uint32,
                indexBuffer: buffers.indexBuffer,
                indexBufferOffset: 0
            )
        }

        // 3. Draw Crisp CAD Crease Edges (strictly depth-occluded — zero NDC-Z bleed-through!)
        enc.setDepthBias(0.0, slopeScale: 0.0, clamp: 0.0)
        enc.setRenderPipelineState(linePipeline)
        enc.setDepthStencilState(depthReadOnlyState)
        enc.setCullMode(.none)
        enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

        for (part, buffers) in renderedBuffers {
            guard let creaseBuf = buffers.creaseBuffer, buffers.creaseVertexCount > 0 else { continue }
            let isSel = snapshot.selectedPartIDs.contains(part.partID)
            let isThreaded = part.node.thread != nil
            let edgeColor: SIMD4<Float>
            if isSel {
                // Keep thread lines subtle & clean so shaded solid ridges remain the star
                edgeColor = isThreaded
                    ? SIMD4<Float>(0.10, 0.48, 0.98, 0.45)
                    : SIMD4<Float>(0.10, 0.48, 0.98, 0.92)
            } else if snapshot.isDarkMode {
                edgeColor = isThreaded
                    ? SIMD4<Float>(0.88, 0.91, 0.96, 0.20)
                    : SIMD4<Float>(0.88, 0.91, 0.96, 0.34)
            } else {
                edgeColor = isThreaded
                    ? SIMD4<Float>(0.12, 0.15, 0.20, 0.22)
                    : SIMD4<Float>(0.12, 0.15, 0.20, 0.36)
            }

            let modelMat = float4x4FromDouble(snapshot.testPartTransforms[part.partID] ?? .identity)
            var lineUniforms = ObjectUniforms(
                baseColor: edgeColor,
                selected: 0,
                hovered: 0,
                depthBias: 0.0,
                modelMatrix: modelMat
            )
            enc.setVertexBuffer(creaseBuf, offset: 0, index: 0)
            enc.setVertexBytes(&lineUniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.setFragmentBytes(&lineUniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.drawPrimitives(type: .line, vertexStart: 0, vertexCount: buffers.creaseVertexCount)
        }

        // 4. Draw X-Ray Hole Previews & Subtracted Cutter Ghosts (visible right through solids!)
        enc.setRenderPipelineState(ghostPipeline)
        enc.setDepthStencilState(depthAlwaysState)
        enc.setCullMode(.none)
        enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

        // Resolve linked group of the currently selected hole (if any) so ALL pierced sibling holes highlight together!
        let selectedLinkGroupID: UUID? = snapshot.selectedHoleID.flatMap { selID in
            snapshot.evaluatedParts.lazy.flatMap(\.holePreviews).first { $0.holeID == selID }?.spec.linkGroupID
        }

        for part in snapshot.evaluatedParts {
            let parentSelected = snapshot.selectedPartIDs.contains(part.partID)

            // Editable holes on this part (only show X-ray ghost when actively hovering/selecting a hole or picking in Fit Hole!)
            for preview in part.holePreviews {
                let isSelectedHole = snapshot.selectedHoleID == preview.holeID
                let isLinkedSibling = (selectedLinkGroupID != nil && preview.spec.linkGroupID == selectedLinkGroupID)
                let isHoveredHole = snapshot.hoveredHoleID == preview.holeID
                let isFitTarget = snapshot.fitTargetHoleID == preview.holeID
                let showAllForFitPick = snapshot.isFitHoleMode && snapshot.fitTargetHoleID == nil
                guard isSelectedHole || isLinkedSibling || isHoveredHole || isFitTarget || showAllForFitPick else { continue }

                if let ghostBuf = makeTemporaryBuffers(for: preview.renderMesh) {
                    let color: SIMD4<Float>
                    if isFitTarget {
                        color = SIMD4<Float>(0.58, 0.30, 0.98, 0.72)
                    } else if showAllForFitPick {
                        color = isHoveredHole
                            ? SIMD4<Float>(0.68, 0.36, 1.0, 0.65)
                            : SIMD4<Float>(0.98, 0.44, 0.18, 0.48)
                    } else if isSelectedHole {
                        color = SIMD4<Float>(0.98, 0.38, 0.22, 0.62)
                    } else if isLinkedSibling {
                        color = SIMD4<Float>(0.18, 0.68, 0.95, 0.46)
                    } else if isHoveredHole {
                        color = SIMD4<Float>(1.0, 0.56, 0.26, 0.45)
                    } else {
                        color = SIMD4<Float>(0.95, 0.42, 0.28, 0.20)
                    }
                    drawGhost(buffers: ghostBuf, color: color, encoder: enc)
                }
            }

            // Non-destructive subtracted cutter ghosts when part is selected
            if parentSelected {
                for cutter in part.cutterPreviews {
                    if let ghostBuf = makeTemporaryBuffers(for: cutter.renderMesh) {
                        let color = SIMD4<Float>(0.92, 0.28, 0.32, 0.22)
                        drawGhost(buffers: ghostBuf, color: color, encoder: enc)
                    }
                }
            }
        }

        // Live Hole-Tool hover ghost preview
        if let hoverMesh = snapshot.activeHoverHoleMesh,
           let hoverBuf = makeTemporaryBuffers(for: hoverMesh) {
            transientBuffers.append(hoverBuf.vertexBuffer)
            transientBuffers.append(hoverBuf.indexBuffer)
            drawGhost(
                buffers: hoverBuf,
                color: SIMD4<Float>(1.0, 0.42, 0.20, 0.68),
                encoder: enc
            )
        }

        // Live 3D Text-Tool hover ghost preview (Cyan for Raised, Coral-Orange for Engraved / Cut-Through)
        if let textMesh = snapshot.activeHoverTextMesh,
           let textBuf = makeTemporaryBuffers(for: textMesh) {
            transientBuffers.append(textBuf.vertexBuffer)
            transientBuffers.append(textBuf.indexBuffer)
            let isRaised = (snapshot.activeHoverTextMode == .emboss)
            let col = isRaised
                ? SIMD4<Float>(0.12, 0.72, 1.0, 0.78)
                : SIMD4<Float>(1.0, 0.40, 0.24, 0.72)
            drawGhost(buffers: textBuf, color: col, encoder: enc)
        }

        // Live Honeycomb Plastic-Saver hover ghost preview (Warm golden-amber hex cells!)
        if let hcMesh = snapshot.activeHoverHoneycombMesh,
           let hcBuf = makeTemporaryBuffers(for: hcMesh) {
            transientBuffers.append(hcBuf.vertexBuffer)
            transientBuffers.append(hcBuf.indexBuffer)
            drawGhost(
                buffers: hcBuf,
                color: SIMD4<Float>(0.98, 0.68, 0.12, 0.64),
                encoder: enc
            )
        }

        // Live Sweet Teeth hover ghost preview (Rose-pink for Raised teeth, Coral-orange for Cut-In notches!)
        if let teethMesh = snapshot.activeHoverSweetTeethMesh,
           let teethBuf = makeTemporaryBuffers(for: teethMesh) {
            transientBuffers.append(teethBuf.vertexBuffer)
            transientBuffers.append(teethBuf.indexBuffer)
            let isRaised = (snapshot.activeHoverSweetTeethMode != .recessed)
            let col = isRaised
                ? SIMD4<Float>(0.98, 0.30, 0.60, 0.78)
                : SIMD4<Float>(1.00, 0.42, 0.22, 0.74)
            drawGhost(buffers: teethBuf, color: col, encoder: enc)
        }

        // 5. Subtle selection bounding box outline for selected part(s)
        if !snapshot.selectedPartIDs.isEmpty {
            enc.setRenderPipelineState(linePipeline)
            enc.setDepthStencilState(depthReadOnlyState)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            for part in snapshot.evaluatedParts where snapshot.selectedPartIDs.contains(part.partID) {
                let bboxLines = boundingBoxLineVertices(part.boundingBox)
                if let buf = device.makeBuffer(
                    bytes: bboxLines,
                    length: MemoryLayout<SIMD3<Float>>.stride * bboxLines.count,
                    options: .storageModeShared
                ) {
                    var lineUniforms = ObjectUniforms(
                        baseColor: SIMD4<Float>(0.16, 0.54, 1.0, 0.42),
                        selected: 0,
                        hovered: 0,
                        depthBias: 0.0
                    )
                    enc.setVertexBuffer(buf, offset: 0, index: 0)
                    enc.setVertexBytes(&lineUniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                    enc.setFragmentBytes(&lineUniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                    enc.drawPrimitives(type: .line, vertexStart: 0, vertexCount: bboxLines.count)
                }
            }
        }

        // 6. Crisp Bold Edge-to-Edge Hole Guide Lines (inverted high-contrast color of the host object!)
        if let guides = snapshot.activeHoleEdgeGuides {
            let hostColor = hostPartColor(for: guides.hostPartID)
            let inverted = hostColor.invertedGuideColors
            let halfWidthPx: Float = max(1.6, 1.35 * backingScale)

            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            drawThickGuideSegments(
                endpoints: guides.uAxisLineVertices,
                color: inverted.u,
                halfWidthPx: halfWidthPx,
                encoder: enc
            )
            drawThickGuideSegments(
                endpoints: guides.vAxisLineVertices,
                color: inverted.v,
                halfWidthPx: halfWidthPx,
                encoder: enc
            )
        }

        // 7. Interactive 3-Axis Rotation Gizmo Rings
        if let gizmo = snapshot.rotationGizmo {
            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            drawRotationGizmo(gizmo, backingScale: backingScale, encoder: enc)
        }

        // 7b. Spacebar Orient-by-Side Glowing Face Target Pad
        if let face = snapshot.orientHoveredFace {
            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            drawFaceTarget(
                face: face,
                color: SIMD4<Float>(0.10, 0.72, 1.0, 1.0),
                backingScale: backingScale,
                encoder: enc
            )
        }

        // 7c. Morpho Interactive 3D Clay Sculpt Brush Ring (exact live radius circle + Push Out / Push In arrow!)
        if let pick = snapshot.morphoBrushPick {
            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            drawMorphoBrushRing(
                pick: pick,
                radiusMM: snapshot.morphoBrushRadiusMM,
                mode: snapshot.morphoBrushMode,
                backingScale: backingScale,
                encoder: enc
            )
        }

        // 8. Face-to-Face Stick & Merge Target Pads & Connecting Preview Line
        if snapshot.stickAnchorFace != nil || snapshot.stickHoveredFace != nil {
            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            if let anchor = snapshot.stickAnchorFace {
                drawFaceTarget(
                    face: anchor,
                    color: SIMD4<Float>(0.12, 0.86, 0.46, 1.0),
                    backingScale: backingScale,
                    encoder: enc
                )
            }
            if let hovered = snapshot.stickHoveredFace {
                let hostColor = hostPartColor(for: hovered.partID)
                let color = hostColor.invertedGuideColors.u
                drawFaceTarget(
                    face: hovered,
                    color: color,
                    backingScale: backingScale,
                    encoder: enc
                )
                // Draw connecting preview bridge line from Face 2 -> Face 1!
                if let anchor = snapshot.stickAnchorFace {
                    let pA = anchor.worldPoint + anchor.worldNormal * 1.5
                    let pB = hovered.worldPoint + hovered.worldNormal * 1.5
                    drawThickGuideSegments(
                        endpoints: [
                            SIMD3<Float>(Float(pA.x), Float(pA.y), Float(pA.z)),
                            SIMD3<Float>(Float(pB.x), Float(pB.y), Float(pB.z))
                        ],
                        color: SIMD4<Float>(0.14, 0.88, 0.54, 0.92),
                        halfWidthPx: max(1.6, 1.3 * backingScale),
                        encoder: enc
                    )
                }
            }
        }

        // 8b. Direct Place-Hinge Live 3D Ghost (Leaf A + Leaf B + Pivot Axis!) & Selected Hinge Axes
        if let cand = snapshot.hoverHingeCandidate {
            let colorA: SIMD4<Float>
            let colorB: SIMD4<Float>
            if cand.canConnectTwoParts || cand.isOnBed {
                // Crisp dual-tone Indigo (Leaf A) & Cyan (Leaf B) so user sees both leaves & orientation instantly!
                colorA = SIMD4<Float>(0.34, 0.44, 1.0, 0.78)
                colorB = SIMD4<Float>(0.12, 0.80, 0.88, 0.78)
            } else {
                // Warm amber warning tint when hovering a single surface (not yet spanning 2 objects)
                colorA = SIMD4<Float>(0.98, 0.62, 0.16, 0.56)
                colorB = SIMD4<Float>(0.98, 0.44, 0.16, 0.56)
            }

            enc.setRenderPipelineState(ghostPipeline)
            enc.setDepthStencilState(depthReadOnlyState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            if let bufsA = makeTemporaryBuffers(for: cand.ghostMeshA) {
                transientBuffers.append(bufsA.vertexBuffer)
                transientBuffers.append(bufsA.indexBuffer)
                drawGhost(buffers: bufsA, color: colorA, encoder: enc)
            }
            if let bufsB = makeTemporaryBuffers(for: cand.ghostMeshB) {
                transientBuffers.append(bufsB.vertexBuffer)
                transientBuffers.append(bufsB.indexBuffer)
                drawGhost(buffers: bufsB, color: colorB, encoder: enc)
            }

            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            let a = SIMD3<Float>(Float(cand.worldAxisStart.x), Float(cand.worldAxisStart.y), Float(cand.worldAxisStart.z))
            let b = SIMD3<Float>(Float(cand.worldAxisEnd.x), Float(cand.worldAxisEnd.y), Float(cand.worldAxisEnd.z))
            let axisCol = (cand.canConnectTwoParts || cand.isOnBed)
                ? SIMD4<Float>(0.38, 0.48, 1.0, 0.98)
                : SIMD4<Float>(1.0, 0.64, 0.18, 0.95)
            drawUniformThickSegments(
                endpoints: [a, b],
                color: axisCol,
                halfWidthPx: max(2.2, 1.75 * backingScale),
                encoder: enc
            )
        }

        if !snapshot.activeHingeAxes.isEmpty {
            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            for axis in snapshot.activeHingeAxes {
                let a = SIMD3<Float>(Float(axis.worldStart.x), Float(axis.worldStart.y), Float(axis.worldStart.z))
                let b = SIMD3<Float>(Float(axis.worldEnd.x), Float(axis.worldEnd.y), Float(axis.worldEnd.z))
                drawUniformThickSegments(
                    endpoints: [a, b],
                    color: SIMD4<Float>(0.42, 0.46, 1.0, 0.88),
                    halfWidthPx: max(1.4, 1.15 * backingScale),
                    encoder: enc
                )
            }
        }

        // 8b2. Interlocking Slide (Dovetail / T-Slot) Live Dual-Tone 3D Ghost (Teal Rail + Orange Groove + Travel Arrow!)
        if let cand = snapshot.hoverSlideCandidate {
            let railCol: SIMD4<Float> = cand.canConnectTwoParts
                ? SIMD4<Float>(0.10, 0.78, 0.62, 0.80)
                : SIMD4<Float>(0.98, 0.62, 0.16, 0.50)
            let grooveCol: SIMD4<Float> = cand.canConnectTwoParts
                ? SIMD4<Float>(1.00, 0.44, 0.16, 0.56)
                : SIMD4<Float>(0.98, 0.36, 0.16, 0.36)

            enc.setRenderPipelineState(ghostPipeline)
            enc.setDepthStencilState(depthReadOnlyState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            if let gBufs = makeTemporaryBuffers(for: cand.grooveGhostMesh) {
                transientBuffers.append(gBufs.vertexBuffer)
                transientBuffers.append(gBufs.indexBuffer)
                drawGhost(buffers: gBufs, color: grooveCol, encoder: enc)
            }
            if let rBufs = makeTemporaryBuffers(for: cand.railGhostMesh) {
                transientBuffers.append(rBufs.vertexBuffer)
                transientBuffers.append(rBufs.indexBuffer)
                drawGhost(buffers: rBufs, color: railCol, encoder: enc)
            }

            // Crisp slide-travel axis line + double arrow tips
            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            let dir = cand.worldSlideDir
            let pStart = cand.worldSlideStart - dir * 4.5
            let pEnd = cand.worldSlideEnd + dir * 4.5
            let ref: SIMD3<Double> = abs(dir.z) < 0.85 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0)
            let wing = simd_normalize(simd_cross(dir, ref)) * 2.4

            var segs: [SIMD3<Float>] = []
            func add(_ u: SIMD3<Double>, _ v: SIMD3<Double>) {
                segs.append(SIMD3<Float>(Float(u.x), Float(u.y), Float(u.z)))
                segs.append(SIMD3<Float>(Float(v.x), Float(v.y), Float(v.z)))
            }
            add(pStart, pEnd)
            add(pEnd, pEnd - dir * 3.0 + wing)
            add(pEnd, pEnd - dir * 3.0 - wing)
            add(pStart, pStart + dir * 3.0 + wing)
            add(pStart, pStart + dir * 3.0 - wing)

            let arrowCol = cand.canConnectTwoParts
                ? SIMD4<Float>(0.10, 0.86, 0.68, 0.98)
                : SIMD4<Float>(1.0, 0.64, 0.18, 0.92)
            drawUniformThickSegments(
                endpoints: segs,
                color: arrowCol,
                halfWidthPx: max(2.0, 1.6 * backingScale),
                encoder: enc
            )
        }

        if !snapshot.activeSlideAxes.isEmpty {
            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            for axis in snapshot.activeSlideAxes {
                let a = SIMD3<Float>(Float(axis.worldStart.x), Float(axis.worldStart.y), Float(axis.worldStart.z))
                let b = SIMD3<Float>(Float(axis.worldEnd.x), Float(axis.worldEnd.y), Float(axis.worldEnd.z))
                drawUniformThickSegments(
                    endpoints: [a, b],
                    color: SIMD4<Float>(0.12, 0.84, 0.66, 0.90),
                    halfWidthPx: max(1.4, 1.15 * backingScale),
                    encoder: enc
                )
            }
        }

        // 8c. Straight-Line Cut Tool 3D laser slicing plane preview + targeted part outlines
        if let cutPlane = snapshot.activeCutPlane, cutPlane.segmentLengthMM >= 1.0 {

            // Compute depth span along cutPlane.depthDirection covering all visible objects
            var sceneBox = BoundingBox3D.zero
            for p in snapshot.evaluatedParts {
                sceneBox = sceneBox.union(p.boundingBox)
            }
            let halfDepth = max(35.0, simd_length(sceneBox.size) * 0.65)
            let d = cutPlane.depthDirection
            let p0 = cutPlane.worldStart - d * halfDepth
            let p1 = cutPlane.worldEnd - d * halfDepth
            let p2 = cutPlane.worldEnd + d * halfDepth
            let p3 = cutPlane.worldStart + d * halfDepth

            let nF = SIMD3<Float>(Float(cutPlane.planeNormal.x), Float(cutPlane.planeNormal.y), Float(cutPlane.planeNormal.z))
            let v0 = RenderVertex(position: SIMD3<Float>(Float(p0.x), Float(p0.y), Float(p0.z)), normal: nF)
            let v1 = RenderVertex(position: SIMD3<Float>(Float(p1.x), Float(p1.y), Float(p1.z)), normal: nF)
            let v2 = RenderVertex(position: SIMD3<Float>(Float(p2.x), Float(p2.y), Float(p2.z)), normal: nF)
            let v3 = RenderVertex(position: SIMD3<Float>(Float(p3.x), Float(p3.y), Float(p3.z)), normal: nF)
            let quadVerts = [v0, v1, v2, v0, v2, v3]

            if let qBuf = device.makeBuffer(
                bytes: quadVerts,
                length: MemoryLayout<RenderVertex>.stride * quadVerts.count,
                options: .storageModeShared
            ) {
                transientBuffers.append(qBuf)
                enc.setRenderPipelineState(ghostPipeline)
                enc.setDepthStencilState(depthReadOnlyState)
                enc.setCullMode(.none)
                enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                var planeUniforms = ObjectUniforms(
                    baseColor: SIMD4<Float>(0.98, 0.22, 0.24, 0.24),
                    selected: 0,
                    hovered: 0,
                    depthBias: 0
                )
                enc.setVertexBuffer(qBuf, offset: 0, index: 0)
                enc.setVertexBytes(&planeUniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.setFragmentBytes(&planeUniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: quadVerts.count)
            }

            // Crisp crimson bounding outlines around every object that will be cut
            if !snapshot.cutTargetedPartIDs.isEmpty {
                enc.setRenderPipelineState(thickLinePipeline)
                enc.setDepthStencilState(depthAlwaysState)
                enc.setCullMode(.none)
                enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

                for part in snapshot.evaluatedParts where snapshot.cutTargetedPartIDs.contains(part.partID) {
                    let boxPts = boundingBoxLineVertices(part.boundingBox)
                    drawUniformThickSegments(
                        endpoints: boxPts,
                        color: SIMD4<Float>(1.0, 0.28, 0.28, 0.90),
                        halfWidthPx: max(1.3, 1.05 * backingScale),
                        encoder: enc
                    )
                }
            }
        }

        // 9. Fit-the-Hole connecting preview bridge from hovered candidate object -> locked target hole
        if snapshot.isFitHoleMode,
           let targetHoleID = snapshot.fitTargetHoleID,
           let hoveredObjID = snapshot.fitHoveredPartID,
           let hoveredObj = snapshot.evaluatedParts.first(where: { $0.partID == hoveredObjID }),
           let targetPreview = snapshot.evaluatedParts.lazy.flatMap(\.holePreviews).first(where: { $0.holeID == targetHoleID }) {
            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            let pFrom = hoveredObj.boundingBox.center
            let pTo = targetPreview.worldEntryPoint + targetPreview.worldNormal * 1.5
            drawUniformThickSegments(
                endpoints: [
                    SIMD3<Float>(Float(pFrom.x), Float(pFrom.y), Float(pFrom.z)),
                    SIMD3<Float>(Float(pTo.x), Float(pTo.y), Float(pTo.z))
                ],
                color: SIMD4<Float>(0.60, 0.32, 1.0, 0.95),
                halfWidthPx: max(1.8, 1.45 * backingScale),
                encoder: enc
            )
        }

        // 10. Non-Destructive X-Ray Cross-Section Plane Outline Frame
        if snapshot.sectionPlaneEnabled, !snapshot.evaluatedParts.isEmpty {
            var sceneBox = BoundingBox3D.zero
            for p in snapshot.evaluatedParts {
                sceneBox = sceneBox.union(p.boundingBox)
            }
            if !sceneBox.isEmpty {
                let pad = 8.0
                let mn = sceneBox.min - SIMD3(pad, pad, pad)
                let mx = sceneBox.max + SIMD3(pad, pad, pad)
                let v = snapshot.sectionOffsetMM
                let corners: [SIMD3<Float>]
                switch snapshot.sectionAxis {
                case .x:
                    let x = Float(v)
                    corners = [
                        SIMD3(x, Float(mn.y), Float(max(0, mn.z))),
                        SIMD3(x, Float(mx.y), Float(max(0, mn.z))),
                        SIMD3(x, Float(mx.y), Float(mx.z)),
                        SIMD3(x, Float(mn.y), Float(mx.z))
                    ]
                case .y:
                    let y = Float(v)
                    corners = [
                        SIMD3(Float(mn.x), y, Float(max(0, mn.z))),
                        SIMD3(Float(mx.x), y, Float(max(0, mn.z))),
                        SIMD3(Float(mx.x), y, Float(mx.z)),
                        SIMD3(Float(mn.x), y, Float(mx.z))
                    ]
                case .z:
                    let z = Float(v)
                    corners = [
                        SIMD3(Float(mn.x), Float(mn.y), z),
                        SIMD3(Float(mx.x), Float(mn.y), z),
                        SIMD3(Float(mx.x), Float(mx.y), z),
                        SIMD3(Float(mn.x), Float(mx.y), z)
                    ]
                }
                let framePts: [SIMD3<Float>] = [
                    corners[0], corners[1],
                    corners[1], corners[2],
                    corners[2], corners[3],
                    corners[3], corners[0]
                ]
                enc.setRenderPipelineState(thickLinePipeline)
                enc.setDepthStencilState(depthAlwaysState)
                enc.setCullMode(.none)
                enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                drawUniformThickSegments(
                    endpoints: framePts,
                    color: SIMD4<Float>(0.10, 0.78, 0.96, 0.78),
                    halfWidthPx: max(1.2, 0.95 * backingScale),
                    encoder: enc
                )
            }
        }

        // 11. Measure Tool 3D Caliper Line & Endpoint Ticks
        if let start = snapshot.measureStart, let end = snapshot.measureEnd ?? snapshot.measureHovered {
            let pA = SIMD3<Float>(Float(start.worldPoint.x), Float(start.worldPoint.y), Float(start.worldPoint.z))
            let pB = SIMD3<Float>(Float(end.worldPoint.x), Float(end.worldPoint.y), Float(end.worldPoint.z))

            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            // Main caliper line
            drawUniformThickSegments(
                endpoints: [pA, pB],
                color: SIMD4<Float>(0.98, 0.72, 0.14, 0.98),
                halfWidthPx: max(2.0, 1.5 * backingScale),
                encoder: enc
            )

            // Subtle axis projection legs (X, Y, Z) so you immediately see ΔX, ΔY, ΔZ in 3D!
            let pX = SIMD3<Float>(pB.x, pA.y, pA.z)
            let pXY = SIMD3<Float>(pB.x, pB.y, pA.z)
            var legs: [SIMD3<Float>] = []
            if abs(pB.x - pA.x) > 0.2 { legs.append(contentsOf: [pA, pX]) }
            if abs(pB.y - pA.y) > 0.2 { legs.append(contentsOf: [pX, pXY]) }
            if abs(pB.z - pA.z) > 0.2 { legs.append(contentsOf: [pXY, pB]) }
            if !legs.isEmpty {
                drawUniformThickSegments(
                    endpoints: legs,
                    color: SIMD4<Float>(0.18, 0.80, 0.98, 0.55),
                    halfWidthPx: max(1.0, 0.8 * backingScale),
                    encoder: enc
                )
            }
        }

        // 12. Test-Modelo Joint Axes & Fusion-Style Glowing Crimson 3D Collision Volumes!
        if snapshot.isTestModeloMode {

            // 12a. Draw glowing motion joint axes (Gear axles, Hinge pins, Slide vectors, Screw axes)
            let enabledMechs = snapshot.testMechanisms.filter(\.isEnabled)
            if !enabledMechs.isEmpty {
                enc.setRenderPipelineState(thickLinePipeline)
                enc.setDepthStencilState(depthAlwaysState)
                enc.setCullMode(.none)
                enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

                for mech in enabledMechs {
                    let axisColor: SIMD4<Float>
                    switch mech.kind {
                    case .gearTrain:   axisColor = SIMD4<Float>(1.00, 0.72, 0.14, 0.92)
                    case .hinge:       axisColor = SIMD4<Float>(0.42, 0.48, 1.00, 0.95)
                    case .slide:       axisColor = SIMD4<Float>(0.10, 0.86, 0.68, 0.95)
                    case .screw:       axisColor = SIMD4<Float>(0.12, 0.78, 0.96, 0.95)
                    case .customSpin:  axisColor = SIMD4<Float>(0.80, 0.42, 1.00, 0.92)
                    case .customSlide: axisColor = SIMD4<Float>(0.24, 0.88, 0.48, 0.92)
                    }

                    if mech.kind == .gearTrain && !mech.gearMembers.isEmpty {
                        for g in mech.gearMembers {
                            let halfL = max(8.0, g.pitchRadiusMM * 0.45)
                            let p0 = g.pivot - g.axis * halfL
                            let p1 = g.pivot + g.axis * halfL
                            drawUniformThickSegments(
                                endpoints: [
                                    SIMD3<Float>(Float(p0.x), Float(p0.y), Float(p0.z)),
                                    SIMD3<Float>(Float(p1.x), Float(p1.y), Float(p1.z))
                                ],
                                color: axisColor,
                                halfWidthPx: max(1.6, 1.25 * backingScale),
                                encoder: enc
                            )
                        }
                    } else {
                        let a = SIMD3<Float>(Float(mech.visualAxisStart.x), Float(mech.visualAxisStart.y), Float(mech.visualAxisStart.z))
                        let b = SIMD3<Float>(Float(mech.visualAxisEnd.x), Float(mech.visualAxisEnd.y), Float(mech.visualAxisEnd.z))
                        drawUniformThickSegments(
                            endpoints: [a, b],
                            color: axisColor,
                            halfWidthPx: max(1.8, 1.4 * backingScale),
                            encoder: enc
                        )
                    }
                }
            }

            // 12b. Draw exact 3D Manifold collision intersection volumes in glowing X-Ray crimson red!
            if !snapshot.testCollisionMeshes.isEmpty {
                enc.setRenderPipelineState(ghostPipeline)
                enc.setDepthStencilState(depthAlwaysState)
                enc.setCullMode(.none)
                enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

                for colMesh in snapshot.testCollisionMeshes {
                    if let cBuf = makeTemporaryBuffers(for: colMesh) {
                        transientBuffers.append(cBuf.vertexBuffer)
                        transientBuffers.append(cBuf.indexBuffer)
                        drawGhost(
                            buffers: cBuf,
                            color: SIMD4<Float>(1.0, 0.10, 0.14, 0.86),
                            encoder: enc
                        )
                    }
                }
            }
        }

        // 13. Assemblo Smart Magnetic Assembly — 60 FPS GPU Snap Ghost, Anchor Rings & Seam Connector Pins!
        if snapshot.isAssembloMode {

            // 13a. Live 60 FPS GPU Translucent Ghost of Moving Part at the Snapped Pose!
            if let snap = snapshot.assembloSnapPreview,
               let partBuf = partCache[snap.movingPartID]?.buffers {
                enc.setRenderPipelineState(ghostPipeline)
                enc.setDepthStencilState(depthReadOnlyState)
                enc.setCullMode(.none)
                enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                let mat = float4x4FromDouble(snap.deltaMatrix)
                drawGhost(
                    buffers: partBuf,
                    color: SIMD4<Float>(0.08, 0.84, 0.72, 0.56),
                    modelMatrix: mat,
                    encoder: enc
                )
            }

            // 13b. Exact 3D Collision Overlay inside Assemblo when Check Fit flags an overlap
            if !snapshot.assembloCollisionMeshes.isEmpty {
                enc.setRenderPipelineState(ghostPipeline)
                enc.setDepthStencilState(depthAlwaysState)
                enc.setCullMode(.none)
                enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                for colMesh in snapshot.assembloCollisionMeshes {
                    if let cBuf = makeTemporaryBuffers(for: colMesh) {
                        transientBuffers.append(cBuf.vertexBuffer)
                        transientBuffers.append(cBuf.indexBuffer)
                        drawGhost(buffers: cBuf, color: SIMD4<Float>(1.0, 0.16, 0.18, 0.82), encoder: enc)
                    }
                }
            }

            // 13c. Glowing Magnetic Anchor Rings, Normal Arrows & Snap Connecting Line
            if snapshot.assembloPickedAnchor != nil || snapshot.assembloHoveredAnchor != nil || snapshot.assembloConnectorPreview != nil {
                enc.setRenderPipelineState(thickLinePipeline)
                enc.setDepthStencilState(depthAlwaysState)
                enc.setCullMode(.none)
                enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

                if let picked = snapshot.assembloPickedAnchor {
                    drawAssembloAnchorRing(
                        anchor: picked,
                        color: SIMD4<Float>(0.10, 0.90, 0.62, 1.0),
                        backingScale: backingScale,
                        encoder: enc
                    )
                }
                if let hovered = snapshot.assembloHoveredAnchor {
                    let isTarget = (snapshot.assembloPickedAnchor != nil && hovered.partID != snapshot.assembloPickedAnchor?.partID)
                    let col = isTarget
                        ? SIMD4<Float>(0.14, 0.76, 1.0, 1.0)
                        : SIMD4<Float>(1.0, 0.74, 0.16, 1.0)
                    drawAssembloAnchorRing(
                        anchor: hovered,
                        color: col,
                        backingScale: backingScale,
                        encoder: enc
                    )
                }
                if let snap = snapshot.assembloSnapPreview {
                    let a = SIMD3<Float>(Float(snap.anchorA.worldPoint.x), Float(snap.anchorA.worldPoint.y), Float(snap.anchorA.worldPoint.z))
                    let b = SIMD3<Float>(Float(snap.anchorB.worldPoint.x), Float(snap.anchorB.worldPoint.y), Float(snap.anchorB.worldPoint.z))
                    drawUniformThickSegments(
                        endpoints: [a, b],
                        color: SIMD4<Float>(0.10, 0.94, 0.76, 0.92),
                        halfWidthPx: max(1.8, 1.45 * backingScale),
                        encoder: enc
                    )
                }
                if let conn = snapshot.assembloConnectorPreview {
                    drawAssembloConnectorRings(
                        preview: conn,
                        backingScale: backingScale,
                        encoder: enc
                    )
                }
            }
        }

        // 14. v1.5.0 Print Prep: Live 3D Brim / Mouse Ears (Mint-Cyan) & Breakaway Supports (Amber-Gold)!
        if snapshot.printPrepBrimMesh != nil || snapshot.printPrepSupportMesh != nil {
            enc.setRenderPipelineState(ghostPipeline)
            enc.setDepthStencilState(depthReadOnlyState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            if let brimMesh = snapshot.printPrepBrimMesh, !brimMesh.isEmpty,
               let bBuf = makeTemporaryBuffers(for: brimMesh) {
                transientBuffers.append(bBuf.vertexBuffer)
                transientBuffers.append(bBuf.indexBuffer)
                drawGhost(buffers: bBuf, color: SIMD4<Float>(0.10, 0.84, 0.88, 0.74), encoder: enc)
            }
            if let supMesh = snapshot.printPrepSupportMesh, !supMesh.isEmpty,
               let sBuf = makeTemporaryBuffers(for: supMesh) {
                transientBuffers.append(sBuf.vertexBuffer)
                transientBuffers.append(sBuf.indexBuffer)
                drawGhost(buffers: sBuf, color: SIMD4<Float>(1.0, 0.66, 0.14, 0.74), encoder: enc)
            }
        }

        // 14a. Underside Transparent Glass Bed Pass (only when camera is below Z = 0, blended cleanly over underside!)
        if lookingFromUnderBed {
            drawPrintBeds(encoder: enc, frameUniforms: &frameUniforms, depthState: depthReadOnlyState)
        }

        // 14b. Interactive Print Prep hover guides (Red highlight = click to delete pillar; Cyan pillar = click to add!)
        if snapshot.isPrintPrepMode && (snapshot.hoveredSupportAnchor != nil || snapshot.hoveredManualSupportTop != nil) {
            enc.setRenderPipelineState(thickLinePipeline)
            enc.setDepthStencilState(depthAlwaysState)
            enc.setCullMode(.none)
            enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)

            if let anc = snapshot.hoveredSupportAnchor {
                let p0 = SIMD3<Float>(Float(anc.basePoint.x), Float(anc.basePoint.y), Float(anc.basePoint.z))
                let p1 = SIMD3<Float>(Float(anc.topPoint.x), Float(anc.topPoint.y), Float(anc.topPoint.z))
                drawUniformThickSegments(
                    endpoints: [p0, p1],
                    color: SIMD4<Float>(1.0, 0.22, 0.24, 1.0),
                    halfWidthPx: max(2.6, 2.0 * backingScale),
                    encoder: enc
                )
            } else if let top = snapshot.hoveredManualSupportTop {
                let p0 = SIMD3<Float>(Float(top.x), Float(top.y), Float(snapshot.hoveredManualSupportBaseZ))
                let p1 = SIMD3<Float>(Float(top.x), Float(top.y), Float(top.z))
                var segs: [SIMD3<Float>] = [p0, p1]
                let steps = 20
                let r: Float = 2.0
                for i in 0..<steps {
                    let a0 = Float(i) * (2.0 * .pi / Float(steps))
                    let a1 = Float(i + 1) * (2.0 * .pi / Float(steps))
                    segs.append(SIMD3<Float>(p1.x + cos(a0) * r, p1.y + sin(a0) * r, p1.z))
                    segs.append(SIMD3<Float>(p1.x + cos(a1) * r, p1.y + sin(a1) * r, p1.z))
                }
                drawUniformThickSegments(
                    endpoints: segs,
                    color: SIMD4<Float>(0.10, 0.88, 0.96, 0.98),
                    halfWidthPx: max(2.0, 1.6 * backingScale),
                    encoder: enc
                )
            }
        }
    }

    private func drawPrintBeds(
        encoder enc: MTLRenderCommandEncoder,
        frameUniforms: inout FrameUniforms,
        depthState: MTLDepthStencilState
    ) {
        enc.setRenderPipelineState(gridPipeline)
        enc.setDepthStencilState(depthState)
        enc.setCullMode(.none)
        enc.setVertexBuffer(bedQuadBuffer, offset: 0, index: 0)
        enc.setVertexBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentBytes(&frameUniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        let plateCount = max(1, min(PrintBedSpec.maxBedCount, snapshot.bedCount))
        for plateIdx in 0..<plateCount {
            let centerXY = PrintBedSpec.plateCenterXY(
                index: plateIdx,
                bedWidth: snapshot.bedSize.x,
                bedDepth: snapshot.bedSize.y
            )
            var plateUniforms = GridPlateUniforms(
                offsetAndActive: SIMD4<Float>(
                    Float(centerXY.x),
                    Float(centerXY.y),
                    plateIdx == snapshot.activeBedIndex ? 1.0 : 0.0,
                    Float(plateCount)
                )
            )
            enc.setVertexBytes(&plateUniforms, length: MemoryLayout<GridPlateUniforms>.stride, index: 2)
            enc.setFragmentBytes(&plateUniforms, length: MemoryLayout<GridPlateUniforms>.stride, index: 2)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }
    }

    private func drawRotationGizmo(
        _ gizmo: RotationGizmoState,
        backingScale: Float,
        encoder: MTLRenderCommandEncoder
    ) {
        let baseHalfW = max(2.2, 1.85 * backingScale)
        let ringSegs = 72

        for axis in RotationAxis.allCases {
            let isActive = gizmo.activeAxis == axis
            let isHovered = gizmo.hoveredAxis == axis
            let isDimmed = (gizmo.activeAxis != nil && !isActive)

            let baseRGB: SIMD3<Float>
            switch axis {
            case .x: baseRGB = SIMD3<Float>(0.98, 0.24, 0.24)
            case .y: baseRGB = SIMD3<Float>(0.16, 0.86, 0.42)
            case .z: baseRGB = SIMD3<Float>(0.14, 0.54, 1.00)
            }
            let alpha: Float = isActive ? 1.0 : (isHovered ? 1.0 : (isDimmed ? 0.25 : 0.90))
            let color = SIMD4<Float>(baseRGB.x, baseRGB.y, baseRGB.z, alpha)
            let hw = (isActive || isHovered) ? (baseHalfW * 1.55) : baseHalfW

            let basis = axis.tangentBasis
            var pts: [SIMD3<Float>] = []
            pts.reserveCapacity(ringSegs * 2 + 4)

            for i in 0..<ringSegs {
                let a0 = (2.0 * .pi * Double(i)) / Double(ringSegs)
                let a1 = (2.0 * .pi * Double(i + 1)) / Double(ringSegs)
                let p0 = gizmo.center + (basis.u * cos(a0) + basis.v * sin(a0)) * gizmo.radius
                let p1 = gizmo.center + (basis.u * cos(a1) + basis.v * sin(a1)) * gizmo.radius
                pts.append(SIMD3<Float>(Float(p0.x), Float(p0.y), Float(p0.z)))
                pts.append(SIMD3<Float>(Float(p1.x), Float(p1.y), Float(p1.z)))
            }

            // While dragging this ring, draw radial start & current spokes to visualize the swept angle!
            if isActive {
                let cF = SIMD3<Float>(Float(gizmo.center.x), Float(gizmo.center.y), Float(gizmo.center.z))
                let aStart = gizmo.activeStartAngleRad
                let aCur = aStart + gizmo.activeDeltaDeg * .pi / 180.0
                let pStart = gizmo.center + (basis.u * cos(aStart) + basis.v * sin(aStart)) * gizmo.radius
                let pCur = gizmo.center + (basis.u * cos(aCur) + basis.v * sin(aCur)) * gizmo.radius
                pts.append(cF)
                pts.append(SIMD3<Float>(Float(pStart.x), Float(pStart.y), Float(pStart.z)))
                pts.append(cF)
                pts.append(SIMD3<Float>(Float(pCur.x), Float(pCur.y), Float(pCur.z)))
            }

            drawUniformThickSegments(endpoints: pts, color: color, halfWidthPx: hw, encoder: encoder)
        }
    }

    private func drawFaceTarget(
        face: FacePick,
        color: SIMD4<Float>,
        backingScale: Float,
        encoder: MTLRenderCommandEncoder
    ) {
        let n = simd_normalize(face.worldNormal)
        let ref: SIMD3<Double> = abs(n.z) < 0.9 ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(0, 1, 0)
        let u = simd_normalize(simd_cross(ref, n))
        let v = simd_normalize(simd_cross(n, u))

        let origin = face.worldPoint + n * 0.35
        let ringRadius = 6.5
        let segs = 32
        var pts: [SIMD3<Float>] = []
        pts.reserveCapacity(segs * 2 + 12)

        func addSeg(_ a: SIMD3<Double>, _ b: SIMD3<Double>) {
            pts.append(SIMD3<Float>(Float(a.x), Float(a.y), Float(a.z)))
            pts.append(SIMD3<Float>(Float(b.x), Float(b.y), Float(b.z)))
        }

        // Outer target ring on the chosen face
        for i in 0..<segs {
            let a0 = (2.0 * .pi * Double(i)) / Double(segs)
            let a1 = (2.0 * .pi * Double(i + 1)) / Double(segs)
            addSeg(
                origin + (u * cos(a0) + v * sin(a0)) * ringRadius,
                origin + (u * cos(a1) + v * sin(a1)) * ringRadius
            )
        }

        // Crosshair inside target pad
        addSeg(origin - u * 4.0, origin + u * 4.0)
        addSeg(origin - v * 4.0, origin + v * 4.0)

        // Outward surface normal arrow so orientation is unmistakable
        let tip = origin + n * 12.0
        let neck = origin + n * 8.5
        addSeg(origin, tip)
        addSeg(tip, neck + u * 2.4)
        addSeg(tip, neck - u * 2.4)
        addSeg(tip, neck + v * 2.4)
        addSeg(tip, neck - v * 2.4)

        drawUniformThickSegments(
            endpoints: pts,
            color: color,
            halfWidthPx: max(1.7, 1.45 * backingScale),
            encoder: encoder
        )
    }

    private func drawUniformThickSegments(
        endpoints: [SIMD3<Float>],
        color: SIMD4<Float>,
        halfWidthPx: Float,
        encoder: MTLRenderCommandEncoder
    ) {
        guard endpoints.count >= 2 else { return }
        let segCount = endpoints.count / 2
        var verts: [ThickLineVertex] = []
        verts.reserveCapacity(segCount * 6)
        for i in 0..<segCount {
            let a = endpoints[i * 2]
            let b = endpoints[i * 2 + 1]
            let pa = SIMD4<Float>(a.x, a.y, a.z, 1)
            let pb = SIMD4<Float>(b.x, b.y, b.z, 1)
            let v0 = ThickLineVertex(posA: pa, posB: pb, cornerData: SIMD4<Float>(0, -1, halfWidthPx, 0))
            let v1 = ThickLineVertex(posA: pa, posB: pb, cornerData: SIMD4<Float>(1, -1, halfWidthPx, 0))
            let v2 = ThickLineVertex(posA: pa, posB: pb, cornerData: SIMD4<Float>(1,  1, halfWidthPx, 0))
            let v3 = ThickLineVertex(posA: pa, posB: pb, cornerData: SIMD4<Float>(0,  1, halfWidthPx, 0))
            verts.append(contentsOf: [v0, v1, v2, v0, v2, v3])
        }
        guard let buf = device.makeBuffer(
            bytes: verts,
            length: MemoryLayout<ThickLineVertex>.stride * verts.count,
            options: .storageModeShared
        ) else { return }
        transientBuffers.append(buf)

        var uniforms = ObjectUniforms(baseColor: color, selected: 0, hovered: 0, depthBias: 0.0007)
        encoder.setVertexBuffer(buf, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: verts.count)
    }

    private func drawMorphoBrushRing(
        pick: FacePick,
        radiusMM: Double,
        mode: MorphoBrushMode,
        backingScale: Float,
        encoder: MTLRenderCommandEncoder
    ) {
        let n = simd_length(pick.worldNormal) > 1e-6 ? simd_normalize(pick.worldNormal) : SIMD3<Double>(0, 0, 1)
        let ref: SIMD3<Double> = abs(n.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0)
        let u = simd_normalize(simd_cross(ref, n))
        let v = simd_cross(n, u)
        let center = pick.worldPoint + n * 0.25
        let r = max(2.0, radiusMM)

        let ringColor: SIMD4<Float> = mode == .pushOut
            ? SIMD4<Float>(0.88, 0.26, 0.96, 0.96)
            : SIMD4<Float>(0.16, 0.76, 1.00, 0.96)

        // Outer brush influence circle + inner falloff peak ring
        let segs = 40
        var outerPts: [SIMD3<Float>] = []
        var innerPts: [SIMD3<Float>] = []
        outerPts.reserveCapacity(segs * 2)
        innerPts.reserveCapacity(segs * 2)
        for i in 0..<segs {
            let a0 = (2.0 * Double.pi * Double(i)) / Double(segs)
            let a1 = (2.0 * Double.pi * Double(i + 1)) / Double(segs)
            let p0 = center + (u * cos(a0) + v * sin(a0)) * r
            let p1 = center + (u * cos(a1) + v * sin(a1)) * r
            outerPts.append(SIMD3<Float>(Float(p0.x), Float(p0.y), Float(p0.z)))
            outerPts.append(SIMD3<Float>(Float(p1.x), Float(p1.y), Float(p1.z)))

            let q0 = center + (u * cos(a0) + v * sin(a0)) * (r * 0.35)
            let q1 = center + (u * cos(a1) + v * sin(a1)) * (r * 0.35)
            innerPts.append(SIMD3<Float>(Float(q0.x), Float(q0.y), Float(q0.z)))
            innerPts.append(SIMD3<Float>(Float(q1.x), Float(q1.y), Float(q1.z)))
        }
        drawUniformThickSegments(
            endpoints: outerPts,
            color: ringColor,
            halfWidthPx: max(1.8, 1.4 * backingScale),
            encoder: encoder
        )
        drawUniformThickSegments(
            endpoints: innerPts,
            color: SIMD4<Float>(ringColor.x, ringColor.y, ringColor.z, 0.45),
            halfWidthPx: max(1.1, 0.85 * backingScale),
            encoder: encoder
        )

        // Normal direction arrow (pointing out for Push Out, pointing inward for Push In)
        let arrowLen = min(max(4.0, r * 0.6), 12.0)
        let tip = center + n * arrowLen
        let headBase = mode == .pushOut ? (tip - n * 2.2) : (center + n * 2.2)
        let headTip = mode == .pushOut ? tip : center
        let arrowPts: [SIMD3<Float>] = [
            SIMD3<Float>(Float(center.x), Float(center.y), Float(center.z)),
            SIMD3<Float>(Float(tip.x), Float(tip.y), Float(tip.z)),
            SIMD3<Float>(Float(headTip.x), Float(headTip.y), Float(headTip.z)),
            SIMD3<Float>(Float((headBase + u * 1.4).x), Float((headBase + u * 1.4).y), Float((headBase + u * 1.4).z)),
            SIMD3<Float>(Float(headTip.x), Float(headTip.y), Float(headTip.z)),
            SIMD3<Float>(Float((headBase - u * 1.4).x), Float((headBase - u * 1.4).y), Float((headBase - u * 1.4).z))
        ]
        drawUniformThickSegments(
            endpoints: arrowPts,
            color: ringColor,
            halfWidthPx: max(1.8, 1.4 * backingScale),
            encoder: encoder
        )
    }

    private func hostPartColor(for hostPartID: UUID) -> PartColor {
        for part in snapshot.evaluatedParts {
            if part.partID == hostPartID {
                return part.node.color
            }
            if part.holePreviews.contains(where: { $0.ownerPartID == hostPartID }) {
                return part.node.color
            }
        }
        return .studioBlue
    }

    private func drawThickGuideSegments(
        endpoints: [SIMD3<Float>],
        color: SIMD4<Float>,
        halfWidthPx: Float,
        encoder: MTLRenderCommandEncoder
    ) {
        guard endpoints.count >= 2 else { return }
        let segCount = endpoints.count / 2
        var verts: [ThickLineVertex] = []
        verts.reserveCapacity(segCount * 6)

        for i in 0..<segCount {
            let a = endpoints[i * 2]
            let b = endpoints[i * 2 + 1]
            let pa = SIMD4<Float>(a.x, a.y, a.z, 1)
            let pb = SIMD4<Float>(b.x, b.y, b.z, 1)

            // First segment is the full edge-to-edge main line; tick marks are slightly slimmer
            let hw = (i == 0) ? halfWidthPx : (halfWidthPx * 0.8)
            let v0 = ThickLineVertex(posA: pa, posB: pb, cornerData: SIMD4<Float>(0, -1, hw, 0))
            let v1 = ThickLineVertex(posA: pa, posB: pb, cornerData: SIMD4<Float>(1, -1, hw, 0))
            let v2 = ThickLineVertex(posA: pa, posB: pb, cornerData: SIMD4<Float>(1,  1, hw, 0))
            let v3 = ThickLineVertex(posA: pa, posB: pb, cornerData: SIMD4<Float>(0,  1, hw, 0))
            verts.append(contentsOf: [v0, v1, v2, v0, v2, v3])
        }

        guard let buf = device.makeBuffer(
            bytes: verts,
            length: MemoryLayout<ThickLineVertex>.stride * verts.count,
            options: .storageModeShared
        ) else { return }
        transientBuffers.append(buf)

        var uniforms = ObjectUniforms(baseColor: color, selected: 0, hovered: 0, depthBias: 0.0006)
        encoder.setVertexBuffer(buf, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: verts.count)
    }

    private func drawAssembloAnchorRing(
        anchor: AssembloAnchor,
        color: SIMD4<Float>,
        backingScale: Float,
        encoder: MTLRenderCommandEncoder
    ) {
        let n = simd_length(anchor.worldNormal) > 1e-6 ? simd_normalize(anchor.worldNormal) : SIMD3<Double>(0, 0, 1)
        let ref: SIMD3<Double> = abs(n.z) < 0.9 ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(1, 0, 0)
        let u = simd_normalize(simd_cross(n, ref))
        let v = simd_cross(n, u)
        let radius = max(3.2, min(22.0, anchor.radiusMM > 0.5 ? anchor.radiusMM : 5.5))
        let c = anchor.worldPoint + n * 0.25

        var segs: [SIMD3<Float>] = []
        let steps = anchor.isHex ? 6 : 28
        for i in 0..<steps {
            let a0 = (2.0 * Double.pi * Double(i)) / Double(steps)
            let a1 = (2.0 * Double.pi * Double(i + 1)) / Double(steps)
            let p0 = c + (u * cos(a0) + v * sin(a0)) * radius
            let p1 = c + (u * cos(a1) + v * sin(a1)) * radius
            segs.append(SIMD3<Float>(Float(p0.x), Float(p0.y), Float(p0.z)))
            segs.append(SIMD3<Float>(Float(p1.x), Float(p1.y), Float(p1.z)))
        }

        let crossR = min(radius * 0.5, 3.0)
        let cu0 = c - u * crossR, cu1 = c + u * crossR
        let cv0 = c - v * crossR, cv1 = c + v * crossR
        let tip = c + n * max(7.0, min(14.0, radius * 1.3))
        segs.append(SIMD3<Float>(Float(cu0.x), Float(cu0.y), Float(cu0.z)))
        segs.append(SIMD3<Float>(Float(cu1.x), Float(cu1.y), Float(cu1.z)))
        segs.append(SIMD3<Float>(Float(cv0.x), Float(cv0.y), Float(cv0.z)))
        segs.append(SIMD3<Float>(Float(cv1.x), Float(cv1.y), Float(cv1.z)))
        segs.append(SIMD3<Float>(Float(c.x), Float(c.y), Float(c.z)))
        segs.append(SIMD3<Float>(Float(tip.x), Float(tip.y), Float(tip.z)))

        drawUniformThickSegments(
            endpoints: segs,
            color: color,
            halfWidthPx: max(1.8, 1.5 * backingScale),
            encoder: encoder
        )
    }

    private func drawAssembloConnectorRings(
        preview: AssembloConnectorPreview,
        backingScale: Float,
        encoder: MTLRenderCommandEncoder
    ) {
        let n = simd_normalize(preview.seamNormal)
        let ref: SIMD3<Double> = abs(n.z) < 0.9 ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(1, 0, 0)
        let u = simd_normalize(simd_cross(n, ref))
        let v = simd_cross(n, u)
        let r = max(1.2, preview.spec.diameterMM * 0.5)
        let halfL = max(1.5, preview.spec.lengthMM * 0.7)
        let steps = (preview.spec.kind == .hexKey) ? 6 : 24
        let col: SIMD4<Float> = (preview.spec.kind == .magnetPockets)
            ? SIMD4<Float>(0.96, 0.36, 0.72, 1.0)
            : SIMD4<Float>(0.10, 0.88, 0.68, 1.0)

        var segs: [SIMD3<Float>] = []
        for pt in preview.points {
            let pA = pt - n * halfL
            let pB = pt + n * halfL
            segs.append(SIMD3<Float>(Float(pA.x), Float(pA.y), Float(pA.z)))
            segs.append(SIMD3<Float>(Float(pB.x), Float(pB.y), Float(pB.z)))
            for ringCenter in [pt, pB] {
                for i in 0..<steps {
                    let a0 = (2.0 * Double.pi * Double(i)) / Double(steps)
                    let a1 = (2.0 * Double.pi * Double(i + 1)) / Double(steps)
                    let q0 = ringCenter + (u * cos(a0) + v * sin(a0)) * r
                    let q1 = ringCenter + (u * cos(a1) + v * sin(a1)) * r
                    segs.append(SIMD3<Float>(Float(q0.x), Float(q0.y), Float(q0.z)))
                    segs.append(SIMD3<Float>(Float(q1.x), Float(q1.y), Float(q1.z)))
                }
            }
        }
        drawUniformThickSegments(
            endpoints: segs,
            color: col,
            halfWidthPx: max(1.8, 1.5 * backingScale),
            encoder: encoder
        )
    }

    private func drawGhost(
        buffers: GPUMeshBuffers,
        color: SIMD4<Float>,
        modelMatrix: simd_float4x4 = matrix_identity_float4x4,
        encoder: MTLRenderCommandEncoder
    ) {
        var ghostUniforms = ObjectUniforms(
            baseColor: color,
            selected: 0,
            hovered: 0,
            depthBias: 0,
            modelMatrix: modelMatrix
        )
        encoder.setVertexBuffer(buffers.vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&ghostUniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
        encoder.setFragmentBytes(&ghostUniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
        encoder.drawIndexedPrimitives(
            type: .triangle,
            indexCount: buffers.indexCount,
            indexType: .uint32,
            indexBuffer: buffers.indexBuffer,
            indexBufferOffset: 0
        )
    }

    private func float4x4FromDouble(_ m: simd_double4x4) -> simd_float4x4 {
        simd_float4x4(columns: (
            SIMD4<Float>(Float(m.columns.0.x), Float(m.columns.0.y), Float(m.columns.0.z), Float(m.columns.0.w)),
            SIMD4<Float>(Float(m.columns.1.x), Float(m.columns.1.y), Float(m.columns.1.z), Float(m.columns.1.w)),
            SIMD4<Float>(Float(m.columns.2.x), Float(m.columns.2.y), Float(m.columns.2.z), Float(m.columns.2.w)),
            SIMD4<Float>(Float(m.columns.3.x), Float(m.columns.3.y), Float(m.columns.3.z), Float(m.columns.3.w))
        ))
    }

    private func gpuBuffers(for part: EvaluatedPart) -> GPUMeshBuffers? {
        if let cached = partCache[part.partID], cached.node == part.node {
            return cached.buffers
        }
        guard let buffers = makeTemporaryBuffers(for: part.renderMesh) else { return nil }
        partCache[part.partID] = (part.node, buffers)
        return buffers
    }

    private func makeTemporaryBuffers(for mesh: RenderMesh) -> GPUMeshBuffers? {
        guard !mesh.vertices.isEmpty, !mesh.indices.isEmpty else { return nil }
        guard let vBuf = device.makeBuffer(
            bytes: mesh.vertices,
            length: MemoryLayout<RenderVertex>.stride * mesh.vertices.count,
            options: .storageModeShared
        ),
        let iBuf = device.makeBuffer(
            bytes: mesh.indices,
            length: MemoryLayout<UInt32>.stride * mesh.indices.count,
            options: .storageModeShared
        ) else {
            return nil
        }

        var creaseBuf: MTLBuffer?
        if !mesh.creaseEdgeVertices.isEmpty {
            creaseBuf = device.makeBuffer(
                bytes: mesh.creaseEdgeVertices,
                length: MemoryLayout<SIMD3<Float>>.stride * mesh.creaseEdgeVertices.count,
                options: .storageModeShared
            )
        }

        return GPUMeshBuffers(
            vertexBuffer: vBuf,
            indexBuffer: iBuf,
            indexCount: mesh.indices.count,
            creaseBuffer: creaseBuf,
            creaseVertexCount: mesh.creaseEdgeVertices.count
        )
    }

    private func boundingBoxLineVertices(_ box: BoundingBox3D) -> [SIMD3<Float>] {
        let p = SIMD3<Float>(Float(box.min.x), Float(box.min.y), Float(box.min.z))
        let q = SIMD3<Float>(Float(box.max.x), Float(box.max.y), Float(box.max.z))
        let c000 = SIMD3<Float>(p.x, p.y, p.z)
        let c100 = SIMD3<Float>(q.x, p.y, p.z)
        let c110 = SIMD3<Float>(q.x, q.y, p.z)
        let c010 = SIMD3<Float>(p.x, q.y, p.z)
        let c001 = SIMD3<Float>(p.x, p.y, q.z)
        let c101 = SIMD3<Float>(q.x, p.y, q.z)
        let c111 = SIMD3<Float>(q.x, q.y, q.z)
        let c011 = SIMD3<Float>(p.x, q.y, q.z)
        return [
            c000, c100, c100, c110, c110, c010, c010, c000,
            c001, c101, c101, c111, c111, c011, c011, c001,
            c000, c001, c100, c101, c110, c111, c010, c011
        ]
    }
}
