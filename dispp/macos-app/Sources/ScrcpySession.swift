import Foundation
import Darwin

final class ScrcpySession {
    let id: String
    let title: String
    let options: ScrcpySessionOptions

    var onStateChange: ((Bool) -> Void)?
    var onFpsUpdate: ((String) -> Void)?
    var onExit: ((String, Int32, String?) -> Void)?

    private(set) var isRunning: Bool = false

    private var process: Process?
    private var startTime: Date?
    private var hasRetriedH264 = false
    private var stoppingManually = false
    private var collectedStderr = ""
    private let lock = NSLock()

    init(id: String = UUID().uuidString, options: ScrcpySessionOptions) {
        self.id = id
        self.title = options.windowTitle
        self.options = options
    }

    @discardableResult
    func start() -> Bool {
        lock.lock()
        if isRunning {
            lock.unlock()
            return false
        }
        hasRetriedH264 = false
        stoppingManually = false
        lock.unlock()

        return launch(with: options)
    }

    func stop() {
        lock.lock()
        stoppingManually = true
        let proc = process
        lock.unlock()

        if let proc = proc, proc.isRunning {
            proc.terminate()
        }
    }

    static func execQuickMode(options: ScrcpySessionOptions) -> Never {
        setenv("PATH", BinaryLocator.envPath, 1)
        if let resourcePath = Bundle.main.resourcePath {
            setenv("SCRCPY_ICON_DIR", resourcePath, 1)
        }

        guard let scrcpyPath = BinaryLocator.scrcpy() else {
            fputs("dispp: scrcpy binary not found\n", stderr)
            exit(127)
        }

        let args = [scrcpyPath] + ScrcpyArgs.build(options: options)
        var cArgs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) }
        cArgs.append(nil)

        execv(scrcpyPath, &cArgs)
        let err = String(cString: strerror(errno))
        fputs("dispp: failed to exec scrcpy: \(err)\n", stderr)
        for ptr in cArgs {
            free(ptr)
        }
        exit(126)
    }

    private func launch(with opts: ScrcpySessionOptions) -> Bool {
        guard let scrcpyPath = BinaryLocator.scrcpy() else {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.onExit?(self.id, 127, "scrcpy binary not found")
            }
            return false
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: scrcpyPath)
        proc.arguments = ScrcpyArgs.build(options: opts)

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = BinaryLocator.envPath
        if let resourcePath = Bundle.main.resourcePath {
            env["SCRCPY_ICON_DIR"] = resourcePath
        }
        proc.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        lock.lock()
        collectedStderr = ""
        process = proc
        startTime = Date()
        isRunning = true
        lock.unlock()

        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            self?.processOutputText(text, isStderr: false)
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            self?.processOutputText(text, isStderr: true)
        }

        let effectiveCodec = (opts.codecOverride ?? opts.preset.videoCodec).lowercased()

        proc.terminationHandler = { [weak self] terminated in
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil

            let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            if !remainingOut.isEmpty, let text = String(data: remainingOut, encoding: .utf8) {
                self?.processOutputText(text, isStderr: false)
            }
            let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            if !remainingErr.isEmpty, let text = String(data: remainingErr, encoding: .utf8) {
                self?.processOutputText(text, isStderr: true)
            }

            guard let self = self else { return }
            let exitCode = terminated.terminationStatus

            self.lock.lock()
            let elapsed = self.startTime.map { Date().timeIntervalSince($0) } ?? .infinity
            let stderrText = self.collectedStderr
            let shouldRetry = !self.stoppingManually
                && !self.hasRetriedH264
                && exitCode != 0
                && elapsed < 4.0
                && effectiveCodec == "h265"
                && Self.looksLikeCodecError(stderrText)
            if shouldRetry {
                self.hasRetriedH264 = true
            }
            self.process = nil
            self.isRunning = false
            self.lock.unlock()

            if shouldRetry {
                let fallback = ScrcpySessionOptions(
                    preset: opts.preset,
                    settings: opts.settings,
                    serial: opts.serial,
                    useTcpip: opts.useTcpip,
                    codecOverride: "h264",
                    virtualDisplaySize: opts.virtualDisplaySize,
                    startAppPackage: opts.startAppPackage,
                    windowTitle: opts.windowTitle,
                    recordPath: opts.recordPath
                )
                if self.launch(with: fallback) {
                    return
                }
            }

            let hint = exitCode == 0 ? nil : Self.extractErrorHint(from: stderrText)
            DispatchQueue.main.async {
                self.onStateChange?(false)
                self.onExit?(self.id, exitCode, hint)
            }
        }

        do {
            try proc.run()
            DispatchQueue.main.async { [weak self] in
                self?.onStateChange?(true)
            }
            return true
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            lock.lock()
            process = nil
            isRunning = false
            lock.unlock()

            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.onStateChange?(false)
                self.onExit?(self.id, -1, error.localizedDescription)
            }
            return false
        }
    }

    private func processOutputText(_ text: String, isStderr: Bool) {
        if isStderr {
            lock.lock()
            collectedStderr.append(text)
            if collectedStderr.count > 8192 {
                collectedStderr = String(collectedStderr.suffix(8192))
            }
            lock.unlock()
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.range(of: "fps", options: .caseInsensitive) != nil {
                DispatchQueue.main.async { [weak self] in
                    self?.onFpsUpdate?(line)
                }
            }
        }
    }

    private static func looksLikeCodecError(_ stderr: String) -> Bool {
        let lower = stderr.lowercased()
        return lower.contains("encoder") || lower.contains("codec") || lower.contains("configure")
    }

    private static func extractErrorHint(from stderr: String) -> String? {
        let lines = stderr
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return lines.last
    }
}
