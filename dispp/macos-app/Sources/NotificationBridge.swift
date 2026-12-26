import Foundation
import UserNotifications

struct TabletNotification: Equatable {
    let key: String
    let pkg: String
    let title: String
    let text: String
}

final class NotificationBridge: NSObject, UNUserNotificationCenterDelegate {
    var onOpenApp: ((String) -> Void)?

    private var timer: Timer?
    private let queue = DispatchQueue(label: "com.dispp.notification-bridge", qos: .utility)
    private var seenKeys: Set<String> = []
    private var isAuthorized = false
    private let lock = NSLock()

    deinit {
        stop()
    }

    func start(interval: TimeInterval = 5.0) {
        if Bundle.main.bundleIdentifier != nil {
            let center = UNUserNotificationCenter.current()
            center.delegate = self
            center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
                self?.lock.lock()
                self?.isAuthorized = granted
                self?.lock.unlock()
            }
        }

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.timer?.invalidate()
            self.pollOnce()
            self.timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                self?.pollOnce()
            }
        }
    }

    func stop() {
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

    static func parseNotifications(_ output: String) -> [TabletNotification] {
        var results: [TabletNotification] = []
        let lines = output.components(separatedBy: .newlines)

        var currentKey: String?
        var currentPkg: String?
        var currentTitle: String?
        var currentText: String?

        func flushCurrent() {
            if let key = currentKey, let pkg = currentPkg, !key.isEmpty, !pkg.isEmpty {
                let title = currentTitle ?? ""
                let text = currentText ?? ""
                if !title.isEmpty || !text.isEmpty {
                    results.append(TabletNotification(key: key, pkg: pkg, title: title, text: text))
                }
            }
            currentKey = nil
            currentPkg = nil
            currentTitle = nil
            currentText = nil
        }

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)

            if line.hasPrefix("NotificationRecord(") {
                flushCurrent()
                currentKey = extractToken(named: "key", in: line)
                    ?? extractRecordId(from: line)
                currentPkg = extractToken(named: "pkg", in: line)
                continue
            }

            guard currentKey != nil else { continue }

            if currentPkg == nil, let pkg = extractToken(named: "pkg", in: line) {
                currentPkg = pkg
            }

            if currentTitle == nil, let title = extractExtraString(named: "android.title", in: line) {
                currentTitle = title
            }

            if currentText == nil, let text = extractExtraString(named: "android.text", in: line) {
                currentText = text
            }
        }

        flushCurrent()
        return results
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let pkg = response.notification.request.content.userInfo["pkg"] as? String, !pkg.isEmpty {
            DispatchQueue.main.async { [weak self] in
                self?.onOpenApp?(pkg)
            }
        }
        completionHandler()
    }

    private func pollOnce() {
        queue.async { [weak self] in
            guard let self = self, let adbPath = BinaryLocator.adb() else { return }

            let process = Process()
            process.executableURL = URL(fileURLWithPath: adbPath)
            process.arguments = ["shell", "dumpsys", "notification", "--noredact"]

            var env = ProcessInfo.processInfo.environment
            env["PATH"] = BinaryLocator.envPath
            process.environment = env

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            do {
                try process.run()
            } catch {
                return
            }

            let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            _ = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            guard process.terminationStatus == 0,
                  let output = String(data: stdoutData, encoding: .utf8) else {
                return
            }

            let notifications = Self.parseNotifications(output)
            self.deliverNewNotifications(notifications)
        }
    }

    private func deliverNewNotifications(_ notifications: [TabletNotification]) {
        var toPost: [TabletNotification] = []

        lock.lock()
        let authorized = isAuthorized
        for item in notifications {
            if seenKeys.insert(item.key).inserted {
                toPost.append(item)
            }
        }
        lock.unlock()

        guard authorized, Bundle.main.bundleIdentifier != nil else { return }

        let center = UNUserNotificationCenter.current()
        for item in toPost {
            let content = UNMutableNotificationContent()
            content.title = item.title.isEmpty ? item.pkg : item.title
            content.body = item.text
            content.sound = .default
            content.userInfo = ["pkg": item.pkg]

            let request = UNNotificationRequest(
                identifier: item.key,
                content: content,
                trigger: nil
            )
            center.add(request, withCompletionHandler: nil)
        }
    }

    private static func extractRecordId(from line: String) -> String? {
        guard let open = line.firstIndex(of: "(") else { return nil }
        let afterOpen = line[line.index(after: open)...]
        let id = afterOpen.prefix { $0 != ":" && $0 != " " && $0 != ")" }
        return id.isEmpty ? nil : String(id)
    }

    private static func extractToken(named name: String, in line: String) -> String? {
        let needle = "\(name)="
        guard let range = line.range(of: needle) else { return nil }
        let remainder = line[range.upperBound...]
        let value = remainder.prefix { !$0.isWhitespace && $0 != ")" }
        return value.isEmpty ? nil : String(value)
    }

    private static func extractExtraString(named name: String, in line: String) -> String? {
        let prefix = "\(name)=String ("
        guard let startRange = line.range(of: prefix) else { return nil }
        let afterPrefix = line[startRange.upperBound...]
        guard let endIndex = afterPrefix.lastIndex(of: ")") else { return nil }
        return String(afterPrefix[..<endIndex])
    }
}
