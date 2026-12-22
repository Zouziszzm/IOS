import SwiftUI

/// ASCII-style `[████░░░░]` progress bar.
public struct TermBar: View {
    public let progress: Double
    public let width: Int
    public let color: Color

    public init(progress: Double, width: Int = 12, color: Color = TerminalTheme.accentCyan) {
        self.progress = min(1, max(0, progress))
        self.width = max(4, width)
        self.color = color
    }

    public var body: some View {
        let filledCount = Int((progress * Double(width)).rounded())
        let emptyCount = max(0, width - filledCount)
        HStack(spacing: 0) {
            Text("[")
                .foregroundStyle(TerminalTheme.dimText)
            Text(String(repeating: "█", count: filledCount))
                .foregroundStyle(color)
            Text(String(repeating: "░", count: emptyCount))
                .foregroundStyle(TerminalTheme.border)
            Text("]")
                .foregroundStyle(TerminalTheme.dimText)
        }
        .font(TerminalTheme.mono(12))
    }
}

/// Hatched `▒░` bar for future or empty calendar states.
public struct TermHatchedBar: View {
    public let count: Int

    public init(count: Int = 6) {
        self.count = count
    }

    public var body: some View {
        Text(String(repeating: "▒░", count: max(1, count / 2)))
            .font(TerminalTheme.mono(10))
            .foregroundStyle(TerminalTheme.border)
            .lineLimit(1)
    }
}
