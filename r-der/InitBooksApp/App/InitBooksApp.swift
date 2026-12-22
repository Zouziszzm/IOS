import BackgroundTasks
import InitBooksCore
import SwiftData
import SwiftUI

@main
struct InitBooksApp: App {
    nonisolated private static let chapterRefreshTaskID = "com.static.initbooks.chapterRefresh"

    @Environment(\.scenePhase) private var scenePhase
    @State private var settings = AppSettings()
    @State private var showSplash = true

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Book.self,
            BookBookmark.self,
            InitBooksCore.Category.self,
            ReadingSession.self,
            DayLog.self,
            StreakState.self,
            Badge.self,
            Quote.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // Recover from incompatible dev schema changes by recreating the local store.
            let storeURL = config.url
            let fm = FileManager.default
            for suffix in ["", "-shm", "-wal"] {
                let candidate = URL(fileURLWithPath: storeURL.path + suffix)
                try? fm.removeItem(at: candidate)
            }
            do {
                return try ModelContainer(for: schema, configurations: [config])
            } catch {
                fatalError("Could not create ModelContainer: \(error)")
            }
        }
    }()

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootTabView()
                    .environment(settings)
                    .preferredColorScheme(.dark)
                    .opacity(showSplash ? 0 : 1)
                    .onOpenURL { url in
                        let context = sharedModelContainer.mainContext
                        let existing = (try? context.fetch(FetchDescriptor<Book>())) ?? []
                        _ = try? LibraryService.importFile(
                            from: url,
                            context: context,
                            existingBooksCount: existing.count
                        )
                    }

                if showSplash {
                    SplashScreenView {
                        showSplash = false
                    }
                    .transition(.opacity)
                }
            }
        }
        .modelContainer(sharedModelContainer)
        .backgroundTask(.appRefresh(Self.chapterRefreshTaskID)) {
            let enabled = UserDefaults.standard.object(forKey: "chapterNotificationsEnabled") as? Bool ?? true
            if enabled {
                await ChapterUpdateMonitor.checkAllSavedBooks(
                    container: sharedModelContainer,
                    sendNotifications: true
                )
            }
            Self.scheduleChapterRefresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background && settings.chapterNotificationsEnabled {
                Self.scheduleChapterRefresh()
            }
        }
    }

    nonisolated private static func scheduleChapterRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: chapterRefreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
