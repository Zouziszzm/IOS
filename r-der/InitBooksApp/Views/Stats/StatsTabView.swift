import InitBooksCore
import SwiftData
import SwiftUI

public struct StatsTabView: View {
    @Query private var books: [Book]
    @Query private var sessions: [ReadingSession]
    @Query private var dayLogs: [DayLog]
    @Query private var streakStates: [StreakState]

    @State private var chartMode: ChartPeriod = .daily

    private enum ChartPeriod: String, CaseIterable {
        case daily, weekly, monthly
    }

    private let categoryPalette: [Color] = [
        TerminalTheme.accentOrange,
        Color(hex: "#C4B5FD"),
        Color(hex: "#58A6FF"),
        TerminalTheme.primaryText,
        TerminalTheme.dimText
    ]

    public init() {}

    public var body: some View {
        let totalSecs = StatsCalculator.totalSeconds(sessions: sessions)
        let totalPages = StatsCalculator.totalPages(sessions: sessions)
        let finishedCount = books.filter(\.isFinished).count
        let wpm = StatsCalculator.wordsPerMinute(sessions: sessions)
        let streak = streakStates.first ?? StreakState()
        let shares = StatsCalculator.categoryShares(books: books, sessions: sessions)
        let summaries = StatsCalculator.bookSummaries(books: books, sessions: sessions)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TermCard(title: "summary", comment: "totals") {
                    HStack {
                        statMetric(label: "time", value: TimeFormatter.format(totalSecs))
                        Spacer()
                        statMetric(label: "pages", value: "\(totalPages)")
                        Spacer()
                        statMetric(label: "finished", value: "\(finishedCount)")
                        Spacer()
                        statMetric(label: "wpm", value: "\(Int(wpm.rounded()))")
                    }
                }

                TermCard(title: "streaks", comment: "shields") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text("current:")
                            Image(systemName: "flame").foregroundStyle(TerminalTheme.accentOrange)
                            Text("\(streak.current)d   best: \(streak.best)d")
                        }
                        HStack(spacing: 6) {
                            Text("shields:")
                            Image(systemName: "shield").foregroundStyle(Color(hex: "#58A6FF"))
                            Text("\(streak.shieldsAvailable) avail  (\(streak.shieldsEarned) earned / \(streak.shieldsUsed) used)")
                                .foregroundStyle(Color(hex: "#58A6FF"))
                        }
                    }
                    .font(TerminalTheme.mono(12))
                    .foregroundStyle(TerminalTheme.primaryText)
                }

                heatmapCard
                periodDustChartCard
                dotEqualizerHoursCard

                if !shares.isEmpty {
                    categoryShareCard(shares)
                }
                if !summaries.isEmpty {
                    perBookCard(summaries)
                }
            }
            .padding(16)
        }
        .background(TerminalTheme.background)
    }

    private func statMetric(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(TerminalTheme.mono(16, weight: .bold))
                .foregroundStyle(TerminalTheme.accentOrange)
            Text(label)
                .font(TerminalTheme.mono(11))
                .foregroundStyle(TerminalTheme.dimText)
        }
    }

    private var heatmapCard: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let byDay = Dictionary(dayLogs.map { (calendar.startOfDay(for: $0.date), $0.totalSeconds) }, uniquingKeysWith: +)

        return TermCard(title: "heatmap", comment: "12w") {
            VStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach((0..<12).reversed(), id: \.self) { weekAgo in
                            let dayOffset = -(weekAgo * 7 + (6 - row))
                            let date = calendar.date(byAdding: .day, value: dayOffset, to: today) ?? today
                            let secs = byDay[date] ?? 0
                            Circle()
                                .fill(heatFill(for: secs))
                                .frame(width: secs > 0 ? 10 : 5, height: secs > 0 ? 10 : 5)
                                .frame(maxWidth: .infinity, minHeight: 12)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var periodDustChartCard: some View {
        let rows = periodRows()
        return TermCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("chart")
                        .font(TerminalTheme.mono(12, weight: .semibold))
                        .foregroundStyle(TerminalTheme.primaryText)
                    Spacer()
                    HStack(spacing: 12) {
                        ForEach(ChartPeriod.allCases, id: \.self) { mode in
                            Button(mode.rawValue) { chartMode = mode }
                                .font(TerminalTheme.mono(11, weight: chartMode == mode ? .bold : .regular))
                                .foregroundStyle(chartMode == mode ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                                .buttonStyle(.plain)
                        }
                    }
                }

                DustAreaChartView(points: rows)
            }
        }
    }

    private var dotEqualizerHoursCard: some View {
        let buckets = StatsCalculator.timeOfDayBuckets(sessions: sessions)
        let labels = ["night", "morning", "afternoon", "evening"]
        let maxSecs = max(1, buckets.map(\.seconds).max() ?? 1)
        let levels = 8

        return TermCard(title: "peak hours", comment: "rhythm") {
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(Array(buckets.enumerated()), id: \.offset) { idx, item in
                    let activeDots = item.seconds > 0 ? max(1, Int((item.seconds / maxSecs) * Double(levels))) : 0
                    VStack(spacing: 6) {
                        Text(TimeFormatter.format(item.seconds))
                            .font(TerminalTheme.mono(10))
                            .foregroundStyle(item.seconds > 0 ? TerminalTheme.primaryText : TerminalTheme.dimText)

                        VStack(spacing: 3) {
                            ForEach((1...levels).reversed(), id: \.self) { level in
                                Circle()
                                    .fill(level <= activeDots ? TerminalTheme.accentOrange : TerminalTheme.border.opacity(0.45))
                                    .frame(width: 7, height: 7)
                            }
                        }

                        Text(labels[idx])
                            .font(TerminalTheme.mono(10))
                            .foregroundStyle(TerminalTheme.dimText)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func categoryShareCard(_ shares: [CategoryShare]) -> some View {
        TermCard(title: "categories", comment: "share") {
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(Array(shares.enumerated()), id: \.element.id) { idx, share in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(categoryPalette[idx % categoryPalette.count])
                                .frame(width: max(4, geo.size.width * share.fraction))
                        }
                    }
                }
                .frame(height: 10)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                    ForEach(Array(shares.enumerated()), id: \.element.id) { idx, share in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(categoryPalette[idx % categoryPalette.count])
                                .frame(width: 6, height: 6)
                            Text("\(share.name) \(Int((share.fraction * 100).rounded()))%")
                                .font(TerminalTheme.mono(11))
                                .foregroundStyle(TerminalTheme.primaryText)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    private func perBookCard(_ summaries: [BookStatSummary]) -> some View {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        return TermCard(title: "books", comment: "breakdown") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(summaries) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(TerminalTheme.mono(13, weight: .semibold))
                            .foregroundStyle(TerminalTheme.primaryText)
                        let etaText = item.estimatedFinishDate.map { "eta \(fmt.string(from: $0))" } ?? "eta --"
                        Text("\(TimeFormatter.format(item.totalSeconds)) · \(item.sessionCount) sess · avg \(TimeFormatter.format(item.averageSessionSeconds)) · \(etaText)")
                            .font(TerminalTheme.mono(11))
                            .foregroundStyle(TerminalTheme.dimText)
                    }
                }
            }
        }
    }

    private func heatFill(for seconds: TimeInterval) -> Color {
        switch seconds {
        case ..<1: return TerminalTheme.border.opacity(0.4)
        case ..<600: return Color(hex: "#C4B5FD").opacity(0.65)
        case ..<1800: return TerminalTheme.accentOrange.opacity(0.65)
        default: return TerminalTheme.accentOrange
        }
    }

    private func periodRows() -> [(label: String, seconds: TimeInterval)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        switch chartMode {
        case .daily:
            let fmt = DateFormatter()
            fmt.dateFormat = "EEE"
            return (0..<7).reversed().map { offset in
                let d = cal.date(byAdding: .day, value: -offset, to: today) ?? today
                let secs = dayLogs.first { cal.isDate($0.date, inSameDayAs: d) }?.totalSeconds ?? 0
                return (fmt.string(from: d).lowercased(), secs)
            }
        case .weekly:
            return (0..<4).reversed().map { w in
                let start = cal.date(byAdding: .day, value: -(w * 7 + 6), to: today) ?? today
                let end = cal.date(byAdding: .day, value: -(w * 7), to: today) ?? today
                let secs = dayLogs.filter { $0.date >= start && $0.date <= end }.reduce(0) { $0 + $1.totalSeconds }
                return ("w-\(w)", secs)
            }
        case .monthly:
            let fmt = DateFormatter()
            fmt.dateFormat = "MMM"
            return (0..<4).reversed().map { m in
                let target = cal.date(byAdding: .month, value: -m, to: today) ?? today
                let comps = cal.dateComponents([.year, .month], from: target)
                let secs = dayLogs.filter { cal.dateComponents([.year, .month], from: $0.date) == comps }.reduce(0) { $0 + $1.totalSeconds }
                return (fmt.string(from: target).lowercased(), secs)
            }
        }
    }
}
