import XCTest
@testable import InitBooksCore

final class ParserTests: XCTestCase {
    func testTXTParserSplitsAndCountsWords() throws {
        let sample = """
        It was a dark and rainy night.

        He waited by the station, hoping she would turn back.
        """
        let book = try TXTParser.parse(text: sample, title: "Rainy Station", author: "A. Author")
        XCTAssertEqual(book.title, "Rainy Station")
        XCTAssertEqual(book.format, .txt)
        XCTAssertEqual(book.chapters.count, 1)
        XCTAssertEqual(book.totalWords, 17)
    }

    func testEPUBXHTMLExtraction() {
        let xhtml = """
        <html><head><title>Chapter One</title></head>
        <body><h1>Chapter One</h1><p>Hello &amp; welcome.</p><p>Second paragraph&mdash;here.</p></body></html>
        """
        let result = EPUBParser.extractText(fromXHTML: xhtml)
        XCTAssertEqual(result.title, "Chapter One")
        XCTAssertTrue(result.body.contains("Hello & welcome."))
        XCTAssertTrue(result.body.contains("Second paragraph—here."))
    }
}
