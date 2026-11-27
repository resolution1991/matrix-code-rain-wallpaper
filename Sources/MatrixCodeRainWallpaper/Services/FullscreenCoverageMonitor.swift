import CoreGraphics
import Foundation

enum FullscreenCoverageMonitor {
    static func fullyCoveredScreens(in screens: [CGRect]) -> Set<Int> {
        guard !screens.isEmpty else { return [] }
        let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] ?? []
        return fullyCoveredScreens(in: screens, with: windows)
    }

    static func fullyCoveredScreens(in screens: [CGRect], with windows: [[String: Any]]) -> Set<Int> {
        let ownerPID = ProcessInfo.processInfo.processIdentifier
        let opaqueBounds = windows.compactMap { info -> CGRect? in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner != ownerPID,
                  info[kCGWindowAlpha as String] as? Double == 1,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        return Set(screens.indices.filter { index in
            opaqueBounds.contains { $0.contains(screens[index]) }
        })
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
}
