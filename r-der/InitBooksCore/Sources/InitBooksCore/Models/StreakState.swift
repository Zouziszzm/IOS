import Foundation
import SwiftData

@Model
public final class StreakState {
    @Attribute(.unique) public var id: String
    public var current: Int
    public var best: Int
    public var shieldsEarned: Int
    public var shieldsAvailable: Int
    public var shieldsUsed: Int
    public var lastCountedDay: Date?

    public init(
        id: String = "singleton",
        current: Int = 0,
        best: Int = 0,
        shieldsEarned: Int = 0,
        shieldsAvailable: Int = 0,
        shieldsUsed: Int = 0,
        lastCountedDay: Date? = nil
    ) {
        self.id = id
        self.current = current
        self.best = best
        self.shieldsEarned = shieldsEarned
        self.shieldsAvailable = shieldsAvailable
        self.shieldsUsed = shieldsUsed
        self.lastCountedDay = lastCountedDay
    }
}
