import InitBooksCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

public struct BooksTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings

    @Query(sort: \Book.dateAdded, order: .reverse) private var books: [Book]
    @Query(sort: \InitBooksCore.Category.sortOrder) private var categories: [InitBooksCore.Category]
    @Query private var dayLogs: [DayLog]
    @Query private var sessions: [ReadingSession]
    @Query private var streakStates: [StreakState]
    @Query private var quotes: [Quote]

    @State private var weekOffset = 0
    @State private var selectedMediaType: MediaType = .manhwa
    @Namespace private var mediaNamespace
    @State private var pinnedCollapsed = false
    @State private var timeMode: TimeFormatter.DisplayMode = .adaptive
    @State private var showImporter = false
    @State private var showSourceBrowser = false
    @State private var showLibrarySearch = false
    @State private var libraryQuery = ""
    @State private var librarySort: LibrarySortOption = .recent
    @State private var importError: String?
    @State private var activeBook: Book?
    @State private var shareImage: UIImage?
    @State private var moveTargetBook: Book?
    @State private var newCategoryName = ""
    @State private var selectedBookIDs: Set<UUID> = []
    @State private var updatedBookIDs: Set<UUID> = ChapterUpdateMonitor.booksWithUpdates()
    @State private var isManhwaGridMode = true
    @State private var isNovelGridMode = false
    @State private var updateStatusMessage: String?

    private var isGridLayout: Bool {
        (settings.isAdultMode || selectedMediaType == .manhwa) ? isManhwaGridMode : isNovelGridMode
    }

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                mediaTypeBar
                profileHeaderRow
                quoteStrip
                dateAndStreakRow

                WeekCalendarStripView(
                    weekOffset: $weekOffset,
                    dayLogs: dayLogs,
                    booksByID: Dictionary(books.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                )

                libraryHeader

                if showLibrarySearch {
                    LibrarySearchSortBar(query: $libraryQuery, sortOption: $librarySort)
                }

                if let continueBook = recentBook {
                    ContinueReadingStrip(book: continueBook) {
                        openBook(continueBook)
                    }
                }

                if let updateStatusMessage {
                    Text(updateStatusMessage)
                        .font(TerminalTheme.mono(11))
                        .foregroundStyle(TerminalTheme.accentOrange)
                }

                if !selectedBookIDs.isEmpty {
                    selectionActionBar
                }

                if filteredBooks.isEmpty {
                    emptyLibraryButton
                } else {
                    categorySections
                }
            }
            .onChange(of: selectedMediaType) { _, _ in
                selectedBookIDs.removeAll()
            }
            .padding(16)
        }
        .background(TerminalTheme.background)
        .refreshable {
            let res = await ChapterUpdateMonitor.checkAllSavedBooks(
                context: modelContext,
                sendNotifications: settings.chapterNotificationsEnabled
            )
            updatedBookIDs = ChapterUpdateMonitor.booksWithUpdates()
            updateStatusMessage = "checked \(res.checkedBooks): \(res.newChapters) new, \(res.unlockedChapters) unlocked"
        }
        .onAppear {
            updatedBookIDs = ChapterUpdateMonitor.booksWithUpdates()
        }
        .sheet(isPresented: $showSourceBrowser) {
            SourceBrowserView(mediaType: selectedMediaType) { book in
                openBook(book)
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.epub, .plainText],
            allowsMultipleSelection: true
        ) { result in
            handleImport(result)
        }
        .fullScreenCover(item: $activeBook) { book in
            if book.mediaType == .manhwa {
                ManhwaReaderView(book: book)
            } else {
                ReaderView(book: book)
            }
        }
        .sheet(isPresented: Binding(get: { shareImage != nil }, set: { if !$0 { shareImage = nil } })) {
            if let shareImage {
                ShareSheetView(items: [shareImage])
            }
        }
        .alert("Move to Category", isPresented: Binding(get: { moveTargetBook != nil }, set: { if !$0 { moveTargetBook = nil } })) {
            TextField("Category name (e.g. romance)", text: $newCategoryName)
            Button("Move") {
                if let book = moveTargetBook {
                    let target = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if !target.isEmpty {
                        book.categoryName = target
                        LibraryService.ensureCategoryExists(name: target, context: modelContext)
                        try? modelContext.save()
                    }
                }
                moveTargetBook = nil
                newCategoryName = ""
            }
            Button("Cancel", role: .cancel) { moveTargetBook = nil }
        }
        .alert("Import Error", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "")
        }
    }

    private var mediaTypeBar: some View {
        HStack(spacing: 20) {
            ForEach(MediaType.allCases, id: \.self) { type in
                let title = type == .novel ? "novels" : "manhwa"
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        selectedMediaType = type
                    }
                } label: {
                    VStack(spacing: 4) {
                        Text(title)
                            .font(TerminalTheme.mono(13, weight: selectedMediaType == type ? .bold : .regular))
                            .foregroundStyle(selectedMediaType == type ? TerminalTheme.primaryText : TerminalTheme.dimText)
                        if selectedMediaType == type {
                            Rectangle()
                                .fill(TerminalTheme.accentOrange)
                                .frame(height: 2)
                                .matchedGeometryEffect(id: "mediaUnderline", in: mediaNamespace)
                        } else {
                            Rectangle()
                                .fill(Color.clear)
                                .frame(height: 2)
                        }
                    }
                }
                .buttonStyle(.plain)

                if type != MediaType.allCases.last {
                    Text("|")
                        .font(TerminalTheme.mono(13))
                        .foregroundStyle(TerminalTheme.border)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var profileHeaderRow: some View {
        HStack {
            Text(settings.displayName)
                .font(TerminalTheme.mono(15, weight: .bold))
                .foregroundStyle(TerminalTheme.primaryText)
            Spacer()
            Button(action: shareQuoteCard) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14))
                    .foregroundStyle(TerminalTheme.dimText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share daily quote")
        }
    }

    private var quoteStrip: some View {
        let quote = QuoteService.dailyQuote(from: quotes)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "quote.opening")
                    .font(.system(size: 12))
                    .foregroundStyle(TerminalTheme.accentOrange)
                    .padding(.top, 2)

                Text(quote.text)
                    .font(TerminalTheme.mono(12))
                    .foregroundStyle(TerminalTheme.dimText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: shareQuoteCard) {
                    Image(systemName: "quote.closing")
                        .font(.system(size: 12))
                        .foregroundStyle(TerminalTheme.accentOrange)
                }
                .buttonStyle(.plain)
            }

            Text("— \(quote.author)")
                .font(TerminalTheme.mono(11))
                .foregroundStyle(TerminalTheme.dimText.opacity(0.85))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
        }
    }

    private var dateAndStreakRow: some View {
        let streak = streakStates.first ?? StreakState()
        let fmt = DateFormatter()
        fmt.dateFormat = "EEEE, d MMMM yyyy"
        let lightPurple = Color(hex: "#C4B5FD")
        let shieldBlue = Color(hex: "#58A6FF")

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.system(size: 12))
                    .foregroundStyle(lightPurple)
                Text(fmt.string(from: Date()))
                    .font(TerminalTheme.mono(13))
                    .foregroundStyle(lightPurple)
            }
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: "flame")
                        .font(.system(size: 13, weight: .medium))
                    Text("\(streak.current) days")
                }
                .foregroundStyle(TerminalTheme.accentOrange)

                Text("·")
                    .foregroundStyle(TerminalTheme.dimText)

                HStack(spacing: 4) {
                    Image(systemName: "shield")
                        .font(.system(size: 13, weight: .medium))
                    Text("\(streak.shieldsAvailable)")
                }
                .foregroundStyle(shieldBlue)
            }
            .font(TerminalTheme.mono(13, weight: .semibold))
        }
    }

    private var filteredBooks: [Book] {
        let base = books.filter { $0.isAdult == settings.isAdultMode && (settings.isAdultMode || $0.mediaType == selectedMediaType) }
        let q = libraryQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let searched = q.isEmpty ? base : base.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.author.localizedCaseInsensitiveContains(q)
        }
        switch librarySort {
        case .recent:
            return searched.sorted { ($0.lastReadAt ?? $0.dateAdded) > ($1.lastReadAt ?? $1.dateAdded) }
        case .progress:
            return searched.sorted { $0.progress > $1.progress }
        case .title:
            return searched.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .chaptersHigh:
            return searched.sorted {
                let c0 = LibraryService.loadChapterEntries(for: $0.id)?.count ?? 0
                let c1 = LibraryService.loadChapterEntries(for: $1.id)?.count ?? 0
                return c0 > c1
            }
        }
    }

    private var recentBook: Book? {
        books
            .filter { $0.isAdult == settings.isAdultMode && (settings.isAdultMode || $0.mediaType == selectedMediaType) && $0.lastReadAt != nil }
            .max { ($0.lastReadAt ?? .distantPast) < ($1.lastReadAt ?? .distantPast) }
    }

    private func openBook(_ book: Book) {
        ChapterUpdateMonitor.clearUpdatedFlag(for: book.id)
        updatedBookIDs.remove(book.id)
        activeBook = book
    }

    private var libraryHeader: some View {
        HStack(spacing: 12) {
            Text("library")
                .font(TerminalTheme.mono(13, weight: .semibold))
                .foregroundStyle(TerminalTheme.primaryText)

            Spacer()
            if !books.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { showLibrarySearch.toggle() }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(showLibrarySearch || !libraryQuery.isEmpty || librarySort != .recent ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                }
                .buttonStyle(.plain)
            }
            if !filteredBooks.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        if settings.isAdultMode || selectedMediaType == .manhwa {
                            isManhwaGridMode.toggle()
                        } else {
                            isNovelGridMode.toggle()
                        }
                    }
                } label: {
                    Image(systemName: isGridLayout ? "list.bullet" : "square.grid.2x2")
                        .font(.system(size: 13))
                        .foregroundStyle(TerminalTheme.dimText)
                }
                .buttonStyle(.plain)
            }
            Button {
                showSourceBrowser = true
            } label: {
                Text("browse")
                    .font(TerminalTheme.mono(12, weight: .semibold))
                    .foregroundStyle(TerminalTheme.dimText)
            }
            .buttonStyle(.plain)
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
        }
    }

    private var selectionActionBar: some View {
        HStack(spacing: 12) {
            Text("\(selectedBookIDs.count) selected")
                .font(TerminalTheme.mono(11, weight: .semibold))
                .foregroundStyle(TerminalTheme.primaryText)

            Spacer()

            Button("archive") {
                for book in books where selectedBookIDs.contains(book.id) {
                    book.categoryName = "archived"
                    book.isPinned = false
                }
                try? modelContext.save()
                selectedBookIDs.removeAll()
            }
            .font(TerminalTheme.mono(11, weight: .semibold))
            .foregroundStyle(TerminalTheme.dimText)

            Button("pin") {
                for book in books where selectedBookIDs.contains(book.id) {
                    book.isPinned.toggle()
                }
                try? modelContext.save()
                selectedBookIDs.removeAll()
            }
            .font(TerminalTheme.mono(11, weight: .semibold))
            .foregroundStyle(TerminalTheme.dimText)

            Button("delete") {
                let targets = books.filter { selectedBookIDs.contains($0.id) }
                for book in targets {
                    LibraryService.deleteBook(book, context: modelContext)
                }
                selectedBookIDs.removeAll()
            }
            .font(TerminalTheme.mono(11, weight: .bold))
            .foregroundStyle(TerminalTheme.accentOrange)

            Button("clear") {
                selectedBookIDs.removeAll()
            }
            .font(TerminalTheme.mono(11))
            .foregroundStyle(TerminalTheme.dimText)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.accentOrange, lineWidth: 1))
    }

    private var emptyLibraryButton: some View {
        Button {
            showImporter = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                Text("add")
                    .font(TerminalTheme.mono(13, weight: .semibold))
            }
            .foregroundStyle(TerminalTheme.accentOrange)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.clear)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(TerminalTheme.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var categorySections: some View {
        let pinned = filteredBooks.filter(\.isPinned)
        if !pinned.isEmpty {
            sectionView(
                title: "pinned",
                sectionBooks: pinned,
                isCollapsed: pinnedCollapsed,
                onToggle: { pinnedCollapsed.toggle() }
            )
        }

        let categoryNames = orderedCategoryNames()
        ForEach(categoryNames, id: \.self) { name in
            let sectionBooks = filteredBooks.filter { !$0.isPinned && $0.categoryName == name }
            if !sectionBooks.isEmpty {
                let cat = categories.first { $0.name == name }
                sectionView(
                    title: name,
                    sectionBooks: sectionBooks,
                    isCollapsed: cat?.isCollapsed ?? false,
                    onToggle: {
                        if let cat {
                            cat.isCollapsed.toggle()
                            try? modelContext.save()
                        }
                    }
                )
            }
        }
    }

    private func sectionView(
        title: String,
        sectionBooks: [Book],
        isCollapsed: Bool,
        onToggle: @escaping () -> Void
    ) -> some View {
        let todayLog = dayLogs.first { Calendar.current.isDateInToday($0.date) }
        let readCount = sectionBooks.filter { (todayLog?.perBookSeconds[$0.id] ?? 0) >= settings.dailyGoalSeconds }.count

        return VStack(alignment: .leading, spacing: 8) {
            TermHeader(title, trailing: "[\(readCount)/\(sectionBooks.count)]", isCollapsed: isCollapsed, onTap: onToggle)
            if !isCollapsed {
                if isGridLayout {
                    let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                    LazyVGrid(columns: cols, spacing: 10) {
                        ForEach(sectionBooks) { book in
                            let todaySecs = todayLog?.perBookSeconds[book.id] ?? 0
                            let bookStreak = StreakEngine.perBookStreak(bookID: book.id, dayLogs: dayLogs)

                            SavedBookGridCard(
                                book: book,
                                readToday: todaySecs >= settings.dailyGoalSeconds,
                                isSelected: selectedBookIDs.contains(book.id),
                                hasUpdate: updatedBookIDs.contains(book.id),
                                bookStreak: bookStreak,
                                onOpen: {
                                    if selectedBookIDs.isEmpty {
                                        openBook(book)
                                    } else if selectedBookIDs.contains(book.id) {
                                        selectedBookIDs.remove(book.id)
                                    } else {
                                        selectedBookIDs.insert(book.id)
                                    }
                                },
                                onToggleSelect: {
                                    if selectedBookIDs.contains(book.id) {
                                        selectedBookIDs.remove(book.id)
                                    } else {
                                        selectedBookIDs.insert(book.id)
                                    }
                                }
                            )
                            .contextMenu { bookContextMenu(for: book) }
                        }
                    }
                } else {
                    ForEach(sectionBooks) { book in
                        let todaySecs = todayLog?.perBookSeconds[book.id] ?? 0
                        let totalSecs = sessions.filter { $0.bookID == book.id }.reduce(0) { $0 + $1.duration }
                        let bookStreak = StreakEngine.perBookStreak(bookID: book.id, dayLogs: dayLogs)

                        BookRowView(
                            book: book,
                            readToday: todaySecs >= settings.dailyGoalSeconds,
                            isSelected: selectedBookIDs.contains(book.id),
                            hasUpdate: updatedBookIDs.contains(book.id),
                            bookStreak: bookStreak,
                            totalBookSeconds: totalSecs,
                            timeMode: timeMode,
                            onToggleSelect: {
                                if selectedBookIDs.contains(book.id) {
                                    selectedBookIDs.remove(book.id)
                                } else {
                                    selectedBookIDs.insert(book.id)
                                }
                            },
                            onOpen: {
                                if selectedBookIDs.isEmpty {
                                    openBook(book)
                                } else if selectedBookIDs.contains(book.id) {
                                    selectedBookIDs.remove(book.id)
                                } else {
                                    selectedBookIDs.insert(book.id)
                                }
                            },
                            onToggleTimeMode: {
                                timeMode = (timeMode == .adaptive) ? .exact : .adaptive
                            }
                        )
                        .contextMenu { bookContextMenu(for: book) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func bookContextMenu(for book: Book) -> some View {
        Button(book.isPinned ? "Unpin" : "Pin") {
            book.isPinned.toggle()
            try? modelContext.save()
        }
        if book.sourceURLString != nil {
            Button("Check Updates") {
                Task {
                    updateStatusMessage = "checking \(book.title)..."
                    let res = await ChapterUpdateMonitor.checkBook(book, sendNotifications: settings.chapterNotificationsEnabled)
                    if res.newChapters == 0 && res.unlockedChapters == 0 {
                        updateStatusMessage = "\(book.title): up to date."
                    } else {
                        updateStatusMessage = "\(book.title): +\(res.newChapters) new, \(res.unlockedChapters) unlocked."
                    }
                }
            }
        }
        Button("Move Category") {
            newCategoryName = book.categoryName
            moveTargetBook = book
        }
        Button("Delete", role: .destructive) {
            LibraryService.deleteBook(book, context: modelContext)
        }
    }

    private func orderedCategoryNames() -> [String] {
        var names = categories.map(\.name)
        for book in filteredBooks where !book.isPinned && !names.contains(book.categoryName) {
            names.append(book.categoryName)
        }
        return names
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                do {
                    _ = try LibraryService.importFile(from: url, context: modelContext, existingBooksCount: books.count)
                } catch {
                    importError = error.localizedDescription
                }
            }
        case .failure(let error):
            importError = error.localizedDescription
        }
    }

    @MainActor
    private func shareQuoteCard() {
        let quote = QuoteService.dailyQuote(from: quotes)
        shareImage = QuoteShareCardView(quote: quote).renderImage()
    }
}

public struct ShareSheetView: UIViewControllerRepresentable {
    public let items: [Any]
    public init(items: [Any]) { self.items = items }
    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
