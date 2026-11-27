import Metal
import MetalKit
import QuartzCore
import simd

final class MetalRainRenderer: NSObject, MTKViewDelegate {
    private struct RainColumn {
        var centerX: Float
        var headY: Float
        var speed: Float
        var lengthInCells: Float
        var cellHeight: Float
        var inverseCellHeight: Float
        var tailDistance: Float
        var glyphSize: SIMD2<Float>
        var glyphUVOffset: UInt32
        var depthBrightness: Float
        var rowCount: Int
        var glyphOffset: Int
    }

    private struct GlyphInstance {
        var position: SIMD2<Float>
        var size: SIMD2<Float>
        var uvOrigin: SIMD2<Float>
        var uvSize: SIMD2<Float>
        var color: SIMD4<Float>
    }

    private struct RainColumnStaticState {
        var metrics0: SIMD4<Float>
        var metrics1: SIMD4<Float>
        var glyphInfo: SIMD4<UInt32>
    }

    struct GlyphUV {
        var origin: SIMD2<Float>
        var size: SIMD2<Float>
    }

    private struct RenderResourceKey: Hashable {
        let deviceID: ObjectIdentifier
        let pixelFormat: MTLPixelFormat
    }

    private struct RenderResources {
        let texture: MTLTexture
        let clockUVs: [GlyphUV]
        let rainUVBuffer: MTLBuffer
        let rainPipeline: MTLRenderPipelineState
        let clockGlyphPipeline: MTLRenderPipelineState
        let compositePipeline: MTLRenderPipelineState
        let presentationPipeline: MTLRenderPipelineState
    }

    private static let resourceLock = NSLock()
    private static var resources: [RenderResourceKey: RenderResources] = [:]
    private static var libraries: [ObjectIdentifier: MTLLibrary] = [:]

    private static func sharedResources(device: MTLDevice, pixelFormat: MTLPixelFormat) -> RenderResources {
        let key = RenderResourceKey(deviceID: ObjectIdentifier(device), pixelFormat: pixelFormat)
        resourceLock.lock()
        defer { resourceLock.unlock() }
        if let cached = resources[key] { return cached }

        let library: MTLLibrary
        if let existing = libraries[key.deviceID] {
            library = existing
        } else {
            do {
                library = try device.makeLibrary(source: shaderSource, options: nil)
            } catch {
                fatalError("Unable to compile Metal shaders: \(error)")
            }
            libraries[key.deviceID] = library
        }

        func pipeline(vertex: String, fragment: String, premultiplied: Bool = false, blending: Bool = true) -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = pixelFormat
            color.isBlendingEnabled = blending
            color.sourceRGBBlendFactor = premultiplied ? .one : .sourceAlpha
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.sourceAlphaBlendFactor = .one
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            do {
                return try device.makeRenderPipelineState(descriptor: descriptor)
            } catch {
                fatalError("Unable to build Metal pipeline: \(error)")
            }
        }

        let texture = makePixelAtlas(device: device)
        let rainUVs = PixelRainFont.Size.allCases.flatMap { size in
            makePixelGlyphUVs(side: size.rawValue, band: size.atlasBand)
        }
        let clockUVs = makePixelGlyphUVs(side: PixelGlyphFont.cellSize) + rainUVs
        let rainUVBuffer = rainUVs.withUnsafeBytes { bytes in
            device.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count, options: .storageModeShared)!
        }
        let result = RenderResources(
            texture: texture, clockUVs: clockUVs, rainUVBuffer: rainUVBuffer,
            rainPipeline: pipeline(vertex: "rain_vertex_main", fragment: "texture_fragment_main"),
            clockGlyphPipeline: pipeline(vertex: "vertex_main", fragment: "pixel_clock_fragment"),
            compositePipeline: pipeline(vertex: "vertex_main", fragment: "texture_fragment_main", premultiplied: true),
            presentationPipeline: pipeline(vertex: "vertex_main", fragment: "texture_fragment_main", blending: false)
        )
        resources[key] = result
        return result
    }

    private struct ClockLayout {
        let origin: SIMD2<Float>
        let size: SIMD2<Float>
        let cellAdvance: Float
        let firstGlyphCenter: Float
        let glyphAdvance: Float
        let glyphSize: SIMD2<Float>
        let glowSize: SIMD2<Float>?
        let glyphUVOffset: Int
    }

    private struct Uniforms {
        var viewportSize: SIMD2<Float>
        var rainVisibleSlotsPerColumn: UInt32
        var padding: UInt32
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct GlyphInstance {
        float2 position;
        float2 size;
        float2 uvOrigin;
        float2 uvSize;
        float4 color;
    };

    struct RainColumnStaticState {
        float4 metrics0;
        float4 metrics1;
        uint4 glyphInfo;
    };

    struct GlyphUV {
        float2 origin;
        float2 size;
    };

    struct Uniforms {
        float2 viewportSize;
        uint rainVisibleSlotsPerColumn;
        uint padding;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
        float4 color;
    };

    vertex VertexOut vertex_main(
        uint vertexID [[vertex_id]],
        uint instanceID [[instance_id]],
        constant GlyphInstance *instances [[buffer(0)]],
        constant Uniforms &uniforms [[buffer(1)]]
    ) {
        float2 corners[6] = {
            float2(-0.5, -0.5),
            float2(0.5, -0.5),
            float2(-0.5, 0.5),
            float2(0.5, -0.5),
            float2(0.5, 0.5),
            float2(-0.5, 0.5)
        };

        float2 texcoords[6] = {
            float2(0.0, 0.0),
            float2(1.0, 0.0),
            float2(0.0, 1.0),
            float2(1.0, 0.0),
            float2(1.0, 1.0),
            float2(0.0, 1.0)
        };

        GlyphInstance instance = instances[instanceID];
        float2 pixel = instance.position + corners[vertexID] * instance.size;
        float2 clip = float2(
            pixel.x / uniforms.viewportSize.x * 2.0 - 1.0,
            1.0 - pixel.y / uniforms.viewportSize.y * 2.0
        );

        VertexOut out;
        out.position = float4(clip, 0.0, 1.0);
        out.uv = instance.uvOrigin + texcoords[vertexID] * instance.uvSize;
        out.color = instance.color;
        return out;
    }

    static float4 rain_color(float depthBrightness, float ageInCells, float length) {
        float progress = min(1.0, max(0.0, ageInCells) / max(1.0, length));

        if (ageInCells < 1.0) {
            return float4(
                0.45 + 0.38 * depthBrightness,
                0.72 + 0.28 * depthBrightness,
                0.45 + 0.30 * depthBrightness,
                0.62 + 0.34 * depthBrightness
            );
        }

        float alpha = max(0.025, pow(1.0 - progress, 1.7) * (0.42 + 0.58 * depthBrightness));
        return float4(
            0.0,
            0.34 + 0.48 * depthBrightness,
            0.05 + 0.14 * depthBrightness,
            alpha
        );
    }

    vertex VertexOut rain_vertex_main(
        uint vertexID [[vertex_id]],
        uint instanceID [[instance_id]],
        constant RainColumnStaticState *columns [[buffer(0)]],
        constant Uniforms &uniforms [[buffer(1)]],
        constant uint *glyphIndices [[buffer(2)]],
        constant GlyphUV *glyphUVs [[buffer(3)]],
        constant float *headYs [[buffer(4)]]
    ) {
        float2 texcoords[4] = {
            float2(0.0, 0.0),
            float2(1.0, 0.0),
            float2(0.0, 1.0),
            float2(1.0, 1.0)
        };

        uint slotsPerColumn = max(1u, uniforms.rainVisibleSlotsPerColumn);
        uint columnIndex = instanceID / slotsPerColumn;
        uint slot = instanceID - columnIndex * slotsPerColumn;
        RainColumnStaticState column = columns[columnIndex];

        float cellHeight = column.metrics0.y;
        float inverseCellHeight = column.metrics0.z;
        float length = column.metrics0.w;
        float2 glyphSize = column.metrics1.xy;
        float depthBrightness = column.metrics1.z;
        float headY = headYs[columnIndex];
        uint rowCount = column.glyphInfo.x;
        uint glyphOffset = column.glyphInfo.y;
        uint safeRowCount = max(1u, rowCount);
        uint firstVisibleRow = uint(max(0.0, ceil((headY - length * cellHeight) * inverseCellHeight)));
        uint row = firstVisibleRow + slot;
        uint glyphRow = min(row, safeRowCount - 1u);
        uint glyphIndex = column.glyphInfo.z + glyphIndices[glyphOffset + glyphRow];
        GlyphUV glyphUV = glyphUVs[glyphIndex];

        float y = float(row) * cellHeight;
        float ageInCells = (headY - y) * inverseCellHeight;
        bool visible = row < rowCount && ageInCells >= 0.0 && ageInCells <= length;
        float visibleMask = visible ? 1.0 : 0.0;
        float2 origin = float2(column.metrics0.x, y + column.metrics1.w);
        float2 pixel = origin + texcoords[vertexID] * glyphSize * visibleMask;
        float2 clip = float2(
            pixel.x / uniforms.viewportSize.x * 2.0 - 1.0,
            1.0 - pixel.y / uniforms.viewportSize.y * 2.0
        );

        VertexOut out;
        out.position = float4(clip, 0.0, 1.0);
        out.uv = glyphUV.origin + texcoords[vertexID] * glyphUV.size;
        out.color = rain_color(depthBrightness, ageInCells, length) * visibleMask;
        return out;
    }

    fragment float4 texture_fragment_main(
        VertexOut in [[stage_in]],
        texture2d<float> sourceTexture [[texture(0)]]
    ) {
        constexpr sampler textureSampler(address::clamp_to_edge, filter::nearest);
        return sourceTexture.sample(textureSampler, in.uv) * in.color;
    }

    fragment float4 pixel_clock_fragment(VertexOut in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
        constexpr sampler nearest(address::clamp_to_edge, filter::nearest);
        float2 atlasSize = float2(atlas.get_width(), atlas.get_height());
        float2 footprint = fwidth(in.uv) * atlasSize;
        if (all(footprint <= 1.001)) {
            return atlas.sample(nearest, in.uv) * in.color;
        }

        // Cover every source dot when fitting all nine glyphs into a very small cluster.
        constexpr float cellSize = \(PixelGlyphFont.cellSize).0;
        float2 center = in.uv * atlasSize;
        float2 cell = floor(center / cellSize) * cellSize;
        float2 lo = max(cell, center - footprint * 0.5);
        float2 hi = min(cell + cellSize, center + footprint * 0.5);
        float coverage = 0.0;
        for (int y = int(floor(lo.y)); y < int(ceil(hi.y)); ++y) {
            for (int x = int(floor(lo.x)); x < int(ceil(hi.x)); ++x) {
                float2 texel = float2(x, y);
                float2 overlap = max(0.0, min(hi, texel + 1.0) - max(lo, texel));
                coverage += atlas.read(uint2(x, y)).a * overlap.x * overlap.y;
            }
        }
        return float4(in.color.rgb, in.color.a * coverage / (footprint.x * footprint.y));
    }

    """

    private static let glyphSymbols = PixelGlyphFont.symbols

    private let minRainLength = 10
    private let maxRainLength = 32
    private var rainGeometry = RainGeometry(pointsToSceneScale: 1)
    private let clockWidthFraction: Float = 0.62
    private let clockSpacingScale: Float = 0.8
    private let rainGlyphMutationPeriod: TimeInterval = 0.5
    private let rainGlyphMutationChance: Float = 0.12

    private let device: MTLDevice
    let commandQueue: MTLCommandQueue
    private let rainPipelineState: MTLRenderPipelineState
    private let pipelineState: MTLRenderPipelineState
    private let texturePipelineState: MTLRenderPipelineState
    private let presentationPipeline: MTLRenderPipelineState
    private let atlasTexture: MTLTexture
    private let clockUVs: [GlyphUV]
    private let rainUVBuffer: MTLBuffer
    private static let frameBufferCount = 3
    private let frameSlots = (0..<frameBufferCount).map { _ in DispatchSemaphore(value: 1) }
    private var rainColumnStaticBuffers = [MTLBuffer?](repeating: nil, count: frameBufferCount)
    private var rainColumnStaticBufferVersions = [UInt64](repeating: 0, count: frameBufferCount)
    private var rainHeadYBuffers = [MTLBuffer?](repeating: nil, count: frameBufferCount)
    private var rainGlyphIndexBuffers = [MTLBuffer?](repeating: nil, count: frameBufferCount)
    private var rainGlyphIndexBufferVersions = [UInt64](repeating: 0, count: frameBufferCount)
    private var rainInstanceCapacity = 1
    private var rainVisibleSlotsPerColumn = 1
    private var rainGlyphRowsPerColumn = 1
    private var rainColumnStaticVersion: UInt64 = 1
    private var rainGlyphIndexVersion: UInt64 = 1
    private var rainGlyphIndices: [UInt32] = []
    private var clockInstanceBuffers = [MTLBuffer?](repeating: nil, count: frameBufferCount)
    private var clockTexture: MTLTexture?
    private var clockTextureQuad: GlyphInstance?
    private var random = RainRandom()
    private var columns: [RainColumn] = []
    private var clockInstances: [GlyphInstance] = []
    private var viewportSize = SIMD2<Float>(1, 1)
    private var clockFittingSize = SIMD2<Float>(1, 1)
    private var frameIndex = 0
    private var lastFrameTime = CACurrentMediaTime()
    private var clockInstancesDirty = true
    private var clockInstanceCount = 0
    private var nextRainGlyphMutationTime: TimeInterval = 0
    private var clockMosaic: ClockMosaic?
    private var clockRevision: UInt64?
    private var rainDensity: RainDensity

    init(
        device: MTLDevice,
        pixelFormat: MTLPixelFormat,
        clockMosaic: ClockMosaic?,
        rainDensity: RainDensity
    ) {
        self.device = device
        self.clockMosaic = clockMosaic
        self.rainDensity = rainDensity

        guard let commandQueue = device.makeCommandQueue() else {
            fatalError("Unable to create Metal command queue")
        }

        self.commandQueue = commandQueue

        let resources = Self.sharedResources(device: device, pixelFormat: pixelFormat)
        atlasTexture = resources.texture
        clockUVs = resources.clockUVs
        rainUVBuffer = resources.rainUVBuffer
        rainPipelineState = resources.rainPipeline
        pipelineState = resources.clockGlyphPipeline
        texturePipelineState = resources.compositePipeline
        presentationPipeline = resources.presentationPipeline

        super.init()

        nextRainGlyphMutationTime = CACurrentMediaTime() + rainGlyphMutationPeriod
    }

    func resetFrameClock() {
        lastFrameTime = CACurrentMediaTime()
    }

    func updateVisualSettings(clockMosaic: ClockMosaic?, rainDensity: RainDensity) {
        if self.clockMosaic !== clockMosaic {
            self.clockMosaic = clockMosaic
            discardClockResources()
        }

        if self.rainDensity != rainDensity {
            self.rainDensity = rainDensity
            rebuildColumns()
        }
    }

    func resize(to size: CGSize, fittingClockTo clockSize: CGSize? = nil, pointsToSceneScale: Float = 1) {
        let newSize = SIMD2<Float>(max(1, Float(size.width)), max(1, Float(size.height)))
        let fit = clockSize ?? size
        let newFit = SIMD2<Float>(max(1, Float(fit.width)), max(1, Float(fit.height)))
        let scale = pointsToSceneScale > 0 && pointsToSceneScale.isFinite ? pointsToSceneScale : 1
        let rainChanged = viewportSize != newSize || rainGeometry.pointsToSceneScale != scale
        guard rainChanged || newFit != clockFittingSize else { return }
        if rainChanged {
            viewportSize = newSize
            rainGeometry = RainGeometry(pointsToSceneScale: scale)
            rebuildColumns()
        }
        clockFittingSize = newFit

        if clockMosaic != nil {
            clockInstancesDirty = true
            clockTexture = nil
            clockTextureQuad = nil
        }
    }

    func resize(for view: MTKView, drawableSize: CGSize) {
        let scale = Float(drawableSize.height / max(1, view.bounds.height))
        resize(to: drawableSize, pointsToSceneScale: scale)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        resize(for: view, drawableSize: size)
    }

    func draw(in view: MTKView) {
        resize(for: view, drawableSize: view.drawableSize)
        submitScene(now: CACurrentMediaTime(), on: view) { view.currentRenderPassDescriptor }
    }

    /// Direct and shared outputs use the same simulation, render passes and upload slots.
    @MainActor @discardableResult
    func submitScene(now: TimeInterval, on view: MTKView? = nil,
                     renderPass: () -> MTLRenderPassDescriptor?) -> Bool {
        let bufferIndex = frameIndex
        let slot = frameSlots[bufferIndex]
        guard slot.wait(timeout: .now()) == .success else { return false }
        var submitted = false
        defer { if !submitted { slot.signal() } }

        // Acquire the drawable only after a reusable upload slot is available.
        guard let descriptor = renderPass() else { return false }
        let drawable = view?.currentDrawable
        guard view == nil || drawable != nil, let commandBuffer = commandQueue.makeCommandBuffer() else { return false }
        let advancesFrame = now > lastFrameTime
        if advancesFrame {
            let delta = Float(min(0.1, now - lastFrameTime))
            lastFrameTime = now
            updateState(delta: delta, now: now)
        }

        let rainColumnStaticBuffer = prepareRainColumnStaticBuffer(at: bufferIndex)
        let rainHeadYBuffer = prepareRainHeadYBuffer(at: bufferIndex)
        let rainGlyphIndexBuffer = prepareRainGlyphIndexBuffer(at: bufferIndex)
        let rainInstanceCount = columns.isEmpty ? 0 : rainInstanceCapacity

        if let clockMosaic, advancesFrame || clockInstancesDirty {
            renderClockTextureIfNeeded(
                commandBuffer: commandBuffer, bufferIndex: bufferIndex,
                mosaic: clockMosaic.snapshot(at: now)
            )
        }

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            clockInstancesDirty = true
            return false
        }

        var uniforms = Uniforms(
            viewportSize: viewportSize,
            rainVisibleSlotsPerColumn: UInt32(max(1, rainVisibleSlotsPerColumn)),
            padding: 0
        )
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentTexture(atlasTexture, index: 0)

        if let rainColumnStaticBuffer, let rainHeadYBuffer, let rainGlyphIndexBuffer, rainInstanceCount > 0 {
            encoder.setRenderPipelineState(rainPipelineState)
            encoder.setVertexBuffer(rainColumnStaticBuffer, offset: 0, index: 0)
            encoder.setVertexBuffer(rainGlyphIndexBuffer, offset: 0, index: 2)
            encoder.setVertexBuffer(rainUVBuffer, offset: 0, index: 3)
            encoder.setVertexBuffer(rainHeadYBuffer, offset: 0, index: 4)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: rainInstanceCount)
        }

        if let clockTexture, var clockTextureQuad {
            encoder.setRenderPipelineState(texturePipelineState)
            encoder.setVertexBytes(&clockTextureQuad, length: MemoryLayout<GlyphInstance>.stride, index: 0)
            encoder.setFragmentTexture(clockTexture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 1)
        }

        encoder.endEncoding()

        commandBuffer.addCompletedHandler { _ in slot.signal() }
        if let capture = PerformanceCapture.active {
            let kind: PerformanceCapture.Work = drawable == nil ? .shared : .direct
            capture.observe(commandBuffer, as: kind,
                            source: kind == .shared ? descriptor.colorAttachments[0].texture : nil)
            if let drawable, let view { capture.observe(drawable, on: view) }
        }
        if let drawable { commandBuffer.present(drawable) }
        frameIndex = (frameIndex + 1) % Self.frameBufferCount
        submitted = true
        commandBuffer.commit()
        return true
    }

    /// Draw an opaque crop when the destination can't be reached by a blit.
    func encodePresentation(of texture: MTLTexture, crop: CGRect, to target: MTLTexture,
                            in command: MTLCommandBuffer) -> Bool {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return false }
        let output = SIMD2<Float>(Float(target.width), Float(target.height))
        let source = SIMD2<Float>(Float(texture.width), Float(texture.height))
        var quad = GlyphInstance(position: output / 2, size: output,
                                 uvOrigin: SIMD2<Float>(Float(crop.minX), Float(crop.minY)) / source,
                                 uvSize: SIMD2<Float>(Float(crop.width), Float(crop.height)) / source,
                                 color: SIMD4<Float>(repeating: 1))
        var uniforms = Uniforms(viewportSize: output, rainVisibleSlotsPerColumn: 1, padding: 0)
        encoder.setRenderPipelineState(presentationPipeline)
        encoder.setVertexBytes(&quad, length: MemoryLayout<GlyphInstance>.stride, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 1)
        encoder.endEncoding()
        return true
    }

    private func updateState(delta: Float, now: TimeInterval) {
        for index in columns.indices {
            columns[index].headY += columns[index].speed * delta

            let tailY = columns[index].headY - columns[index].tailDistance
            if tailY > viewportSize.y + columns[index].cellHeight {
                recycleColumn(at: index)
            }
        }

        if now >= nextRainGlyphMutationTime {
            mutateRainGlyphs()
            nextRainGlyphMutationTime = now + rainGlyphMutationPeriod
        }
    }

    private func rebuildColumns() {
        guard viewportSize.x > 0, viewportSize.y > 0 else {
            columns = []
            rainInstanceCapacity = 1
            rainVisibleSlotsPerColumn = 1
            rainGlyphRowsPerColumn = 1
            rainGlyphIndices = []
            markRainColumnStaticDirty()
            markRainGlyphIndicesDirty()
            return
        }

        let spacing = rainGeometry.columnSpacing
        let mediumCount = max(1, Int(viewportSize.x / spacing))
        let count = max(1, Int((Float(mediumCount) * rainDensity.columnMultiplier).rounded()))
        let effectiveColumnSpacing = spacing / rainDensity.columnMultiplier
        rainGlyphRowsPerColumn = max(1, Int(ceil(viewportSize.y / rainGeometry.minimumCellHeight)) + 2)
        rainVisibleSlotsPerColumn = min(rainGlyphRowsPerColumn, rainGeometry.visibleSlots(maxReferenceTailLength: maxRainLength))
        rainGlyphIndices = (0..<(count * rainGlyphRowsPerColumn)).map { _ in
            UInt32(randomGlyphIndex())
        }
        columns = (0..<count).map { index in
            let centerX = (Float(index) + 0.5) * effectiveColumnSpacing
            return makeColumn(
                centerX: centerX,
                headY: random.nextFloat(in: 0...viewportSize.y),
                glyphOffset: index * rainGlyphRowsPerColumn
            )
        }
        rainInstanceCapacity = max(1, count * rainVisibleSlotsPerColumn)
        markRainColumnStaticDirty()
        markRainGlyphIndicesDirty()
    }

    private func makeColumn(centerX: Float, headY: Float, glyphOffset: Int) -> RainColumn {
        let speed = random.nextFloat(in: RainGeometry.speedRange)
        let tailLength = random.nextInt(in: minRainLength...maxRainLength)
        let style = rainGeometry.column(speed: speed, referenceTailLength: tailLength)
        let rowCount = min(rainGlyphRowsPerColumn, max(1, Int(ceil(viewportSize.y / style.cellHeight)) + 2))
        return RainColumn(
            centerX: centerX,
            headY: headY,
            speed: style.speed,
            lengthInCells: style.tailDistance / style.cellHeight,
            cellHeight: style.cellHeight,
            inverseCellHeight: 1 / style.cellHeight,
            tailDistance: style.tailDistance,
            glyphSize: style.glyphSize,
            glyphUVOffset: style.glyphUVOffset,
            depthBrightness: style.depthBrightness,
            rowCount: rowCount,
            glyphOffset: glyphOffset
        )
    }

    private func recycleColumn(at index: Int) {
        let previous = columns[index]
        let headY = random.nextFloat(in: -220...0) * rainGeometry.pointsToSceneScale
        columns[index] = makeColumn(centerX: previous.centerX, headY: headY, glyphOffset: previous.glyphOffset)
        markRainColumnStaticDirty()
    }

    private func mutateRainGlyphs() {
        var columnIndex = random.skipCount(untilChance: rainGlyphMutationChance)
        var mutated = false

        while columnIndex < columns.count {
            let column = columns[columnIndex]
            guard column.rowCount > 0 else {
                columnIndex += 1 + random.skipCount(untilChance: rainGlyphMutationChance)
                continue
            }

            let tailY = column.headY - column.tailDistance
            let firstRow = max(0, Int(floor(tailY * column.inverseCellHeight)))
            let lastRow = min(
                column.rowCount - 1,
                Int(ceil((column.headY + column.cellHeight) * column.inverseCellHeight))
            )

            if firstRow <= lastRow {
                let row = random.nextInt(in: firstRow...lastRow)
                rainGlyphIndices[column.glyphOffset + row] = UInt32(randomGlyphIndex())
                mutated = true
            }

            columnIndex += 1 + random.skipCount(untilChance: rainGlyphMutationChance)
        }

        if mutated {
            markRainGlyphIndicesDirty()
        }
    }

    private func discardClockResources() {
        clockInstanceBuffers = [MTLBuffer?](repeating: nil, count: Self.frameBufferCount)
        clockTexture = nil
        clockTextureQuad = nil
        clockInstances.removeAll(keepingCapacity: false)
        clockRevision = nil
        clockInstancesDirty = true
        clockInstanceCount = 0
    }

    private func prepareRainColumnStaticBuffer(at bufferIndex: Int) -> MTLBuffer? {
        guard !columns.isEmpty else {
            return nil
        }

        let requiredLength = columns.count * MemoryLayout<RainColumnStaticState>.stride

        if rainColumnStaticBuffers[bufferIndex] == nil || (rainColumnStaticBuffers[bufferIndex]?.length ?? 0) < requiredLength {
            let capacity = max(requiredLength, (rainColumnStaticBuffers[bufferIndex]?.length ?? 4096) * 2)
            rainColumnStaticBuffers[bufferIndex] = device.makeBuffer(length: capacity, options: .storageModeShared)
            rainColumnStaticBufferVersions[bufferIndex] = 0
        }

        guard let buffer = rainColumnStaticBuffers[bufferIndex] else {
            return nil
        }

        guard rainColumnStaticBufferVersions[bufferIndex] != rainColumnStaticVersion else {
            return buffer
        }

        let pointer = buffer.contents().bindMemory(to: RainColumnStaticState.self, capacity: columns.count)

        for index in columns.indices {
            let column = columns[index]
            let left = column.centerX - column.glyphSize.x / 2
            let topInset = (column.cellHeight - column.glyphSize.y) / 2
            pointer[index] = RainColumnStaticState(
                metrics0: SIMD4<Float>(
                    floor(left),
                    column.cellHeight,
                    column.inverseCellHeight,
                    column.lengthInCells
                ),
                metrics1: SIMD4<Float>(
                    column.glyphSize.x,
                    column.glyphSize.y,
                    column.depthBrightness,
                    floor(topInset)
                ),
                glyphInfo: SIMD4<UInt32>(
                    UInt32(column.rowCount),
                    UInt32(column.glyphOffset),
                    column.glyphUVOffset,
                    0
                )
            )
        }

        rainColumnStaticBufferVersions[bufferIndex] = rainColumnStaticVersion
        return buffer
    }

    private func prepareRainHeadYBuffer(at bufferIndex: Int) -> MTLBuffer? {
        guard !columns.isEmpty else {
            return nil
        }

        let requiredLength = columns.count * MemoryLayout<Float>.stride

        if rainHeadYBuffers[bufferIndex] == nil || (rainHeadYBuffers[bufferIndex]?.length ?? 0) < requiredLength {
            let capacity = max(requiredLength, (rainHeadYBuffers[bufferIndex]?.length ?? 4096) * 2)
            rainHeadYBuffers[bufferIndex] = device.makeBuffer(length: capacity, options: .storageModeShared)
        }

        guard let buffer = rainHeadYBuffers[bufferIndex] else {
            return nil
        }

        let pointer = buffer.contents().bindMemory(to: Float.self, capacity: columns.count)

        for index in columns.indices {
            pointer[index] = columns[index].headY
        }

        return buffer
    }

    private func prepareRainGlyphIndexBuffer(at bufferIndex: Int) -> MTLBuffer? {
        guard !rainGlyphIndices.isEmpty else {
            return nil
        }

        let requiredLength = rainGlyphIndices.count * MemoryLayout<UInt32>.stride

        if rainGlyphIndexBuffers[bufferIndex] == nil || (rainGlyphIndexBuffers[bufferIndex]?.length ?? 0) < requiredLength {
            let capacity = max(requiredLength, (rainGlyphIndexBuffers[bufferIndex]?.length ?? 4096) * 2)
            rainGlyphIndexBuffers[bufferIndex] = device.makeBuffer(length: capacity, options: .storageModeShared)
            rainGlyphIndexBufferVersions[bufferIndex] = 0
        }

        guard let buffer = rainGlyphIndexBuffers[bufferIndex] else {
            return nil
        }

        if rainGlyphIndexBufferVersions[bufferIndex] != rainGlyphIndexVersion {
            let _ = rainGlyphIndices.withUnsafeBytes { bytes in
                memcpy(buffer.contents(), bytes.baseAddress!, requiredLength)
            }
            rainGlyphIndexBufferVersions[bufferIndex] = rainGlyphIndexVersion
        }

        return buffer
    }

    private func makeClockLayout() -> ClockLayout? {
        let targetWidth = clockFittingSize.x * clockWidthFraction
        guard let grid = PixelClockGrid(
            viewport: clockFittingSize, columns: ClockMosaic.columns, rows: ClockMosaic.rows,
            targetWidth: targetWidth * clockSpacingScale
        ) else { return nil }
        let size = SIMD2<Float>(Float(ClockMosaic.columns * grid.cellAdvance), Float(ClockMosaic.rows * grid.cellAdvance))
        let offset = (viewportSize - size) / 2
        let glyphSize = Float(grid.glyphSize)
        let inset = Float((grid.glyphAdvance - grid.glyphSize) / 2)
        return ClockLayout(
            origin: SIMD2<Float>(floor(offset.x), floor(offset.y)), size: size,
            cellAdvance: Float(grid.cellAdvance), firstGlyphCenter: inset + glyphSize / 2,
            glyphAdvance: Float(grid.glyphAdvance), glyphSize: SIMD2<Float>(repeating: glyphSize),
            glowSize: grid.compactGlyph == nil ? SIMD2<Float>(repeating: glyphSize + 2) : nil,
            glyphUVOffset: grid.compactGlyph.map { Self.glyphSymbols.count + Int($0.uvOffset) } ?? 0
        )
    }

    private func renderClockTextureIfNeeded(
        commandBuffer: MTLCommandBuffer, bufferIndex: Int, mosaic: ClockMosaic.Snapshot
    ) {
        if clockRevision != mosaic.revision {
            clockInstancesDirty = true
        }

        guard clockInstancesDirty else {
            return
        }

        clockRevision = mosaic.revision
        guard let screenLayout = makeClockLayout(),
              let clockTexture = ensureClockTexture(size: screenLayout.size) else {
            self.clockTexture = nil
            clockTextureQuad = nil
            clockInstanceCount = 0
            clockInstancesDirty = false
            return
        }

        clockInstances.removeAll(keepingCapacity: true)
        clockInstances.reserveCapacity(estimateClockInstanceCapacity(layout: screenLayout, mosaic: mosaic))
        buildClockInstances(into: &clockInstances, layout: screenLayout, mosaic: mosaic)
        clockInstanceCount = clockInstances.count

        guard clockInstanceCount > 0,
              let clockInstanceBuffer = uploadInstances(clockInstances, using: &clockInstanceBuffers[bufferIndex]) else {
            clockTextureQuad = nil
            clockInstancesDirty = false
            return
        }

        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = clockTexture
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        descriptor.colorAttachments[0].storeAction = .store

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }

        encoder.setRenderPipelineState(pipelineState)
        encoder.setVertexBuffer(clockInstanceBuffer, offset: 0, index: 0)

        var uniforms = Uniforms(
            viewportSize: screenLayout.size,
            rainVisibleSlotsPerColumn: UInt32(max(1, rainVisibleSlotsPerColumn)),
            padding: 0
        )
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentTexture(atlasTexture, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: clockInstanceCount)
        encoder.endEncoding()

        clockTextureQuad = GlyphInstance(
            position: screenLayout.origin + screenLayout.size / 2,
            size: screenLayout.size,
            uvOrigin: SIMD2<Float>(0, 0),
            uvSize: SIMD2<Float>(1, 1),
            color: SIMD4<Float>(1, 1, 1, 1)
        )
        clockInstancesDirty = false
    }

    private func ensureClockTexture(size: SIMD2<Float>) -> MTLTexture? {
        let width = max(1, Int(ceil(size.x)))
        let height = max(1, Int(ceil(size.y)))

        if let clockTexture,
           clockTexture.width == width,
           clockTexture.height == height {
            return clockTexture
        }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.storageMode = .private
        descriptor.usage = [.renderTarget, .shaderRead]

        clockTexture = device.makeTexture(descriptor: descriptor)
        return clockTexture
    }

    private func buildClockInstances(
        into instances: inout [GlyphInstance], layout: ClockLayout, mosaic: ClockMosaic.Snapshot
    ) {
        for row in 0..<ClockMosaic.rows {
            for column in 0..<ClockMosaic.columns {
                let clusterIndex = row * ClockMosaic.columns + column
                let glyphs = mosaic.cells[clusterIndex]
                guard !glyphs.isEmpty else { continue }

                // The clock is rendered into its own texture with a local origin of zero.
                let cellOrigin = SIMD2<Float>(Float(column), Float(row)) * layout.cellAdvance
                for glyphRow in 0..<ClockMosaic.glyphsPerSide {
                    for glyphColumn in 0..<ClockMosaic.glyphsPerSide {
                        let glyph = glyphs[glyphRow * ClockMosaic.glyphsPerSide + glyphColumn]
                        let uv = clockUVs[layout.glyphUVOffset + glyph.glyphIndex]
                        let offset = SIMD2<Float>(Float(glyphColumn), Float(glyphRow)) * layout.glyphAdvance
                        let center = cellOrigin + offset + layout.firstGlyphCenter
                        if let glowSize = layout.glowSize {
                            appendGlyph(uv, position: center, size: glowSize,
                                        color: SIMD4<Float>(0.16, 0.76, 0.24, 0.076), into: &instances)
                        }
                        appendGlyph(uv, position: center, size: layout.glyphSize,
                                    color: clockColor(for: glyph.whiteness), into: &instances)
                    }
                }
            }
        }
    }

    private func appendGlyph(
        _ uv: GlyphUV,
        position: SIMD2<Float>,
        size: SIMD2<Float>,
        color: SIMD4<Float>,
        into instances: inout [GlyphInstance]
    ) {
        instances.append(
            GlyphInstance(
                position: position,
                size: size,
                uvOrigin: uv.origin,
                uvSize: uv.size,
                color: color
            )
        )
    }

    private func uploadInstances(_ instances: [GlyphInstance], using buffer: inout MTLBuffer?) -> MTLBuffer? {
        let requiredLength = instances.count * MemoryLayout<GlyphInstance>.stride
        guard requiredLength > 0 else {
            return nil
        }

        if buffer == nil || (buffer?.length ?? 0) < requiredLength {
            let capacity = max(requiredLength, (buffer?.length ?? 4096) * 2)
            buffer = device.makeBuffer(length: capacity, options: .storageModeShared)
        }

        guard let buffer else {
            return nil
        }

        let _ = instances.withUnsafeBytes { bytes in
            memcpy(buffer.contents(), bytes.baseAddress, requiredLength)
        }

        return buffer
    }

    private func estimateClockInstanceCapacity(layout: ClockLayout, mosaic: ClockMosaic.Snapshot) -> Int {
        let litClusters = mosaic.cells.reduce(0) { $0 + ($1.isEmpty ? 0 : 1) }
        let side = ClockMosaic.glyphsPerSide
        return litClusters * side * side * (layout.glowSize == nil ? 1 : 2)
    }

    private func clockColor(for whiteness: Float) -> SIMD4<Float> {
        let value = max(0, min(1, whiteness))
        return SIMD4<Float>(
            0.20 + 0.30 * value,
            0.72 + 0.24 * value,
            0.22 + 0.20 * value,
            0.70 + 0.18 * value
        )
    }

    private func randomGlyphIndex() -> Int {
        random.nextIndex(count: Self.glyphSymbols.count)
    }

    private func markRainColumnStaticDirty() {
        rainColumnStaticVersion &+= 1

        if rainColumnStaticVersion == 0 {
            rainColumnStaticVersion = 1
            rainColumnStaticBufferVersions = [UInt64](repeating: 0, count: Self.frameBufferCount)
        }
    }

    private func markRainGlyphIndicesDirty() {
        rainGlyphIndexVersion &+= 1

        if rainGlyphIndexVersion == 0 {
            rainGlyphIndexVersion = 1
            rainGlyphIndexBufferVersions = [UInt64](repeating: 0, count: Self.frameBufferCount)
        }
    }

    static func makePixelGlyphUVs(side: Int, band: Int = 0) -> [GlyphUV] {
        let atlasSize = SIMD2<Float>(Float(PixelGlyphFont.width), Float(PixelRainFont.atlasHeight))
        let cell = PixelGlyphFont.cellSize
        return glyphSymbols.indices.map { index in
            let x = index % PixelGlyphFont.columns * cell
            let y = band * PixelGlyphFont.height + index / PixelGlyphFont.columns * cell
            return GlyphUV(origin: SIMD2(Float(x), Float(y)) / atlasSize,
                           size: SIMD2(repeating: Float(side)) / atlasSize)
        }
    }

    private static func makePixelAtlas(device: MTLDevice) -> MTLTexture {
        let width = PixelGlyphFont.width
        let height = PixelRainFont.atlasHeight
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false
        )
        descriptor.usage = .shaderRead
        let texture = device.makeTexture(descriptor: descriptor)!
        PixelRainFont.atlasTexels().withUnsafeBytes { bytes in
            texture.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                withBytes: bytes.baseAddress!, bytesPerRow: width * MemoryLayout<UInt32>.stride
            )
        }
        return texture
    }
}
