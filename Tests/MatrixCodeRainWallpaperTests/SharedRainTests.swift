import AppKit
import MetalKit
import Testing
@testable import MatrixCodeRainWallpaper

@Suite("Shared rain and performance capture")
struct SharedRainTests {
    private func surface(_ width: Int, _ height: Int, pointHeight: CGFloat? = nil) -> RainDisplaySurface {
        RainDisplaySurface(pixels: CGSize(width: width, height: height), pointHeight: pointHeight)!
    }

    @Test func singleScreenAndUnplugReturnToDirectDrawing() throws {
        let a = surface(1280, 720)
        let b = surface(720, 1280)
        #expect(RainDisplayLayout(surfaces: []) == nil)
        #expect(RainDisplayLayout(surfaces: [a]) == nil)
        let both = try #require(RainDisplayLayout(surfaces: [a, b]))
        #expect(RainDisplayLayout(surfaces: [b, a]) == both)
        #expect(RainDisplayLayout(surfaces: [b]) == nil)
    }

    @Test func two4KRetroOutputsCanCopyOneWholeFrame() throws {
        let canvas = PixelCanvas(backingSize: CGSize(width: 3840, height: 2160))
        let screen = try #require(RainDisplaySurface(pixels: canvas.size))
        let layout = try #require(RainDisplayLayout(surfaces: [screen, screen]))
        #expect(layout.pixels == CGSize(width: 1280, height: 720))
        #expect(layout.crop(for: screen) == CGRect(origin: .zero, size: canvas.size))
        #expect(layout.clock == canvas.size)
        #expect(Int(layout.pixels.width * layout.pixels.height) * 4 == 3_686_400)
    }

    @Test func portraitAndLandscapeKeepWholeGlyphsAndTheSameClock() throws {
        let wide = surface(1280, 720, pointHeight: 1080)
        let tall = surface(720, 1280, pointHeight: 1920)
        let notebook = surface(960, 622, pointHeight: 1244)
        let layout = try #require(RainDisplayLayout(surfaces: [wide, tall, notebook]))
        #expect(layout.pixels == CGSize(width: 1280, height: 1280))
        #expect(layout.clock == CGSize(width: 720, height: 622))
        #expect(layout.pointsToSceneScale == 0.5)
        #expect(RainDisplayLayout(surfaces: [notebook, tall, wide]) == layout)
        #expect(layout.crop(for: wide) == CGRect(x: 0, y: 280, width: 1280, height: 720))
        #expect(layout.crop(for: tall) == CGRect(x: 280, y: 0, width: 720, height: 1280))
        #expect(layout.crop(for: notebook) == CGRect(x: 160, y: 329, width: 960, height: 622))
        let clock = CGRect(x: 280, y: 329, width: 720, height: 622)
        for screen in [wide, tall, notebook] {
            let crop = layout.crop(for: screen)
            #expect(crop.contains(clock))
            #expect(crop.size == screen.pixels && crop == crop.integral)
        }
    }

    @Test func oddSizedPixelCropsStayOnTexels() throws {
        let a = surface(1009, 655)
        let b = surface(1280, 720)
        let layout = try #require(RainDisplayLayout(surfaces: [a, b]))
        #expect(layout.crop(for: a) == CGRect(x: 135, y: 32, width: 1009, height: 655))
    }

    @Test func refreshCallbacksShareOneTickAndAnyRemainingScreenCanAdvanceIt() {
        var cadence = RainFrameCadence()
        var produced = 0
        var requested = 0
        for i in 0..<480 {
            let base = Double(i) / 16
            // The two displays request the same scene at different times.
            for offset in [0.002, 0.028] {
                requested += 1
                if cadence.needsFrame(at: base + offset) {
                    produced += 1
                    cadence.didSubmit(at: base + offset)
                }
            }
        }
        #expect(produced == 480 && requested == 960)
        #expect(!cadence.needsFrame(at: 29))
        #expect(cadence.needsFrame(at: 30.01))
        // Back-pressure on the first request leaves the tick available to another output.
        #expect(cadence.needsFrame(at: 30.04))
        cadence.didSubmit(at: 30.04)
        #expect(!cadence.needsFrame(at: 30.05))
    }

    @Test func syncDefaultsOnAndKeepsTheSavedChoice() throws {
        let name = "RainSyncTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(SettingsStore.load(from: defaults).synchronizesRain)

        defaults.set(false, forKey: "settings.showsDigitalClock")
        defaults.set("high", forKey: "settings.rainDensity")
        var settings = SettingsStore.load(from: defaults)
        #expect(settings.synchronizesRain && !settings.showsDigitalClock && settings.rainDensity == .high)
        settings.synchronizesRain = false
        SettingsStore.save(settings, to: defaults)
        #expect(SettingsStore.load(from: defaults) == settings)
        settings.synchronizesRain = true
        SettingsStore.save(settings, to: defaults)
        #expect(SettingsStore.load(from: defaults) == settings)
    }

    @Test @MainActor func captureSeparatesSceneWorkFromOutputAndUsesPresentedTimes() {
        let capture = PerformanceCapture(configuration: "双屏", started: 10)
        let display = WallpaperDisplayID.display(1)
        capture.updatePlayback([display: WallpaperDisplayPlayback(name: "A", pauseReason: nil)], at: 10)
        capture.recordSubmission(.shared)
        capture.record(.shared, success: true, start: 10, end: 10.004)
        capture.recordSubmission(.copy)
        capture.record(.copy, success: true, start: 10.01, end: 10.012)
        capture.recordSubmission(.copy)
        capture.record(.copy, success: false, start: 0, end: 0)
        for time in [9.0, 10.2, 10.3, 10.4, 12.1] {
            capture.recordPresentation(display: display, time: time)
        }
        capture.sampleMemory(configuration: "竖屏")
        let report = capture.report(ended: 12)
        #expect(report.contains("3.00 ms/s"))
        #expect(report.contains("共享雨景绘制  提交 1  完成 1"))
        #expect(report.contains("共享帧输出  提交 2  完成 2"))
        #expect(report.contains("实际呈现 3 帧  1.50 FPS"))
        #expect(report.contains("帧间隔 P95 100.0 ms"))
        #expect(report.contains("错误 1") && capture.configurationChanged)
        let idle = PerformanceCapture(configuration: "暂停", started: 0).report(ended: 30)
        #expect(idle.contains("无有效 GPU 时间戳"))
    }

    @Test @MainActor func captureUsesEachDisplaysPlayingTimeAndSkipsPauseIntervals() throws {
        let capture = PerformanceCapture(configuration: "双屏", started: 10)
        let a = WallpaperDisplayID.display(1)
        let b = WallpaperDisplayID.display(2)
        let playing = WallpaperDisplayPlayback(name: "A", pauseReason: nil)
        let paused = WallpaperDisplayPlayback(name: "A", pauseReason: .fullscreen)
        let alwaysPaused = WallpaperDisplayPlayback(name: "B", pauseReason: .fullscreen)
        capture.updatePlayback([a: playing, b: alwaysPaused], at: 10)
        #expect(!capture.configurationChanged)
        capture.updatePlayback([a: paused, b: alwaysPaused], at: 12)
        capture.updatePlayback([a: playing, b: alwaysPaused], at: 18)

        // A late callback is attributed using the presentation time, not callback order.
        for time in [18.5, 12.0, 10.3, 15.0, 18.3, 10.2, 20.0] {
            capture.recordPresentation(display: a, time: time)
        }
        let report = capture.report(ended: 20)
        let aLine = try #require(report.split(separator: "\n").first { $0.hasPrefix("A [1]") })
        let bLine = try #require(report.split(separator: "\n").first { $0.hasPrefix("B [2]") })
        #expect(aLine.contains("播放 4.0 s"))
        #expect(aLine.contains("实际呈现 4 帧  1.00 FPS"))
        #expect(aLine.contains("帧间隔 P95 200.0 ms"))
        #expect(aLine.contains("全屏遮挡 6.0 s"))
        #expect(bLine.contains("未播放") && bLine.contains("全屏遮挡 10.0 s"))
        #expect(!bLine.contains("FPS"))
        #expect(capture.configurationChanged)
    }

    @Test @MainActor func captureHandlesDisconnectAndReconnectOfTheSameDisplay() {
        let capture = PerformanceCapture(configuration: "一屏", started: 10)
        let id = WallpaperDisplayID.display(1)
        let playback = [id: WallpaperDisplayPlayback(name: "A", pauseReason: nil)]
        capture.updatePlayback(playback, at: 10)
        capture.updatePlayback([:], at: 12)
        capture.updatePlayback(playback, at: 18)
        capture.recordPresentation(display: id, time: 11)
        capture.recordPresentation(display: id, time: 19)
        let report = capture.report(ended: 20)
        #expect(report.contains("A [1]  播放 4.0 s  实际呈现 2 帧  0.50 FPS  断开 6.0 s"))
        #expect(!report.contains("帧间隔 P95"))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "Requires a Metal device"))
    @MainActor func twoOutputsReceiveTheSameRenderedPixelsAndOneSurvivesDetaching() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let settings = AppSettings()
        let clock = ClockMosaic()
        let pool = SynchronizedRainRenderers()
        let group = pool.group(for: device, settings: settings, clock: clock)
        #expect(group === pool.group(for: device, settings: settings, clock: clock))
        let sizes = [CGSize(width: 256, height: 144), CGSize(width: 144, height: 256)]
        let views = sizes.map { size in
            let view = MTKView(frame: CGRect(origin: .zero, size: size), device: device)
            view.isPaused = true
            view.autoResizeDrawable = false
            view.drawableSize = size
            group.setSurface(for: view, pixels: size)
            return view
        }
        let now = CACurrentMediaTime()
        let source = try #require(group.frame(at: now))
        #expect(source === group.frame(at: now))
        let a = try readPresentation(group, source: source, crop: CGRect(x: 0, y: 56, width: 256, height: 144), size: sizes[0])
        let b = try readPresentation(group, source: source, crop: CGRect(x: 56, y: 0, width: 144, height: 256), size: sizes[1])
        #expect(a.contains { $0 & 0xffffff != 0 })
        for y in 0..<144 {
            let offsetA = y * 256 + 56
            let offsetB = (y + 56) * 144
            #expect(a[offsetA..<(offsetA + 144)].elementsEqual(b[offsetB..<(offsetB + 144)]))
        }
        group.detach(views[0])
        #expect(group.frame(at: now + 1) == nil)
        group.setSurface(for: views[0], pixels: sizes[0])
        #expect(group.frame(at: now + 2) != nil)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "Requires a Metal device"))
    @MainActor func compactClockRendersAllNineGlyphsInACluster() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let size = CGSize(width: 51, height: 15)
        let now = CACurrentMediaTime()
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 12)))
        let clock = ClockMosaic()
        let snapshot = clock.snapshot(at: now) { date }
        #expect(snapshot.cells[14].count == 9)

        let settings = AppSettings()
        let group = SynchronizedRainRenderer(device: device, settings: settings, clock: clock)
        let views = (0..<2).map { _ in
            let view = MTKView(frame: CGRect(origin: .zero, size: size), device: device)
            view.isPaused = true
            group.setSurface(for: view, pixels: size)
            return view
        }
        let source = try #require(group.frame(at: now))
        let pixels = try readPresentation(group, source: source, crop: views[0].bounds, size: size)
        // The leading cluster of the final zero is beyond the last rain column.
        for y in 0..<3 {
            for x in 42..<45 {
                #expect(pixels[y * 51 + x] & 0x00ff00 > 0)
            }
        }
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "Requires a Metal device"))
    @MainActor func clockForegroundKeepsNativeStrokeWidths() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 12)))
        let settings = AppSettings()
        let cases = [(CGSize(width: 1024, height: 576), 10, 8),
                     (CGSize(width: 1280, height: 720), 12, 8), (CGSize(width: 320, height: 240), 6, 5)]
        for (size, pitch, glyphSide) in cases {
            let clock = ClockMosaic()
            let group = SynchronizedRainRenderer(device: device, settings: settings, clock: clock)
            let views = (0..<2).map { _ in
                let view = MTKView(frame: CGRect(origin: .zero, size: size), device: device)
                view.isPaused = true
                group.setSurface(for: view, pixels: size)
                return view
            }
            let now = CACurrentMediaTime()
            let clusterColumn = 14
            let glyphs = clock.snapshot(at: now) { date }.cells[clusterColumn]
            let glyphsPerSide = ClockMosaic.glyphsPerSide
            try #require(glyphs.count == glyphsPerSide * glyphsPerSide)
            let clusterSide = pitch * glyphsPerSide
            let x = (Int(size.width) - ClockMosaic.columns * clusterSide) / 2 + clusterColumn * clusterSide
            let y = (Int(size.height) - ClockMosaic.rows * clusterSide) / 2
            let crop = CGRect(x: x, y: y, width: clusterSide, height: clusterSide)
            let source = try #require(group.frame(at: now))
            let pixels = try readPresentation(group, source: source, crop: crop, size: crop.size)
            group.update(clock: nil, density: settings.rainDensity)
            let rain = try #require(group.frame(at: now))
            let background = try readPresentation(group, source: rain, crop: crop, size: crop.size)
            let inset = (pitch - glyphSide) / 2
            var expected = [Bool](repeating: false, count: pixels.count)
            for (index, glyph) in glyphs.enumerated() {
                let mask = glyphSide == 8 ? PixelGlyphFont.entries[glyph.glyphIndex].bits :
                    PixelRainFont.compactMasks[glyph.glyphIndex].small
                let startX = index % glyphsPerSide * pitch + inset
                let startY = index / glyphsPerSide * pitch + inset
                for row in 0..<glyphSide {
                    for column in 0..<glyphSide {
                        expected[(startY + row) * clusterSide + startX + column] =
                            mask & (UInt64(1) << (63 - row * 8 - column)) != 0
                    }
                }
            }
            // Inspect dark background pixels so the clock's foreground and glow have distinct levels.
            let clearPixels = background.indices.filter { (background[$0] >> 8) & 0xff <= 16 }
            #expect(clearPixels.count >= pixels.count / 2)
            let mismatches = clearPixels.filter { index in
                let isLit = (pixels[index] >> 8) & 0xff >= 80
                return isLit != expected[index]
            }.count
            #expect(mismatches == 0, "Clock foreground mismatch at \(size)")
            withExtendedLifetime(views) {}
        }
    }

    @MainActor private func readPresentation(_ group: SynchronizedRainRenderer, source: MTLTexture,
                                             crop: CGRect, size: CGSize) throws -> [UInt32] {
        let width = Int(size.width), height = Int(size.height)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.storageMode = .private
        descriptor.usage = [.renderTarget, .shaderRead]
        let target = try #require(source.device.makeTexture(descriptor: descriptor))
        let command = try #require(group.presentation(of: source, crop: crop, to: target))
        let stride = ((width * 4 + 255) / 256) * 256
        let bytes = try #require(source.device.makeBuffer(length: stride * height, options: .storageModeShared))
        let blit = try #require(command.makeBlitCommandEncoder())
        blit.copy(from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: width, height: height, depth: 1), to: bytes, destinationOffset: 0,
                  destinationBytesPerRow: stride, destinationBytesPerImage: stride * height)
        blit.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        try #require(command.status == .completed)
        return (0..<height).flatMap { y in
            Array(UnsafeBufferPointer(start: bytes.contents().advanced(by: y * stride).assumingMemoryBound(to: UInt32.self), count: width))
        }
    }
}
