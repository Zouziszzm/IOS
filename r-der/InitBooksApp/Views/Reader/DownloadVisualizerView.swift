import SwiftUI

/// Real-time terminal progress visualizer for batch chapter downloads.
public struct DownloadVisualizerView: View {
    public let manager: BatchDownloadManager

    public init(manager: BatchDownloadManager) {
        self.manager = manager
    }

    public var body: some View {
        if manager.isActive || manager.statusNote != nil {
            TermCard(title: "download", comment: manager.isActive ? "active" : "done") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(manager.isActive ? manager.currentTitle : (manager.statusNote ?? ""))
                            .font(TerminalTheme.mono(12, weight: .semibold))
                            .foregroundStyle(TerminalTheme.primaryText)
                            .lineLimit(1)
                        Spacer()
                        if manager.isActive {
                            Button("cancel") { manager.cancel() }
                                .font(TerminalTheme.mono(11, weight: .semibold))
                                .foregroundStyle(TerminalTheme.accentOrange)
                                .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 8) {
                        TermBar(progress: manager.progress, width: 18, color: TerminalTheme.accentOrange)
                        Text("\(manager.completedChapters)/\(manager.totalChapters)")
                            .font(TerminalTheme.mono(11))
                            .foregroundStyle(TerminalTheme.dimText)
                        Spacer()
                        Text(manager.formatBytes(manager.savedBytes))
                            .font(TerminalTheme.mono(11, weight: .semibold))
                            .foregroundStyle(Color(hex: "#C4B5FD"))
                    }
                }
            }
        }
    }
}
