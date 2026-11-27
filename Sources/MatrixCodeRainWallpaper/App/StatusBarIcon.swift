import AppKit

enum StatusBarIcon {
    private static let canvasSide: CGFloat = 18

    static func makeLogoIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: canvasSide, height: canvasSide), flipped: false) { rect in
            drawPortal(in: rect)
            return true
        }
        image.accessibilityDescription = "Matrix code rain wallpaper"
        image.isTemplate = true
        return image
    }

    private static func drawPortal(in rect: NSRect) {
        let side = min(rect.width, rect.height)
        let unit = side / canvasSide
        let left = rect.midX - side / 2
        let top = rect.midY + side / 2
        let path = NSBezierPath()

        // Fill whole grid cells to keep the frame and rain sharp at 1× and 2×.
        func block(_ column: CGFloat, _ row: CGFloat, _ width: CGFloat, _ height: CGFloat) {
            path.appendRect(NSRect(
                x: left + column * unit, y: top - (row + height) * unit,
                width: width * unit, height: height * unit
            ))
        }

        // A 14 × 16 pt doorway with two-point strokes and visible breaks.
        block(2, 1, 6, 2)
        block(10, 1, 6, 2)
        block(2, 3, 2, 5)
        block(14, 3, 2, 5)
        block(2, 10, 2, 5)
        block(14, 10, 2, 5)
        block(2, 15, 5, 2)
        block(11, 15, 5, 2)

        // Three staggered streams of pixel rain.
        block(5, 4, 2, 3)
        block(5, 8, 2, 2)
        block(8, 6, 2, 3)
        block(11, 8, 2, 3)
        block(11, 12, 2, 2)

        NSColor.black.setFill()
        path.fill()
    }
}
