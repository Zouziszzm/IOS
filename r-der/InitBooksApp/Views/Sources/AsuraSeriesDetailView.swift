import InitBooksCore
import SwiftUI

/// Chapter list sheet for an AsuraScans novel with live unlock countdowns and notifications.
public struct AsuraSeriesDetailView: View {
    public let series: AsuraSeries
    @Binding public var scheduledNotifyIDs: Set<String>
    public let onImportAllOpen: () -> Void
    public let onImportChapter: (AsuraChapter) -> Void

    public init(
        series: AsuraSeries,
        scheduledNotifyIDs: Binding<Set<String>>,
        onImportAllOpen: @escaping () -> Void,
        onImportChapter: @escaping (AsuraChapter) -> Void
    ) {
        self.series = series
        self._scheduledNotifyIDs = scheduledNotifyIDs
        self.onImportAllOpen = onImportAllOpen
        self.onImportChapter = onImportChapter
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(series.title)
                    .font(TerminalTheme.mono(15, weight: .bold))
                    .foregroundStyle(TerminalTheme.primaryText)
                    .lineLimit(1)
                Spacer()
                Button("+ import all open", action: onImportAllOpen)
                    .font(TerminalTheme.mono(11, weight: .bold))
                    .foregroundStyle(TerminalTheme.accentOrange)
            }

            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(series.chapters) { chapter in
                            chapterRow(chapter, now: timeline.date)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(TerminalTheme.background.ignoresSafeArea())
    }

    private func chapterRow(_ chapter: AsuraChapter, now: Date) -> some View {
        let locked = chapter.isCurrentlyLocked(now: now)
        return HStack {
            Text(chapter.title)
                .font(TerminalTheme.mono(12))
                .foregroundStyle(locked ? TerminalTheme.dimText : TerminalTheme.primaryText)
            Spacer()
            if locked, let unlocksAt = chapter.unlocksAt {
                let remaining = max(0, unlocksAt.timeIntervalSince(now))
                HStack(spacing: 8) {
                    Text(TimeFormatter.format(remaining))
                        .font(TerminalTheme.mono(10))
                        .foregroundStyle(TerminalTheme.dimText)
                    Button(scheduledNotifyIDs.contains(chapter.id) ? "notified" : "notify") {
                        scheduledNotifyIDs.insert(chapter.id)
                        Task {
                            await NotificationService.scheduleChapterUnlockNotification(
                                novelTitle: series.title,
                                chapterTitle: chapter.title,
                                unlocksAt: unlocksAt,
                                chapterID: chapter.id
                            )
                        }
                    }
                    .font(TerminalTheme.mono(10, weight: .semibold))
                    .foregroundStyle(TerminalTheme.accentOrange)
                    .buttonStyle(.plain)
                }
            } else if locked {
                Text("locked")
                    .font(TerminalTheme.mono(10))
                    .foregroundStyle(TerminalTheme.dimText)
            } else {
                Button("+ add") {
                    onImportChapter(chapter)
                }
                .font(TerminalTheme.mono(11, weight: .semibold))
                .foregroundStyle(TerminalTheme.accentOrange)
            }
        }
        .padding(8)
        .overlay(CornerBracketsShape(length: 6).stroke(TerminalTheme.border, lineWidth: 1))
    }
}
