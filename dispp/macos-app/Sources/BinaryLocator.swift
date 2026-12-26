import Foundation

enum BinaryLocator {
    static let envPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    private static let adbCandidates = [
        "/opt/homebrew/bin/adb",
        "/usr/local/bin/adb",
    ]

    private static let scrcpyCandidates = [
        "/opt/homebrew/bin/scrcpy",
        "/usr/local/bin/scrcpy",
    ]

    static func adb() -> String? {
        return firstExecutable(in: adbCandidates)
    }

    static func scrcpy() -> String? {
        return firstExecutable(in: scrcpyCandidates)
    }

    private static func firstExecutable(in candidates: [String]) -> String? {
        let fm = FileManager.default
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }
}
