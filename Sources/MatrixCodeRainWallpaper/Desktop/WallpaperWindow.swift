import AppKit
import CoreGraphics
import IOKit.graphics
import Metal

final class WallpaperWindow: NSWindow {
    let displayID: WallpaperDisplayID
    private(set) var displayName: String
    private var rainView: MetalRainView?

    private static func nativePixelSize(for display: CGDirectDisplayID, screenSize: CGSize) -> CGSize? {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode],
              let native = modes.filter({ $0.ioFlags & UInt32(kDisplayModeNativeFlag) != 0 }).max(by: {
                  $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight
              }) else { return nil }
        let portrait = screenSize.height > screenSize.width
        let swapAxes = portrait != (native.pixelHeight > native.pixelWidth)
        return swapAxes ? CGSize(width: native.pixelHeight, height: native.pixelWidth)
                        : CGSize(width: native.pixelWidth, height: native.pixelHeight)
    }

    init(screen: NSScreen, isPaused: Bool, settings: AppSettings, clockMosaic: ClockMosaic?, pool: SynchronizedRainRenderers?) {
        let frame = screen.frame
        let id = WallpaperDisplayID(screen)
        displayID = id
        displayName = screen.localizedName

        super.init(
            contentRect: frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        let desktopLevel = CGWindowLevelForKey(.desktopWindow)
        level = NSWindow.Level(rawValue: Int(desktopLevel + 1))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = false
        hasShadow = false
        isOpaque = true
        backgroundColor = .black
        isReleasedWhenClosed = false
        canHide = false

        let display = id.number
        let view = MetalRainView(
            frame: NSRect(origin: .zero, size: frame.size),
            settings: settings, clockMosaic: clockMosaic, pool: pool,
            device: display.flatMap { CGDirectDisplayCopyCurrentMetalDevice($0) } ?? MTLCreateSystemDefaultDevice(),
            nativePixelSize: display.flatMap { Self.nativePixelSize(for: $0, screenSize: frame.size) }
        )
        view.autoresizingMask = [.width, .height]
        contentView = view
        rainView = view

        if isPaused {
            view.pause()
        }
    }

    func pauseAnimation() {
        rainView?.pause()
    }

    func resumeAnimation() {
        rainView?.resume()
    }

    func updateVisualSettings(_ settings: AppSettings, clockMosaic: ClockMosaic?, pool: SynchronizedRainRenderers?) {
        rainView?.updateVisualSettings(settings, clockMosaic: clockMosaic, pool: pool)
    }

    func updateDisplay(_ screen: NSScreen, settings: AppSettings, clock: ClockMosaic?) {
        displayName = screen.localizedName
        if frame != screen.frame { setFrame(screen.frame, display: true) }
        let display = displayID.number
        rainView?.updateDisplay(
            device: display.flatMap { CGDirectDisplayCopyCurrentMetalDevice($0) } ?? MTLCreateSystemDefaultDevice(),
            nativePixelSize: display.flatMap { Self.nativePixelSize(for: $0, screenSize: screen.frame.size) },
            settings: settings, clock: clock
        )
    }

    override func close() {
        rainView?.shutdown()
        super.close()
    }

    func showWallpaper() {
        orderFrontRegardless()
    }

    func hideWallpaper() {
        orderOut(nil)
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }
}
