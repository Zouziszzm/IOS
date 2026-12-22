import Foundation
import InitBooksCore
import SwiftData

/// Checks saved manhwas, mangas, and novels for newly released or newly unlocked chapters and triggers notifications.
@MainActor
public enum ChapterUpdateMonitor {
    private static let lastCheckKey = "chapterUpdateMonitor.lastCheck"
    private static let updatedIDsKey = "chapterUpdateMonitor.updatedBookIDs"
    private static let minimumInterval: TimeInterval = 900 // 15 minutes
    private static var isChecking = false

    public static func booksWithUpdates() -> Set<UUID> {
        let raw = UserDefaults.standard.stringArray(forKey: updatedIDsKey) ?? []
        return Set(raw.compactMap { UUID(uuidString: $0) })
    }

    public static func markBookUpdated(_ id: UUID) {
        var set = booksWithUpdates()
        set.insert(id)
        UserDefaults.standard.set(set.map(\.uuidString), forKey: updatedIDsKey)
    }

    public static func clearUpdatedFlag(for id: UUID) {
        var set = booksWithUpdates()
        if set.remove(id) != nil {
            UserDefaults.standard.set(set.map(\.uuidString), forKey: updatedIDsKey)
        }
    }

    public struct CheckSummary: Sendable {
        public let checkedBooks: Int
        public let newChapters: Int
        public let unlockedChapters: Int
    }

    /// Runs an update check if `chapterNotificationsEnabled` is on and `minimumInterval` has elapsed.
    public static func checkIfDue(context: ModelContext, enabled: Bool) async {
        guard enabled else { return }
        let lastCheck = UserDefaults.standard.double(forKey: lastCheckKey)
        if lastCheck > 0, Date().timeIntervalSince1970 - lastCheck < minimumInterval {
            return
        }
        _ = await checkAllSavedBooks(context: context, sendNotifications: true)
    }

    /// Checks every saved book in `container` for new or unlocked chapters (safe to call from background tasks).
    @discardableResult
    public static func checkAllSavedBooks(
        container: ModelContainer,
        sendNotifications: Bool = true
    ) async -> CheckSummary {
        await checkAllSavedBooks(context: container.mainContext, sendNotifications: sendNotifications)
    }

    /// Checks every saved book with a remote `sourceURLString` for new or unlocked chapters.
    @discardableResult
    public static func checkAllSavedBooks(
        context: ModelContext,
        sendNotifications: Bool = true
    ) async -> CheckSummary {
        guard !isChecking else { return CheckSummary(checkedBooks: 0, newChapters: 0, unlockedChapters: 0) }
        isChecking = true
        defer {
            isChecking = false
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
        }

        let allBooks = (try? context.fetch(FetchDescriptor<Book>())) ?? []
        let tracked = allBooks.filter { book in
            guard let src = book.sourceURLString, !src.isEmpty else { return false }
            return URL(string: src) != nil
        }

        var checked = 0
        var totalNew = 0
        var totalUnlocked = 0

        for book in tracked {
            let result = await checkBook(book, sendNotifications: sendNotifications)
            checked += 1
            totalNew += result.newChapters
            totalUnlocked += result.unlockedChapters
        }

        return CheckSummary(checkedBooks: checked, newChapters: totalNew, unlockedChapters: totalUnlocked)
    }

    /// Checks a single saved book for new or unlocked chapters, preserving existing cached content.
    @discardableResult
    public static func checkBook(
        _ book: Book,
        sendNotifications: Bool = true
    ) async -> (newChapters: Int, unlockedChapters: Int) {
        guard let src = book.sourceURLString, let url = URL(string: src) else {
            return (0, 0)
        }

        let previous = LibraryService.loadChapterEntries(for: book.id) ?? []
        let fetched: [StoredChapterEntry]
        do {
            fetched = try await ManhwaSourceRouter.fetchChapters(seriesURL: url)
        } catch {
            return (0, 0)
        }
        guard !fetched.isEmpty else { return (0, 0) }

        let prevByURL = Dictionary(previous.map { ($0.urlString, $0) }, uniquingKeysWith: { first, _ in first })
        let now = Date()

        var merged: [StoredChapterEntry] = []
        var newCount = 0
        var unlockedCount = 0
        var latestNewTitle: String?

        for entry in fetched {
            if let old = prevByURL[entry.urlString] {
                let wasLocked = old.isLocked
                let isNowLocked = entry.isCurrentlyLocked(now: now)
                if wasLocked && !isNowLocked {
                    unlockedCount += 1
                }
                let updated = StoredChapterEntry(
                    title: entry.title,
                    urlString: entry.urlString,
                    content: old.content ?? entry.content,
                    isLocked: isNowLocked,
                    unlocksAt: entry.unlocksAt
                )
                merged.append(updated)
            } else {
                if !previous.isEmpty {
                    newCount += 1
                    latestNewTitle = entry.title
                }
                merged.append(entry)
            }
        }

        LibraryService.saveChapterEntries(merged, for: book.id)

        if sendNotifications {
            if newCount > 0 || unlockedCount > 0 {
                markBookUpdated(book.id)
                await NotificationService.notifyChapterUpdate(
                    bookTitle: book.title,
                    bookID: book.id,
                    newCount: newCount,
                    unlockedCount: unlockedCount,
                    latestTitle: latestNewTitle
                )
            }
            await NotificationService.scheduleUnlockNotifications(for: book.title, entries: merged)
        } else if newCount > 0 || unlockedCount > 0 {
            markBookUpdated(book.id)
        }

        return (newCount, unlockedCount)
    }
}
