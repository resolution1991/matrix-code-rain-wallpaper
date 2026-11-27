import AppKit
import Testing
@testable import MatrixCodeRainWallpaper

@Suite("Status bar icon")
struct StatusBarIconTests {
    @Test @MainActor func doorwayAndRainAreCrispAtMenuBarScales() throws {
        let icon = StatusBarIcon.makeLogoIcon()
        #expect(icon.isTemplate)
        #expect(icon.size == NSSize(width: 18, height: 18))

        let filled = [
            (2, 1), (2, 2), (15, 2), (2, 6), (3, 6), (14, 6), (15, 6), (2, 10), (15, 16),
            (5, 4), (6, 6), (5, 8), (6, 9), (8, 6), (9, 8), (11, 8), (12, 10), (11, 12), (12, 13)
        ]
        let gaps = [
            (1, 6), (4, 6), (8, 1), (9, 2), (2, 8), (3, 9), (14, 8), (15, 9), (7, 16), (10, 15),
            (5, 7), (7, 6), (10, 8), (11, 11), (13, 10), (11, 14)
        ]
        for scale in [1, 2] {
            let side = 18 * scale
            let bitmap = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            icon.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()

            for y in 0..<side {
                for x in 0..<side {
                    let color = try #require(bitmap.colorAt(x: x, y: y))
                    #expect(color.alphaComponent == 0 || color.alphaComponent == 1)
                }
            }
            for (x, y) in filled {
                let color = try #require(bitmap.colorAt(x: x * scale, y: y * scale))
                #expect(color.alphaComponent == 1)
                #expect(color.redComponent == 0 && color.greenComponent == 0 && color.blueComponent == 0)
            }
            for (x, y) in gaps {
                #expect(bitmap.colorAt(x: x * scale, y: y * scale)?.alphaComponent == 0)
            }
        }
    }
}
