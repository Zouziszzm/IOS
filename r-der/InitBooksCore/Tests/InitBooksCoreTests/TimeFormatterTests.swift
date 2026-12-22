import XCTest
@testable import InitBooksCore

final class TimeFormatterTests: XCTestCase {
    func testAdaptiveFormatting() {
        XCTAssertEqual(TimeFormatter.format(0), "0s")
        XCTAssertEqual(TimeFormatter.format(42), "42s")
        XCTAssertEqual(TimeFormatter.format(59), "59s")
        XCTAssertEqual(TimeFormatter.format(60), "1m")
        XCTAssertEqual(TimeFormatter.format(37 * 60), "37m")
        XCTAssertEqual(TimeFormatter.format(5 * 3600 + 20 * 60), "5h 20m")
        XCTAssertEqual(TimeFormatter.format(3 * 3600), "3h")
        XCTAssertEqual(TimeFormatter.format(312 * 3600 + 45 * 60), "312h")
    }

    func testExactFormatting() {
        XCTAssertEqual(TimeFormatter.format(42, mode: .exact), "00:42")
        XCTAssertEqual(TimeFormatter.format(3665, mode: .exact), "1:01:05")
    }

    func testLevelTitles() {
        XCTAssertEqual(TimeFormatter.levelTitle(totalSeconds: 0).level, 1)
        XCTAssertEqual(TimeFormatter.levelTitle(totalSeconds: 10 * 3600).level, 2)
        XCTAssertEqual(TimeFormatter.levelTitle(totalSeconds: 120 * 3600).title, "archivist")
    }
}
