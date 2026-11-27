import AppKit

enum WallpaperDisplayID: Hashable {
    case display(CGDirectDisplayID)
    case object(ObjectIdentifier)

    init(_ screen: NSScreen) {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            self = .display(number.uint32Value)
        } else {
            self = .object(ObjectIdentifier(screen))
        }
    }

    var number: CGDirectDisplayID? {
        guard case .display(let number) = self else { return nil }
        return number
    }
}

enum WallpaperPauseReason: String, CaseIterable {
    case displaySleep = "显示器休眠"
    case battery = "离电"
    case manual = "手动"
    case fullscreen = "全屏遮挡"
}

struct WallpaperPausePolicy {
    let manual: Bool
    let battery: Bool
    let displaySleep: Bool

    var globalReason: WallpaperPauseReason? {
        if displaySleep { return .displaySleep }
        if battery { return .battery }
        if manual { return .manual }
        return nil
    }

    func reason(fullyCovered: Bool, isVisible: Bool) -> WallpaperPauseReason? {
        globalReason ?? (fullyCovered && !isVisible ? .fullscreen : nil)
    }
}

struct WallpaperDisplayPlayback: Equatable {
    let name: String
    let pauseReason: WallpaperPauseReason?
}
