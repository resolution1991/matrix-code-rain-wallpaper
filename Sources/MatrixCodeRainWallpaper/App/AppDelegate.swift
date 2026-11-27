import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let appDisplayName = "Matrix code rain wallpaper"
    private static let authorCredit = "by Algernon"

    private let wallpaperController = WallpaperController()
    private var statusItem: NSStatusItem?
    private let appNameItem = NSMenuItem(
        title: AppDelegate.appDisplayName,
        action: nil,
        keyEquivalent: ""
    )
    private let authorItem = NSMenuItem(
        title: AppDelegate.authorCredit,
        action: nil,
        keyEquivalent: ""
    )
    private let pauseResumeItem = NSMenuItem(
        title: "暂停 / Pause",
        action: #selector(togglePause),
        keyEquivalent: ""
    )
    private let launchAtLoginItem = NSMenuItem(
        title: "开机自启动 / Launch at Login",
        action: #selector(toggleLaunchAtLogin),
        keyEquivalent: ""
    )
    private let pauseWhenFullscreenItem = NSMenuItem(
        title: "全屏自动暂停 / Pause in Full Screen",
        action: #selector(togglePauseWhenFullscreen),
        keyEquivalent: ""
    )
    private let pauseWhenOnBatteryItem = NSMenuItem(
        title: "离电自动暂停 / Pause on Battery",
        action: #selector(togglePauseWhenOnBattery),
        keyEquivalent: ""
    )
    private let showDigitalClockItem = NSMenuItem(
        title: "数字时钟 / Digital Clock",
        action: #selector(toggleDigitalClock),
        keyEquivalent: ""
    )
    private let syncRainItem = NSMenuItem(
        title: "多屏同步雨景 / Sync Rain Across Displays",
        action: #selector(toggleSynchronizedRain),
        keyEquivalent: ""
    )
    private let rainDensityItem = NSMenuItem(
        title: "雨滴密度 / Rain Density",
        action: nil,
        keyEquivalent: ""
    )
    private let startSampleItem = NSMenuItem(title: "开始 30 秒采样 / Start 30s Sample",
                                             action: #selector(startPerformanceSample), keyEquivalent: "")
    private let copySampleItem = NSMenuItem(title: "复制最近报告 / Copy Last Report",
                                            action: #selector(copyPerformanceReport), keyEquivalent: "")
    private var sampleTimer: Timer?
    private var lastReport: String?
    private var rainDensityItems: [RainDensity: NSMenuItem] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureStatusItem()
        wallpaperController.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        sampleTimer?.invalidate()
        PerformanceCapture.active = nil
        wallpaperController.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.title = ""
            button.image = StatusBarIcon.makeLogoIcon()
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.toolTip = "\(Self.appDisplayName)\n\(Self.authorCredit)"
        }

        let menu = NSMenu()
        appNameItem.isEnabled = false
        authorItem.isEnabled = false
        pauseResumeItem.target = self
        launchAtLoginItem.target = self
        pauseWhenFullscreenItem.target = self
        pauseWhenOnBatteryItem.target = self
        showDigitalClockItem.target = self
        syncRainItem.target = self
        configureRainDensityMenu()

        menu.addItem(appNameItem)
        menu.addItem(authorItem)
        menu.addItem(.separator())
        menu.addItem(pauseResumeItem)
        menu.addItem(.separator())
        menu.addItem(launchAtLoginItem)
        menu.addItem(pauseWhenFullscreenItem)
        menu.addItem(pauseWhenOnBatteryItem)
        menu.addItem(.separator())
        menu.addItem(showDigitalClockItem)
        menu.addItem(syncRainItem)
        menu.addItem(rainDensityItem)
        menu.addItem(.separator())
        let sampleItem = NSMenuItem(title: "性能采样 / Performance", action: nil, keyEquivalent: "")
        let sampleMenu = NSMenu()
        sampleMenu.autoenablesItems = false
        startSampleItem.target = self
        copySampleItem.target = self
        copySampleItem.isEnabled = false
        sampleMenu.addItem(startSampleItem)
        sampleMenu.addItem(copySampleItem)
        sampleItem.submenu = sampleMenu
        menu.addItem(sampleItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出 / Quit", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        item.menu = menu

        statusItem = item
        updateMenuItems()
    }

    @objc private func togglePause() {
        wallpaperController.togglePause()
        updateMenuItems()
    }

    @objc private func toggleLaunchAtLogin() {
        var settings = wallpaperController.settings
        settings.launchAtLogin.toggle()

        do {
            try LoginItemManager.setEnabled(settings.launchAtLogin)
        } catch {
            NSSound.beep()

            if LoginItemManager.state == .requiresApproval {
                LoginItemManager.openSystemSettings()
            } else {
                settings.launchAtLogin = LoginItemManager.state == .enabled
            }
        }

        wallpaperController.updateSettings(settings)
        updateMenuItems()
    }

    @objc private func togglePauseWhenFullscreen() {
        var settings = wallpaperController.settings
        settings.pauseWhenFullscreen.toggle()
        wallpaperController.updateSettings(settings)
        updateMenuItems()
    }

    @objc private func togglePauseWhenOnBattery() {
        var settings = wallpaperController.settings
        settings.pauseWhenOnBattery.toggle()
        wallpaperController.updateSettings(settings)
        updateMenuItems()
    }

    @objc private func toggleDigitalClock() {
        var settings = wallpaperController.settings
        settings.showsDigitalClock.toggle()
        wallpaperController.updateSettings(settings)
        updateMenuItems()
    }

    @objc private func toggleSynchronizedRain() {
        var settings = wallpaperController.settings
        settings.synchronizesRain.toggle()
        wallpaperController.updateSettings(settings)
        updateMenuItems()
    }

    @objc private func selectRainDensity(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let density = RainDensity(rawValue: rawValue) else {
            return
        }

        var settings = wallpaperController.settings
        guard settings.rainDensity != density else {
            return
        }

        settings.rainDensity = density
        wallpaperController.updateSettings(settings)
        updateMenuItems()
    }

    private var sampleConfiguration: String {
        let settings = wallpaperController.settings
        let screens = NSScreen.screens.map { screen in
            let size = screen.frame.size
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return "\(screen.localizedName) [\(id?.stringValue ?? "?")] \(Int(size.width))×\(Int(size.height)) pt @\(screen.backingScaleFactor)×"
        }.sorted().joined(separator: ", ")
        let options = [settings.synchronizesRain ? "同步雨景" : "独立雨景",
                       "密度 " + settings.rainDensity.rawValue, settings.showsDigitalClock ? "时钟开" : "时钟关"]
        return options.joined(separator: " · ") + "\n屏幕  " + screens
    }

    @objc private func startPerformanceSample() {
        guard PerformanceCapture.active == nil else { return }
        let capture = PerformanceCapture(configuration: sampleConfiguration)
        capture.updatePlayback(wallpaperController.displayPlayback, at: capture.started)
        PerformanceCapture.active = capture
        capture.sampleMemory(configuration: capture.configuration)
        startSampleItem.isEnabled = false
        startSampleItem.title = "采样中 / Sampling…"
        let timer = Timer(timeInterval: 1, target: self, selector: #selector(sampleTick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        sampleTimer = timer
    }

    @objc private func sampleTick() {
        guard let capture = PerformanceCapture.active else { return }
        let now = CACurrentMediaTime()
        capture.sampleMemory(configuration: sampleConfiguration)
        guard now - capture.started >= PerformanceCapture.duration else { return }
        PerformanceCapture.active = nil
        sampleTimer?.invalidate()
        sampleTimer = nil
        // Give in-flight presentations a chance to supply their actual display timestamps.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.lastReport = capture.report(ended: now)
            self.copySampleItem.isEnabled = true
            self.startSampleItem.title = "开始 30 秒采样 / Start 30s Sample"
            self.startSampleItem.isEnabled = true
        }
    }

    @objc private func copyPerformanceReport() {
        guard let lastReport else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lastReport, forType: .string)
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }

    private func updateMenuItems() {
        let settings = wallpaperController.settings

        pauseResumeItem.title = wallpaperController.isManuallyPaused ? "继续 / Resume" : "暂停 / Pause"
        pauseResumeItem.state = wallpaperController.isManuallyPaused ? .on : .off

        launchAtLoginItem.title = launchAtLoginTitle(for: settings)
        launchAtLoginItem.state = settings.launchAtLogin ? .on : .off

        pauseWhenFullscreenItem.state = settings.pauseWhenFullscreen ? .on : .off
        pauseWhenOnBatteryItem.state = settings.pauseWhenOnBattery ? .on : .off
        showDigitalClockItem.state = settings.showsDigitalClock ? .on : .off
        syncRainItem.state = settings.synchronizesRain ? .on : .off

        for (density, item) in rainDensityItems {
            item.state = density == settings.rainDensity ? .on : .off
        }
    }

    private func configureRainDensityMenu() {
        let menu = NSMenu()
        let titles: [RainDensity: String] = [
            .low: "低 / Low",
            .medium: "中（默认）/ Medium (Default)",
            .high: "高 / High"
        ]

        for density in RainDensity.allCases {
            let item = NSMenuItem(
                title: titles[density] ?? density.rawValue,
                action: #selector(selectRainDensity(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = density.rawValue
            menu.addItem(item)
            rainDensityItems[density] = item
        }

        rainDensityItem.submenu = menu
    }

    private func launchAtLoginTitle(for settings: AppSettings) -> String {
        if settings.launchAtLogin, LoginItemManager.state == .requiresApproval {
            return "开机自启动（需允许）/ Launch at Login (Approval Needed)"
        }

        return "开机自启动 / Launch at Login"
    }
}
