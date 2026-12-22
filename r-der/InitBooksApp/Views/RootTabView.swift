import InitBooksCore
import SwiftData
import SwiftUI

public enum AppTab: String, CaseIterable {
    case books
    case stats
    case profile
}

public struct RootTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppSettings.self) private var settings

    @Query private var dayLogs: [DayLog]
    @Query private var streakStates: [StreakState]
    @Query private var quotes: [Quote]

    @State private var selectedTab: AppTab = {
        if let idx = ProcessInfo.processInfo.arguments.firstIndex(of: "-initialTab"),
           idx + 1 < ProcessInfo.processInfo.arguments.count,
           let tab = AppTab(rawValue: ProcessInfo.processInfo.arguments[idx + 1]) {
            return tab
        }
        return .books
    }()
    @Namespace private var tabNamespace

    public init() {}

    public var body: some View {
        ZStack {
            VStack(spacing: 0) {
                tabBar
                Divider().background(TerminalTheme.border)

                Group {
                    switch selectedTab {
                    case .books:
                        BooksTabView()
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    case .stats:
                        StatsTabView()
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    case .profile:
                        ProfileTabView()
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.easeInOut(duration: 0.24), value: selectedTab)
            }
            .background(TerminalTheme.background.ignoresSafeArea())

            if settings.isAdultMode && (scenePhase == .inactive || scenePhase == .background) {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(TerminalTheme.background.opacity(0.65))
                    .ignoresSafeArea()
            }
        }
        .task {
            bootstrapIfNeeded()
            await refreshOnlineQuotesIfNeeded()
            await ChapterUpdateMonitor.checkIfDue(
                context: modelContext,
                enabled: settings.chapterNotificationsEnabled
            )
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await ChapterUpdateMonitor.checkIfDue(
                        context: modelContext,
                        enabled: settings.chapterNotificationsEnabled
                    )
                }
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 20) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Text(tab.rawValue)
                            .font(TerminalTheme.mono(14, weight: selectedTab == tab ? .bold : .regular))
                            .foregroundStyle(selectedTab == tab ? TerminalTheme.primaryText : TerminalTheme.dimText)
                        if selectedTab == tab {
                            Rectangle()
                                .fill(TerminalTheme.accentOrange)
                                .frame(height: 2)
                                .matchedGeometryEffect(id: "tabUnderline", in: tabNamespace)
                        } else {
                            Rectangle()
                                .fill(Color.clear)
                                .frame(height: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 5.0)
                        .onEnded { _ in
                            guard tab == .books else { return }
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            withAnimation(.easeInOut(duration: 0.2)) {
                                settings.isAdultMode.toggle()
                                selectedTab = .books
                            }
                        }
                )
                if tab != AppTab.allCases.last {
                    Text("|")
                        .font(TerminalTheme.mono(14))
                        .foregroundStyle(TerminalTheme.border)
                }
            }
            if settings.isAdultMode {
                Button("18+") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        settings.isAdultMode = false
                    }
                }
                .font(TerminalTheme.mono(11, weight: .bold))
                .foregroundStyle(TerminalTheme.accentOrange)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .overlay(CornerBracketsShape(length: 4).stroke(TerminalTheme.accentOrange, lineWidth: 1))
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(TerminalTheme.background)
    }

    private func bootstrapIfNeeded() {
        let state: StreakState
        if let existing = streakStates.first {
            state = existing
        } else {
            let created = StreakState()
            modelContext.insert(created)
            state = created
        }
        StreakEngine.evaluate(
            state: state,
            dayLogs: dayLogs,
            thresholdSeconds: settings.dailyGoalSeconds
        )
        try? modelContext.save()
    }

    private func refreshOnlineQuotesIfNeeded() async {
        let hasRecent = quotes.contains {
            Calendar.current.isDateInToday($0.fetchedAt)
        }
        guard !hasRecent else { return }
        let fetched = await QuoteService.fetchOnlineLoveQuotes()
        for item in fetched {
            modelContext.insert(Quote(text: item.text, author: item.author, source: item.source))
        }
        if !fetched.isEmpty {
            try? modelContext.save()
        }
    }
}
