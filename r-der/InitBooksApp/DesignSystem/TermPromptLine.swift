import SwiftUI

/// `user@init.Books $ daily _` prompt line with blinking cursor and optional trailing action.
public struct TermPromptLine: View {
    public let command: String
    public let onShare: (() -> Void)?

    @State private var cursorVisible = true

    public init(command: String = "daily", onShare: (() -> Void)? = nil) {
        self.command = command
        self.onShare = onShare
    }

    public var body: some View {
        HStack(spacing: 4) {
            Text("user@init.Books")
                .foregroundStyle(TerminalTheme.accentGreen)
            Text("$")
                .foregroundStyle(TerminalTheme.dimText)
            Text(command)
                .foregroundStyle(TerminalTheme.primaryText)
            Text("_")
                .foregroundStyle(TerminalTheme.accentAmber)
                .opacity(cursorVisible ? 1 : 0)
            Spacer()
            if let onShare {
                Button(action: onShare) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14))
                        .foregroundStyle(TerminalTheme.dimText)
                }
                .accessibilityLabel("Share daily progress")
            }
        }
        .font(TerminalTheme.mono(13, weight: .medium))
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(550))
                cursorVisible.toggle()
            }
        }
    }
}
