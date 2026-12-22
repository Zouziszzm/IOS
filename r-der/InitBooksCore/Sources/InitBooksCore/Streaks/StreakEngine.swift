import Foundation

/// Evaluates daily reading streaks and auto-consumes shields on missed days.
public enum StreakEngine {
    /// Applies missed-day shield protection up to `today`, and counts `today` if `todaySeconds >= thresholdSeconds`.
    public static func evaluate(
        state: StreakState,
        dayLogs: [DayLog],
        thresholdSeconds: TimeInterval,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let today = calendar.startOfDay(for: now)
        let logByDay = Dictionary(dayLogs.map { (calendar.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { first, _ in first })

        // 1. Reconcile any gap between lastCountedDay and yesterday.
        if let last = state.lastCountedDay {
            let lastDay = calendar.startOfDay(for: last)
            let daysBetween = calendar.dateComponents([.day], from: lastDay, to: today).day ?? 0
            if daysBetween > 1 {
                for offset in 1..<daysBetween {
                    guard let missedDay = calendar.date(byAdding: .day, value: offset, to: lastDay) else { continue }
                    let logged = logByDay[missedDay]?.totalSeconds ?? 0
                    if logged >= thresholdSeconds {
                        incrementStreak(state: state, on: missedDay)
                    } else if state.shieldsAvailable > 0 {
                        state.shieldsAvailable -= 1
                        state.shieldsUsed += 1
                        state.lastCountedDay = missedDay
                    } else {
                        state.current = 0
                    }
                }
            }
        }

        // 2. Evaluate today.
        let todaySeconds = logByDay[today]?.totalSeconds ?? 0
        let lastCounted = state.lastCountedDay.map { calendar.startOfDay(for: $0) }
        if todaySeconds >= thresholdSeconds, lastCounted != today {
            if let last = lastCounted,
               let diff = calendar.dateComponents([.day], from: last, to: today).day,
               diff > 1 {
                state.current = 0
            }
            incrementStreak(state: state, on: today)
        }
    }

    private static func incrementStreak(state: StreakState, on day: Date) {
        state.current += 1
        if state.current > state.best {
            state.best = state.current
        }
        if state.current % 2 == 0 {
            state.shieldsEarned += 1
            state.shieldsAvailable += 1
        }
        state.lastCountedDay = day
    }

    /// Computes consecutive days ending today (or yesterday) that a specific book was read.
    public static func perBookStreak(
        bookID: UUID,
        dayLogs: [DayLog],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        let today = calendar.startOfDay(for: now)
        let readDays = Set(dayLogs.compactMap { log -> Date? in
            (log.perBookSeconds[bookID] ?? 0) > 0 ? calendar.startOfDay(for: log.date) : nil
        })

        var cursor = today
        if !readDays.contains(cursor) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
                  readDays.contains(yesterday) else {
                return 0
            }
            cursor = yesterday
        }

        var streak = 0
        while readDays.contains(cursor) {
            streak += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return streak
    }
}
