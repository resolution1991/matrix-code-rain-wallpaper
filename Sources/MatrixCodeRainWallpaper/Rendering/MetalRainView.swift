import AppKit
import MetalKit

final class MetalRainView: NSView {
    private let metalView: MTKView
    private var rainRenderer: MetalRainRenderer?
    private var sharedRenderer: SynchronizedRainRenderer?
    private var pool: SynchronizedRainRenderers?
    private var animationPaused = false
    private var nativePixelSize: CGSize?

    init(frame frameRect: NSRect, settings: AppSettings, clockMosaic: ClockMosaic?,
         pool: SynchronizedRainRenderers? = nil, device: MTLDevice? = MTLCreateSystemDefaultDevice(),
         nativePixelSize: CGSize? = nil) {
        self.pool = pool
        self.nativePixelSize = nativePixelSize
        metalView = MTKView(frame: .zero, device: device)
        super.init(frame: frameRect)

        wantsLayer = true
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
        metalView.colorPixelFormat = .bgra8Unorm
        metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        metalView.preferredFramesPerSecond = RainFrameCadence.framesPerSecond
        metalView.autoResizeDrawable = false
        metalView.enableSetNeedsDisplay = false
        metalView.framebufferOnly = true
        metalView.isPaused = true
        addSubview(metalView)
        installRenderer(for: settings, clockMosaic: clockMosaic)
        metalView.isPaused = metalView.device == nil
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func pause() {
        animationPaused = true
        metalView.isPaused = true
    }

    func resume() {
        guard animationPaused else { return }
        animationPaused = false
        guard rainRenderer != nil || sharedRenderer != nil else { return }
        rainRenderer?.resetFrameClock()
        sharedRenderer?.resetFrameClockIfIdle()
        metalView.isPaused = false
    }

    func updateVisualSettings(_ settings: AppSettings, clockMosaic: ClockMosaic?, pool: SynchronizedRainRenderers? = nil) {
        if self.pool !== pool {
            self.pool = pool
            installRenderer(for: settings, clockMosaic: clockMosaic)
        } else {
            sharedRenderer?.update(clock: clockMosaic, density: settings.rainDensity)
            rainRenderer?.updateVisualSettings(
                clockMosaic: clockMosaic,
                rainDensity: settings.rainDensity
            )
        }
    }

    private func installRenderer(for settings: AppSettings, clockMosaic: ClockMosaic?) {
        detachRenderer()
        guard let device = metalView.device else { return }
        if !metalView.framebufferOnly { metalView.framebufferOnly = true }
        updateCanvas()
        if let pool {
            let renderer = pool.group(for: device, settings: settings, clock: clockMosaic)
            if device !== renderer.device { metalView.device = renderer.device }
            sharedRenderer = renderer
            renderer.setSurface(for: metalView, pixels: metalView.drawableSize)
            metalView.delegate = renderer
            return
        }
        let renderer = MetalRainRenderer(
            device: device,
            pixelFormat: metalView.colorPixelFormat,
            clockMosaic: clockMosaic,
            rainDensity: settings.rainDensity
        )
        rainRenderer = renderer
        metalView.delegate = renderer
        renderer.resize(for: metalView, drawableSize: metalView.drawableSize)
    }

    func updateDisplay(device: MTLDevice?, nativePixelSize: CGSize?, settings: AppSettings, clock: ClockMosaic?) {
        let changedSize = self.nativePixelSize != nativePixelSize
        self.nativePixelSize = nativePixelSize
        guard metalView.device?.registryID != device?.registryID else {
            if changedSize { updateCanvas() }
            return
        }
        detachRenderer()
        metalView.device = device
        installRenderer(for: settings, clockMosaic: clock)
        metalView.isPaused = animationPaused || device == nil
    }

    private func detachRenderer() {
        metalView.delegate = nil
        sharedRenderer?.detach(metalView)
        sharedRenderer = nil
        rainRenderer = nil
    }

    func shutdown() {
        pause()
        detachRenderer()
        metalView.releaseDrawables()
    }

    override func layout() {
        super.layout()
        updateCanvas()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateCanvas()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateCanvas()
    }

    private func updateCanvas() {
        guard !bounds.isEmpty else { return }
        let backing = convertToBacking(bounds)
        let canvas = PixelCanvas(backingSize: backing.size, nativeSize: nativePixelSize)
        let frame = convertFromBacking(NSRect(origin: backing.origin, size: canvas.presentationSize))
        if metalView.frame != frame { metalView.frame = frame }
        if metalView.drawableSize != canvas.size { metalView.drawableSize = canvas.size }
        if metalView.layer?.magnificationFilter != .nearest { metalView.layer?.magnificationFilter = .nearest }
        sharedRenderer?.setSurface(for: metalView, pixels: canvas.size)
        rainRenderer?.resize(for: metalView, drawableSize: canvas.size)
    }
}
