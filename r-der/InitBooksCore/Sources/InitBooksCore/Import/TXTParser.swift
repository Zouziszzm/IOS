import Foundation

/// Parses plain-text (.txt) novels into chapters or readable chunks.
public enum TXTParser {
    private static let wordsPerChunk = 2500

    public static func parse(url: URL) throws -> ParsedBook {
        guard let data = try? Data(contentsOf: url) else {
            throw BookParserError.unreadableFile
        }
        let text = decodeText(from: data)
        let title = url.deletingPathExtension().lastPathComponent
        return try parse(text: text, title: title)
    }

    public static func parse(text: String, title: String, author: String = "Unknown") throws -> ParsedBook {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalized.isEmpty else {
            throw BookParserError.emptyContent
        }

        let chapters = splitIntoChapters(normalized)
        return ParsedBook(title: title, author: author, format: .txt, chapters: chapters)
    }

    private static func decodeText(from data: Data) -> String {
        let encodings: [String.Encoding] = [.utf8, .utf16, .utf16LittleEndian, .utf16BigEndian, .isoLatin1]
        for encoding in encodings {
            if let str = String(data: data, encoding: encoding) {
                return str
            }
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func splitIntoChapters(_ text: String) -> [ParsedChapter] {
        let paragraphs = text.components(separatedBy: "\n\n")
        var chapters: [ParsedChapter] = []
        var buffer: [String] = []
        var wordCount = 0

        for paragraph in paragraphs {
            let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            buffer.append(trimmed)
            wordCount += trimmed.split { $0.isWhitespace }.count

            if wordCount >= wordsPerChunk {
                let idx = chapters.count
                chapters.append(ParsedChapter(
                    index: idx,
                    title: "Part \(idx + 1)",
                    content: buffer.joined(separator: "\n\n")
                ))
                buffer.removeAll()
                wordCount = 0
            }
        }

        if !buffer.isEmpty {
            let idx = chapters.count
            chapters.append(ParsedChapter(
                index: idx,
                title: idx == 0 ? "Full Text" : "Part \(idx + 1)",
                content: buffer.joined(separator: "\n\n")
            ))
        }
        return chapters
    }
}
