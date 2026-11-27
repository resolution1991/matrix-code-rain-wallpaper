import Testing
import Foundation
import CoreGraphics
@testable import MatrixCodeRainWallpaper

@Suite("Fullscreen coverage geometry")
struct FullscreenCoverageMonitorGeometryTests {
    // Primary display: 1920x1080, AppKit frame anchored (0,0) bottom-left.
    private let main = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    private func convert(_ frame: CGRect) -> CGRect {
        FullscreenCoverageMonitor.windowSpaceFrame(
            screenFrame: frame,
            primaryDisplayBounds: main
        )
    }

    private func assertNearlyEqual(_ a: CGRect, _ b: CGRect) {
        #expect(abs(a.minX - b.minX) < 0.001)
        #expect(abs(a.minY - b.minY) < 0.001)
        #expect(abs(a.width - b.width) < 0.001)
        #expect(abs(a.height - b.height) < 0.001)
    }

    private func windowInfo(bounds: CGRect, layer: Int = 0, pid: pid_t = 4242, alpha: Double = 1) -> [String: Any] {
        [
            kCGWindowLayer as String: layer,
            kCGWindowOwnerPID as String: pid,
            kCGWindowAlpha as String: alpha,
            kCGWindowBounds as String: NSDictionary(dictionary: [
                "X": bounds.minX,
                "Y": bounds.minY,
                "Width": bounds.width,
                "Height": bounds.height
            ])
        ]
    }

    private func assertCovers(_ screenFrame: CGRect, windowBounds: CGRect, expected: Bool) {
        let screen = convert(screenFrame)
        let covered = FullscreenCoverageMonitor.fullyCoveredScreens(in: [screen], with: [windowInfo(bounds: windowBounds)])
        #expect(covered.contains(0) == expected)
    }

    @Test("Single display maps fullscreen to itself")
    func singleDisplayMapsFullscreenToItself() {
        assertNearlyEqual(convert(main), CGRect(x: 0, y: 0, width: 1920, height: 1080))
    }

    @Test("Secondary display to the right lands at positive x")
    func secondaryToRight() {
        let secondary = CGRect(x: 1920, y: 140, width: 1280, height: 800)
        let expected = CGRect(x: 1920, y: 1080 - (140 + 800), width: 1280, height: 800)
        assertNearlyEqual(convert(secondary), expected)
    }

    @Test("Secondary display above the primary lands at negative y (old bug)")
    func secondaryAbovePrimaryGetsNegativeY() {
        let secondary = CGRect(x: 0, y: 1080, width: 1600, height: 900)
        let expected = CGRect(x: 0, y: 1080 - (1080 + 900), width: 1600, height: 900) // y == -900
        assertNearlyEqual(convert(secondary), expected)
    }

    @Test("Secondary display to the left lands at negative x (old bug)")
    func secondaryToLeftGetsNegativeX() {
        let secondary = CGRect(x: -1280, y: 140, width: 1280, height: 800)
        let expected = CGRect(x: -1280, y: 1080 - (140 + 800), width: 1280, height: 800)
        assertNearlyEqual(convert(secondary), expected)
    }

    @Test("Fullscreen window on a display above the primary is detected")
    func fullscreenAbovePrimaryIsDetected() {
        let secondary = CGRect(x: 0, y: 1080, width: 1600, height: 900)
        let fullscreenBounds = CGRect(x: 0, y: -900, width: 1600, height: 900) // WindowServer space
        assertCovers(secondary, windowBounds: fullscreenBounds, expected: true)
    }

    @Test("Fullscreen window on a display to the left is detected")
    func fullscreenToLeftIsDetected() {
        let secondary = CGRect(x: -1280, y: 140, width: 1280, height: 800)
        let fullscreenBounds = CGRect(x: -1280, y: 1080 - (140 + 800), width: 1280, height: 800)
        assertCovers(secondary, windowBounds: fullscreenBounds, expected: true)
    }

    @Test("A partial (non-fullscreen) window is not covering")
    func partialWindowIsNotCovering() {
        let secondary = CGRect(x: 1920, y: 140, width: 1280, height: 800)
        let partial = CGRect(x: 1920, y: 140, width: 640, height: 800) // left half only
        assertCovers(secondary, windowBounds: partial, expected: false)
    }

    @Test("Our own wallpaper windows are never treated as covering")
    func ownProcessIsExcluded() {
        let screen = convert(main)
        let own = ProcessInfo.processInfo.processIdentifier
        let covered = FullscreenCoverageMonitor.fullyCoveredScreens(
            in: [screen],
            with: [windowInfo(bounds: screen, pid: own)]
        )
        #expect(covered.isEmpty)
    }

    @Test func reportsOnlyTheFullyCoveredOutput() {
        let secondary = convert(CGRect(x: 0, y: main.height, width: 1920, height: 1080))
        let covered = FullscreenCoverageMonitor.fullyCoveredScreens(
            in: [convert(main), secondary], with: [windowInfo(bounds: secondary)]
        )
        let policy = WallpaperPausePolicy(manual: false, battery: false, displaySleep: false)
        #expect(covered == [1])
        #expect(policy.reason(fullyCovered: covered.contains(0), isVisible: false) == nil)
        #expect(policy.reason(fullyCovered: covered.contains(1), isVisible: false) == .fullscreen)
        #expect(policy.reason(fullyCovered: covered.contains(1), isVisible: true) == nil)
    }

    @Test func nearFullscreenAndTranslucentWindowsNeverQualify() {
        let screens = [convert(main), convert(main.offsetBy(dx: main.width, dy: 0))]
        let windows = [
            windowInfo(bounds: screens[0].insetBy(dx: 0, dy: 16)),
            windowInfo(bounds: screens[1], alpha: 0.25)
        ]
        for index in screens.indices {
            #expect(FullscreenCoverageMonitor.fullyCoveredScreens(in: [screens[index]], with: [windows[index]]).isEmpty)
        }
        #expect(FullscreenCoverageMonitor.fullyCoveredScreens(in: screens, with: windows).isEmpty)
    }

    @Test func fullOpaqueCoveragePausesOnlyWhileWallpaperIsInvisible() {
        let screen = convert(main)
        let covered = FullscreenCoverageMonitor.fullyCoveredScreens(in: [screen], with: [windowInfo(bounds: screen)])
        let policy = WallpaperPausePolicy(manual: false, battery: false, displaySleep: false)
        #expect(covered == [0])
        #expect(policy.reason(fullyCovered: covered.contains(0), isVisible: false) == .fullscreen)
        #expect(policy.reason(fullyCovered: covered.contains(0), isVisible: true) == nil)
    }

    @Test func globalPauseReasonsAlsoApplyToAVisibleDisplay() {
        let manual = WallpaperPausePolicy(manual: true, battery: false, displaySleep: false)
        let battery = WallpaperPausePolicy(manual: true, battery: true, displaySleep: false)
        let asleep = WallpaperPausePolicy(manual: true, battery: true, displaySleep: true)
        #expect(manual.reason(fullyCovered: false, isVisible: true) == .manual)
        #expect(battery.reason(fullyCovered: false, isVisible: true) == .battery)
        #expect(asleep.reason(fullyCovered: false, isVisible: true) == .displaySleep)
    }

    @Test func fullscreenPreferenceKeepsItsExistingSavedValue() throws {
        let name = "FullscreenTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        let key = "settings.pauseWhenAllScreensAreFullscreen"
        defer { defaults.removePersistentDomain(forName: name) }

        #expect(SettingsStore.load(from: defaults).pauseWhenFullscreen)
        defaults.set(false, forKey: key)
        var settings = SettingsStore.load(from: defaults)
        #expect(!settings.pauseWhenFullscreen)
        settings.pauseWhenFullscreen = true
        SettingsStore.save(settings, to: defaults)
        #expect(defaults.bool(forKey: key))
    }
}
