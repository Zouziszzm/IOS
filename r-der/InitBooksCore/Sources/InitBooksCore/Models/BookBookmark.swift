import Foundation
import SwiftData

/// Persisted line-level bookmark inside a book.
@Model
public final class BookBookmark {
    @Attribute(.unique) public var id: UUID
    public var bookID: UUID
    public var chapterIndex: Int
    public var chapterTitle: String
    public var lineIndex: Int
    public var snippet: String
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        bookID: UUID,
        chapterIndex: Int,
        chapterTitle: String,
        lineIndex: Int,
        snippet: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.bookID = bookID
        self.chapterIndex = chapterIndex
        self.chapterTitle = chapterTitle
        self.lineIndex = lineIndex
        self.snippet = snippet
        self.createdAt = createdAt
    }
}

/// Persisted chapter entry (open content or locked metadata) for multi-chapter web novels.
public struct StoredChapterEntry: Codable, Identifiable, Sendable, Equatable {
    public var id: String { urlString }
    public let title: String
    public let urlString: String
    public var content: String?
    public var isLocked: Bool
    public var unlocksAt: Date?

    public init(
        title: String,
        urlString: String,
        content: String? = nil,
        isLocked: Bool = false,
        unlocksAt: Date? = nil
    ) {
        self.title = title
        self.urlString = urlString
        self.content = content
        self.isLocked = isLocked
        self.unlocksAt = unlocksAt
    }

    public func isCurrentlyLocked(now: Date = Date()) -> Bool {
        guard isLocked else { return false }
        if let unlocksAt { return now < unlocksAt }
        return true
    }
}
