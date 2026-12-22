import Foundation
import InitBooksCore
import SwiftData

/// Tracks active reading time, pauses on 60s idle, and persists ReadingSession + DayLog + StreakState.
@Observable
@MainActor
public final class SessionTracker {
    public private(set) var elapsedSeconds: TimeInterval = 0
    public private(set) var isPaused = false

    private var bookID: UUID?
    private var sessionStart: Date?
    private var lastActivity = Date()
    private var timer: Timer?
    private let idleTimeout: TimeInterval = 60

    public init() {}

    public func start(bookID: UUID) {
        self.bookID = bookID
        self.sessionStart = Date()
        self.lastActivity = Date()
        self.elapsedSeconds = 0
        self.isPaused = false

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    public func recordActivity() {
        lastActivity = Date()
        if isPaused {
            isPaused = false
        }
    }

    public func pause() {
        isPaused = true
    }

    private func tick() {
        guard !isPaused else { return }
        if Date().timeIntervalSince(lastActivity) >= idleTimeout {
            isPaused = true
            return
        }
        elapsedSeconds += 1
    }

    public func stopAndPersist(
        book: Book,
        pagesRead: Int,
        wordsRead: Int,
        context: ModelContext,
        thresholdSeconds: TimeInterval
    ) {
        timer?.invalidate()
        timer = nil

        guard let bookID, let start = sessionStart, elapsedSeconds >= 1 else { return }
        let now = Date()
        let session = ReadingSession(
            bookID: bookID,
            start: start,
            end: now,
            duration: elapsedSeconds,
            pagesRead: pagesRead,
            wordsRead: wordsRead
        )
        context.insert(session)

        let today = Calendar.current.startOfDay(for: now)
        let descriptor = FetchDescriptor<DayLog>(predicate: #Predicate { $0.date == today })
        let log: DayLog
        if let existing = try? context.fetch(descriptor).first {
            log = existing
        } else {
            log = DayLog(date: today)
            context.insert(log)
        }
        log.addReading(bookID: bookID, seconds: elapsedSeconds)

        let allLogs = (try? context.fetch(FetchDescriptor<DayLog>())) ?? [log]
        let streak = (try? context.fetch(FetchDescriptor<StreakState>()).first) ?? {
            let s = StreakState()
            context.insert(s)
            return s
        }()
        StreakEngine.evaluate(state: streak, dayLogs: allLogs, thresholdSeconds: thresholdSeconds, now: now)

        book.lastReadAt = now
        unlockBadgesIfNeeded(streak: streak, context: context)
        try? context.save()
        elapsedSeconds = 0
    }

    private func unlockBadgesIfNeeded(streak: StreakState, context: ModelContext) {
        let existing = (try? context.fetch(FetchDescriptor<Badge>())) ?? []
        var byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for def in BadgeDefinition.defaults where byID[def.id] == nil {
            let badge = Badge(id: def.id, title: def.title, detail: def.detail, symbol: def.symbol)
            context.insert(badge)
            byID[def.id] = badge
        }

        let sessions = (try? context.fetch(FetchDescriptor<ReadingSession>())) ?? []
        let totalHours = sessions.reduce(0) { $0 + $1.duration } / 3600.0
        let finishedBooks = ((try? context.fetch(FetchDescriptor<Book>())) ?? []).filter(\.isFinished).count
        let bookmarkCount = (try? context.fetch(FetchDescriptor<BookBookmark>()).count) ?? 0
        let cal = Calendar.current
        let hasNightOwl = sessions.contains { (0..<5).contains(cal.component(.hour, from: $0.start)) }
        let hasEarlyBird = sessions.contains { (5..<8).contains(cal.component(.hour, from: $0.start)) }
        let hasSpeedrun = sessions.contains {
            $0.duration >= 60 && (Double($0.wordsRead) / ($0.duration / 60.0)) >= 300
        }

        let now = Date()
        func unlock(_ id: String, when condition: Bool) {
            if condition, let badge = byID[id], badge.unlockedAt == nil {
                badge.unlockedAt = now
            }
        }
        unlock("first_session", when: !sessions.isEmpty)
        unlock("streak_7", when: streak.current >= 7 || streak.best >= 7)
        unlock("streak_30", when: streak.current >= 30 || streak.best >= 30)
        unlock("streak_100", when: streak.current >= 100 || streak.best >= 100)
        unlock("hours_10", when: totalHours >= 10)
        unlock("hours_50", when: totalHours >= 50)
        unlock("hours_100", when: totalHours >= 100)
        unlock("hours_500", when: totalHours >= 500)
        unlock("first_book", when: finishedBooks >= 1)
        unlock("books_10", when: finishedBooks >= 10)
        unlock("night_owl", when: hasNightOwl)
        unlock("early_bird", when: hasEarlyBird)
        unlock("speedrunner", when: hasSpeedrun)
        unlock("highlighter", when: bookmarkCount >= 10)
    }
}
