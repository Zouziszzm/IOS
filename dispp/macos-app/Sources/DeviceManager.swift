import Foundation

enum DeviceConnectionState: Equatable {
    case disconnected
    case unauthorized
    case ready(serial: String)
}

enum DeviceManagerError: LocalizedError {
    case adbNotFound
    case commandFailed(String)
    case emptyOutput
    case ipNotFound

    var errorDescription: String? {
        switch self {
        case .adbNotFound:
            return "adb binary not found."
        case .commandFailed(let message):
            return message.isEmpty ? "adb command failed." : message
        case .emptyOutput:
            return "adb command returned no output."
        case .ipNotFound:
            return "Could not determine device wlan0 IPv4 address."
        }
    }
}

final class DeviceManager {
    var onStateChange: ((DeviceConnectionState) -> Void)?
    private(set) var state: DeviceConnectionState = .disconnected

    private var timer: Timer?
    private let queue = DispatchQueue(label: "com.dispp.device-manager", qos: .utility)
    private let stateLock = NSLock()

    deinit {
        stopTracking()
    }

    static func parseDevicesOutput(_ output: String) -> DeviceConnectionState {
        var sawUnauthorized = false
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("*") || line.hasPrefix("List of devices") {
                continue
            }
            let parts = line.split(whereSeparator: { $0.isWhitespace })
            guard parts.count >= 2 else { continue }
            let serial = String(parts[0])
            let status = String(parts[1])
            if status == "device" {
                return .ready(serial: serial)
            }
            if status == "unauthorized" {
                sawUnauthorized = true
            }
        }
        return sawUnauthorized ? .unauthorized : .disconnected
    }

    @discardableResult
    func refreshNow() -> DeviceConnectionState {
        let newState = fetchDeviceState()
        updateState(newState)
        return newState
    }

    func startTracking() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.timer?.invalidate()
            self.pollOnce()
            self.timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
                self?.pollOnce()
            }
        }
    }

    func stopTracking() {
        if Thread.isMainThread {
            timer?.invalidate()
            timer = nil
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.timer?.invalidate()
                self?.timer = nil
            }
        }
    }

    func takeScreenshot(to url: URL, completion: @escaping (Result<URL, Error>) -> Void) {
        queue.async {
            do {
                let result = try Self.runAdb(arguments: ["exec-out", "screencap", "-p"])
                guard result.exitCode == 0 else {
                    let err = String(data: result.stderr, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Screenshot failed"
                    throw DeviceManagerError.commandFailed(err)
                }
                guard !result.stdout.isEmpty else {
                    throw DeviceManagerError.emptyOutput
                }
                try result.stdout.write(to: url, options: .atomic)
                DispatchQueue.main.async {
                    completion(.success(url))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    func wakeScreen() {
        queue.async {
            _ = try? Self.runAdb(arguments: ["shell", "input", "keyevent", "KEYCODE_WAKEUP"])
        }
    }

    func sleepScreen() {
        queue.async {
            _ = try? Self.runAdb(arguments: ["shell", "input", "keyevent", "KEYCODE_SLEEP"])
        }
    }

    func enableTcpip(port: Int = 5555, completion: @escaping (Result<String, Error>) -> Void) {
        queue.async {
            do {
                let tcpResult = try Self.runAdb(arguments: ["tcpip", String(port)])
                guard tcpResult.exitCode == 0 else {
                    let err = String(data: tcpResult.stderr, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "adb tcpip failed"
                    throw DeviceManagerError.commandFailed(err)
                }

                let ipResult = try Self.runAdb(arguments: ["shell", "ip", "-f", "inet", "addr", "show", "wlan0"])
                guard ipResult.exitCode == 0 else {
                    let err = String(data: ipResult.stderr, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Failed to read wlan0 IP"
                    throw DeviceManagerError.commandFailed(err)
                }

                let output = String(data: ipResult.stdout, encoding: .utf8) ?? ""
                guard let ip = Self.parseIPv4Address(from: output) else {
                    throw DeviceManagerError.ipNotFound
                }

                DispatchQueue.main.async {
                    completion(.success(ip))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    private func pollOnce() {
        queue.async { [weak self] in
            guard let self = self else { return }
            let newState = self.fetchDeviceState()
            self.updateState(newState)
        }
    }

    private func fetchDeviceState() -> DeviceConnectionState {
        guard let result = try? Self.runAdb(arguments: ["devices"]), result.exitCode == 0 else {
            return .disconnected
        }
        let output = String(data: result.stdout, encoding: .utf8) ?? ""
        return Self.parseDevicesOutput(output)
    }

    private var savedRefreshRates: (peak: String, min: String)?

    func lockRefreshRate(_ hz: Int) {
        let queue = DispatchQueue.global(qos: .userInitiated)
        queue.async { [weak self] in
            guard let self = self else { return }
            self.stateLock.lock()
            let needSave = (self.savedRefreshRates == nil)
            self.stateLock.unlock()

            if needSave {
                let peak = (try? Self.runAdb(arguments: ["shell", "settings", "get", "system", "peak_refresh_rate"]))
                    .flatMap { String(data: $0.stdout, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) } ?? "null"
                let minVal = (try? Self.runAdb(arguments: ["shell", "settings", "get", "system", "min_refresh_rate"]))
                    .flatMap { String(data: $0.stdout, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) } ?? "null"
                self.stateLock.lock()
                if self.savedRefreshRates == nil {
                    self.savedRefreshRates = (peak: peak, min: minVal)
                }
                self.stateLock.unlock()
            }

            let val = "\(hz).0"
            _ = try? Self.runAdb(arguments: ["shell", "settings", "put", "system", "peak_refresh_rate", val])
            _ = try? Self.runAdb(arguments: ["shell", "settings", "put", "system", "min_refresh_rate", val])
        }
    }

    func restoreRefreshRate() {
        stateLock.lock()
        guard let saved = savedRefreshRates else {
            stateLock.unlock()
            return
        }
        savedRefreshRates = nil
        stateLock.unlock()

        let apply: (String, String) -> Void = { key, value in
            if value.isEmpty || value == "null" {
                _ = try? Self.runAdb(arguments: ["shell", "settings", "delete", "system", key])
            } else {
                _ = try? Self.runAdb(arguments: ["shell", "settings", "put", "system", key, value])
            }
        }
        apply("peak_refresh_rate", saved.peak)
        apply("min_refresh_rate", saved.min)
    }

    private func updateState(_ newState: DeviceConnectionState) {
        stateLock.lock()
        let changed = (state != newState)
        state = newState
        stateLock.unlock()

        guard changed else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.onStateChange?(newState)
        }
    }

    private static func parseIPv4Address(from output: String) -> String? {
        let pattern = #"inet\s+(\d{1,3}(?:\.\d{1,3}){3})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(output.startIndex..<output.endIndex, in: output)
        guard let match = regex.firstMatch(in: output, range: range),
              let ipRange = Range(match.range(at: 1), in: output) else {
            return nil
        }
        return String(output[ipRange])
    }

    private struct CommandResult {
        let exitCode: Int32
        let stdout: Data
        let stderr: Data
    }

    private static func runAdb(arguments: [String]) throws -> CommandResult {
        guard let adbPath = BinaryLocator.adb() else {
            throw DeviceManagerError.adbNotFound
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: adbPath)
        process.arguments = arguments

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = BinaryLocator.envPath
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()

        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        return CommandResult(exitCode: process.terminationStatus, stdout: stdoutData, stderr: stderrData)
    }
}
