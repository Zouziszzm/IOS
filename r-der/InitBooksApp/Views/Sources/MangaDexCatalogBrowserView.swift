import InitBooksCore
import SwiftData
import SwiftUI

/// Multi-source Manhwa browser supporting MangaDex, FlameComics, WeebCentral, and AsuraScans.
public struct MangaDexCatalogBrowserView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @Query private var books: [Book]

    @State private var items: [ManhwaCatalogItem] = []
    @State private var selectedIDs: Set<String> = []
    @State private var searchQuery = ""
    @State private var showSources = false
    @State private var showSearch = false
    @State private var showFilters = false
    @State private var showDebug = false
    @State private var debugLogs: [String] = []
    @State private var selectedSort: ManhwaSortOption = .popular
    @State private var selectedChapterFilter: ManhwaChapterFilter = .all
    @State private var selectedStatuses: Set<String> = []
    @State private var selectedGenres: Set<String> = []
    @State private var currentPage = 1
    @State private var hasNextPage = true
    @State private var loadGeneration = 0
    @State private var enrichTask: Task<Void, Never>?
    @State private var isGridMode = true
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var statusMessage: String?
    @State private var popupItem: ManhwaCatalogItem?
    @FocusState private var isSearchFocused: Bool

    public var onOpenSavedBook: ((Book) -> Void)?

    private var hasActiveFilters: Bool {
        selectedSort != .popular || selectedChapterFilter != .all || !selectedStatuses.isEmpty || !selectedGenres.isEmpty
    }

    public init(onOpenSavedBook: ((Book) -> Void)? = nil) {
        self.onOpenSavedBook = onOpenSavedBook
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showSources {
                sourceChipsRow
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            toolbarRow

            if showSearch {
                searchBar
                    .transition(.opacity)
            }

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
                    activeSummary: "sources: \(settings.selectedManhwaSources.map(\.rawValue).joined(separator: ", ")) · page \(currentPage)"
                ) {
                    Task { debugLogs = await RateLimitedHTTPClient.shared.getLogs() }
                }
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(TerminalTheme.mono(11))
                    .foregroundStyle(TerminalTheme.accentOrange)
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

            if isLoading && items.isEmpty {
                ScrollView {
                    if isGridMode { ManhwaSkeletonGrid(count: 9) } else { ManhwaSkeletonList(count: 6) }
                }
            } else if displayedItems.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Text("no manhwa found")
                        .font(TerminalTheme.mono(12))
                        .foregroundStyle(TerminalTheme.dimText)
                    HStack(spacing: 10) {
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
                        Button("retry") {
                            Task { await loadCatalog(query: searchQuery.isEmpty ? nil : searchQuery, resetPage: true) }
                        }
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
                            Color.clear
                                .frame(height: 16)
                                .onAppear { Task { await loadNextPage() } }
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
        .task {
            if items.isEmpty { await loadCatalog(query: nil) }
        }
        .sheet(item: $popupItem) { item in
            popupSheet(for: item)
        }
    }

    private var toolbarRow: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showSources.toggle()
                    if showSources {
                        showSearch = false
                        isSearchFocused = false
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.stack.3d.up")
                        .font(.system(size: 11))
                    Text("sources (\(settings.selectedManhwaSources.count))")
                        .font(TerminalTheme.mono(11, weight: .semibold))
                }
                .foregroundStyle(showSources ? TerminalTheme.accentOrange : TerminalTheme.primaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .overlay(CornerBracketsShape(length: 5).stroke(
                    showSources ? TerminalTheme.accentOrange : TerminalTheme.border,
                    lineWidth: 1
                ))
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showSearch.toggle()
                    if showSearch {
                        showSources = false
                        isSearchFocused = true
                    } else {
                        isSearchFocused = false
                    }
                }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundStyle(showSearch || !searchQuery.isEmpty ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                    .padding(7)
                    .overlay(CornerBracketsShape(length: 5).stroke(
                        showSearch ? TerminalTheme.accentOrange : TerminalTheme.border,
                        lineWidth: 1
                    ))
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showFilters.toggle() }
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 13))
                    .foregroundStyle(showFilters || hasActiveFilters ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                    .padding(7)
                    .overlay(CornerBracketsShape(length: 5).stroke(
                        showFilters ? TerminalTheme.accentOrange : TerminalTheme.border,
                        lineWidth: 1
                    ))
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showDebug.toggle() }
                Task { debugLogs = await RateLimitedHTTPClient.shared.getLogs() }
            } label: {
                Image(systemName: "ladybug")
                    .font(.system(size: 13))
                    .foregroundStyle(showDebug ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                    .padding(7)
                    .overlay(CornerBracketsShape(length: 5).stroke(
                        showDebug ? TerminalTheme.accentOrange : TerminalTheme.border,
                        lineWidth: 1
                    ))
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.15)) { isGridMode.toggle() }
            } label: {
                Image(systemName: isGridMode ? "list.bullet" : "square.grid.2x2")
                    .font(.system(size: 13))
                    .foregroundStyle(TerminalTheme.accentOrange)
                    .padding(7)
                    .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            TextField("search manhwa...", text: $searchQuery)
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

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                    Task { await loadCatalog(query: nil, resetPage: true) }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12))
                        .foregroundStyle(TerminalTheme.dimText)
                        .padding(7)
                        .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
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

    private var sourceChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ManhwaSourceOption.allCases) { option in
                    let active = settings.selectedManhwaSources.contains(option)
                    Button {
                        settings.toggleManhwaSource(option)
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

    private var availableGenres: [String] {
        let all = Set(items.flatMap { $0.summary.genres.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } }.filter { !$0.isEmpty })
        return all.sorted()
    }

    private var savedBooksByURL: [String: Book] {
        Dictionary(
            books.compactMap { b in b.sourceURLString.map { ($0, b) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private var displayedItems: [ManhwaCatalogItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = items.filter { item in
            let itemStatus = item.summary.status.lowercased()
            let matchesStatus = selectedStatuses.isEmpty || selectedStatuses.contains(itemStatus)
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
                            VStack {
                                Spacer()
                                HStack {
                                    Text("saved")
                                        .font(TerminalTheme.mono(7, weight: .bold))
                                        .foregroundStyle(Color(hex: "#C4B5FD"))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(TerminalTheme.background.opacity(0.9))
                                    Spacer()
                                }
                            }
                            .padding(4)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(isSelected ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: isSelected ? 2 : 1)
                    )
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
                .onAppear {
                    if idx >= triggerIdx { Task { await loadNextPage() } }
                }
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
                .onTapGesture {
                    if selectedIDs.isEmpty { popupItem = item } else { toggleSelection(item.id) }
                }
                .onLongPressGesture { toggleSelection(item.id) }
                .onAppear {
                    if idx >= triggerIdx { Task { await loadNextPage() } }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(isSelected ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: isSelected ? 1.5 : 1)
                )
            }
        }
    }

    private func popupSheet(for item: ManhwaCatalogItem) -> some View {
        let savedBook = savedBooksByURL[item.summary.seriesURL.absoluteString]
        return ManhwaDetailPopupSheet(
            sourceName: item.source.rawValue,
            summary: item.summary,
            isSelected: selectedIDs.contains(item.id),
            isAlreadySaved: savedBook != nil,
            onToggleSelect: { toggleSelection(item.id) },
            onOpenInReader: savedBook.map { book in
                {
                    popupItem = nil
                    onOpenSavedBook?(book)
                }
            },
            onClose: { popupItem = nil },
            onDetailResolved: { detail in
                applyDetail(detail, to: item.id)
            }
        )
        .onAppear { enrichTask?.cancel() }
    }

    private func applyDetail(_ detail: ManhwaSeriesDetail, to itemID: String) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        let old = items[idx]
        let mergedDesc = detail.description.isEmpty ? old.summary.description : detail.description
        let mergedCh = detail.latestChapter ?? old.summary.latestChapter
        let mergedUnlocked = detail.latestUnlockedChapter ?? old.summary.latestUnlockedChapter
        let updatedSummary = AsuraNovelSummary(
            title: old.summary.title,
            description: mergedDesc,
            coverURL: old.summary.coverURL,
            seriesURL: old.summary.seriesURL,
            status: old.summary.status,
            genres: old.summary.genres,
            latestChapter: mergedCh,
            latestUnlockedChapter: mergedUnlocked
        )
        items[idx] = ManhwaCatalogItem(source: old.source, summary: updatedSummary)
    }

    private func toggleSelection(_ id: String) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
    }

    private func loadCatalog(query: String?, resetPage: Bool = false) async {
        if resetPage { currentPage = 1 }
        loadGeneration += 1
        let generation = loadGeneration
        let page = currentPage
        isLoading = true
        isLoadingMore = false
        hasNextPage = true
        statusMessage = nil
        defer {
            if loadGeneration == generation { isLoading = false }
        }

        let (batch, errors) = await fetchPage(page: page, query: query)
        guard loadGeneration == generation else { return }

        var seen = Set<String>()
        let unique = batch.filter { seen.insert($0.id).inserted }
        items = unique
        hasNextPage = !unique.isEmpty
        if unique.isEmpty, let firstErr = errors.first {
            statusMessage = firstErr
        } else if !errors.isEmpty {
            statusMessage = errors.joined(separator: " · ")
        }
        if showDebug { debugLogs = await RateLimitedHTTPClient.shared.getLogs() }
        startEnrichment(for: unique, generation: generation)
    }

    private func loadNextPage() async {
        guard !isLoading, !isLoadingMore, hasNextPage else { return }
        let generation = loadGeneration
        let nextPage = currentPage + 1
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        isLoadingMore = true
        defer {
            if loadGeneration == generation { isLoadingMore = false }
        }

        let (batch, _) = await fetchPage(page: nextPage, query: query.isEmpty ? nil : query)
        guard loadGeneration == generation else { return }

        let existingIDs = Set(items.map(\.id))
        var seen = existingIDs
        let fresh = batch.filter { seen.insert($0.id).inserted }
        if fresh.isEmpty {
            hasNextPage = false
        } else {
            currentPage = nextPage
            items.append(contentsOf: fresh)
            startEnrichment(for: fresh, generation: generation)
        }
        if showDebug { debugLogs = await RateLimitedHTTPClient.shared.getLogs() }
    }

    private func fetchPage(page: Int, query: String?) async -> ([ManhwaCatalogItem], [String]) {
        let activeStatuses = Array(selectedStatuses).sorted()
        let activeSort = selectedSort
        let sources = settings.selectedManhwaSources
        var merged: [ManhwaCatalogItem] = []
        var errors: [String] = []

        await withTaskGroup(of: (ManhwaSourceOption, [AsuraNovelSummary], String?).self) { group in
            for src in sources {
                group.addTask {
                    do {
                        let list: [AsuraNovelSummary]
                        switch src {
                        case .mangaDex:
                            list = try await MangaDexService.fetchManhwaCatalog(
                                query: query,
                                limit: 40,
                                offset: (page - 1) * 40,
                                statuses: activeStatuses,
                                sort: activeSort
                            )
                        case .flameComics:
                            list = try await FlameComicsService.fetchManhwaCatalog(page: page, pageSize: 40)
                        case .weebCentral:
                            list = try await WeebCentralService.fetchManhwaCatalog(
                                query: query,
                                limit: 32,
                                offset: (page - 1) * 32,
                                statuses: activeStatuses,
                                sort: activeSort
                            )
                        case .asuraScans:
                            list = try await AsuraScansService.fetchManhwaCatalog(page: page)
                        }
                        return (src, list, nil)
                    } catch {
                        return (src, [], "\(src.rawValue): \(error.localizedDescription)")
                    }
                }
            }
            for await (src, list, err) in group {
                merged.append(contentsOf: list.map { ManhwaCatalogItem(source: src, summary: $0) })
                if let err { errors.append(err) }
            }
        }
        return (merged, errors)
    }

    private func startEnrichment(for targets: [ManhwaCatalogItem], generation: Int) {
        enrichTask?.cancel()
        enrichTask = Task {
            for item in targets where item.summary.latestChapter == nil || item.summary.description.isEmpty {
                if Task.isCancelled || loadGeneration != generation { break }
                if let detail = try? await ManhwaSourceRouter.fetchSeriesDetail(seriesURL: item.summary.seriesURL) {
                    if Task.isCancelled || loadGeneration != generation { break }
                    applyDetail(detail, to: item.id)
                    if showDebug { debugLogs = await RateLimitedHTTPClient.shared.getLogs() }
                }
            }
        }
    }

    private func batchImportSelected() async {
        let targets = items.filter { selectedIDs.contains($0.id) }
        guard !targets.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }

        var importedCount = 0
        var skippedCount = 0
        let existingURLs = Set(books.compactMap(\.sourceURLString))
        for (idx, item) in targets.enumerated() {
            if existingURLs.contains(item.summary.seriesURL.absoluteString) {
                skippedCount += 1
                continue
            }
            statusMessage = "adding \(idx + 1)/\(targets.count): \(item.summary.title)..."
            var summaryText = item.summary.description
            if summaryText.isEmpty, let detail = try? await ManhwaSourceRouter.fetchSeriesDetail(seriesURL: item.summary.seriesURL) {
                summaryText = detail.description
            }
            let entries = (try? await ManhwaSourceRouter.fetchChapters(seriesURL: item.summary.seriesURL)) ?? []
            if settings.chapterNotificationsEnabled {
                await NotificationService.scheduleUnlockNotifications(for: item.summary.title, entries: entries)
            }
            _ = try? LibraryService.importAsuraNovel(
                title: item.summary.title,
                author: item.source.rawValue,
                seriesURLString: item.summary.seriesURL.absoluteString,
                coverURLString: item.summary.coverURL?.absoluteString,
                summary: summaryText,
                entries: entries,
                categoryName: "manhwa",
                mediaType: .manhwa,
                context: modelContext,
                existingBooksCount: books.count + importedCount
            )
            importedCount += 1
        }
        selectedIDs.removeAll()
        if skippedCount > 0 {
            statusMessage = "Added \(importedCount) manhwa(s) (\(skippedCount) already in library)."
        } else {
            statusMessage = "Added \(importedCount) manhwa(s)."
        }
    }
}

private struct ManhwaCatalogItem: Identifiable {
    let source: ManhwaSourceOption
    let summary: AsuraNovelSummary
    var id: String { "\(source.rawValue)-\(summary.id)" }
}
