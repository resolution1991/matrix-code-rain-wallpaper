import MetalKit
import QuartzCore

/// Views own their device's group, so disconnecting the last display releases the scene.
final class SynchronizedRainRenderers {
    private let groups = NSMapTable<NSNumber, SynchronizedRainRenderer>.strongToWeakObjects()

    @MainActor func group(for device: MTLDevice, settings: AppSettings, clock: ClockMosaic?) -> SynchronizedRainRenderer {
        let id = NSNumber(value: device.registryID)
        if let group = groups.object(forKey: id) { return group }
        let group = SynchronizedRainRenderer(device: device, settings: settings, clock: clock)
        groups.setObject(group, forKey: id)
        return group
    }
}

@MainActor
final class SynchronizedRainRenderer: NSObject, MTKViewDelegate {
    private struct Output {
        var surface: RainDisplaySurface
        weak var view: MTKView?
        let slot = DispatchSemaphore(value: 1)
        var fallback: MetalRainRenderer?
        var lastPresentation: UInt64?
    }

    let device: MTLDevice
    private let sceneRenderer: MetalRainRenderer
    private var clock: ClockMosaic?
    private var density: RainDensity
    private var outputs: [ObjectIdentifier: Output] = [:]
    private var layout: RainDisplayLayout?
    private var source: MTLTexture?
    private var allocationFailed = false
    private var cadence = RainFrameCadence()
    private var frameRevision: UInt64 = 0

    init(device: MTLDevice, settings: AppSettings, clock: ClockMosaic?) {
        self.device = device
        self.clock = clock
        density = settings.rainDensity
        sceneRenderer = MetalRainRenderer(device: device, pixelFormat: .bgra8Unorm, clockMosaic: clock,
                                          rainDensity: settings.rainDensity)
    }

    func setSurface(for view: MTKView, pixels: CGSize) {
        let key = ObjectIdentifier(view)
        guard let surface = RainDisplaySurface(pixels: pixels, pointHeight: view.bounds.height) else {
            detach(view)
            return
        }
        guard outputs[key]?.surface != surface else { return }
        if outputs[key] == nil {
            outputs[key] = Output(surface: surface, view: view)
        } else {
            outputs[key]?.surface = surface
            outputs[key]?.lastPresentation = nil
        }
        updateLayout()
    }

    func detach(_ view: MTKView) {
        guard outputs.removeValue(forKey: ObjectIdentifier(view)) != nil else { return }
        updateLayout()
    }

    private func updateLayout() {
        let previous = layout
        layout = RainDisplayLayout(surfaces: outputs.values.map(\.surface))
        guard previous != layout else { return }
        if previous?.pixels != layout?.pixels { source = nil }
        allocationFailed = false
        cadence = RainFrameCadence()
        for id in Array(outputs.keys) { outputs[id]?.fallback = nil }
        if let layout {
            sceneRenderer.resize(to: layout.pixels, fittingClockTo: layout.clock, pointsToSceneScale: layout.pointsToSceneScale)
        }
    }

    func update(clock: ClockMosaic?, density: RainDensity) {
        guard self.clock !== clock || self.density != density else { return }
        self.clock = clock
        self.density = density
        cadence = RainFrameCadence()
        sceneRenderer.updateVisualSettings(clockMosaic: clock, rainDensity: density)
        for output in outputs.values { output.fallback?.updateVisualSettings(clockMosaic: clock, rainDensity: density) }
    }

    func resetFrameClockIfIdle() {
        guard !outputs.values.contains(where: { $0.view?.isPaused == false }) else { return }
        cadence = RainFrameCadence()
        sceneRenderer.resetFrameClock()
        for output in outputs.values { output.fallback?.resetFrameClock() }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        setSurface(for: view, pixels: size)
    }

    func draw(in view: MTKView) {
        setSurface(for: view, pixels: view.drawableSize)
        let key = ObjectIdentifier(view)
        guard let output = outputs[key] else { return }
        guard let layout else {
            if !view.framebufferOnly { view.framebufferOnly = true }
            sceneRenderer.draw(in: view)
            return
        }

        let now = CACurrentMediaTime()
        let crop = layout.crop(for: output.surface)
        if view.framebufferOnly != allocationFailed { view.framebufferOnly = allocationFailed }

        if output.lastPresentation == frameRevision && !cadence.needsFrame(at: now) { return }
        guard output.slot.wait(timeout: .now()) == .success else { return }
        var submitted = false
        defer { if !submitted { output.slot.signal() } }
        // A backing change may leave a drawable from the previous size for this callback.
        guard let drawable = view.currentDrawable,
              drawable.texture.width == Int(output.surface.pixels.width),
              drawable.texture.height == Int(output.surface.pixels.height) else { return }
        guard let texture = frame(at: now) else {
            if allocationFailed { drawFallback(in: view, key: key) }
            return
        }
        guard output.lastPresentation != frameRevision,
              let command = presentation(of: texture, crop: crop, to: drawable.texture) else { return }
        let slot = output.slot
        command.addCompletedHandler { _ in slot.signal() }
        if let capture = PerformanceCapture.active {
            capture.observe(command, as: .copy)
            capture.observe(drawable, on: view)
        }
        command.present(drawable)
        outputs[key]?.lastPresentation = frameRevision
        submitted = true
        command.commit()
    }

    /// The first visible consumer in each time slot submits the producer. All consumers
    /// and the producer commit on the main actor to one queue using a tracked texture.
    func frame(at time: TimeInterval) -> MTLTexture? {
        guard let layout, !allocationFailed else { return nil }
        if source == nil {
            let width = Int(layout.pixels.width)
            let height = Int(layout.pixels.height)
            let limit = device.supportsFamily(.mac2) ? 16384 : 8192
            guard width <= limit, height <= limit else {
                allocationFailed = true
                return nil
            }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
            )
            descriptor.storageMode = .private
            descriptor.hazardTrackingMode = .tracked
            descriptor.usage = [.renderTarget, .shaderRead]
            source = device.makeTexture(descriptor: descriptor)
            guard source != nil else {
                allocationFailed = true
                return nil
            }
            source?.label = "Shared rain frame"
        }
        guard let source else { return nil }
        if cadence.needsFrame(at: time) {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = source
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
            pass.colorAttachments[0].storeAction = .store
            let rendered = sceneRenderer.submitScene(now: time) { pass }
            if rendered {
                frameRevision &+= 1
                cadence.didSubmit(at: time)
            }
        }
        // If all upload slots are busy, keep the last submitted image. A newly
        // allocated texture only becomes readable after its first successful submission.
        return cadence.lastFrameTime == nil ? nil : source
    }

    func presentation(of source: MTLTexture, crop: CGRect, to target: MTLTexture) -> MTLCommandBuffer? {
        guard crop.size == CGSize(width: target.width, height: target.height),
              let command = sceneRenderer.commandQueue.makeCommandBuffer() else { return nil }
        if !target.isFramebufferOnly, let blit = command.makeBlitCommandEncoder() {
            blit.copy(from: source, sourceSlice: 0, sourceLevel: 0,
                      sourceOrigin: MTLOrigin(x: Int(crop.minX), y: Int(crop.minY), z: 0),
                      sourceSize: MTLSize(width: target.width, height: target.height, depth: 1),
                      to: target, destinationSlice: 0, destinationLevel: 0,
                      destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
            blit.endEncoding()
        } else if !sceneRenderer.encodePresentation(of: source, crop: crop, to: target, in: command) {
            return nil
        }
        return command
    }

    private func drawFallback(in view: MTKView, key: ObjectIdentifier) {
        if outputs[key]?.fallback == nil {
            outputs[key]?.fallback = MetalRainRenderer(device: device, pixelFormat: view.colorPixelFormat,
                                                       clockMosaic: clock, rainDensity: density)
        }
        outputs[key]?.fallback?.draw(in: view)
    }
}
