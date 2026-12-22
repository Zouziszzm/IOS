import Foundation
import SwiftData

@Model
public final class Badge {
    @Attribute(.unique) public var id: String
    public var title: String
    public var detail: String
    public var symbol: String
    public var unlockedAt: Date?

    public var isUnlocked: Bool { unlockedAt != nil }

    public init(
        id: String,
        title: String,
        detail: String,
        symbol: String,
        unlockedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.unlockedAt = unlockedAt
    }
}

public struct BadgeDefinition: Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let symbol: String

    public static let defaults: [BadgeDefinition] = [
        BadgeDefinition(id: "first_session", title: "First Page", detail: "Complete your first reading session", symbol: "book"),
        BadgeDefinition(id: "streak_7", title: "7-Day Flame", detail: "Read 7 consecutive days", symbol: "flame"),
        BadgeDefinition(id: "streak_30", title: "30-Day Ember", detail: "Read 30 consecutive days", symbol: "flame.fill"),
        BadgeDefinition(id: "streak_100", title: "100-Day Shield", detail: "Read 100 consecutive days", symbol: "bolt.shield"),
        BadgeDefinition(id: "hours_10", title: "10h Chronicler", detail: "Log 10 total reading hours", symbol: "clock"),
        BadgeDefinition(id: "hours_50", title: "50h Lorekeeper", detail: "Log 50 total reading hours", symbol: "hourglass"),
        BadgeDefinition(id: "hours_100", title: "100h Archivist", detail: "Log 100 total reading hours", symbol: "star"),
        BadgeDefinition(id: "hours_500", title: "500h Grandmaster", detail: "Log 500 total reading hours", symbol: "crown"),
        BadgeDefinition(id: "first_book", title: "First EOF", detail: "Finish your first book", symbol: "checkmark.circle"),
        BadgeDefinition(id: "books_10", title: "10-Book Shelf", detail: "Finish 10 books", symbol: "books.vertical"),
        BadgeDefinition(id: "night_owl", title: "Night Owl", detail: "Read between 00:00 and 05:00", symbol: "moon.stars"),
        BadgeDefinition(id: "early_bird", title: "Early Bird", detail: "Read between 05:00 and 08:00", symbol: "sunrise"),
        BadgeDefinition(id: "speedrunner", title: "Speedrunner", detail: "Reach 300+ WPM in a session", symbol: "hare"),
        BadgeDefinition(id: "highlighter", title: "Highlighter", detail: "Save 10+ line bookmarks", symbol: "bookmark")
    ]
}
