import Foundation
import SwiftData

/// Supported novel file formats.
public enum BookFormat: String, Codable, Sendable, CaseIterable {
    case epub
    case txt
}

/// Content type: visual manhwa or text novel.
public enum MediaType: String, Codable, Sendable, CaseIterable {
    case manhwa
    case novel
}

/// Persisted reading position within a book.
public struct BookPosition: Codable, Equatable, Sendable {
    public var chapterIndex: Int
    public var characterOffset: Int

    public init(chapterIndex: Int = 0, characterOffset: Int = 0) {
        self.chapterIndex = chapterIndex
        self.characterOffset = characterOffset
    }
}

/// Curated terminal accent colors assigned to books.
public enum BookAccentPalette {
    public static let hexColors: [String] = [
        "#E3B341", // Yellow
        "#39C5CF", // Cyan
        "#58A6FF", // Blue
        "#BC8CFF", // Purple
        "#FF7B72", // Red
        "#3FB950"  // Green
    ]

    public static func colorHex(forIndex index: Int) -> String {
        hexColors[abs(index) % hexColors.count]
    }
}

@Model
public final class Book {
    @Attribute(.unique) public var id: UUID
    public var title: String
    public var author: String
    public var fileName: String
    public var formatRaw: String
    public var colorHex: String
    public var categoryName: String
    public var isPinned: Bool
    public var progress: Double
    public var lastChapterIndex: Int
    public var lastCharacterOffset: Int
    public var totalWords: Int
    public var isFinished: Bool
    public var dateAdded: Date
    public var lastReadAt: Date?
    public var coverURLString: String?
    public var summary: String?
    public var sourceURLString: String?
    public var mediaTypeRaw: String?
    public var isAdult: Bool = false

    public var mediaType: MediaType {
        get { mediaTypeRaw.flatMap(MediaType.init(rawValue:)) ?? .novel }
        set { mediaTypeRaw = newValue.rawValue }
    }

    public var format: BookFormat {
        get { BookFormat(rawValue: formatRaw) ?? .txt }
        set { formatRaw = newValue.rawValue }
    }

    public var lastPosition: BookPosition {
        get { BookPosition(chapterIndex: lastChapterIndex, characterOffset: lastCharacterOffset) }
        set {
            lastChapterIndex = newValue.chapterIndex
            lastCharacterOffset = newValue.characterOffset
        }
    }

    public init(
        id: UUID = UUID(),
        title: String,
        author: String = "Unknown",
        fileName: String,
        format: BookFormat,
        colorHex: String = BookAccentPalette.hexColors[0],
        categoryName: String = "reading",
        isPinned: Bool = false,
        progress: Double = 0,
        lastPosition: BookPosition = BookPosition(),
        totalWords: Int = 0,
        isFinished: Bool = false,
        dateAdded: Date = Date(),
        lastReadAt: Date? = nil,
        coverURLString: String? = nil,
        summary: String? = nil,
        sourceURLString: String? = nil,
        mediaType: MediaType = .novel,
        isAdult: Bool = false
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.fileName = fileName
        self.formatRaw = format.rawValue
        self.colorHex = colorHex
        self.categoryName = categoryName
        self.isPinned = isPinned
        self.progress = progress
        self.lastChapterIndex = lastPosition.chapterIndex
        self.lastCharacterOffset = lastPosition.characterOffset
        self.totalWords = totalWords
        self.isFinished = isFinished
        self.dateAdded = dateAdded
        self.lastReadAt = lastReadAt
        self.coverURLString = coverURLString
        self.summary = summary
        self.sourceURLString = sourceURLString
        self.mediaTypeRaw = mediaType.rawValue
        self.isAdult = isAdult
    }
}
