import AppKit
import CoreGraphics
import Foundation

enum FullscreenCoverageMonitor {
    static func areAllScreensCoveredByFullscreenWindows() -> Bool {
        let screens = screenRectsInWindowCoordinates()
        guard !screens.isEmpty else {
            return false
        }

        let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] ?? []

        return screens.allSatisfy { screen in
            windows.contains { windowInfo in
                covers(screen: screen, with: windowInfo)
            }
        }
    }

    /// Converts one *AppKit* screen frame into the WindowServer *global* coordinate
    /// space used by `CGWindowListCopyWindowInfo` (`kCGWindowBounds`).
    ///
    /// The WindowServer global space has its origin at the TOP-LEFT of the PRIMARY
    /// (menu-bar) display, with y increasing downward. `CGDisplayBounds(CGMainDisplayID())`
    /// is expressed in that same space, so it is the correct anchor. AppKit screen
    /// frames use a bottom-left origin on the same primary display, so each frame only
    /// needs a vertical flip about the primary display's height; the x axis is already
    /// aligned horizontally.
    ///
    /// Anchoring at the union of *all* screens (the previous approach) produced a
    /// different space whenever a secondary display extended above or to the left of
    /// the primary display, which made the fullscreen-coverage comparison fail there.
    static func windowSpaceFrame(screenFrame: CGRect, primaryDisplayBounds: CGRect) -> CGRect {
        CGRect(
            x: screenFrame.minX - primaryDisplayBounds.minX,
            y: primaryDisplayBounds.height - screenFrame.maxY,
            width: screenFrame.width,
            height: screenFrame.height
        )
    }

    private static func screenRectsInWindowCoordinates() -> [CGRect] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            return []
        }

        let primaryBounds = CGDisplayBounds(CGMainDisplayID())
        guard primaryBounds.width > 0, primaryBounds.height > 0 else {
            return []
        }

        return screens.map { screen in
            windowSpaceFrame(screenFrame: screen.frame, primaryDisplayBounds: primaryBounds)
        }
    }

    static func covers(screen: CGRect, with windowInfo: [String: Any]) -> Bool {
        guard
            let layer = windowInfo[kCGWindowLayer as String] as? Int,
            layer == 0,
            let ownerPID = windowInfo[kCGWindowOwnerPID as String] as? pid_t,
            ownerPID != ProcessInfo.processInfo.processIdentifier,
            let boundsDictionary = windowInfo[kCGWindowBounds as String] as? NSDictionary,
            let bounds = CGRect(dictionaryRepresentation: boundsDictionary)
        else {
            return false
        }

        if let alpha = windowInfo[kCGWindowAlpha as String] as? Double, alpha <= 0.05 {
            return false
        }

        let intersection = screen.intersection(bounds)
        guard !intersection.isNull, !intersection.isEmpty else {
            return false
        }

        let screenArea = screen.width * screen.height
        guard screenArea > 0 else {
            return false
        }

        let coveredArea = intersection.width * intersection.height
        let coverage = coveredArea / screenArea

        return coverage >= 0.92
            && bounds.width >= screen.width * 0.90
            && bounds.height >= screen.height * 0.90
    }
}
