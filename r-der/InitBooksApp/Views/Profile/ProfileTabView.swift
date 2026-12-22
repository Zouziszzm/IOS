import InitBooksCore
import SwiftData
import SwiftUI

public struct ProfileTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings

    @Query private var books: [Book]
    @Query private var sessions: [ReadingSession]
    @Query private var badges: [Badge]

    @State private var showImporter = false
    @State private var showSourceBrowser = false
    @State private var showResetConfirm = false
    @State private var chapterCheckStatus: String?
    @State private var cacheBytes: Int = ManhwaCacheService.totalCacheBytes()

    public init() {}

    public var body: some View {
        @Bindable var bindableSettings = settings
        let totalSecs = StatsCalculator.totalSeconds(sessions: sessions)
        let levelInfo = TimeFormatter.levelTitle(totalSeconds: totalSecs)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TermCard(title: "profile", comment: "lvl \(levelInfo.level)") {
                    HStack(spacing: 12) {
                        Image(systemName: "terminal")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(TerminalTheme.accentOrange)
                            .padding(10)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(TerminalTheme.border, lineWidth: 1))

                        VStack(alignment: .leading, spacing: 4) {
                            TextField("Display Name", text: $bindableSettings.displayName)
                                .font(TerminalTheme.mono(15, weight: .bold))
                                .foregroundStyle(TerminalTheme.primaryText)
                            Text("\(levelInfo.title) · \(TimeFormatter.format(totalSecs)) logged")
                                .font(TerminalTheme.mono(11))
                                .foregroundStyle(TerminalTheme.dimText)
                        }
                    }
                }

                TermCard(title: "badges", comment: "\(badges.filter(\.isUnlocked).count)/\(BadgeDefinition.defaults.count)") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(BadgeDefinition.defaults, id: \.id) { def in
                            let unlocked = badges.first { $0.id == def.id }?.isUnlocked ?? false
                            HStack(spacing: 8) {
                                TermCheckbox(isChecked: unlocked, accentColor: TerminalTheme.accentOrange)
                                Image(systemName: def.symbol)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(unlocked ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                                    .frame(width: 16)
                                Text(def.title)
                                    .font(TerminalTheme.mono(12, weight: .semibold))
                                    .foregroundStyle(unlocked ? TerminalTheme.primaryText : TerminalTheme.dimText)
                                Spacer()
                                Text(def.detail)
                                    .font(TerminalTheme.mono(10))
                                    .foregroundStyle(TerminalTheme.dimText)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                TermCard(title: "novel sources", comment: "multi-select") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(NovelSourceOption.onlineCases) { option in
                            let isSelected = settings.selectedNovelSources.contains(option)
                            Button {
                                settings.toggleNovelSource(option)
                            } label: {
                                HStack(spacing: 8) {
                                    TermCheckbox(isChecked: isSelected, accentColor: TerminalTheme.accentOrange)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(option.rawValue)
                                            .font(TerminalTheme.mono(12, weight: .semibold))
                                            .foregroundStyle(isSelected ? TerminalTheme.primaryText : TerminalTheme.dimText)
                                        Text(option.subtitle)
                                            .font(TerminalTheme.mono(10))
                                            .foregroundStyle(TerminalTheme.dimText)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            showSourceBrowser = true
                        } label: {
                            Text("open novel browser")
                                .font(TerminalTheme.mono(12, weight: .semibold))
                                .foregroundStyle(TerminalTheme.accentOrange)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                }

                TermCard(title: "manhwa sources", comment: "multi-select") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(ManhwaSourceOption.allCases) { option in
                            let isSelected = settings.selectedManhwaSources.contains(option)
                            Button {
                                settings.toggleManhwaSource(option)
                            } label: {
                                HStack(spacing: 8) {
                                    TermCheckbox(isChecked: isSelected, accentColor: TerminalTheme.accentOrange)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(option.rawValue)
                                            .font(TerminalTheme.mono(12, weight: .semibold))
                                            .foregroundStyle(isSelected ? TerminalTheme.primaryText : TerminalTheme.dimText)
                                        Text(option.subtitle)
                                            .font(TerminalTheme.mono(10))
                                            .foregroundStyle(TerminalTheme.dimText)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        HStack {
                            Text("chapter alerts")
                                .font(TerminalTheme.mono(12))
                                .foregroundStyle(TerminalTheme.primaryText)
                            Spacer()
                            Button {
                                settings.chapterNotificationsEnabled.toggle()
                                if settings.chapterNotificationsEnabled {
                                    Task { _ = await NotificationService.requestAuthorizationIfNeeded() }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    TermCheckbox(
                                        isChecked: settings.chapterNotificationsEnabled,
                                        accentColor: TerminalTheme.accentOrange
                                    )
                                    Text(settings.chapterNotificationsEnabled ? "on" : "off")
                                        .font(TerminalTheme.mono(12, weight: .semibold))
                                        .foregroundStyle(settings.chapterNotificationsEnabled ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        HStack {
                            Button("check chapters now") {
                                Task {
                                    chapterCheckStatus = "checking..."
                                    let summary = await ChapterUpdateMonitor.checkAllSavedBooks(
                                        context: modelContext,
                                        sendNotifications: settings.chapterNotificationsEnabled
                                    )
                                    chapterCheckStatus = "checked \(summary.checkedBooks): \(summary.newChapters) new, \(summary.unlockedChapters) unlocked"
                                }
                            }
                            .font(TerminalTheme.mono(11, weight: .semibold))
                            .foregroundStyle(TerminalTheme.accentOrange)
                            .buttonStyle(.plain)

                            Spacer()
                            if let chapterCheckStatus {
                                Text(chapterCheckStatus)
                                    .font(TerminalTheme.mono(10))
                                    .foregroundStyle(TerminalTheme.dimText)
                                    .lineLimit(1)
                            }
                        }

                        HStack {
                            Text("image cache")
                                .font(TerminalTheme.mono(12))
                                .foregroundStyle(TerminalTheme.primaryText)
                            Spacer()
                            Text(formatCacheSize(cacheBytes))
                                .font(TerminalTheme.mono(11))
                                .foregroundStyle(TerminalTheme.dimText)
                            Button("clear") {
                                ManhwaCacheService.clearAllCache()
                                cacheBytes = ManhwaCacheService.totalCacheBytes()
                            }
                            .font(TerminalTheme.mono(11, weight: .semibold))
                            .foregroundStyle(TerminalTheme.accentOrange)
                            .buttonStyle(.plain)
                        }
                    }
                }

                TermCard(title: "import", comment: "epub & txt") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Import from Files, iCloud Drive, or the iOS Share Sheet.")
                            .font(TerminalTheme.mono(11))
                            .foregroundStyle(TerminalTheme.dimText)
                        HStack {
                            Button {
                                showImporter = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 11, weight: .bold))
                                    Text("add")
                                }
                                .font(TerminalTheme.mono(12, weight: .semibold))
                                .foregroundStyle(TerminalTheme.accentOrange)
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Text("\(books.count) books")
                                .font(TerminalTheme.mono(11))
                                .foregroundStyle(TerminalTheme.dimText)
                        }
                    }
                }

                TermCard(title: "settings", comment: "config") {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("daily goal")
                                .font(TerminalTheme.mono(12))
                                .foregroundStyle(TerminalTheme.primaryText)
                            Spacer()
                            HStack(spacing: 8) {
                                cornerStepButton("-") {
                                    if settings.dailyGoalMinutes > 1 {
                                        settings.dailyGoalMinutes -= 1
                                    }
                                }
                                cornerStepButton("+") {
                                    if settings.dailyGoalMinutes < 120 {
                                        settings.dailyGoalMinutes += 1
                                    }
                                }
                                Text("\(settings.dailyGoalMinutes)m")
                                    .font(TerminalTheme.mono(12, weight: .semibold))
                                    .foregroundStyle(TerminalTheme.accentOrange)
                                    .frame(minWidth: 34, alignment: .trailing)
                            }
                        }

                        HStack {
                            Text("daily reminder")
                                .font(TerminalTheme.mono(12))
                                .foregroundStyle(TerminalTheme.primaryText)
                            Spacer()
                            Button {
                                settings.reminderEnabled.toggle()
                                Task {
                                    await NotificationService.syncReminder(
                                        enabled: settings.reminderEnabled,
                                        hour: settings.reminderHour,
                                        minute: settings.reminderMinute
                                    )
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    TermCheckbox(
                                        isChecked: settings.reminderEnabled,
                                        accentColor: TerminalTheme.accentOrange
                                    )
                                    Text(settings.reminderEnabled ? "on" : "off")
                                        .font(TerminalTheme.mono(12, weight: .semibold))
                                        .foregroundStyle(settings.reminderEnabled ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        HStack {
                            Text("chapter alerts")
                                .font(TerminalTheme.mono(12))
                                .foregroundStyle(TerminalTheme.primaryText)
                            Spacer()
                            Button {
                                settings.chapterNotificationsEnabled.toggle()
                                if settings.chapterNotificationsEnabled {
                                    Task { _ = await NotificationService.requestAuthorizationIfNeeded() }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    TermCheckbox(
                                        isChecked: settings.chapterNotificationsEnabled,
                                        accentColor: TerminalTheme.accentOrange
                                    )
                                    Text(settings.chapterNotificationsEnabled ? "on" : "off")
                                        .font(TerminalTheme.mono(12, weight: .semibold))
                                        .foregroundStyle(settings.chapterNotificationsEnabled ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        HStack {
                            Button("check chapters now") {
                                Task {
                                    chapterCheckStatus = "checking..."
                                    let summary = await ChapterUpdateMonitor.checkAllSavedBooks(
                                        context: modelContext,
                                        sendNotifications: settings.chapterNotificationsEnabled
                                    )
                                    chapterCheckStatus = "checked \(summary.checkedBooks): \(summary.newChapters) new, \(summary.unlockedChapters) unlocked"
                                }
                            }
                            .font(TerminalTheme.mono(11, weight: .semibold))
                            .foregroundStyle(TerminalTheme.accentOrange)
                            .buttonStyle(.plain)

                            Spacer()
                            if let chapterCheckStatus {
                                Text(chapterCheckStatus)
                                    .font(TerminalTheme.mono(10))
                                    .foregroundStyle(TerminalTheme.dimText)
                                    .lineLimit(1)
                            }
                        }

                        HStack {
                            Text("image cache")
                                .font(TerminalTheme.mono(12))
                                .foregroundStyle(TerminalTheme.primaryText)
                            Spacer()
                            Text(formatCacheSize(cacheBytes))
                                .font(TerminalTheme.mono(11))
                                .foregroundStyle(TerminalTheme.dimText)
                            Button("clear") {
                                ManhwaCacheService.clearAllCache()
                                cacheBytes = ManhwaCacheService.totalCacheBytes()
                            }
                            .font(TerminalTheme.mono(11, weight: .semibold))
                            .foregroundStyle(TerminalTheme.accentOrange)
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button {
                    showResetConfirm = true
                } label: {
                    Text("reset app")
                        .font(TerminalTheme.mono(12, weight: .bold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .overlay(CornerBracketsShape(length: 6).stroke(TerminalTheme.accentOrange.opacity(0.7), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
        .background(TerminalTheme.background)
        .alert("reset app", isPresented: $showResetConfirm) {
            Button("confirm", role: .destructive) {
                LibraryService.resetAllLocalData(context: modelContext)
                settings.resetToDefaults()
                Task { await NotificationService.syncReminder(enabled: false, hour: 21, minute: 0) }
            }
            Button("cancel", role: .cancel) {}
        } message: {
            Text("This will clean all local data, books, stats, and bookmarks, and reset the app. Proceed?")
        }
        .sheet(isPresented: $showSourceBrowser) {
            SourceBrowserView(mediaType: .novel)
        }
        .onAppear {
            cacheBytes = ManhwaCacheService.totalCacheBytes()
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.epub, .plainText],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                for url in urls {
                    _ = try? LibraryService.importFile(from: url, context: modelContext, existingBooksCount: books.count)
                }
            }
        }
    }

    private func cornerStepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(TerminalTheme.mono(13, weight: .bold))
                .foregroundStyle(TerminalTheme.dimText)
                .frame(width: 24, height: 24)
                .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func formatCacheSize(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1_048_576 { return "\(bytes / 1024) KB" }
        return String(format: "%.1f MB", Double(bytes) / 1_048_576.0)
    }
}
