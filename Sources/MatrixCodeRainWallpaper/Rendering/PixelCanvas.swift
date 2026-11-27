import Foundation

/// Each canvas pixel covers a whole number of display pixels. The layer frame
/// converts that grid to backing coordinates for macOS scaled display modes.
struct PixelCanvas {
    let size: CGSize
    let magnification: CGFloat
    let presentationSize: CGSize

    init(backingSize: CGSize, nativeSize: CGSize? = nil) {
        let width = max(1, backingSize.width.rounded())
        let height = max(1, backingSize.height.rounded())
        let backing = CGSize(width: width, height: height)
        let display: CGSize
        // An oversampled desktop with a matching aspect ratio maps to the full panel.
        if let nativeSize, nativeSize.width >= 1, nativeSize.height >= 1,
           width >= nativeSize.width, height >= nativeSize.height,
           abs(height - width * nativeSize.height / nativeSize.width) <= 2 {
            display = nativeSize
        } else {
            display = backing
        }

        magnification = max(1, ceil(min(display.width, display.height) / 720))
        size = CGSize(width: ceil(display.width / magnification), height: ceil(display.height / magnification))
        presentationSize = CGSize(width: size.width * magnification * (width / display.width),
                                  height: size.height * magnification * (height / display.height))
    }
}

/// The same glyph pitch applies within and between three-by-three clusters.
struct PixelClockGrid {
    let cellAdvance: Int
    let glyphAdvance: Int
    let glyphSize: Int
    let compactGlyph: PixelRainFont.Size?

    init?(viewport: SIMD2<Float>, columns: Int, rows: Int, targetWidth: Float) {
        guard columns > 0, rows > 0 else { return nil }
        let side = ClockMosaic.glyphsPerSide
        let glyphColumns = Float(columns * side)
        let glyphRows = Float(rows * side)
        let maximum = Int(min(viewport.x / glyphColumns, viewport.y / glyphRows))
        guard maximum >= 1 else { return nil }
        let preferred = Int((targetWidth / glyphColumns).rounded())
        let cellSize = PixelGlyphFont.cellSize
        glyphAdvance = min(maximum, max(cellSize, preferred))
        cellAdvance = glyphAdvance * side

        // Keep the cell pitch while enlarging the ink only by whole multiples.
        // Narrow layouts can use a smaller bitmap and leave a one-pixel gap when it fits.
        compactGlyph = glyphAdvance < cellSize
            ? PixelRainFont.Size(rawValue: max(PixelRainFont.Size.small.rawValue, glyphAdvance - 1))
            : nil
        let integralSize = max(1, glyphAdvance / cellSize) * cellSize
        glyphSize = min(glyphAdvance, compactGlyph?.rawValue ?? integralSize)
    }
}
