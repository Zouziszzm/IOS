import InitBooksCore
import SwiftData
import SwiftUI

/// Multi-source novel browser unifying AsuraScans, Gutendex, and Standard Ebooks Atom/OPDS feeds.
public struct NovelCatalogBrowserView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @Query private var books: [Book]

    public let onChallenge: (URL) -> Void
    public let onOpenSavedBook: ((Book) -> Void)?

    @State private var items: [NovelCatalogItem] = []
    @State private var selectedIDs: Set<String> = []
    @State private var scheduledNotifyIDs: Set<String> = []
    @State private var searchQuery = ""
    @State private var customSeriesURL = ""

    @State private var showSources = false
    @State private var showSearch = false
    @State private var showFilters = false
    @State private var showDebug = false
    @State private var showURLInput = false
    @State private var debugLogs: [String] = []

    @State private var selectedSort: ManhwaSortOption = .popular
    @State private var selectedChapterFilter: ManhwaChapterFilter = .all
    @State private var selectedStatuses: Set<String> = []
    @State private var selectedGenres: Set<String> = []

    @State private var currentPage = 1
    @State private var hasNextPage = true
    @State private var loadGeneration = 0
    @State private var isGridMode = true
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var statusMessage: String?
    @State private var externalFallbackURL: URL?
    @State private var popupItem: NovelCatalogItem?
    @State private var inspectedSeries: AsuraSeries?
    @FocusState private var isSearchFocused: Bool

    private var hasActiveFilters: Bool {
        selectedSort != .popular || selectedChapterFilter != .all || !selectedStatuses.isEmpty || !selectedGenres.isEmpty
    }

    public init(onChallenge: @escaping (URL) -> Void, onOpenSavedBook: ((Book) -> Void)? = nil) {
        self.onChallenge = onChallenge
        self.onOpenSavedBook = onOpenSavedBook
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showSources {
                sourceChipsRow.transition(.move(edge: .top).combined(with: .opacity))
            }
            toolbarRow
            if showSearch { searchBar.transition(.opacity) }
            if showURLInput { urlInputBar }
            if showFilters {
                ManhwaMultiFilterBar(
                    selectedSort: $selectedSort,
                    selectedChapterFilter: $selectedChapterFilter,
                    selectedStatuses: $selectedStatuses,
                    selectedGenres: $selectedGenres,
                    availableGenres: availableGenres,
                    onServerFilterChanged: {
                        Task { await loadCatalog(query: searchQuery.isEmpty ? nil : searchQuery, resetPage: true) }
                    },
                    onClearAll: {
                        selectedSort = .popular
                        selectedChapterFilter = .all
                        selectedStatuses.removeAll()
                        selectedGenres.removeAll()
                        Task { await loadCatalog(query: searchQuery.isEmpty ? nil : searchQuery, resetPage: true) }
                    }
                )
            }
            if showDebug {
                ManhwaDebugPanel(
                    logs: debugLogs,
                    activeSummary: "novel sources: \(settings.selectedNovelSources.map(\.rawValue).joined(separator: ", ")) · page \(currentPage)"
                ) {
                    Task { debugLogs = await RateLimitedHTTPClient.shared.getLogs() }
                }
            }
            if let statusMessage {
                HStack(spacing: 8) {
                    Text(statusMessage)
                        .font(TerminalTheme.mono(11))
                        .foregroundStyle(TerminalTheme.accentOrange)
                    if let externalFallbackURL {
                        Button("open Safari") { onChallenge(externalFallbackURL) }
                            .font(TerminalTheme.mono(11, weight: .bold))
                            .foregroundStyle(TerminalTheme.accentOrange)
                            .buttonStyle(.plain)
                    }
                }
            }
            if !selectedIDs.isEmpty {
                HStack {
                    Text("\(selectedIDs.count) selected")
                        .font(TerminalTheme.mono(11, weight: .semibold))
                        .foregroundStyle(TerminalTheme.primaryText)
                    Spacer()
                    Button("clear") { selectedIDs.removeAll() }
                        .font(TerminalTheme.mono(11))
                        .foregroundStyle(TerminalTheme.dimText)
                    Button("add") { Task { await batchImportSelected() } }
                        .font(TerminalTheme.mono(11, weight: .bold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.accentOrange, lineWidth: 1))
            }

            catalogBody
        }
        .task { if items.isEmpty { await loadCatalog(query: nil) } }
        .sheet(item: $popupItem) { item in popupSheet(for: item) }
        .sheet(item: Binding(
            get: { inspectedSeries.map { NovelSeriesWrapper(series: $0) } },
            set: { inspectedSeries = $0?.series }
        )) { wrapper in
            AsuraSeriesDetailView(
                series: wrapper.series,
                scheduledNotifyIDs: $scheduledNotifyIDs,
                onImportAllOpen: { Task { await importFullAsuraSeries(wrapper.series) } },
                onImportChapter: { ch in Task { await importSingleAsuraChapter(series: wrapper.series, chapter: ch) } }
            )
        }
    }

    @ViewBuilder
    private var catalogBody: some View {
        if isLoading && items.isEmpty {
            ScrollView {
                if isGridMode { ManhwaSkeletonGrid(count: 9) } else { ManhwaSkeletonList(count: 6) }
            }
        } else if displayedItems.isEmpty {
            Spacer()
            VStack(spacing: 10) {
                Text("no novels found")
                    .font(TerminalTheme.mono(12))
                    .foregroundStyle(TerminalTheme.dimText)
                HStack(spacing: 12) {
                    if hasActiveFilters || !searchQuery.isEmpty {
                        Button("clear filters") {
                            searchQuery = ""
                            selectedSort = .popular
                            selectedChapterFilter = .all
                            selectedStatuses.removeAll()
                            selectedGenres.removeAll()
                            Task { await loadCatalog(query: nil, resetPage: true) }
                        }
                        .font(TerminalTheme.mono(11, weight: .semibold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                        .buttonStyle(.plain)
                    }
                    Button("retry") { Task { await loadCatalog(query: searchQuery.isEmpty ? nil : searchQuery, resetPage: true) } }
                        .font(TerminalTheme.mono(11, weight: .semibold))
                        .foregroundStyle(TerminalTheme.dimText)
                        .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)
            Spacer()
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    if isGridMode { gridContent } else { listContent }
                    if isLoadingMore {
                        if isGridMode { ManhwaSkeletonGrid(count: 3) } else { ManhwaSkeletonList(count: 2) }
                    } else if hasNextPage {
                        Color.clear.frame(height: 16).onAppear { Task { await loadNextPage() } }
                    } else if !items.isEmpty {
                        Text("— end of catalog —")
                            .font(TerminalTheme.mono(10))
                            .foregroundStyle(TerminalTheme.dimText.opacity(0.7))
                            .padding(.vertical, 8)
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private var toolbarRow: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showSources.toggle()
                    if showSources { showSearch = false; isSearchFocused = false }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "square.stack.3d.up").font(.system(size: 11))
                    Text("sources (\(settings.selectedNovelSources.count))")
                        .font(TerminalTheme.mono(11, weight: .semibold))
                }
                .foregroundStyle(showSources ? TerminalTheme.accentOrange : TerminalTheme.primaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .overlay(CornerBracketsShape(length: 5).stroke(showSources ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Spacer()

            iconButton("link", active: showURLInput) {
                withAnimation(.easeInOut(duration: 0.15)) { showURLInput.toggle() }
            }
            iconButton("magnifyingglass", active: showSearch || !searchQuery.isEmpty) {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showSearch.toggle()
                    if showSearch { showSources = false; isSearchFocused = true } else { isSearchFocused = false }
                }
            }
            iconButton("line.3.horizontal.decrease", active: showFilters || hasActiveFilters) {
                withAnimation(.easeInOut(duration: 0.15)) { showFilters.toggle() }
            }
            iconButton("ladybug", active: showDebug) {
                withAnimation(.easeInOut(duration: 0.15)) { showDebug.toggle() }
                Task { debugLogs = await RateLimitedHTTPClient.shared.getLogs() }
            }
            iconButton(isGridMode ? "list.bullet" : "square.grid.2x2", active: true) {
                withAnimation(.easeInOut(duration: 0.15)) { isGridMode.toggle() }
            }
        }
    }

    private func iconButton(_ systemName: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13))
                .foregroundStyle(active ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                .padding(7)
                .overlay(CornerBracketsShape(length: 5).stroke(active ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var sourceChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(NovelSourceOption.onlineCases) { option in
                    let active = settings.selectedNovelSources.contains(option)
                    Button {
                        settings.toggleNovelSource(option)
                        Task { await loadCatalog(query: searchQuery.isEmpty ? nil : searchQuery, resetPage: true) }
                    } label: {
                        HStack(spacing: 5) {
                            TermCheckbox(isChecked: active, accentColor: TerminalTheme.accentOrange)
                            Text(option.rawValue)
                                .font(TerminalTheme.mono(11, weight: active ? .bold : .regular))
                                .foregroundStyle(active ? TerminalTheme.primaryText : TerminalTheme.dimText)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .overlay(CornerBracketsShape(length: 4).stroke(active ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            TextField("search novels...", text: $searchQuery)
                .font(TerminalTheme.mono(12))
                .foregroundStyle(TerminalTheme.primaryText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($isSearchFocused)
                .padding(8)
                .overlay(CornerBracketsShape(length: 6).stroke(TerminalTheme.border, lineWidth: 1))
                .onSubmit {
                    isSearchFocused = false
                    Task { await loadCatalog(query: searchQuery, resetPage: true) }
                }

            Button {
                isSearchFocused = false
                Task { await loadCatalog(query: searchQuery, resetPage: true) }
            } label: {
                Text("go")
                    .font(TerminalTheme.mono(11, weight: .bold))
                    .foregroundStyle(TerminalTheme.accentOrange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.accentOrange, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private var urlInputBar: some View {
        HStack(spacing: 8) {
            TextField("https://asurascans.com/novels/...", text: $customSeriesURL)
                .font(TerminalTheme.mono(11))
                .foregroundStyle(TerminalTheme.primaryText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(7)
                .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
            Button("open") {
                if let url = URL(string: customSeriesURL.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    Task { await openAsuraSeries(url: url) }
                }
            }
            .font(TerminalTheme.mono(11, weight: .bold))
            .foregroundStyle(TerminalTheme.accentOrange)
            .buttonStyle(.plain)
        }
    }

    private var availableGenres: [String] {
        let all = Set(items.flatMap { $0.summary.genres.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } }.filter { !$0.isEmpty })
        return all.sorted()
    }

    private var savedBooksByURL: [String: Book] {
        Dictionary(books.compactMap { b in b.sourceURLString.map { ($0, b) } }, uniquingKeysWith: { first, _ in first })
    }

    private var displayedItems: [NovelCatalogItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = items.filter { item in
            let matchesStatus = selectedStatuses.isEmpty || selectedStatuses.contains(item.summary.status.lowercased())
            let itemGenres = Set(item.summary.genres.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
            let matchesGenre = selectedGenres.isEmpty || selectedGenres.isSubset(of: itemGenres)
            let matchesChapters: Bool = {
                switch selectedChapterFilter {
                case .all: return true
                case .unlockedOnly: return !item.summary.hasLockedChapters
                case .min20, .min50, .min100:
                    guard let min = selectedChapterFilter.minCount,
                          let count = item.summary.numericLatestChapter else { return false }
                    return count >= min
                }
            }()
            let matchesSearch = q.isEmpty
                || item.summary.title.localizedCaseInsensitiveContains(q)
                || item.summary.description.localizedCaseInsensitiveContains(q)
                || item.author.localizedCaseInsensitiveContains(q)
            return matchesStatus && matchesGenre && matchesChapters && matchesSearch
        }

        switch selectedSort {
        case .popular, .latest:
            return filtered
        case .title:
            return filtered.sorted { $0.summary.title.localizedCaseInsensitiveCompare($1.summary.title) == .orderedAscending }
        case .chaptersHigh:
            return filtered.sorted { a, b in
                switch (a.summary.numericLatestChapter, b.summary.numericLatestChapter) {
                case let (x?, y?) where x != y: return x > y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.summary.title < b.summary.title
                }
            }
        case .chaptersLow:
            return filtered.sorted { a, b in
                switch (a.summary.numericLatestChapter, b.summary.numericLatestChapter) {
                case let (x?, y?) where x != y: return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.summary.title < b.summary.title
                }
            }
        }
    }

    private var gridContent: some View {
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        let list = displayedItems
        let triggerIdx = max(0, list.count - 4)
        let savedMap = savedBooksByURL

        return LazyVGrid(columns: cols, spacing: 10) {
            ForEach(Array(list.enumerated()), id: \.element.id) { idx, item in
                let isSelected = selectedIDs.contains(item.id)
                let isSaved = savedMap[item.summary.seriesURL.absoluteString] != nil
                VStack(alignment: .leading, spacing: 4) {
                    ZStack(alignment: .topLeading) {
                        RemoteImageView(url: item.summary.coverURL, contentMode: .fill)
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 145, maxHeight: 145)
                            .clipped()
                        HStack(alignment: .top, spacing: 2) {
                            Text(item.source.rawValue)
                                .font(TerminalTheme.mono(8, weight: .bold))
                                .foregroundStyle(TerminalTheme.primaryText)
                                .lineLimit(1)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(TerminalTheme.background.opacity(0.85))
                            Spacer(minLength: 2)
                            ManhwaChapterBadge(
                                latestChapter: item.summary.latestChapter,
                                latestUnlockedChapter: item.summary.latestUnlockedChapter
                            )
                        }
                        .padding(4)
                        if isSaved {
                            VStack { Spacer(); HStack { Text("saved").font(TerminalTheme.mono(7, weight: .bold)).foregroundStyle(Color(hex: "#C4B5FD")).padding(.horizontal, 4).padding(.vertical, 1).background(TerminalTheme.background.opacity(0.9)); Spacer() } }.padding(4)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(isSelected ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: isSelected ? 2 : 1))
                    Text(item.summary.title)
                        .font(TerminalTheme.mono(10, weight: .medium))
                        .foregroundStyle(TerminalTheme.primaryText)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if selectedIDs.isEmpty { popupItem = item } else { toggleSelection(item.id) }
                }
                .onLongPressGesture { toggleSelection(item.id) }
                .onAppear { if idx >= triggerIdx { Task { await loadNextPage() } } }
            }
        }
    }

    private var listContent: some View {
        let list = displayedItems
        let triggerIdx = max(0, list.count - 4)
        return LazyVStack(spacing: 8) {
            ForEach(Array(list.enumerated()), id: \.element.id) { idx, item in
                let isSelected = selectedIDs.contains(item.id)
                HStack(alignment: .top, spacing: 10) {
                    RemoteImageView(url: item.summary.coverURL, contentMode: .fill)
                        .frame(width: 54, height: 76)
                        .clipped()
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(TerminalTheme.border, lineWidth: 1))
                    VStack(alignment: .leading, spacing: 4) {
                        let chTag = item.summary.latestChapter.map { " · ch \($0)" } ?? ""
                        Text("[\(item.source.rawValue)\(chTag)] \(item.summary.title)")
                            .font(TerminalTheme.mono(12, weight: .bold))
                            .foregroundStyle(TerminalTheme.primaryText)
                            .lineLimit(2)
                        if !item.summary.description.isEmpty {
                            Text(item.summary.description)
                                .font(TerminalTheme.mono(10))
                                .foregroundStyle(TerminalTheme.dimText)
                                .lineLimit(2)
                        }
                    }
                    Spacer()
                }
                .padding(8)
                .contentShape(Rectangle())
                .onTapGesture { if selectedIDs.isEmpty { popupItem = item } else { toggleSelection(item.id) } }
                .onLongPressGesture { toggleSelection(item.id) }
                .onAppear { if idx >= triggerIdx { Task { await loadNextPage() } } }
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(isSelected ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: isSelected ? 1.5 : 1))
            }
        }
    }

    private func popupSheet(for item: NovelCatalogItem) -> some View {
        let savedBook = savedBooksByURL[item.summary.seriesURL.absoluteString]
        return ManhwaDetailPopupSheet(
            sourceName: item.source.rawValue,
            summary: item.summary,
            isSelected: selectedIDs.contains(item.id),
            isAlreadySaved: savedBook != nil,
            onToggleSelect: { toggleSelection(item.id) },
            onOpenInReader: savedBook.map { b in { popupItem = nil; onOpenSavedBook?(b) } },
            onClose: { popupItem = nil },
            onDetailResolved: { _ in }
        )
    }

    private func toggleSelection(_ id: String) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
    }

    private func loadCatalog(query: String?, resetPage: Bool = false) async {
        if resetPage { currentPage = 1 }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        isLoadingMore = false
        hasNextPage = true
        statusMessage = nil
        externalFallbackURL = nil
        defer { if loadGeneration == generation { isLoading = false } }

        let (batch, errors, fallback) = await fetchPage(page: currentPage, query: query)
        guard loadGeneration == generation else { return }
        var seen = Set<String>()
        let unique = batch.filter { seen.insert($0.id).inserted }
        items = unique
        hasNextPage = !unique.isEmpty
        externalFallbackURL = fallback
        if !errors.isEmpty { statusMessage = errors.joined(separator: " · ") }
        if showDebug { debugLogs = await RateLimitedHTTPClient.shared.getLogs() }
    }

    private func loadNextPage() async {
        guard !isLoading, !isLoadingMore, hasNextPage else { return }
        let generation = loadGeneration
        let nextPage = currentPage + 1
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        isLoadingMore = true
        defer { if loadGeneration == generation { isLoadingMore = false } }

        let (batch, _, _) = await fetchPage(page: nextPage, query: q.isEmpty ? nil : q)
        guard loadGeneration == generation else { return }
        var seen = Set(items.map(\.id))
        let fresh = batch.filter { seen.insert($0.id).inserted }
        if fresh.isEmpty {
            hasNextPage = false
        } else {
            currentPage = nextPage
            items.append(contentsOf: fresh)
        }
        if showDebug { debugLogs = await RateLimitedHTTPClient.shared.getLogs() }
    }

    private func fetchPage(page: Int, query: String?) async -> ([NovelCatalogItem], [String], URL?) {
        let sources = settings.selectedNovelSources
        var merged: [NovelCatalogItem] = []
        var errors: [String] = []
        var challengeFallback: URL?

        await withTaskGroup(of: (NovelSourceOption, [NovelCatalogItem], String?, URL?).self) { group in
            for src in sources {
                group.addTask {
                    do {
                        switch src {
                        case .asuraScans:
                            let list = try await AsuraScansService.fetchNovelCatalog(page: page)
                            return (src, list.map { NovelCatalogItem(source: src, author: "AsuraScans", epubURL: nil, summary: $0) }, nil, nil)
                        case .gutendex:
                            let list = try await GutendexService.fetchNovelCatalog(query: query, page: page)
                            let mapped = list.compactMap { b -> NovelCatalogItem? in
                                guard let epubURL = b.epubURL else { return nil }
                                let s = AsuraNovelSummary(title: b.title, description: b.summary, coverURL: b.coverURL, seriesURL: epubURL, status: "completed", genres: b.genres)
                                return NovelCatalogItem(source: src, author: b.author, epubURL: epubURL, summary: s)
                            }
                            return (src, mapped, nil, nil)
                        case .opdsCatalog:
                            guard page == 1 else { return (src, [], nil, nil) }
                            let list = try await OPDSCatalogService.fetchCatalog()
                            let mapped = list.compactMap { e -> NovelCatalogItem? in
                                guard let epubURL = e.epubURL else { return nil }
                                let s = AsuraNovelSummary(title: e.title, description: e.summary, coverURL: e.coverURL, seriesURL: epubURL, status: "completed", genres: e.genres)
                                return NovelCatalogItem(source: src, author: e.author, epubURL: epubURL, summary: s)
                            }
                            return (src, mapped, nil, nil)
                        case .localFiles, .mangaDex:
                            return (src, [], nil, nil)
                        }
                    } catch SourceFetchError.challengeDetected(let blocked) {
                        return (src, [], "\(src.rawValue): verification required", blocked)
                    } catch {
                        return (src, [], "\(src.rawValue): \(error.localizedDescription)", nil)
                    }
                }
            }
            for await (_, list, err, fallback) in group {
                merged.append(contentsOf: list)
                if let err { errors.append(err) }
                if let fallback { challengeFallback = fallback }
            }
        }
        return (merged, errors, challengeFallback)
    }

    private func batchImportSelected() async {
        let targets = items.filter { selectedIDs.contains($0.id) }
        guard !targets.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        let existingURLs = Set(books.compactMap(\.sourceURLString))
        var imported = 0
        var skipped = 0

        for (idx, item) in targets.enumerated() {
            if existingURLs.contains(item.summary.seriesURL.absoluteString) {
                skipped += 1
                continue
            }
            statusMessage = "adding \(idx + 1)/\(targets.count): \(item.summary.title)..."
            if let epubURL = item.epubURL {
                if let data = try? await RateLimitedHTTPClient.shared.fetchData(url: epubURL, cacheTTL: 86_400),
                   let book = try? LibraryService.importEPUBData(data, fallbackTitle: item.summary.title, context: modelContext, existingBooksCount: books.count + imported) {
                    book.sourceURLString = epubURL.absoluteString
                    book.coverURLString = item.summary.coverURL?.absoluteString
                    book.summary = item.summary.description
                    try? modelContext.save()
                    imported += 1
                }
            } else if let series = try? await AsuraScansService.fetchSeries(url: item.summary.seriesURL) {
                let entries = series.chapters.map {
                    StoredChapterEntry(title: $0.title, urlString: $0.url.absoluteString, content: nil, isLocked: $0.isCurrentlyLocked(), unlocksAt: $0.unlocksAt)
                }
                if settings.chapterNotificationsEnabled {
                    await NotificationService.scheduleUnlockNotifications(for: series.title, entries: entries)
                }
                _ = try? LibraryService.importAsuraNovel(title: item.summary.title, author: "AsuraScans", seriesURLString: item.summary.seriesURL.absoluteString, coverURLString: item.summary.coverURL?.absoluteString, summary: item.summary.description, entries: entries, categoryName: "asura", mediaType: .novel, context: modelContext, existingBooksCount: books.count + imported)
                imported += 1
            } else {
                _ = try? LibraryService.importAsuraNovel(title: item.summary.title, author: "AsuraScans", seriesURLString: item.summary.seriesURL.absoluteString, coverURLString: item.summary.coverURL?.absoluteString, summary: item.summary.description, entries: [], categoryName: "asura", mediaType: .novel, context: modelContext, existingBooksCount: books.count + imported)
                imported += 1
            }
        }
        selectedIDs.removeAll()
        statusMessage = skipped > 0 ? "Added \(imported) novel(s) (\(skipped) already saved)." : "Added \(imported) novel(s)."
    }

    private func openAsuraSeries(url: URL) async {
        isLoading = true
        defer { isLoading = false }
        do { inspectedSeries = try await AsuraScansService.fetchSeries(url: url) }
        catch SourceFetchError.challengeDetected(let blocked) { externalFallbackURL = blocked; statusMessage = "Verification required." }
        catch { statusMessage = error.localizedDescription }
    }

    private func importFullAsuraSeries(_ series: AsuraSeries) async {
        let entries = series.chapters.map {
            StoredChapterEntry(title: $0.title, urlString: $0.url.absoluteString, content: nil, isLocked: $0.isCurrentlyLocked(), unlocksAt: $0.unlocksAt)
        }
        if settings.chapterNotificationsEnabled {
            await NotificationService.scheduleUnlockNotifications(for: series.title, entries: entries)
        }
        _ = try? LibraryService.importAsuraNovel(title: series.title, seriesURLString: series.url.absoluteString, coverURLString: series.coverURL?.absoluteString, summary: series.description, entries: entries, categoryName: "asura", mediaType: .novel, context: modelContext, existingBooksCount: books.count)
        statusMessage = "Added \(series.title)."
    }

    private func importSingleAsuraChapter(series: AsuraSeries, chapter: AsuraChapter) async {
        if let text = try? await AsuraScansService.fetchOpenChapterText(chapter: chapter) {
            _ = try? LibraryService.importTextBook(title: "\(series.title) - \(chapter.title)", author: "AsuraScans", text: text, categoryName: "asura", context: modelContext, existingBooksCount: books.count)
            statusMessage = "Imported \(chapter.title)."
        }
    }
}

private struct NovelCatalogItem: Identifiable {
    let source: NovelSourceOption
    let author: String
    let epubURL: URL?
    let summary: AsuraNovelSummary
    var id: String { "\(source.rawValue)-\(summary.id)" }
}

private struct NovelSeriesWrapper: Identifiable {
    let series: AsuraSeries
    var id: String { series.url.absoluteString }
}
