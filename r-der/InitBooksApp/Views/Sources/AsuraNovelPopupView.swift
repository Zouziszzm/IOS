import InitBooksCore
import SwiftUI

/// Popup detail sheet for a novel from the grid/list showing cover, description, select toggle, and chapters.
public struct AsuraNovelPopupView: View {
    public let novel: AsuraNovelSummary
    public let isSelected: Bool
    public let onToggleSelect: () -> Void
    public let onOpenChapters: () -> Void
    public let onClose: () -> Void

    public init(
        novel: AsuraNovelSummary,
        isSelected: Bool,
        onToggleSelect: @escaping () -> Void,
        onOpenChapters: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.novel = novel
        self.isSelected = isSelected
        self.onToggleSelect = onToggleSelect
        self.onOpenChapters = onOpenChapters
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(novel.status.isEmpty ? "novel" : novel.status)
                    .font(TerminalTheme.mono(11))
                    .foregroundStyle(TerminalTheme.dimText)
                Spacer()
                Button("close", action: onClose)
                    .font(TerminalTheme.mono(12, weight: .semibold))
                    .foregroundStyle(TerminalTheme.accentOrange)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AsyncImage(url: novel.coverURL) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit()
                        default:
                            Rectangle().fill(TerminalTheme.border.opacity(0.35))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                    Text(novel.title)
                        .font(TerminalTheme.mono(16, weight: .bold))
                        .foregroundStyle(TerminalTheme.primaryText)

                    if !novel.genres.isEmpty {
                        Text(novel.genres.prefix(5).joined(separator: " · "))
                            .font(TerminalTheme.mono(11))
                            .foregroundStyle(TerminalTheme.accentOrange)
                    }

                    Text(novel.description.isEmpty ? "No description available." : novel.description)
                        .font(TerminalTheme.mono(12))
                        .foregroundStyle(TerminalTheme.dimText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 12) {
                Button(action: onToggleSelect) {
                    Text(isSelected ? "selected" : "select")
                        .font(TerminalTheme.mono(13, weight: .semibold))
                        .foregroundStyle(isSelected ? TerminalTheme.background : TerminalTheme.accentOrange)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(isSelected ? TerminalTheme.accentOrange : Color.clear)
                        .overlay(CornerBracketsShape(length: 6).stroke(TerminalTheme.accentOrange, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button(action: onOpenChapters) {
                    Text("chapters")
                        .font(TerminalTheme.mono(13, weight: .semibold))
                        .foregroundStyle(TerminalTheme.primaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .overlay(CornerBracketsShape(length: 6).stroke(TerminalTheme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(TerminalTheme.background.ignoresSafeArea())
    }
}
