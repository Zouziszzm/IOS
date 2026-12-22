import Foundation

/// Adaptive duration formatting for terminal-style display.
public enum TimeFormatter {
    public enum DisplayMode: Sendable {
        case adaptive
        case exact
    }

    /// Formats seconds adaptively:
    /// - under 1 min: `42s`
    /// - under 1 hour: `37m`
    /// - 1 to 100 hours: `5h 20m`
    /// - over 100 hours: `312h`
    public static func format(_ seconds: TimeInterval, mode: DisplayMode = .adaptive) -> String {
        let totalSeconds = max(0, Int(seconds.rounded(.down)))
        switch mode {
        case .exact:
            let hrs = totalSeconds / 3600
            let mins = (totalSeconds % 3600) / 60
            let secs = totalSeconds % 60
            if hrs > 0 {
                return String(format: "%d:%02d:%02d", hrs, mins, secs)
            }
            return String(format: "%02d:%02d", mins, secs)

        case .adaptive:
            if totalSeconds < 60 {
                return "\(totalSeconds)s"
            }
            let totalMinutes = totalSeconds / 60
            if totalMinutes < 60 {
                return "\(totalMinutes)m"
            }
            let hours = totalMinutes / 60
            let remainingMinutes = totalMinutes % 60
            if hours >= 100 {
                return "\(hours)h"
            }
            if remainingMinutes == 0 {
                return "\(hours)h"
            }
            return "\(hours)h \(remainingMinutes)m"
        }
    }

    /// Returns a reader level title based on total reading hours.
    public static func levelTitle(totalSeconds: TimeInterval) -> (level: Int, title: String) {
        let hours = totalSeconds / 3600.0
        switch hours {
        case ..<5: return (1, "guest@tty0")
        case ..<20: return (2, "page_turner")
        case ..<50: return (3, "night_reader")
        case ..<100: return (4, "chronicler")
        case ..<250: return (5, "archivist")
        default: return (6, "root@library")
        }
    }
}
