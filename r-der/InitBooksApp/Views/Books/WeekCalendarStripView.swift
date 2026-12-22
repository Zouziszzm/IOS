import InitBooksCore
import SwiftUI

/// Finger-swipeable Mon–Sun week strip with per-book colored time segments.
public struct WeekCalendarStripView: View {
    @Binding public var weekOffset: Int
    public let dayLogs: [DayLog]
    public let booksByID: [UUID: Book]

    private let calendar = Calendar.current

    public init(
        weekOffset: Binding<Int>,
        dayLogs: [DayLog],
        booksByID: [UUID: Book]
    ) {
        self._weekOffset = weekOffset
        self.dayLogs = dayLogs
        self.booksByID = booksByID
    }

    public var body: some View {
        let today = calendar.startOfDay(for: Date())
        let logsByDay = Dictionary(dayLogs.map { (calendar.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { first, _ in first })

        TermCard {
            TabView(selection: $weekOffset) {
                ForEach(-26...0, id: \.self) { offset in
                    weekRow(offset: offset, today: today, logsByDay: logsByDay)
                        .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 52)
        }
    }

    private func weekRow(offset: Int, today: Date, logsByDay: [Date: DayLog]) -> some View {
        let days = weekDays(for: offset)
        return HStack(spacing: 6) {
            ForEach(days, id: \.self) { day in
                let isFuture = day > today
                let isToday = day == today
                let log = logsByDay[day]

                VStack(spacing: 4) {
                    Text(shortWeekday(day))
                        .font(TerminalTheme.mono(10, weight: isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? TerminalTheme.accentOrange : TerminalTheme.dimText)

                    Text("\(calendar.component(.day, from: day))")
                        .font(TerminalTheme.mono(11, weight: isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? TerminalTheme.primaryText : TerminalTheme.dimText)

                    dayBar(log: log, isFuture: isFuture)
                        .frame(height: 8)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func dayBar(log: DayLog?, isFuture: Bool) -> some View {
        if isFuture {
            Color.clear
        } else if let log, log.totalSeconds > 0 {
            let entries = log.perBookSeconds.sorted { $0.value > $1.value }
            GeometryReader { geo in
                HStack(spacing: 1) {
                    ForEach(entries, id: \.key) { bookID, seconds in
                        let fraction = seconds / log.totalSeconds
                        let colorHex = booksByID[bookID]?.colorHex ?? BookAccentPalette.hexColors[0]
                        Rectangle()
                            .fill(Color(hex: colorHex))
                            .frame(width: max(2, geo.size.width * fraction))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
        } else {
            Color.clear
        }
    }

    private func weekDays(for offset: Int) -> [Date] {
        var mondayCal = calendar
        mondayCal.firstWeekday = 2
        let today = mondayCal.startOfDay(for: Date())
        let shifted = mondayCal.date(byAdding: .weekOfYear, value: offset, to: today) ?? today
        let comps = mondayCal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: shifted)
        let start = mondayCal.date(from: comps) ?? shifted
        return (0..<7).compactMap { mondayCal.date(byAdding: .day, value: $0, to: start) }
    }

    private func shortWeekday(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return String(formatter.string(from: date).prefix(3)).lowercased()
    }
}
