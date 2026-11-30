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
        let normalLevel = Int(CGWindowLevelForKey(.normalWindow))
        let opaqueWindows = windows.compactMap { info -> (bounds: CGRect, level: Int)? in
            guard let level = info[kCGWindowLayer as String] as? Int, level >= normalLevel,
                  let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner != ownerPID,
                  info[kCGWindowAlpha as String] as? Double == 1,
                  let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary) else { return nil }
            return (bounds, level)
        }
        return Set(screens.indices.filter { index in
            let area = screens[index]
            guard !area.isEmpty else { return false }
            // A raised media window can cover the whole display. Adjacent ordinary
            // windows may also cover it together, with the Dock left out of the union.
            if opaqueWindows.contains(where: { $0.bounds.contains(area) }) { return true }
            let coverage = CGMutablePath()
            for (bounds, level) in opaqueWindows where level == normalLevel {
                let overlap = area.intersection(bounds)
                if !overlap.isEmpty { coverage.addRect(overlap) }
            }
            guard coverage.boundingBoxOfPath.contains(area) else { return false }
            return CGPath(rect: area, transform: nil).subtracting(coverage, using: .winding).isEmpty
        })
    }

    /// WindowServer uses a top-left origin on the primary display, even when a
    /// secondary display extends above or to the left of it.
    static func windowSpaceFrame(
        screenFrame: CGRect, primaryDisplayBounds: CGRect, visibleFrame: CGRect? = nil, safeAreaTop: CGFloat = 0
    ) -> CGRect {
        // The menu bar and camera housing share the top strip. Keep the full width
        // and bottom edge even when the Dock reduces visibleFrame.
        let visibleTopInset = screenFrame.maxY - (visibleFrame?.maxY ?? screenFrame.maxY)
        let reservedTop = max(0, safeAreaTop, visibleTopInset).rounded(.up)
        let top = reservedTop < screenFrame.height ? reservedTop : 0
        return CGRect(
            x: screenFrame.minX - primaryDisplayBounds.minX,
            y: primaryDisplayBounds.height - screenFrame.maxY + top,
            width: screenFrame.width,
            height: screenFrame.height - top
        )
    }
}
