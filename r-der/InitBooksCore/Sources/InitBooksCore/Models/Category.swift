import Foundation
import SwiftData

@Model
public final class Category {
    @Attribute(.unique) public var id: UUID
    @Attribute(.unique) public var name: String
    public var sortOrder: Int
    public var isCollapsed: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        sortOrder: Int = 0,
        isCollapsed: Bool = false
    ) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.isCollapsed = isCollapsed
    }
}
