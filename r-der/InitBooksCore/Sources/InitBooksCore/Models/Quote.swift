import Foundation
import SwiftData

@Model
public final class Quote {
    @Attribute(.unique) public var id: UUID
    public var text: String
    public var author: String
    public var source: String
    public var fetchedAt: Date
    public var isFavorite: Bool

    public init(
        id: UUID = UUID(),
        text: String,
        author: String,
        source: String = "curated",
        fetchedAt: Date = Date(),
        isFavorite: Bool = false
    ) {
        self.id = id
        self.text = text
        self.author = author
        self.source = source
        self.fetchedAt = fetchedAt
        self.isFavorite = isFavorite
    }
}
