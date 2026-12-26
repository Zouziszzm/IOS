import Cocoa

final class MenuBarController: NSObject, NSMenuDelegate {
    private unowned let delegate: AppDelegate
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private let appsSubmenu = NSMenu()

    private var cachedApps: [TabletApp] = []
    private var isLoadingApps = false
    private var currentState: DeviceConnectionState = .disconnected
    private var isMirroring = false
    private var currentFps: String?

    init(delegate: AppDelegate) {
        self.delegate = delegate
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        appsSubmenu.delegate = self
        menu.delegate = self
        statusItem.menu = menu
        updateButton(state: .disconnected, isMirroring: false)
        rebuildMenu()
    }

    func update(state: DeviceConnectionState, isMirroring: Bool, fps: String?) {
        currentState = state
        self.isMirroring = isMirroring
        currentFps = fps
        updateButton(state: state, isMirroring: isMirroring)
        rebuildMenu()
    }

    private func updateButton(state: DeviceConnectionState, isMirroring: Bool) {
        guard let button = statusItem.button else { return }
        if isMirroring {
            button.title = "D●"
            button.toolTip = "Dispp — Mirroring Active"
        } else {
            switch state {
            case .ready(let serial):
                button.title = "D•"
                button.toolTip = "Dispp — Ready (\(serial))"
            case .unauthorized:
                button.title = "D!"
                button.toolTip = "Dispp — Tablet Unauthorized (Accept USB Debugging)"
            case .disconnected:
                button.title = "D"
                button.toolTip = "Dispp — No Tablet Connected"
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === appsSubmenu {
            populateAppsSubmenu()
            if !isLoadingApps {
                isLoadingApps = true
                AppLauncher.fetchApps { [weak self] result in
                    guard let self = self else { return }
                    self.isLoadingApps = false
                    if case .success(let apps) = result {
                        self.cachedApps = apps
                    }
                    self.populateAppsSubmenu()
                }
            }
        } else {
            rebuildMenu()
        }
    }

    private func rebuildMenu() {
        let s = delegate.settings
        menu.removeAllItems()

        // Status line
        let statusText: String
        switch currentState {
        case .ready(let serial):
            statusText = isMirroring ? "Mirroring (\(serial))" : "Ready (\(serial))"
        case .unauthorized:
            statusText = "Unauthorized — Check Tablet Prompt"
        case .disconnected:
            statusText = s.wirelessHost.isEmpty ? "Disconnected" : "Disconnected (Saved: \(s.wirelessHost))"
        }
        let statusItemRow = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        statusItemRow.isEnabled = false
        menu.addItem(statusItemRow)

        let maxHz = RefreshRate.maxScreenRefreshRate()
        if s.preset == .performance120 && maxHz < 120 {
            let warn = NSMenuItem(title: "⚠ Display is \(maxHz) Hz (<120 Hz)", action: nil, keyEquivalent: "")
            warn.isEnabled = false
            menu.addItem(warn)
        }
        if let fps = currentFps, isMirroring {
            let fpsItem = NSMenuItem(title: "Live FPS: \(fps)", action: nil, keyEquivalent: "")
            fpsItem.isEnabled = false
            menu.addItem(fpsItem)
        }

        menu.addItem(.separator())
        menu.addItem(actionItem("Start Mirroring", action: #selector(onStartMirroring), key: "m"))
        if isMirroring {
            menu.addItem(actionItem("Stop All Sessions", action: #selector(onStopAll), key: "."))
        }

        let appsMenuItem = NSMenuItem(title: "Quick Launch App…", action: nil, keyEquivalent: "")
        appsMenuItem.submenu = appsSubmenu
        populateAppsSubmenu()
        menu.addItem(appsMenuItem)
        menu.addItem(.separator())

        menu.addItem(makeSubmenuItem(title: "Presets", submenu: buildPresetsSubmenu()))
        menu.addItem(makeSubmenuItem(title: "Control & Screen", submenu: buildControlSubmenu()))
        menu.addItem(makeSubmenuItem(title: "Audio & Window", submenu: buildAudioWindowSubmenu()))
        menu.addItem(makeSubmenuItem(title: "Connection", submenu: buildConnectionSubmenu()))
        menu.addItem(makeSubmenuItem(title: "Tools", submenu: buildToolsSubmenu()))
        menu.addItem(.separator())
        menu.addItem(actionItem("Quit Dispp", action: #selector(onQuit), key: "q"))
    }

    private func populateAppsSubmenu() {
        appsSubmenu.removeAllItems()
        if isLoadingApps && cachedApps.isEmpty {
            let loading = NSMenuItem(title: "Loading apps…", action: nil, keyEquivalent: "")
            loading.isEnabled = false
            appsSubmenu.addItem(loading)
            return
        }
        if cachedApps.isEmpty {
            let empty = NSMenuItem(title: "No apps found (connect tablet)", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            appsSubmenu.addItem(empty)
            return
        }
        for app in cachedApps {
            let item = NSMenuItem(title: app.name, action: #selector(onLaunchApp(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = app
            appsSubmenu.addItem(item)
        }
    }

    private func buildPresetsSubmenu() -> NSMenu {
        let sub = NSMenu()
        for preset in MirrorPreset.allCases {
            let item = NSMenuItem(title: preset.displayName, action: #selector(onSelectPreset(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = delegate.settings.preset == preset ? .on : .off
            sub.addItem(item)
        }
        return sub
    }

    private func buildControlSubmenu() -> NSMenu {
        let s = delegate.settings
        let sub = NSMenu()
        sub.addItem(toggleItem("Turn Tablet Screen Off While Mirroring", on: s.turnScreenOff, action: #selector(onToggleTurnScreenOff)))
        sub.addItem(toggleItem("Stay Awake", on: s.stayAwake, action: #selector(onToggleStayAwake)))
        sub.addItem(toggleItem("Power Off on Close", on: s.powerOffOnClose, action: #selector(onTogglePowerOffOnClose)))

        let kbSub = NSMenu()
        for mode in KeyboardMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(onSelectKeyboardMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = s.keyboardMode == mode ? .on : .off
            kbSub.addItem(item)
        }
        sub.addItem(makeSubmenuItem(title: "Keyboard Mode", submenu: kbSub))

        let mouseSub = NSMenu()
        for mode in MouseMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(onSelectMouseMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = s.mouseMode == mode ? .on : .off
            mouseSub.addItem(item)
        }
        sub.addItem(makeSubmenuItem(title: "Mouse/Touch Mode", submenu: mouseSub))

        sub.addItem(toggleItem("Sync Clipboard", on: s.clipboardAutosync, action: #selector(onToggleClipboard)))
        sub.addItem(.separator())
        sub.addItem(actionItem("Wake Tablet Screen", action: #selector(onWakeScreen)))
        sub.addItem(actionItem("Sleep Tablet Screen", action: #selector(onSleepScreen)))
        return sub
    }

    private func buildAudioWindowSubmenu() -> NSMenu {
        let s = delegate.settings
        let sub = NSMenu()
        sub.addItem(toggleItem("Forward Audio", on: s.audioEnabled, action: #selector(onToggleAudio)))
        sub.addItem(toggleItem("Keep Audio on Tablet", on: s.audioDup, action: #selector(onToggleAudioDup)))
        sub.addItem(toggleItem("Always on Top", on: s.alwaysOnTop, action: #selector(onToggleAlwaysOnTop)))
        sub.addItem(toggleItem("Borderless", on: s.borderless, action: #selector(onToggleBorderless)))
        sub.addItem(toggleItem("Show FPS", on: s.showFps, action: #selector(onToggleShowFps)))
        sub.addItem(toggleItem("Mirror Notifications", on: s.showNotifications, action: #selector(onToggleNotifications)))
        return sub
    }

    private func buildConnectionSubmenu() -> NSMenu {
        let s = delegate.settings
        let sub = NSMenu()
        sub.addItem(actionItem("Connect Wirelessly…", action: #selector(onConnectWirelessly)))
        sub.addItem(toggleItem("Auto-Start on Plug-In", on: s.autoStartOnPlug, action: #selector(onToggleAutoStart)))
        sub.addItem(toggleItem("Launch at Login", on: delegate.isLaunchAtLoginEnabled, action: #selector(onToggleLaunchAtLogin)))
        sub.addItem(toggleItem("Quick Mode", on: s.quickMode, action: #selector(onToggleQuickMode)))
        return sub
    }

    private func buildToolsSubmenu() -> NSMenu {
        let sub = NSMenu()
        sub.addItem(actionItem("Take Screenshot", action: #selector(onTakeScreenshot)))
        sub.addItem(actionItem(delegate.isRecording ? "Stop Recording" : "Start Recording", action: #selector(onToggleRecording)))
        return sub
    }

    private func actionItem(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func makeSubmenuItem(title: String, submenu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    private func toggleItem(_ title: String, on: Bool, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        return item
    }

    @objc private func onStartMirroring() { delegate.startMainMirroring(record: false) }
    @objc private func onStopAll() { delegate.stopAllSessions() }
    @objc private func onQuit() { NSApp.terminate(nil) }
    @objc private func onWakeScreen() { delegate.deviceManager.wakeScreen() }
    @objc private func onSleepScreen() { delegate.deviceManager.sleepScreen() }
    @objc private func onConnectWirelessly() { delegate.promptWirelessConnect() }
    @objc private func onTakeScreenshot() { delegate.takeScreenshot() }
    @objc private func onToggleRecording() { delegate.toggleRecording() }
    @objc private func onToggleLaunchAtLogin() { delegate.toggleLaunchAtLogin() }

    @objc private func onLaunchApp(_ sender: NSMenuItem) {
        if let app = sender.representedObject as? TabletApp {
            delegate.openApp(package: app.package, name: app.name)
        }
    }

    @objc private func onSelectPreset(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let preset = MirrorPreset(rawValue: raw) {
            delegate.settings.preset = preset
            rebuildMenu()
        }
    }

    @objc private func onSelectKeyboardMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = KeyboardMode(rawValue: raw) {
            delegate.settings.keyboardMode = mode
            rebuildMenu()
        }
    }

    @objc private func onSelectMouseMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = MouseMode(rawValue: raw) {
            delegate.settings.mouseMode = mode
            rebuildMenu()
        }
    }

    @objc private func onToggleTurnScreenOff() { delegate.settings.turnScreenOff.toggle(); rebuildMenu() }
    @objc private func onToggleStayAwake() { delegate.settings.stayAwake.toggle(); rebuildMenu() }
    @objc private func onTogglePowerOffOnClose() { delegate.settings.powerOffOnClose.toggle(); rebuildMenu() }
    @objc private func onToggleClipboard() { delegate.settings.clipboardAutosync.toggle(); rebuildMenu() }
    @objc private func onToggleAudio() { delegate.settings.audioEnabled.toggle(); rebuildMenu() }
    @objc private func onToggleAudioDup() { delegate.settings.audioDup.toggle(); rebuildMenu() }
    @objc private func onToggleAlwaysOnTop() { delegate.settings.alwaysOnTop.toggle(); rebuildMenu() }
    @objc private func onToggleBorderless() { delegate.settings.borderless.toggle(); rebuildMenu() }
    @objc private func onToggleShowFps() { delegate.settings.showFps.toggle(); rebuildMenu() }
    @objc private func onToggleNotifications() { delegate.setShowNotifications(!delegate.settings.showNotifications) }
    @objc private func onToggleAutoStart() { delegate.settings.autoStartOnPlug.toggle(); rebuildMenu() }
    @objc private func onToggleQuickMode() { delegate.settings.quickMode.toggle(); rebuildMenu() }
}
