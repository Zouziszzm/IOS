import Foundation
import SwiftData

@Model
public final class DayLog {
    @Attribute(.unique) public var date: Date
    public var totalSeconds: TimeInterval
    public var perBookSecondsData: Data

    public var perBookSeconds: [UUID: TimeInterval] {
        get {
            guard !perBookSecondsData.isEmpty,
                  let decoded = try? JSONDecoder().decode([String: TimeInterval].self, from: perBookSecondsData) else {
                return [:]
            }
            var result: [UUID: TimeInterval] = [:]
            for (key, value) in decoded {
                if let uuid = UUID(uuidString: key) {
                    result[uuid] = value
                }
            }
            return result
        }
        set {
            let stringKeyed = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.uuidString, $0.value) })
            perBookSecondsData = (try? JSONEncoder().encode(stringKeyed)) ?? Data()
        }
    }

    public init(
        date: Date,
        totalSeconds: TimeInterval = 0,
        perBookSeconds: [UUID: TimeInterval] = [:],
        calendar: Calendar = .current
    ) {
        self.date = calendar.startOfDay(for: date)
        self.totalSeconds = max(0, totalSeconds)
        let stringKeyed = Dictionary(uniqueKeysWithValues: perBookSeconds.map { ($0.key.uuidString, $0.value) })
        self.perBookSecondsData = (try? JSONEncoder().encode(stringKeyed)) ?? Data()
    }

    public func addReading(bookID: UUID, seconds: TimeInterval) {
        guard seconds > 0 else { return }
        totalSeconds += seconds
        var map = perBookSeconds
        map[bookID, default: 0] += seconds
        perBookSeconds = map
    }
}
