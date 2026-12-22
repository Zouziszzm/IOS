import Foundation
import SwiftData

@Model
public final class ReadingSession {
    @Attribute(.unique) public var id: UUID
    public var bookID: UUID
    public var start: Date
    public var end: Date
    public var duration: TimeInterval
    public var pagesRead: Int
    public var wordsRead: Int

    public init(
        id: UUID = UUID(),
        bookID: UUID,
        start: Date,
        end: Date,
        duration: TimeInterval,
        pagesRead: Int = 0,
        wordsRead: Int = 0
    ) {
        self.id = id
        self.bookID = bookID
        self.start = start
        self.end = end
        self.duration = max(0, duration)
        self.pagesRead = max(0, pagesRead)
        self.wordsRead = max(0, wordsRead)
    }
}
