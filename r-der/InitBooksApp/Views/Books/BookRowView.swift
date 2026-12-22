import InitBooksCore
import SwiftUI

public struct BookRowView: View {
    public let book: Book
    public let readToday: Bool
    public let isSelected: Bool
    public let hasUpdate: Bool
    public let bookStreak: Int
    public let totalBookSeconds: TimeInterval
    public let timeMode: TimeFormatter.DisplayMode
    public let onToggleSelect: () -> Void
    public let onOpen: () -> Void
    public let onToggleTimeMode: () -> Void

    public init(
        book: Book,
        readToday: Bool,
        isSelected: Bool = false,
        hasUpdate: Bool = false,
        bookStreak: Int,
        totalBookSeconds: TimeInterval,
        timeMode: TimeFormatter.DisplayMode,
        onToggleSelect: @escaping () -> Void = {},
        onOpen: @escaping () -> Void = {},
        onToggleTimeMode: @escaping () -> Void
    ) {
        self.book = book
        self.readToday = readToday
        self.isSelected = isSelected
        self.hasUpdate = hasUpdate
        self.bookStreak = bookStreak
        self.totalBookSeconds = totalBookSeconds
        self.timeMode = timeMode
        self.onToggleSelect = onToggleSelect
        self.onOpen = onOpen
        self.onToggleTimeMode = onToggleTimeMode
    }

    public var body: some View {
        HStack(spacing: 10) {
            Button(action: onToggleSelect) {
                TermCheckbox(
                    isChecked: isSelected || readToday,
                    accentColor: isSelected ? TerminalTheme.accentOrange : (readToday ? TerminalTheme.dimText : TerminalTheme.accentOrange)
                )
            }
            .buttonStyle(.plain)

            Button(action: onOpen) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.title)
                            .font(TerminalTheme.mono(14, weight: .medium))
                            .foregroundStyle(TerminalTheme.primaryText)
                            .lineLimit(1)
                        Text("\(book.author) · \(Int(book.progress * 100))%")
                            .font(TerminalTheme.mono(11))
                            .foregroundStyle(TerminalTheme.dimText)
                            .lineLimit(1)
                    }

                    Spacer()

                    if hasUpdate {
                        Text("new")
                            .font(TerminalTheme.mono(9, weight: .bold))
                            .foregroundStyle(TerminalTheme.background)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(TerminalTheme.accentOrange)
                    }

                    if bookStreak > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "flame")
                                .font(.system(size: 12, weight: .medium))
                            Text("\(bookStreak)")
                                .font(TerminalTheme.mono(12))
                        }
                        .foregroundStyle(TerminalTheme.accentOrange)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onToggleTimeMode) {
                Text(TimeFormatter.format(totalBookSeconds, mode: timeMode))
                    .font(TerminalTheme.mono(12))
                    .foregroundStyle(TerminalTheme.dimText)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(isSelected ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: isSelected ? 1.5 : 1)
        )
    }
}
