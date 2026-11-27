import AppKit
import MetalKit
import Testing
@testable import MatrixCodeRainWallpaper

@Suite("Retro bitmap rendering")
struct RetroPixelsTests {
    private let kana = "アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲン"
    private let greek = "ΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩ"
    private let ascii = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"

    @Test func usesOnlyTheRequestedCharacterRepertoire() {
        #expect(PixelGlyphFont.symbols.joined() == kana + greek + ascii)
        #expect(PixelGlyphFont.entries.count == 106)
        let masks = Dictionary(uniqueKeysWithValues: PixelGlyphFont.entries.map { ($0.symbol, $0.bits) })
        for alphabet in [kana, greek] {
            let bitmaps = alphabet.compactMap { masks[String($0)] }
            #expect(Set(bitmaps).count == alphabet.count)
        }
        #expect(PixelGlyphFont.entries.allSatisfy { $0.bits != 0 })
        #expect(PixelGlyphFont.entries.allSatisfy { $0.bits & 0x0101_0101_0101_01ff == 0 })
    }

    @Test func similarGlyphsRetainTheirDistinctiveStrokes() throws {
        let masks = Dictionary(uniqueKeysWithValues: PixelGlyphFont.entries.map { ($0.symbol, $0.bits) })
        for (a, b, differentDots) in [("シ", "ツ", 15), ("ソ", "ン", 13), ("Θ", "Ο", 15), ("Φ", "Ψ", 18), ("Ξ", "Σ", 7)] {
            let left = try #require(masks[a])
            let right = try #require(masks[b])
            #expect((left ^ right).nonzeroBitCount == differentDots)
        }
    }

    @Test func sampledAtlasMatchesReferenceGlyphsAtNativeSize() {
        let texels = PixelRainFont.atlasTexels()
        let uvs = MetalRainRenderer.makePixelGlyphUVs(side: 8)
        #expect(texels.count == 128 * 168)
        #expect(Set(texels) == Set([UInt32.zero, UInt32.max]))

        // FNV-1a over the 106 upstream bitmaps in repertoire order, top-to-bottom, MSB on the left.
        var hash: UInt64 = 0xcbf29ce484222325
        for (index, uv) in uvs.enumerated() {
            let bits = sampledMask(uv, side: 8, texels: texels)
            for y in 0..<8 {
                let row = UInt8(truncatingIfNeeded: bits >> (56 - y * 8))
                hash = (hash ^ UInt64(row)) &* 0x100000001b3
            }
            #expect(bits == PixelGlyphFont.entries[index].bits)
        }
        #expect(hash == 0xdd2722795d594087)
    }

    @Test func nativeRainMasksKeepStraightStrokesOnePixelThick() throws {
        let symbols = PixelGlyphFont.symbols
        #expect(PixelRainFont.compactMasks.map(\.symbol) == symbols)
        let texels = PixelRainFont.atlasTexels()
        for size in PixelRainFont.Size.allCases {
            let side = size.rawValue
            let uvs = MetalRainRenderer.makePixelGlyphUVs(side: side, band: size.atlasBand)
            let masks = uvs.map { sampledMask($0, side: side, texels: texels) }
            switch size {
            case .small: #expect(masks == PixelRainFont.compactMasks.map(\.small))
            case .medium: #expect(masks == PixelRainFont.compactMasks.map(\.medium))
            case .large: #expect(masks == PixelGlyphFont.entries.map(\.bits))
            }
            #expect(masks.allSatisfy { $0 != 0 })
            #expect(Set(masks[0..<46]).count == 46)
            #expect(Set(masks[46..<70]).count == 24)
            #expect(Set(masks[70...]).count == 36)

            for (symbol, count) in [("E", 3), ("F", 2), ("Ξ", 3), ("Z", 2), ("ヨ", 3), ("ラ", 2), ("ヲ", 2)] {
                let index = try #require(symbols.firstIndex(of: symbol))
                let rows = (0..<side).filter { y in
                    UInt8(truncatingIfNeeded: masks[index] >> (56 - 8 * y)).nonzeroBitCount >= 3
                }
                #expect(rows.count == count)
                for (earlier, later) in zip(rows, rows.dropFirst()) {
                    #expect(later - earlier >= 2)
                }
            }
        }
    }

    private func sampledMask(_ uv: MetalRainRenderer.GlyphUV, side: Int, texels: [UInt32]) -> UInt64 {
        let width = PixelGlyphFont.width
        let atlasSize = SIMD2<Float>(Float(width), Float(PixelRainFont.atlasHeight))
        var bits: UInt64 = 0
        for y in 0..<side {
            for x in 0..<side {
                let center = SIMD2<Float>(Float(x) + 0.5, Float(y) + 0.5) / Float(side)
                let sample = (uv.origin + center * uv.size) * atlasSize
                if texels[Int(sample.y) * width + Int(sample.x)] != 0 {
                    bits |= 1 << (63 - y * 8 - x)
                }
            }
        }
        return bits
    }

    @Test func choosesIntegerScaleForEachDisplay() {
        let cases: [(Int, Int, Int, Int, Int)] = [
            (3840, 2160, 1280, 720, 3), (2560, 1440, 1280, 720, 2),
            (1920, 1080, 960, 540, 2), (1440, 2560, 720, 1280, 2),
            (1280, 720, 1280, 720, 1), (426, 240, 426, 240, 1),
            (2880, 1864, 960, 622, 3), (3025, 1965, 1009, 655, 3)
        ]
        for (width, height, sourceWidth, sourceHeight, scale) in cases {
            let backing = CGSize(width: width, height: height)
            let canvas = PixelCanvas(backingSize: backing)
            #expect(canvas.size == CGSize(width: sourceWidth, height: sourceHeight))
            #expect(canvas.magnification == CGFloat(scale))
            let excessWidth = canvas.presentationSize.width - backing.width
            let excessHeight = canvas.presentationSize.height - backing.height
            #expect(excessWidth >= 0 && excessWidth < canvas.magnification)
            #expect(excessHeight >= 0 && excessHeight < canvas.magnification)
        }
    }

    @Test func scaledDisplayDotsStayAlignedWithPanelPixels() {
        let cases: [(CGSize, CGSize, CGSize, CGFloat)] = [
            (CGSize(width: 3420, height: 2214), CGSize(width: 2880, height: 1864), CGSize(width: 960, height: 622), 3),
            (CGSize(width: 4096, height: 2304), CGSize(width: 2560, height: 1440), CGSize(width: 1280, height: 720), 2),
            (CGSize(width: 2304, height: 4096), CGSize(width: 1440, height: 2560), CGSize(width: 720, height: 1280), 2),
        ]
        for (backing, panel, drawable, factor) in cases {
            let canvas = PixelCanvas(backingSize: backing, nativeSize: panel)
            #expect(canvas.size == drawable)
            #expect(canvas.magnification == factor)
            for (deviceExtent, backingExtent, drawnExtent, dotCount) in [
                (panel.width, backing.width, canvas.presentationSize.width, drawable.width),
                (panel.height, backing.height, canvas.presentationSize.height, drawable.height),
            ] {
                let backingPerDot = drawnExtent / dotCount
                #expect(abs(backingPerDot * deviceExtent / backingExtent - factor) < 0.0001)
                for pixel in 0..<Int(deviceExtent) {
                    let backingCenter = floor((CGFloat(pixel) + 0.5) * backingExtent / deviceExtent) + 0.5
                    #expect(Int(backingCenter / backingPerDot) == pixel / Int(factor))
                }
            }
        }

        let backing = CGSize(width: 1920, height: 1080)
        let mismatched = PixelCanvas(backingSize: backing, nativeSize: CGSize(width: 1440, height: 1080))
        let undersampled = PixelCanvas(backingSize: backing, nativeSize: CGSize(width: 2560, height: 1440))
        #expect(mismatched.size == CGSize(width: 960, height: 540))
        #expect(undersampled.size == mismatched.size)
    }

    @Test func retroRainKeepsDistinctSpeedsSizesAndBrightnessAtEveryScale() {
        let speeds: [Float] = [100, 150, 205, 260]
        let sizes: [PixelRainFont.Size] = [.small, .small, .medium, .large]
        for scale: Float in [1.0 / 3.0, 0.5, 2.0 / 3.0, 1, 2] {
            let geometry = RainGeometry(pointsToSceneScale: scale)
            let columns = speeds.map { geometry.column(speed: $0, referenceTailLength: 20) }
            for (index, column) in columns.enumerated() {
                let size = sizes[index]
                #expect(abs(column.speed / scale - speeds[index]) < 0.001)
                #expect(column.glyphSize == SIMD2<Float>(repeating: Float(size.rawValue)))
                #expect(column.glyphUVOffset == size.uvOffset)
                #expect(column.cellHeight - column.glyphSize.y == 2)
            }
            for (nearer, farther) in zip(columns.dropFirst(), columns) {
                #expect(nearer.glyphSize.x >= farther.glyphSize.x)
                #expect(nearer.glyphSize.y >= farther.glyphSize.y)
                #expect(nearer.depthBrightness > farther.depthBrightness)
            }
        }
    }

    @Test func tighterRetroRowsFitTheFullTailAcrossSizeThresholds() {
        let referenceLength = 32
        let speeds: [Float] = [100, 179.9, 180, 235.9, 236, 260]
        for scale: Float in [1.0 / 3.0, 0.5, 2.0 / 3.0, 1, 2] {
            let geometry = RainGeometry(pointsToSceneScale: scale)
            let slots = geometry.visibleSlots(maxReferenceTailLength: referenceLength)
            for speed in speeds {
                let column = geometry.column(speed: speed, referenceTailLength: referenceLength)
                let cells = column.tailDistance / column.cellHeight
                #expect(slots >= Int(cells.rounded(.down)) + 1)
            }
        }

        let internalDisplay = RainGeometry(pointsToSceneScale: 0.5)
        let actualDistances = [100, 150, 205, 260].map {
            internalDisplay.column(speed: $0, referenceTailLength: 20).tailDistance
        }
        #expect(actualDistances == [200, 240, 280, 300])
    }

    @Test func clockKeepsThreeByThreeClustersAtEveryUsableSize() throws {
        let cases: [(Float, Float, Int, Int)] = [
            (1280, 720, 12, 8), (1024, 576, 10, 8), (855, 554, 8, 8), (720, 1280, 8, 8),
            (426, 240, 8, 8), (320, 240, 6, 5), (2048, 48, 3, 3), (2560, 720, 25, 24),
        ]
        for (width, height, advance, glyphSize) in cases {
            let grid = try #require(PixelClockGrid(
                viewport: SIMD2<Float>(width, height), columns: 17, rows: 5, targetWidth: width * 0.62 * 0.8
            ))
            #expect(grid.glyphAdvance == advance)
            #expect(grid.glyphSize == glyphSize)
            #expect(grid.cellAdvance == 3 * grid.glyphAdvance)
            #expect(grid.cellAdvance * 17 <= Int(width))
            #expect(grid.cellAdvance * 5 <= Int(height))
        }
        #expect(PixelClockGrid(viewport: SIMD2<Float>(50, 120), columns: 17, rows: 5, targetWidth: 40) == nil)
    }

    @Test func simultaneousScreensReuseClockUpdatesAndKeepReadableSnapshots() throws {
        let clock = ClockMosaic()
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 12, minute: 34)))
        var wallChecks = 0
        let wallTime = {
            wallChecks += 1
            return date
        }
        let first = clock.snapshot(at: 0, wallTime: wallTime)
        let second = clock.snapshot(at: 0.03, wallTime: wallTime)
        #expect(wallChecks == 1)
        #expect(first.revision == second.revision && first.cells == second.cells)
        #expect(first.cells.count == ClockMosaic.rows * ClockMosaic.columns)
        #expect(first.cells.allSatisfy { $0.isEmpty || $0.count == 9 })
        let changed = clock.snapshot(at: 9, wallTime: wallTime)
        #expect(changed.revision == first.revision + 1)
        #expect(changed.cells != first.cells && first.cells == second.cells)
        let follower = clock.snapshot(at: 9.02, wallTime: wallTime)
        #expect(follower.revision == changed.revision && follower.cells == changed.cells)

        // 12:34 → 12:35. The second column in the top row of the last digit becomes lit.
        let nextMinute = clock.snapshot(at: 61) { date.addingTimeInterval(61) }
        #expect(first.cells[15].isEmpty)
        #expect(!nextMinute.cells[15].isEmpty)
    }

    @Test func clockRereadsWallTimeOnTheNextSnapshotAfterInvalidation() throws {
        let clock = ClockMosaic()
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 12, minute: 34)))
        let advanced = date.addingTimeInterval(61)
        let first = clock.snapshot(at: 100) { date }
        let beforeInvalidation = clock.snapshot(at: 100.1) { advanced }
        #expect(first.revision == beforeInvalidation.revision)
        #expect(beforeInvalidation.cells[15].isEmpty)

        clock.invalidateWallTime()
        let updated = clock.snapshot(at: 100.2) { advanced }
        #expect(updated.revision == first.revision + 1)
        #expect(!updated.cells[15].isEmpty)
        let follower = clock.snapshot(at: 100.21) { date }
        #expect(follower.revision == updated.revision && follower.cells == updated.cells)

        clock.invalidateWallTime()
        let restored = clock.snapshot(at: 100.3) { date }
        #expect(restored.revision == updated.revision + 1)
        #expect(restored.cells.map(\.isEmpty) == first.cells.map(\.isEmpty))
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "Requires a Metal device"))
    @MainActor func viewKeepsItsPixelCanvasAndPauseStateWhenSyncChanges() throws {
        var settings = AppSettings()
        let clock = ClockMosaic()
        let nativeSize = CGSize(width: 2560, height: 1440)
        let view = MetalRainView(
            frame: NSRect(x: 0, y: 0, width: 4096, height: 2304), settings: settings, clockMosaic: clock,
            pool: SynchronizedRainRenderers(), nativePixelSize: nativeSize
        )
        view.pause()
        let metal = try #require(view.subviews.compactMap { $0 as? MTKView }.first)
        let backing = view.convertToBacking(view.bounds).size
        let size = PixelCanvas(backingSize: backing, nativeSize: nativeSize).size
        #expect(metal.delegate is SynchronizedRainRenderer)
        #expect(metal.drawableSize == size)
        settings.synchronizesRain = false
        view.updateVisualSettings(settings, clockMosaic: clock)
        #expect(metal.delegate is MetalRainRenderer)
        #expect(metal.drawableSize == size)
        #expect(metal.layer?.magnificationFilter == .nearest)
        #expect(metal.isPaused)
        settings.synchronizesRain = true
        view.updateVisualSettings(settings, clockMosaic: clock, pool: SynchronizedRainRenderers())
        #expect(metal.delegate is SynchronizedRainRenderer)
        #expect(metal.drawableSize == size)
        #expect(metal.isPaused)
    }
}
