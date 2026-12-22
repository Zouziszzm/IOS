import Foundation

/// A single parsed chapter or section of a novel.
public struct ParsedChapter: Sendable, Equatable {
    public let index: Int
    public let title: String
    public let content: String
    public let wordCount: Int

    public init(index: Int, title: String, content: String) {
        self.index = index
        self.title = title
        self.content = content
        self.wordCount = content.split { $0.isWhitespace || $0.isNewline }.count
    }
}

/// Result of parsing an EPUB or TXT file.
public struct ParsedBook: Sendable, Equatable {
    public let title: String
    public let author: String
    public let format: BookFormat
    public let chapters: [ParsedChapter]

    public var totalWords: Int {
        chapters.reduce(0) { $0 + $1.wordCount }
    }
}

public enum BookParserError: Error, LocalizedError, Equatable {
    case unreadableFile
    case invalidArchive
    case missingContainer
    case missingOPF
    case emptyContent

    public var errorDescription: String? {
        switch self {
        case .unreadableFile: return "Unable to read the selected file."
        case .invalidArchive: return "The EPUB file is not a valid ZIP archive."
        case .missingContainer: return "Missing META-INF/container.xml in EPUB."
        case .missingOPF: return "Missing OPF package document in EPUB."
        case .emptyContent: return "No readable text found in book."
        }
    }
}
