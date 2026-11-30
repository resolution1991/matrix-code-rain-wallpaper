import AppKit

@MainActor
final class WallpaperController: NSObject {
    private var windows: [WallpaperDisplayID: WallpaperWindow] = [:]
    private var fullscreenCheckTimer: Timer?
    private var fullscreenDebounceTimer: Timer?
    private var fullscreenNotificationObservers: [NSObjectProtocol] = []
    private var fullscreenCheckID: UUID?
    private var fullyCoveredScreens: Set<WallpaperDisplayID> = []
    private var powerCheckTimer: Timer?
    private var powerObservation: PowerSourceMonitor.Observation?
    private var powerChecks = PowerCheckRequests()
    private var displaySleepObservers: [NSObjectProtocol] = []
    private var clockObservers: [NSObjectProtocol] = []
    private var appliedWallpaperHiddenState: Bool?
    private var isRunning = false
    private(set) var settings = SettingsStore.load()
    private lazy var rainPool: SynchronizedRainRenderers? = settings.synchronizesRain ? SynchronizedRainRenderers() : nil
    private lazy var clockMosaic: ClockMosaic? = settings.showsDigitalClock ? ClockMosaic() : nil
    private(set) var isManuallyPaused = false
    private var isPausedForPower = false
    private var isPausedForDisplaySleep = false
    private(set) var displayPlayback: [WallpaperDisplayID: WallpaperDisplayPlayback] = [:]

    private var pausePolicy: WallpaperPausePolicy {
        WallpaperPausePolicy(manual: isManuallyPaused, battery: isPausedForPower, displaySleep: isPausedForDisplaySleep)
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        synchronizeLaunchAtLoginState()
        configureFullscreenMonitoring()
        configurePowerMonitoring()
        configureDisplaySleepMonitoring()
        installClockObservers()
        updateFullscreenPauseState()
        updatePowerPauseState()
        updateScreenWindows()
        applyPauseState()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(wallpaperOcclusionChanged),
            name: NSWindow.didChangeOcclusionStateNotification,
            object: nil
        )
    }

    func stop() {
        isRunning = false
        fullscreenCheckTimer?.invalidate()
        fullscreenCheckTimer = nil
        fullscreenDebounceTimer?.invalidate()
        fullscreenDebounceTimer = nil
        resetFullscreenCoverage()
        removeFullscreenNotificationObservers()
        powerCheckTimer?.invalidate()
        powerCheckTimer = nil
        powerObservation?.invalidate()
        powerObservation = nil
        powerChecks.cancel()
        removeDisplaySleepObservers()
        clockObservers.forEach { NotificationCenter.default.removeObserver($0) }
        clockObservers.removeAll()
        isPausedForDisplaySleep = false
        isPausedForPower = false
        NotificationCenter.default.removeObserver(self)
        closeWindows()
        displayPlayback.removeAll()
    }

    @discardableResult
    func togglePause() -> Bool {
        isManuallyPaused ? resume() : pause()
        return isManuallyPaused
    }

    func updateSettings(_ settings: AppSettings) {
        let previousSettings = self.settings
        self.settings = settings
        SettingsStore.save(settings)

        if previousSettings.pauseWhenFullscreen != settings.pauseWhenFullscreen {
            configureFullscreenMonitoring()
            updateFullscreenPauseState()
        }

        if previousSettings.pauseWhenOnBattery != settings.pauseWhenOnBattery {
            configurePowerMonitoring()
            updatePowerPauseState()
        }

        let syncChanged = previousSettings.synchronizesRain != settings.synchronizesRain
        if syncChanged {
            rainPool = settings.synchronizesRain ? SynchronizedRainRenderers() : nil
        }
        if previousSettings.showsDigitalClock != settings.showsDigitalClock {
            clockMosaic = settings.showsDigitalClock ? ClockMosaic() : nil
        }
        if syncChanged ||
            previousSettings.showsDigitalClock != settings.showsDigitalClock ||
            previousSettings.rainDensity != settings.rainDensity {
            windows.values.forEach { $0.updateVisualSettings(settings, clockMosaic: clockMosaic, pool: rainPool) }
        }

        applyPauseState()
    }

    private func pause() {
        isManuallyPaused = true
        applyPauseState()
    }

    private func resume() {
        isManuallyPaused = false
        applyPauseState()
    }

    private func updateScreenWindows() {
        let displays = NSScreen.screens.map { (WallpaperDisplayID($0), $0) }
        let connectedIDs = Set(displays.map { $0.0 })
        for id in Set(windows.keys).subtracting(connectedIDs) {
            let removed = windows.removeValue(forKey: id)
            removed?.pauseAnimation()
            removed?.close()
        }

        let isPaused = pausePolicy.globalReason != nil
        for (id, screen) in displays {
            if let existing = windows[id] {
                existing.updateDisplay(screen, settings: settings, clock: clockMosaic)
            } else {
                let window = WallpaperWindow(
                    screen: screen, isPaused: isPaused, settings: settings, clockMosaic: clockMosaic, pool: rainPool
                )
                windows[id] = window
                if !isPausedForPower { window.showWallpaper() }
            }
        }
    }

    private func closeWindows() {
        for window in windows.values {
            window.pauseAnimation()
            window.close()
        }
        windows.removeAll()
        appliedWallpaperHiddenState = nil
    }

    private func configureFullscreenMonitoring() {
        fullscreenCheckTimer?.invalidate()
        fullscreenCheckTimer = nil
        fullscreenDebounceTimer?.invalidate()
        fullscreenDebounceTimer = nil
        resetFullscreenCoverage()
        removeFullscreenNotificationObservers()

        guard settings.pauseWhenFullscreen, !isPausedForDisplaySleep else { return }

        installFullscreenNotificationObservers()

        // Resizing a window can cover or reveal wallpaper below the menu bar
        // without changing AppKit's occlusion state for the whole window.
        let timer = Timer(
            timeInterval: 1,
            target: self,
            selector: #selector(fullscreenStateMayHaveChanged),
            userInfo: nil,
            repeats: true
        )
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        fullscreenCheckTimer = timer
    }

    private func installFullscreenNotificationObservers() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let notifications: [Notification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]

        fullscreenNotificationObservers = notifications.map { name in
            workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleFullscreenStateUpdate() }
            }
        }
    }

    private func removeFullscreenNotificationObservers() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        fullscreenNotificationObservers.forEach { workspaceCenter.removeObserver($0) }
        fullscreenNotificationObservers.removeAll()
    }

    private func scheduleFullscreenStateUpdate() {
        guard settings.pauseWhenFullscreen, !isPausedForDisplaySleep else { return }

        fullscreenDebounceTimer?.invalidate()

        let timer = Timer(
            timeInterval: 0.25,
            target: self,
            selector: #selector(fullscreenDebounceTimerFired),
            userInfo: nil,
            repeats: false
        )
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        fullscreenDebounceTimer = timer
    }

    private func configurePowerMonitoring() {
        powerCheckTimer?.invalidate()
        powerCheckTimer = nil
        powerObservation?.invalidate()
        powerObservation = nil
        powerChecks.cancel()

        guard settings.pauseWhenOnBattery else {
            isPausedForPower = false
            return
        }
        guard !isPausedForDisplaySleep else { return }

        powerObservation = PowerSourceMonitor.observeChanges { [weak self] in
            DispatchQueue.main.async {
                self?.updatePowerPauseState()
            }
        }

        let timer = Timer(
            timeInterval: powerObservation == nil ? 5 : 60,
            target: self,
            selector: #selector(powerStateMayHaveChanged),
            userInfo: nil,
            repeats: true
        )
        timer.tolerance = powerObservation == nil ? 1 : 10
        RunLoop.main.add(timer, forMode: .common)
        powerCheckTimer = timer
    }

    private func updateFullscreenPauseState() {
        guard settings.pauseWhenFullscreen, !isPausedForDisplaySleep,
              fullscreenCheckID == nil else { return }
        let primary = CGDisplayBounds(CGMainDisplayID())
        let screens = primary.width > 0 && primary.height > 0 ? NSScreen.screens : []
        let ids = screens.map(WallpaperDisplayID.init)
        let frames = screens.map {
            FullscreenCoverageMonitor.windowSpaceFrame(
                screenFrame: $0.frame, primaryDisplayBounds: primary,
                visibleFrame: $0.visibleFrame, safeAreaTop: $0.safeAreaInsets.top
            )
        }

        let checkID = UUID()
        fullscreenCheckID = checkID
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let covered = FullscreenCoverageMonitor.fullyCoveredScreens(in: frames)

            DispatchQueue.main.async {
                guard let self, self.fullscreenCheckID == checkID else { return }
                self.fullscreenCheckID = nil
                self.fullyCoveredScreens = Set(covered.map { ids[$0] })
                self.applyPauseState()
            }
        }
    }

    private func resetFullscreenCoverage() {
        fullscreenCheckID = nil
        fullyCoveredScreens.removeAll()
    }

    private func updatePowerPauseState() {
        guard isRunning, settings.pauseWhenOnBattery, !isPausedForDisplaySleep,
              let id = powerChecks.begin() else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let isConnected = PowerSourceMonitor.isPowerAdapterConnected

            DispatchQueue.main.async {
                guard let self else { return }
                switch self.powerChecks.finish(id) {
                case .discard:
                    return
                case .recheck:
                    self.updatePowerPauseState()
                case .apply:
                    self.isPausedForPower = !isConnected
                    self.applyPauseState()
                }
            }
        }
    }

    private func applyPauseState() {
        let policy = pausePolicy
        let shouldHideWallpaper = isPausedForPower

        var playback: [WallpaperDisplayID: WallpaperDisplayPlayback] = [:]
        var pausedWindows: [WallpaperWindow] = []
        for (id, window) in windows {
            let reason = policy.reason(fullyCovered: fullyCoveredScreens.contains(id))
            playback[id] = WallpaperDisplayPlayback(name: window.displayName, pauseReason: reason)
            if reason != nil { pausedWindows.append(window) }
            else { window.resumeAnimation() }
        }
        // Resume new visible outputs before pausing old ones so a shared scene keeps its clock.
        pausedWindows.forEach { $0.pauseAnimation() }
        if displayPlayback != playback {
            displayPlayback = playback
            PerformanceCapture.active?.updatePlayback(playback)
        }

        if appliedWallpaperHiddenState != shouldHideWallpaper {
            appliedWallpaperHiddenState = shouldHideWallpaper
            if shouldHideWallpaper {
                windows.values.forEach { $0.hideWallpaper() }
            } else {
                windows.values.forEach { $0.showWallpaper() }
            }
        }
    }

    private func synchronizeLaunchAtLoginState() {
        guard settings.launchAtLogin else {
            return
        }

        try? LoginItemManager.setEnabled(true)
    }

    @objc private func fullscreenStateMayHaveChanged() {
        updateFullscreenPauseState()
    }

    @objc private func fullscreenDebounceTimerFired() {
        fullscreenDebounceTimer = nil
        updateFullscreenPauseState()
    }

    @objc private func powerStateMayHaveChanged() {
        updatePowerPauseState()
    }

    @objc private func screenParametersChanged(_ notification: Notification) {
        resetFullscreenCoverage()
        updateScreenWindows()
        applyPauseState()
        updateFullscreenPauseState()
    }

    @objc private func wallpaperOcclusionChanged(_ notification: Notification) {
        guard settings.pauseWhenFullscreen, !isPausedForDisplaySleep,
              let window = notification.object as? WallpaperWindow,
              windows[window.displayID] === window else { return }
        scheduleFullscreenStateUpdate()
    }

    private func installClockObservers() {
        let changes: [Notification.Name] = [.NSSystemClockDidChange, .NSSystemTimeZoneDidChange]
        clockObservers = changes.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.clockMosaic?.invalidateWallTime() }
            }
        }
    }

    // MARK: - Display sleep / wake

    /// Holds back rendering and periodic checks while the display is asleep, so the
    /// fullscreen and power timers (which would otherwise keep firing) and the build-up
    /// of new frames do no wasted work during that idle period.
    private func configureDisplaySleepMonitoring() {
        removeDisplaySleepObservers()

        let center = NSWorkspace.shared.notificationCenter
        displaySleepObservers = [
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.displayDidSleep() }
            },
            center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.displayDidWake() }
            }
        ]
    }

    private func removeDisplaySleepObservers() {
        let center = NSWorkspace.shared.notificationCenter
        displaySleepObservers.forEach { center.removeObserver($0) }
        displaySleepObservers.removeAll()
    }

    private func displayDidSleep() {
        guard !isPausedForDisplaySleep else {
            return
        }

        isPausedForDisplaySleep = true
        suspendPeriodicTimers()
        applyPauseState()
    }

    private func displayDidWake() {
        clockMosaic?.invalidateWallTime()
        guard isPausedForDisplaySleep else {
            return
        }

        isPausedForDisplaySleep = false
        rearmPeriodicTimers()
        updateFullscreenPauseState()
        updatePowerPauseState()
        applyPauseState()
    }

    private func suspendPeriodicTimers() {
        fullscreenCheckTimer?.invalidate()
        fullscreenCheckTimer = nil
        fullscreenDebounceTimer?.invalidate()
        fullscreenDebounceTimer = nil
        resetFullscreenCoverage()
        powerCheckTimer?.invalidate()
        powerCheckTimer = nil
        powerChecks.cancel()
    }

    private func rearmPeriodicTimers() {
        if settings.pauseWhenFullscreen {
            configureFullscreenMonitoring()
        }

        if settings.pauseWhenOnBattery {
            configurePowerMonitoring()
        }
    }
}
