import Foundation

final class DisppSettings {
    static let shared = DisppSettings()

    private let defaults: UserDefaults

    private enum Keys {
        static let preset = "preset"
        static let keyboardMode = "keyboardMode"
        static let mouseMode = "mouseMode"
        static let turnScreenOff = "turnScreenOff"
        static let stayAwake = "stayAwake"
        static let powerOffOnClose = "powerOffOnClose"
        static let audioEnabled = "audioEnabled"
        static let audioDup = "audioDup"
        static let showFps = "showFps"
        static let alwaysOnTop = "alwaysOnTop"
        static let borderless = "borderless"
        static let clipboardAutosync = "clipboardAutosync"
        static let autoStartOnPlug = "autoStartOnPlug"
        static let quickMode = "quickMode"
        static let wirelessHost = "wirelessHost"
        static let favoriteApps = "favoriteApps"
        static let lastVirtualDisplaySize = "lastVirtualDisplaySize"
        static let showNotifications = "showNotifications"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func bool(forKey key: String, default defaultValue: Bool) -> Bool {
        if defaults.object(forKey: key) == nil {
            return defaultValue
        }
        return defaults.bool(forKey: key)
    }

    var preset: MirrorPreset {
        get {
            guard let raw = defaults.string(forKey: Keys.preset),
                  let value = MirrorPreset(rawValue: raw) else {
                return .balanced60
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.preset)
        }
    }

    var keyboardMode: KeyboardMode {
        get {
            guard let raw = defaults.string(forKey: Keys.keyboardMode),
                  let value = KeyboardMode(rawValue: raw) else {
                return .sdk
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.keyboardMode)
        }
    }

    var mouseMode: MouseMode {
        get {
            guard let raw = defaults.string(forKey: Keys.mouseMode),
                  let value = MouseMode(rawValue: raw) else {
                return .sdk
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.mouseMode)
        }
    }

    var turnScreenOff: Bool {
        get { bool(forKey: Keys.turnScreenOff, default: true) }
        set { defaults.set(newValue, forKey: Keys.turnScreenOff) }
    }

    var stayAwake: Bool {
        get { bool(forKey: Keys.stayAwake, default: true) }
        set { defaults.set(newValue, forKey: Keys.stayAwake) }
    }

    var powerOffOnClose: Bool {
        get { bool(forKey: Keys.powerOffOnClose, default: false) }
        set { defaults.set(newValue, forKey: Keys.powerOffOnClose) }
    }

    var audioEnabled: Bool {
        get { bool(forKey: Keys.audioEnabled, default: false) }
        set { defaults.set(newValue, forKey: Keys.audioEnabled) }
    }

    var audioDup: Bool {
        get { bool(forKey: Keys.audioDup, default: false) }
        set { defaults.set(newValue, forKey: Keys.audioDup) }
    }

    var showFps: Bool {
        get { bool(forKey: Keys.showFps, default: false) }
        set { defaults.set(newValue, forKey: Keys.showFps) }
    }

    var alwaysOnTop: Bool {
        get { bool(forKey: Keys.alwaysOnTop, default: false) }
        set { defaults.set(newValue, forKey: Keys.alwaysOnTop) }
    }

    var borderless: Bool {
        get { bool(forKey: Keys.borderless, default: false) }
        set { defaults.set(newValue, forKey: Keys.borderless) }
    }

    var clipboardAutosync: Bool {
        get { bool(forKey: Keys.clipboardAutosync, default: true) }
        set { defaults.set(newValue, forKey: Keys.clipboardAutosync) }
    }

    var autoStartOnPlug: Bool {
        get { bool(forKey: Keys.autoStartOnPlug, default: false) }
        set { defaults.set(newValue, forKey: Keys.autoStartOnPlug) }
    }

    var quickMode: Bool {
        get { bool(forKey: Keys.quickMode, default: false) }
        set { defaults.set(newValue, forKey: Keys.quickMode) }
    }

    var wirelessHost: String {
        get { defaults.string(forKey: Keys.wirelessHost) ?? "" }
        set { defaults.set(newValue, forKey: Keys.wirelessHost) }
    }

    var favoriteApps: [String] {
        get { defaults.stringArray(forKey: Keys.favoriteApps) ?? [] }
        set { defaults.set(newValue, forKey: Keys.favoriteApps) }
    }

    var lastVirtualDisplaySize: String {
        get { defaults.string(forKey: Keys.lastVirtualDisplaySize) ?? "1280x800/240" }
        set { defaults.set(newValue, forKey: Keys.lastVirtualDisplaySize) }
    }

    var showNotifications: Bool {
        get { bool(forKey: Keys.showNotifications, default: false) }
        set { defaults.set(newValue, forKey: Keys.showNotifications) }
    }
}
