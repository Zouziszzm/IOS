import Cocoa
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = DisppSettings.shared
    let deviceManager = DeviceManager()
    let notificationBridge = NotificationBridge()

    private(set) var sessions: [String: ScrcpySession] = [:]
    private(set) var currentFps: String?
    private(set) var recordingSessionId: String?
    private var menuBarController: MenuBarController?
    private var lastState: DeviceConnectionState = .disconnected

    var isMirroring: Bool { !sessions.isEmpty }
    var isRecording: Bool { recordingSessionId != nil && sessions[recordingSessionId!] != nil }

    var isLaunchAtLoginEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if BinaryLocator.adb() == nil || BinaryLocator.scrcpy() == nil {
            showAlert(title: "Missing Dependencies", message: "Install adb and scrcpy via Homebrew: brew install scrcpy android-platform-tools.")
            NSApp.terminate(nil)
            return
        }

        let initialState = deviceManager.refreshNow()
        lastState = initialState
        if settings.quickMode, case .ready(let serial) = initialState {
            ScrcpySession.execQuickMode(options: ScrcpySessionOptions(preset: settings.preset, settings: settings, serial: serial))
        }

        menuBarController = MenuBarController(delegate: self)
        menuBarController?.update(state: initialState, isMirroring: false, fps: nil)

        notificationBridge.onOpenApp = { [weak self] pkg in self?.openApp(package: pkg, name: pkg) }
        if settings.showNotifications { notificationBridge.start() }

        deviceManager.onStateChange = { [weak self] newState in self?.handleStateChange(newState) }
        deviceManager.startTracking()
    }

    func applicationWillTerminate(_ notification: Notification) {
        deviceManager.stopTracking()
        notificationBridge.stop()
        stopAllSessions()
    }

    private func handleStateChange(_ newState: DeviceConnectionState) {
        let wasReady: Bool
        if case .ready = lastState { wasReady = true } else { wasReady = false }
        lastState = newState

        if case .ready = newState, !wasReady, settings.autoStartOnPlug, sessions.isEmpty {
            startMainMirroring(record: false)
        }
        refreshUI()
    }

    func refreshUI() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.menuBarController?.update(
                state: self.deviceManager.state,
                isMirroring: self.isMirroring,
                fps: self.currentFps
            )
        }
    }

    func startMainMirroring(record: Bool = false) {
        let target = resolvedConnectionTarget()
        guard target.serial != nil || target.tcpip != nil else {
            showAlert(title: "No Tablet Connected", message: "Connect via USB (USB debugging enabled) or use Connect Wirelessly.")
            return
        }

        let recordPath = record ? desktopTimestampedPath(ext: "mp4") : nil
        let options = ScrcpySessionOptions(
            preset: settings.preset, settings: settings, serial: target.serial,
            useTcpip: target.tcpip, windowTitle: record ? "Dispp (Recording)" : "Dispp", recordPath: recordPath
        )
        if let session = launchSession(options: options), record {
            recordingSessionId = session.id
            refreshUI()
        }
    }

    func openApp(package: String, name: String) {
        let target = resolvedConnectionTarget()
        guard target.serial != nil || target.tcpip != nil else {
            showAlert(title: "No Tablet Connected", message: "Connect your tablet before launching an app window.")
            return
        }
        let options = ScrcpySessionOptions(
            preset: settings.preset, settings: settings, serial: target.serial, useTcpip: target.tcpip,
            virtualDisplaySize: settings.lastVirtualDisplaySize, startAppPackage: package, windowTitle: name
        )
        _ = launchSession(options: options)
    }

    @discardableResult
    private func launchSession(options: ScrcpySessionOptions) -> ScrcpySession? {
        let session = ScrcpySession(options: options)
        session.onStateChange = { [weak self] _ in self?.refreshUI() }
        session.onFpsUpdate = { [weak self] fps in
            DispatchQueue.main.async { self?.currentFps = fps; self?.refreshUI() }
        }
        session.onExit = { [weak self] id, exitCode, errorHint in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let wasRecording = (self.recordingSessionId == id)
                self.sessions.removeValue(forKey: id)
                if wasRecording { self.recordingSessionId = nil }
                if self.sessions.isEmpty {
                    self.currentFps = nil
                    self.deviceManager.restoreRefreshRate()
                }
                self.refreshUI()
                if exitCode != 0, let hint = errorHint, !hint.isEmpty {
                    self.showAlert(title: "Mirroring Ended (Code \(exitCode))", message: hint)
                } else if wasRecording, let path = options.recordPath {
                    self.showAlert(title: "Recording Saved", message: "Saved to \(path)")
                }
            }
        }

        sessions[session.id] = session
        if options.preset == .smooth90 || options.preset == .performance120 {
            deviceManager.lockRefreshRate(options.preset.maxFps)
        }
        guard session.start() else {
            sessions.removeValue(forKey: session.id)
            showAlert(title: "Failed to Start Session", message: "Could not launch scrcpy.")
            refreshUI()
            return nil
        }

        refreshUI()
        return session
    }

    func stopAllSessions() {
        let active = Array(sessions.values)
        sessions.removeAll()
        recordingSessionId = nil
        currentFps = nil
        for session in active {
            session.stop()
        }
        deviceManager.restoreRefreshRate()
        refreshUI()
    }

    func toggleRecording() {
        if let recId = recordingSessionId, let recSession = sessions[recId] {
            recSession.stop()
        } else {
            startMainMirroring(record: true)
        }
    }

    func takeScreenshot() {
        let path = desktopTimestampedPath(ext: "png")
        let url = URL(fileURLWithPath: path)
        deviceManager.takeScreenshot(to: url) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let savedUrl):
                    self?.showAlert(title: "Screenshot Saved", message: "Saved to \(savedUrl.path)")
                case .failure(let error):
                    self?.showAlert(title: "Screenshot Failed", message: error.localizedDescription)
                }
            }
        }
    }

    func promptWirelessConnect() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Connect Wirelessly"
        alert.informativeText = "Enter the tablet's IP address (e.g. 192.168.1.50:5555), or enable TCP/IP while connected via USB."
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Enable TCP/IP on USB")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.placeholderString = "192.168.1.50:5555"
        input.stringValue = settings.wirelessHost
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            let host = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty else { return }
            settings.wirelessHost = host
            let options = ScrcpySessionOptions(
                preset: settings.preset,
                settings: settings,
                useTcpip: host,
                windowTitle: "Dispp"
            )
            _ = launchSession(options: options)
        } else if response == .alertSecondButtonReturn {
            deviceManager.enableTcpip(port: 5555) { [weak self] result in
                DispatchQueue.main.async {
                    switch result {
                    case .success(let ip):
                        let host = ip.contains(":") ? ip : "\(ip):5555"
                        self?.settings.wirelessHost = host
                        self?.showAlert(
                            title: "TCP/IP Enabled",
                            message: "You can now unplug USB and connect to \(host)."
                        )
                    case .failure(let error):
                        self?.showAlert(title: "TCP/IP Failed", message: error.localizedDescription)
                    }
                }
            }
        }
    }

    func toggleLaunchAtLogin() {
        if #available(macOS 13.0, *) {
            do {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                } else {
                    try SMAppService.mainApp.register()
                }
            } catch {
                showAlert(title: "Launch at Login Failed", message: error.localizedDescription)
            }
        }
        refreshUI()
    }

    func setShowNotifications(_ enabled: Bool) {
        settings.showNotifications = enabled
        if enabled {
            notificationBridge.start()
        } else {
            notificationBridge.stop()
        }
        refreshUI()
    }

    private func resolvedConnectionTarget() -> (serial: String?, tcpip: String?) {
        if case .ready(let serial) = deviceManager.state {
            return (serial: serial, tcpip: nil)
        }
        let host = settings.wirelessHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if !host.isEmpty {
            return (serial: nil, tcpip: host)
        }
        return (serial: nil, tcpip: nil)
    }

    private func desktopTimestampedPath(ext: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let stamp = formatter.string(from: Date())
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        return desktop.appendingPathComponent("Dispp-\(stamp).\(ext)").path
    }

    private func showAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
