import Foundation

struct TabletApp: Equatable {
    let name: String
    let package: String
}

enum AppLauncherError: LocalizedError {
    case scrcpyNotFound
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .scrcpyNotFound:
            return "scrcpy binary not found."
        case .commandFailed(let message):
            return message.isEmpty ? "scrcpy --list-apps failed." : message
        }
    }
}

enum AppLauncher {
    private static let queue = DispatchQueue(label: "com.dispp.app-launcher", qos: .utility)

    static func parseListAppsOutput(_ output: String) -> [TabletApp] {
        var apps: [TabletApp] = []

        for rawLine in output.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("* ") || trimmed.hasPrefix("- ") else {
                continue
            }

            let content = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            guard !content.isEmpty else { continue }

            guard let lastSpace = content.lastIndex(where: { $0.isWhitespace }) else {
                continue
            }

            let package = String(content[content.index(after: lastSpace)...])
                .trimmingCharacters(in: .whitespaces)
            let name = String(content[..<lastSpace])
                .trimmingCharacters(in: .whitespaces)

            guard !name.isEmpty, !package.isEmpty, package.contains(".") else {
                continue
            }

            apps.append(TabletApp(name: name, package: package))
        }

        return apps.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    static func fetchApps(completion: @escaping (Result<[TabletApp], Error>) -> Void) {
        queue.async {
            do {
                guard let scrcpyPath = BinaryLocator.scrcpy() else {
                    throw AppLauncherError.scrcpyNotFound
                }

                let process = Process()
                process.executableURL = URL(fileURLWithPath: scrcpyPath)
                process.arguments = ["--list-apps"]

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

                guard process.terminationStatus == 0 else {
                    let err = String(data: stderrData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Failed to list apps"
                    throw AppLauncherError.commandFailed(err)
                }

                let output = String(data: stdoutData, encoding: .utf8) ?? ""
                let apps = parseListAppsOutput(output)

                DispatchQueue.main.async {
                    completion(.success(apps))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }
}
