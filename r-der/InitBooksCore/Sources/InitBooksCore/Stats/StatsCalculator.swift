import Foundation

public struct BookStatSummary: Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let colorHex: String
    public let totalSeconds: TimeInterval
    public let sessionCount: Int
    public let averageSessionSeconds: TimeInterval
    public let estimatedFinishDate: Date?
}

public struct CategoryShare: Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let seconds: TimeInterval
    public let fraction: Double
}

public enum StatsCalculator {
    /// Total reading time across all sessions.
    public static func totalSeconds(sessions: [ReadingSession]) -> TimeInterval {
        sessions.reduce(0) { $0 + $1.duration }
    }

    /// Total pages read across all sessions.
    public static func totalPages(sessions: [ReadingSession]) -> Int {
        sessions.reduce(0) { $0 + $1.pagesRead }
    }

    /// Average words per minute across sessions with recorded words.
    public static func wordsPerMinute(sessions: [ReadingSession]) -> Double {
        let totalWords = sessions.reduce(0) { $0 + $1.wordsRead }
        let totalMinutes = sessions.reduce(0.0) { $0 + ($1.duration / 60.0) }
        guard totalMinutes > 0 else { return 0 }
        return Double(totalWords) / totalMinutes
    }

    /// Per-book stats including estimated finish date based on reading pace.
    public static func bookSummaries(
        books: [Book],
        sessions: [ReadingSession],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [BookStatSummary] {
        let grouped = Dictionary(grouping: sessions, by: \.bookID)
        return books.map { book in
            let bookSessions = grouped[book.id] ?? []
            let total = bookSessions.reduce(0) { $0 + $1.duration }
            let count = bookSessions.count
            let avg = count > 0 ? total / Double(count) : 0
            let eta = estimateFinishDate(book: book, bookSessions: bookSessions, now: now, calendar: calendar)
            return BookStatSummary(
                id: book.id,
                title: book.title,
                colorHex: book.colorHex,
                totalSeconds: total,
                sessionCount: count,
                averageSessionSeconds: avg,
                estimatedFinishDate: eta
            )
        }
        .sorted { $0.totalSeconds > $1.totalSeconds }
    }

    public static func estimateFinishDate(
        book: Book,
        bookSessions: [ReadingSession],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date? {
        guard !book.isFinished, book.progress > 0.01, book.progress < 1.0 else { return nil }
        let totalSeconds = bookSessions.reduce(0) { $0 + $1.duration }
        guard totalSeconds > 60 else { return nil }
        let remainingFraction = 1.0 - book.progress
        let estimatedRemainingSeconds = totalSeconds * (remainingFraction / book.progress)
        let activeDays = max(1, Set(bookSessions.map { calendar.startOfDay(for: $0.start) }).count)
        let avgSecondsPerDay = totalSeconds / Double(activeDays)
        guard avgSecondsPerDay > 0 else { return nil }
        let daysNeeded = Int(ceil(estimatedRemainingSeconds / avgSecondsPerDay))
        return calendar.date(byAdding: .day, value: daysNeeded, to: now)
    }

    /// Per-category share of reading time.
    public static func categoryShares(books: [Book], sessions: [ReadingSession]) -> [CategoryShare] {
        let bookByID = Dictionary(books.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var byCategory: [String: TimeInterval] = [:]
        var grandTotal: TimeInterval = 0

        for session in sessions {
            let category = bookByID[session.bookID]?.categoryName ?? "uncategorized"
            byCategory[category, default: 0] += session.duration
            grandTotal += session.duration
        }
        guard grandTotal > 0 else { return [] }
        return byCategory
            .map { CategoryShare(name: $0.key, seconds: $0.value, fraction: $0.value / grandTotal) }
            .sorted { $0.seconds > $1.seconds }
    }

    /// Time-of-day distribution in 4 buckets: Night (0-6), Morning (6-12), Afternoon (12-18), Evening (18-24).
    public static func timeOfDayBuckets(sessions: [ReadingSession], calendar: Calendar = .current) -> [(label: String, seconds: TimeInterval)] {
        var buckets: [TimeInterval] = [0, 0, 0, 0]
        for session in sessions {
            let hour = calendar.component(.hour, from: session.start)
            buckets[min(3, hour / 6)] += session.duration
        }
        return [
            ("00-06", buckets[0]),
            ("06-12", buckets[1]),
            ("12-18", buckets[2]),
            ("18-24", buckets[3])
        ]
    }
}
