import XCTest
@testable import InitBooksCore

final class StreakEngineTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)

    private func day(_ offset: Int, from base: Date) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: base))!
    }

    func testStreakAndShieldEarning() {
        let base = calendar.startOfDay(for: Date())
        let state = StreakState()

        // Day 0: 5 mins -> streak 1, 0 shields
        let log0 = DayLog(date: base, totalSeconds: 300, calendar: calendar)
        StreakEngine.evaluate(state: state, dayLogs: [log0], thresholdSeconds: 300, now: base, calendar: calendar)
        XCTAssertEqual(state.current, 1)
        XCTAssertEqual(state.shieldsEarned, 0)

        // Day 1: 5 mins -> streak 2, 1 shield earned
        let d1 = day(1, from: base)
        let log1 = DayLog(date: d1, totalSeconds: 350, calendar: calendar)
        StreakEngine.evaluate(state: state, dayLogs: [log0, log1], thresholdSeconds: 300, now: d1, calendar: calendar)
        XCTAssertEqual(state.current, 2)
        XCTAssertEqual(state.shieldsEarned, 1)
        XCTAssertEqual(state.shieldsAvailable, 1)
    }

    func testShieldAutoProtectsMissedDay() {
        let base = calendar.startOfDay(for: Date())
        let d1 = day(1, from: base)
        let d2 = day(2, from: base)
        let d3 = day(3, from: base)

        let state = StreakState(current: 2, best: 2, shieldsEarned: 1, shieldsAvailable: 1, shieldsUsed: 0, lastCountedDay: d1)
        // Missed d2, read on d3
        let log3 = DayLog(date: d3, totalSeconds: 400, calendar: calendar)
        StreakEngine.evaluate(state: state, dayLogs: [log3], thresholdSeconds: 300, now: d3, calendar: calendar)

        XCTAssertEqual(state.shieldsUsed, 1)
        XCTAssertEqual(state.shieldsAvailable, 0)
        XCTAssertEqual(state.current, 3)
        XCTAssertEqual(state.best, 3)
        _ = d2
    }

    func testStreakResetsWithoutShield() {
        let base = calendar.startOfDay(for: Date())
        let d2 = day(2, from: base)
        let state = StreakState(current: 4, best: 4, shieldsEarned: 0, shieldsAvailable: 0, shieldsUsed: 0, lastCountedDay: base)

        // Missed day 1, no shields, read on day 2
        let log2 = DayLog(date: d2, totalSeconds: 300, calendar: calendar)
        StreakEngine.evaluate(state: state, dayLogs: [log2], thresholdSeconds: 300, now: d2, calendar: calendar)

        XCTAssertEqual(state.current, 1)
        XCTAssertEqual(state.best, 4)
    }

    func testPerBookStreak() {
        let bookID = UUID()
        let base = calendar.startOfDay(for: Date())
        let dMinus1 = day(-1, from: base)
        let dMinus2 = day(-2, from: base)

        let logs = [
            DayLog(date: base, totalSeconds: 120, perBookSeconds: [bookID: 120], calendar: calendar),
            DayLog(date: dMinus1, totalSeconds: 180, perBookSeconds: [bookID: 180], calendar: calendar),
            DayLog(date: dMinus2, totalSeconds: 60, perBookSeconds: [bookID: 60], calendar: calendar)
        ]

        XCTAssertEqual(StreakEngine.perBookStreak(bookID: bookID, dayLogs: logs, now: base, calendar: calendar), 3)
    }
}
