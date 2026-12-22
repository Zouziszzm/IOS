import InitBooksCore
import SwiftUI

/// In-reader chapter list with saved count, ascending/descending sort, and color-coded status.
public struct ReaderChaptersSheet: View {
    public let bookTitle: String
    public let chapters: [ParsedChapter]
    public let storedEntries: [StoredChapterEntry]
    public let currentChapterIndex: Int
    public let maxReadChapterIndex: Int
    public let canSync: Bool
    public let isSyncing: Bool
    public let syncStatus: String?
    public let onSelectChapter: (Int) -> Void
    public let onSync: () -> Void
    public let onClose: () -> Void

    @State private var newestFirst = false
    @State private var notifiedEntryIDs: Set<String> = []

    private let savedPurple = Color(hex: "#C4B5FD")

    public init(
        bookTitle: String,
        chapters: [ParsedChapter],
        storedEntries: [StoredChapterEntry],
        currentChapterIndex: Int,
        maxReadChapterIndex: Int,
        canSync: Bool,
        isSyncing: Bool,
        syncStatus: String?,
        onSelectChapter: @escaping (Int) -> Void,
        onSync: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.bookTitle = bookTitle
        self.chapters = chapters
        self.storedEntries = storedEntries
        self.currentChapterIndex = currentChapterIndex
        self.maxReadChapterIndex = maxReadChapterIndex
        self.canSync = canSync
        self.isSyncing = isSyncing
        self.syncStatus = syncStatus
        self.onSelectChapter = onSelectChapter
        self.onSync = onSync
        self.onClose = onClose
    }

    private var savedCount: Int {
        if !storedEntries.isEmpty {
            return storedEntries.filter { $0.content != nil }.count
        }
        return chapters.count
    }

    private var totalCount: Int {
        storedEntries.isEmpty ? chapters.count : storedEntries.count
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(bookTitle)
                        .font(TerminalTheme.mono(14, weight: .bold))
                        .foregroundStyle(TerminalTheme.primaryText)
                        .lineLimit(1)
                    Text("\(savedCount)/\(totalCount) saved")
                        .font(TerminalTheme.mono(11))
                        .foregroundStyle(savedPurple)
                }
                Spacer()
                Button(newestFirst ? "N→1" : "1→N") {
                    newestFirst.toggle()
                }
                .font(TerminalTheme.mono(11, weight: .semibold))
                .foregroundStyle(TerminalTheme.dimText)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .overlay(CornerBracketsShape(length: 4).stroke(TerminalTheme.border, lineWidth: 1))

                if canSync {
                    Button(isSyncing ? "syncing..." : "sync", action: onSync)
                        .font(TerminalTheme.mono(12, weight: .semibold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                        .disabled(isSyncing)
                }
                Button("close", action: onClose)
                    .font(TerminalTheme.mono(12))
                    .foregroundStyle(TerminalTheme.dimText)
            }

            if let syncStatus {
                Text(syncStatus)
                    .font(TerminalTheme.mono(11))
                    .foregroundStyle(TerminalTheme.accentOrange)
            }

            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                ScrollView {
                    VStack(spacing: 6) {
                        if !storedEntries.isEmpty {
                            let indexed = Array(storedEntries.enumerated())
                            let ordered = newestFirst ? Array(indexed.reversed()) : indexed
                            ForEach(ordered, id: \.element.id) { idx, entry in
                                storedRow(entry, index: idx, now: timeline.date)
                            }
                        } else {
                            let ordered = newestFirst ? Array(chapters.reversed()) : chapters
                            ForEach(ordered, id: \.index) { ch in
                                localRow(ch)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(TerminalTheme.background.ignoresSafeArea())
    }

    private func localRow(_ ch: ParsedChapter) -> some View {
        let isCurrent = ch.index == currentChapterIndex
        return Button {
            onSelectChapter(ch.index)
        } label: {
            HStack {
                Text(ch.title)
                    .font(TerminalTheme.mono(12, weight: isCurrent ? .bold : .regular))
                    .foregroundStyle(savedPurple)
                Spacer()
                Text("saved")
                    .font(TerminalTheme.mono(10))
                    .foregroundStyle(savedPurple)
            }
            .padding(10)
            .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func storedRow(_ entry: StoredChapterEntry, index: Int, now: Date) -> some View {
        let locked = entry.isCurrentlyLocked(now: now)
        let isSaved = !locked && entry.content != nil
        let openIndex = storedEntries.prefix(index).filter { !$0.isCurrentlyLocked(now: now) }.count
        let isRead = !locked && openIndex <= maxReadChapterIndex

        // Color rules: saved (or read+saved) -> purple; read & not saved -> orange; unread -> white; locked -> grey.
        let titleColor: Color = locked
            ? TerminalTheme.dimText
            : (isSaved ? savedPurple : (isRead ? TerminalTheme.accentOrange : TerminalTheme.primaryText))

        let badgeText: String = {
            if locked {
                return entry.unlocksAt.map { TimeFormatter.format(max(0, $0.timeIntervalSince(now))) } ?? "locked"
            }
            if isSaved { return "saved" }
            if isRead { return "read" }
            return "online"
        }()

        return HStack {
            Text(entry.title)
                .font(TerminalTheme.mono(12, weight: !locked && openIndex == currentChapterIndex ? .bold : .regular))
                .foregroundStyle(titleColor)
            Spacer()
            if locked, let unlocksAt = entry.unlocksAt {
                HStack(spacing: 8) {
                    Text(badgeText)
                        .font(TerminalTheme.mono(10))
                        .foregroundStyle(TerminalTheme.dimText)
                    Button(notifiedEntryIDs.contains(entry.id) ? "notified" : "notify") {
                        notifiedEntryIDs.insert(entry.id)
                        Task {
                            await NotificationService.scheduleChapterUnlockNotification(
                                novelTitle: bookTitle,
                                chapterTitle: entry.title,
                                unlocksAt: unlocksAt,
                                chapterID: entry.urlString
                            )
                        }
                    }
                    .font(TerminalTheme.mono(10, weight: .semibold))
                    .foregroundStyle(TerminalTheme.accentOrange)
                    .buttonStyle(.plain)
                }
            } else {
                Text(badgeText)
                    .font(TerminalTheme.mono(10))
                    .foregroundStyle(locked ? TerminalTheme.dimText : titleColor)
            }
        }
        .padding(10)
        .contentShape(Rectangle())
        .onTapGesture {
            if !locked { onSelectChapter(openIndex) }
        }
        .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
    }
}

/// Bookmarks sheet listing line-level highlights with chapter & page info.
public struct ReaderBookmarksSheet: View {
    public let bookmarks: [BookBookmark]
    public let onSelectBookmark: (BookBookmark) -> Void
    public let onDeleteBookmark: (BookBookmark) -> Void
    public let onClose: () -> Void

    public init(
        bookmarks: [BookBookmark],
        onSelectBookmark: @escaping (BookBookmark) -> Void,
        onDeleteBookmark: @escaping (BookBookmark) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.bookmarks = bookmarks
        self.onSelectBookmark = onSelectBookmark
        self.onDeleteBookmark = onDeleteBookmark
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("bookmarks")
                    .font(TerminalTheme.mono(14, weight: .bold))
                    .foregroundStyle(TerminalTheme.primaryText)
                Spacer()
                Button("close", action: onClose)
                    .font(TerminalTheme.mono(12))
                    .foregroundStyle(TerminalTheme.accentOrange)
            }

            if bookmarks.isEmpty {
                Spacer()
                Text("long-press any line while reading to bookmark it")
                    .font(TerminalTheme.mono(11))
                    .foregroundStyle(TerminalTheme.dimText)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(bookmarks) { bm in
                            HStack(alignment: .top, spacing: 8) {
                                Button {
                                    onSelectBookmark(bm)
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("\(bm.chapterTitle) · p.\(bm.lineIndex / 12 + 1) (line \(bm.lineIndex + 1))")
                                            .font(TerminalTheme.mono(11, weight: .semibold))
                                            .foregroundStyle(Color(hex: "#C4B5FD"))
                                        Text(bm.snippet)
                                            .font(TerminalTheme.mono(11))
                                            .foregroundStyle(TerminalTheme.primaryText)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    onDeleteBookmark(bm)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 11))
                                        .foregroundStyle(TerminalTheme.dimText)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .overlay(CornerBracketsShape(length: 5).stroke(Color(hex: "#C4B5FD").opacity(0.6), lineWidth: 1))
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(TerminalTheme.background.ignoresSafeArea())
    }
}
