import XCTest
@testable import InitBooksCore

final class StatsCalculatorTests: XCTestCase {
    func testCategorySharesAndWPM() {
        let b1 = Book(title: "Pride", fileName: "pride.epub", format: .epub, categoryName: "romance", progress: 0.5)
        let b2 = Book(title: "Dune", fileName: "dune.epub", format: .epub, categoryName: "sci-fi", progress: 0.25)

        let now = Date()
        let s1 = ReadingSession(bookID: b1.id, start: now.addingTimeInterval(-600), end: now, duration: 600, pagesRead: 10, wordsRead: 2500)
        let s2 = ReadingSession(bookID: b2.id, start: now.addingTimeInterval(-300), end: now, duration: 300, pagesRead: 5, wordsRead: 1100)

        let wpm = StatsCalculator.wordsPerMinute(sessions: [s1, s2])
        XCTAssertEqual(wpm, 240.0, accuracy: 0.1)

        let shares = StatsCalculator.categoryShares(books: [b1, b2], sessions: [s1, s2])
        XCTAssertEqual(shares.count, 2)
        XCTAssertEqual(shares.first?.name, "romance")
        XCTAssertEqual(shares.first?.fraction ?? 0, 2.0 / 3.0, accuracy: 0.01)

        let eta = StatsCalculator.estimateFinishDate(book: b1, bookSessions: [s1], now: now)
        XCTAssertNotNil(eta)
    }
}
