import Foundation

struct RainDisplaySurface: Equatable {
    let pixels: CGSize
    let pointsToSceneScale: Float

    init?(pixels: CGSize, pointHeight: CGFloat? = nil) {
        let height = pointHeight ?? pixels.height
        guard pixels.width >= 1, pixels.height >= 1, pixels.width.isFinite, pixels.height.isFinite,
              height > 0, height.isFinite else {
            return nil
        }
        self.pixels = CGSize(width: pixels.width.rounded(), height: pixels.height.rounded())
        pointsToSceneScale = Float(self.pixels.height / height)
    }
}

/// All displays see the center of the same scene. The clock fits inside their intersection.
struct RainDisplayLayout: Equatable {
    let pixels: CGSize
    let clock: CGSize
    let pointsToSceneScale: Float

    init?(surfaces: [RainDisplaySurface]) {
        guard surfaces.count > 1, let first = surfaces.first else { return nil }
        var extent = first.pixels
        var common = first.pixels
        var pointsToSceneScale = first.pointsToSceneScale
        for surface in surfaces.dropFirst() {
            extent.width = max(extent.width, surface.pixels.width)
            extent.height = max(extent.height, surface.pixels.height)
            common.width = min(common.width, surface.pixels.width)
            common.height = min(common.height, surface.pixels.height)
            pointsToSceneScale = min(pointsToSceneScale, surface.pointsToSceneScale)
        }
        pixels = extent
        clock = common
        // A shared pixel frame advances at one speed. Use the most reduced output as its reference.
        self.pointsToSceneScale = pointsToSceneScale
    }

    /// Integral 1:1 crops preserve every dot.
    func crop(for surface: RainDisplaySurface) -> CGRect {
        CGRect(x: floor((pixels.width - surface.pixels.width) / 2),
               y: floor((pixels.height - surface.pixels.height) / 2),
               width: surface.pixels.width, height: surface.pixels.height)
    }
}

struct RainFrameCadence {
    static let framesPerSecond = 16
    private(set) var lastFrameTime: TimeInterval?

    func needsFrame(at time: TimeInterval) -> Bool {
        let rate = Double(Self.framesPerSecond)
        return lastFrameTime.map { floor(time * rate) > floor($0 * rate) } ?? true
    }

    mutating func didSubmit(at time: TimeInterval) {
        lastFrameTime = time
    }
}
