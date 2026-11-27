import Foundation

enum SettingsStore {
    private enum Key {
        static let launchAtLogin = "settings.launchAtLogin"
        static let pauseWhenFullscreen = "settings.pauseWhenAllScreensAreFullscreen"
        static let pauseWhenOnBattery = "settings.pauseWhenOnBattery"
        static let showsDigitalClock = "settings.showsDigitalClock"
        static let synchronizesRain = "settings.synchronizesRain"
        static let rainDensity = "settings.rainDensity"
    }

    static func load(from defaults: UserDefaults = .standard) -> AppSettings {
        var settings = AppSettings()

        if defaults.object(forKey: Key.launchAtLogin) != nil {
            settings.launchAtLogin = defaults.bool(forKey: Key.launchAtLogin)
        }

        if defaults.object(forKey: Key.pauseWhenFullscreen) != nil {
            settings.pauseWhenFullscreen = defaults.bool(forKey: Key.pauseWhenFullscreen)
        }

        if defaults.object(forKey: Key.pauseWhenOnBattery) != nil {
            settings.pauseWhenOnBattery = defaults.bool(forKey: Key.pauseWhenOnBattery)
        }

        if defaults.object(forKey: Key.showsDigitalClock) != nil {
            settings.showsDigitalClock = defaults.bool(forKey: Key.showsDigitalClock)
        }

        if defaults.object(forKey: Key.synchronizesRain) != nil {
            settings.synchronizesRain = defaults.bool(forKey: Key.synchronizesRain)
        }

        if let rawDensity = defaults.string(forKey: Key.rainDensity),
           let density = RainDensity(rawValue: rawDensity) {
            settings.rainDensity = density
        }

        return settings
    }

    static func save(_ settings: AppSettings, to defaults: UserDefaults = .standard) {
        defaults.set(settings.launchAtLogin, forKey: Key.launchAtLogin)
        defaults.set(settings.pauseWhenFullscreen, forKey: Key.pauseWhenFullscreen)
        defaults.set(settings.pauseWhenOnBattery, forKey: Key.pauseWhenOnBattery)
        defaults.set(settings.showsDigitalClock, forKey: Key.showsDigitalClock)
        defaults.set(settings.synchronizesRain, forKey: Key.synchronizesRain)
        defaults.set(settings.rainDensity.rawValue, forKey: Key.rainDensity)
    }
}
