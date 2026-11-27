import Foundation

struct RainGeometry {
    static let speedRange: ClosedRange<Float> = 100...260
    private static let minReferenceFontSize: Float = 11
    private static let maxReferenceFontSize: Float = 18
    private static let baseSpacing: Float = 18
    private static let glyphWidthScale: Float = 1.05
    private static let glyphGap: Float = 2
    private static let glyphTiers: [(size: PixelRainFont.Size, upperProgress: Float)] = [
        (.small, 0.5), (.medium, 0.85), (.large, 1)
    ]

    struct Column {
        let speed: Float
        let cellHeight: Float
        let tailDistance: Float
        let glyphSize: SIMD2<Float>
        let glyphUVOffset: UInt32
        let depthBrightness: Float
    }

    let pointsToSceneScale: Float
    private let layoutScale: Float

    init(pointsToSceneScale: Float) {
        self.pointsToSceneScale = pointsToSceneScale
        // Keep the column pitch and tail span on heavily reduced canvases.
        let minimumScale = Float(PixelGlyphFont.cellSize) / (Self.minReferenceFontSize * Self.glyphWidthScale)
        layoutScale = max(minimumScale, pointsToSceneScale)
    }

    var columnSpacing: Float { Self.baseSpacing * layoutScale }
    var minimumCellHeight: Float { cellHeight(for: .small) }

    func column(speed: Float, referenceTailLength: Int) -> Column {
        let range = Self.speedRange
        let progress = (speed - range.lowerBound) / (range.upperBound - range.lowerBound)
        let fontSize = referenceFontSize(at: progress)
        let sizeProgress = (fontSize - Self.minReferenceFontSize) / (Self.maxReferenceFontSize - Self.minReferenceFontSize)
        let size = Self.glyphTiers.first { progress < $0.upperProgress }?.size ?? .large
        return Column(
            speed: speed * pointsToSceneScale,
            cellHeight: cellHeight(for: size),
            tailDistance: Float(referenceTailLength) * referenceCellHeight(for: fontSize),
            glyphSize: SIMD2(repeating: Float(size.rawValue)),
            glyphUVOffset: size.uvOffset,
            depthBrightness: 0.42 + 0.58 * sizeProgress
        )
    }

    func visibleSlots(maxReferenceTailLength: Int) -> Int {
        let longestTailInCells = Self.glyphTiers.reduce(Float.zero) { largest, tier in
            let tailDistance = Float(maxReferenceTailLength) * referenceCellHeight(for: referenceFontSize(at: tier.upperProgress))
            return max(largest, tailDistance / cellHeight(for: tier.size))
        }
        return Int(longestTailInCells.rounded(.up)) + 2
    }

    private func referenceFontSize(at progress: Float) -> Float {
        (Self.minReferenceFontSize + progress * (Self.maxReferenceFontSize - Self.minReferenceFontSize)).rounded()
    }

    private func cellHeight(for size: PixelRainFont.Size) -> Float {
        Float(size.rawValue) + Self.glyphGap
    }

    private func referenceCellHeight(for fontSize: Float) -> Float {
        ((fontSize + 4) * layoutScale).rounded()
    }
}
