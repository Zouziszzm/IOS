import Foundation
import InitBooksCore
import UserNotifications

/// Manages daily reading reminder local notifications.
public enum NotificationService {
    private static let reminderID = "initbooks.daily.reminder"

    public static func syncReminder(enabled: Bool, hour: Int, minute: Int) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [reminderID])
        guard enabled else { return }

        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }

        let content = UNMutableNotificationContent()
        content.title = "user@init.Books $ daily"
        content.body = "5 minutes of reading keeps your streak alive."
        content.sound = .default

        var components = DateComponents()
        components.hour = hour
        components.minute = minute

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(identifier: reminderID, content: content, trigger: trigger)
        try? await center.add(request)
    }

    public static func requestAuthorizationIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    public static func scheduleChapterUnlockNotification(
        novelTitle: String,
        chapterTitle: String,
        unlocksAt: Date,
        chapterID: String
    ) async {
        let interval = unlocksAt.timeIntervalSinceNow
        guard interval > 5 else { return }

        let center = UNUserNotificationCenter.current()
        let granted = await requestAuthorizationIfNeeded()
        guard granted else { return }

        let content = UNMutableNotificationContent()
        content.title = novelTitle
        content.body = "\(chapterTitle) is now unlocked. Want to read?"
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let id = "initbooks.unlock.\(stableHexHash(chapterID))"
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        try? await center.add(request)
    }

    /// Automatically schedules unlock notifications for up to 16 upcoming timer-locked chapters.
    public static func scheduleUnlockNotifications(
        for bookTitle: String,
        entries: [StoredChapterEntry]
    ) async {
        let now = Date()
        let upcoming = entries
            .filter { $0.isCurrentlyLocked(now: now) }
            .compactMap { entry -> (StoredChapterEntry, Date)? in
                guard let unlocksAt = entry.unlocksAt, unlocksAt.timeIntervalSince(now) > 5 else { return nil }
                return (entry, unlocksAt)
            }
            .sorted { $0.1 < $1.1 }
            .prefix(16)

        guard !upcoming.isEmpty else { return }
        let granted = await requestAuthorizationIfNeeded()
        guard granted else { return }

        let center = UNUserNotificationCenter.current()
        for (entry, unlocksAt) in upcoming {
            let interval = unlocksAt.timeIntervalSinceNow
            guard interval > 5 else { continue }
            let content = UNMutableNotificationContent()
            content.title = bookTitle
            content.body = "\(entry.title) is now unlocked. Want to read?"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let id = "initbooks.unlock.\(stableHexHash(entry.urlString))"
            let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    /// Sends an immediate local push notification when saved books gain new or unlocked chapters.
    public static func notifyChapterUpdate(
        bookTitle: String,
        bookID: UUID,
        newCount: Int,
        unlockedCount: Int,
        latestTitle: String?
    ) async {
        guard newCount > 0 || unlockedCount > 0 else { return }
        let granted = await requestAuthorizationIfNeeded()
        guard granted else { return }

        var parts: [String] = []
        if newCount > 0 {
            parts.append(newCount == 1 ? "1 new chapter" : "\(newCount) new chapters")
        }
        if unlockedCount > 0 {
            parts.append(unlockedCount == 1 ? "1 chapter unlocked" : "\(unlockedCount) chapters unlocked")
        }
        let suffix = latestTitle.map { " (\($0))" } ?? ""

        let content = UNMutableNotificationContent()
        content.title = bookTitle
        content.body = "\(parts.joined(separator: " · "))\(suffix)"
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let id = "initbooks.update.\(bookID.uuidString).\(Int(Date().timeIntervalSince1970))"
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private static func stableHexHash(_ input: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in input.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }
}
