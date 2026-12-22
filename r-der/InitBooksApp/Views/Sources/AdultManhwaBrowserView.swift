import InitBooksCore
import SwiftData
import SwiftUI

/// Multi-source 18+ manhwa browser (online-only bookmark saving, zero local image/chapter downloads).
public struct AdultManhwaBrowserView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @Query private var books: [Book]

    @State private var items: [AdultCatalogItem] = []
    @State private var selectedIDs: Set<String> = []
    @State private var searchQuery = ""
    @State private var censorshipFilter: AdultCensorshipFilter = .all
    @State private var showSources = false
    @State private var showSearch = false
    @State private var showFilters = false
    @State private var showDebug = false
    @State private var debugLogs: [String] = []
    @State private var selectedSort: ManhwaSortOption = .popular
    @State private var selectedChapterFilter: ManhwaChapterFilter = .all
    @State private var currentPage = 1
    @State private var hasNextPage = true
    @State private var loadGeneration = 0
    @State private var isGridMode = true
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var statusMessage: String?
    @State private var popupItem: AdultCatalogItem?
    @FocusState private var isSearchFocused: Bool

    public var onOpenSavedBook: ((Book) -> Void)?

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
                VStack(alignment: .leading, spacing: 6) {
                    censorshipChipsRow
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(ManhwaSortOption.allCases) { opt in
                                Button(opt.rawValue) { selectedSort = opt }
                                    .font(TerminalTheme.mono(10, weight: selectedSort == opt ? .bold : .regular))
                                    .foregroundStyle(selectedSort == opt ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .overlay(CornerBracketsShape(length: 4).stroke(selectedSort == opt ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: 1))
                                    .buttonStyle(.plain)
                            }
                            ForEach(ManhwaChapterFilter.allCases) { chip in
                                Button(chip.rawValue) { selectedChapterFilter = chip }
                                    .font(TerminalTheme.mono(10, weight: selectedChapterFilter == chip ? .bold : .regular))
                                    .foregroundStyle(selectedChapterFilter == chip ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .overlay(CornerBracketsShape(length: 4).stroke(selectedChapterFilter == chip ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: 1))
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            if showDebug {
                ManhwaDebugPanel(
                    logs: debugLogs,
                    activeSummary: "18+ sources: \(settings.selectedAdultSources.map(\.rawValue).joined(separator: ", ")) · page \(currentPage)"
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
                    Text("\(selectedIDs.count) selected (online only)")
                        .font(TerminalTheme.mono(11, weight: .semibold))
                        .foregroundStyle(TerminalTheme.primaryText)
                    Spacer()
                    Button("clear") { selectedIDs.removeAll() }
                        .font(TerminalTheme.mono(11))
                        .foregroundStyle(TerminalTheme.dimText)
                    Button("save bookmark") { saveSelectedBookmarks() }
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
                    Text("no 18+ manhwa found")
                        .font(TerminalTheme.mono(12))
                        .foregroundStyle(TerminalTheme.dimText)
                    Button("retry") {
                        Task { await loadCatalog(query: searchQuery.isEmpty ? nil : searchQuery, resetPage: true) }
                    }
                    .font(TerminalTheme.mono(11, weight: .semibold))
                    .foregroundStyle(TerminalTheme.accentOrange)
                    .buttonStyle(.plain)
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
            let savedBook = savedBooksByURL[item.summary.seriesURL.absoluteString]
            ManhwaDetailPopupSheet(
                sourceName: item.source.rawValue,
                summary: item.summary,
                isSelected: selectedIDs.contains(item.id),
                isAlreadySaved: savedBook != nil,
                isAdultOnly: true,
                onToggleSelect: { toggleSelection(item.id) },
                onOpenInReader: savedBook.map { b in { popupItem = nil; onOpenSavedBook?(b) } },
                onClose: { popupItem = nil },
                onDetailResolved: { detail in
                    guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
                    let old = items[idx]
                    let updated = AsuraNovelSummary(
                        title: old.summary.title,
                        description: detail.description.isEmpty ? old.summary.description : detail.description,
                        coverURL: old.summary.coverURL,
                        seriesURL: old.summary.seriesURL,
                        status: old.summary.status,
                        genres: old.summary.genres,
                        latestChapter: detail.latestChapter ?? old.summary.latestChapter,
                        latestUnlockedChapter: detail.latestUnlockedChapter ?? old.summary.latestUnlockedChapter
                    )
                    items[idx] = AdultCatalogItem(source: old.source, summary: updated)
                }
            )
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
                    Text("sources (\(settings.selectedAdultSources.count))")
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
                    .foregroundStyle(showFilters || censorshipFilter != .all ? TerminalTheme.accentOrange : TerminalTheme.dimText)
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
            TextField("search 18+ manhwa...", text: $searchQuery)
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

    private var sourceChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AdultManhwaSourceOption.allCases) { option in
                    let active = settings.selectedAdultSources.contains(option)
                    Button {
                        settings.toggleAdultSource(option)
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

    private var censorshipChipsRow: some View {
        HStack(spacing: 8) {
            ForEach(AdultCensorshipFilter.allCases) { mode in
                Button(mode.rawValue) { censorshipFilter = mode }
                    .font(TerminalTheme.mono(10, weight: censorshipFilter == mode ? .bold : .regular))
                    .foregroundStyle(censorshipFilter == mode ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .overlay(CornerBracketsShape(length: 4).stroke(censorshipFilter == mode ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: 1))
                    .buttonStyle(.plain)
            }
        }
    }

    private var savedBooksByURL: [String: Book] {
        Dictionary(books.compactMap { b in b.sourceURLString.map { ($0, b) } }, uniquingKeysWith: { first, _ in first })
    }

    private var displayedItems: [AdultCatalogItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = items.filter { item in
            let isUncensored = item.summary.genres.contains { $0.localizedCaseInsensitiveContains("uncensored") }
                || item.summary.title.localizedCaseInsensitiveContains("uncensored")
            let matchesCensor: Bool = switch censorshipFilter {
            case .all: true
            case .uncensored: isUncensored
            case .censored: !isUncensored
            }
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
            return matchesCensor && matchesChapters && matchesSearch
        }
        switch selectedSort {
        case .popular, .latest:
            return filtered
        case .title:
            return filtered.sorted { $0.summary.title.localizedCaseInsensitiveCompare($1.summary.title) == .orderedAscending }
        case .chaptersHigh:
            return filtered.sorted { ($0.summary.numericLatestChapter ?? -1) > ($1.summary.numericLatestChapter ?? -1) }
        case .chaptersLow:
            return filtered.sorted {
                switch ($0.summary.numericLatestChapter, $1.summary.numericLatestChapter) {
                case let (x?, y?) where x != y: return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return $0.summary.title < $1.summary.title
                }
            }
        }
    }

    private var gridContent: some View {
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        let list = displayedItems
        let triggerIdx = max(0, list.count - 4)
        return LazyVGrid(columns: cols, spacing: 10) {
            ForEach(Array(list.enumerated()), id: \.element.id) { idx, item in
                let isSelected = selectedIDs.contains(item.id)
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
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(isSelected ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: isSelected ? 1.5 : 1))
            }
        }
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
    }

    private func loadNextPage() async {
        guard !isLoading, !isLoadingMore, hasNextPage else { return }
        let generation = loadGeneration
        let nextPage = currentPage + 1
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        isLoadingMore = true
        defer {
            if loadGeneration == generation { isLoadingMore = false }
        }
        let (batch, _) = await fetchPage(page: nextPage, query: q.isEmpty ? nil : q)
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

    private func fetchPage(page: Int, query: String?) async -> ([AdultCatalogItem], [String]) {
        let sources = settings.selectedAdultSources
        var merged: [AdultCatalogItem] = []
        var errors: [String] = []

        await withTaskGroup(of: (AdultManhwaSourceOption, [AsuraNovelSummary], String?).self) { group in
            for src in sources {
                group.addTask {
                    do {
                        let list: [AsuraNovelSummary]
                        switch src {
                        case .mangaDex18:
                            list = try await MangaDexService.fetchAdultManhwaCatalog(query: query, limit: 40, offset: (page - 1) * 40)
                        case .toonily:
                            list = try await AdultManhwaService.fetchToonilyCatalog(query: query, page: page)
                        case .manhwa18:
                            list = try await AdultManhwaService.fetchManhwa18Catalog(query: query, page: page)
                        }
                        return (src, list, nil)
                    } catch {
                        return (src, [], "\(src.rawValue): \(error.localizedDescription)")
                    }
                }
            }
            for await (src, list, err) in group {
                merged.append(contentsOf: list.map { AdultCatalogItem(source: src, summary: $0) })
                if let err { errors.append(err) }
            }
        }
        return (merged, errors)
    }

    private func saveSelectedBookmarks() {
        let targets = items.filter { selectedIDs.contains($0.id) }
        guard !targets.isEmpty else { return }
        var savedCount = 0
        for item in targets {
            _ = try? LibraryService.importAsuraNovel(
                title: item.summary.title,
                author: item.source.rawValue,
                seriesURLString: item.summary.seriesURL.absoluteString,
                coverURLString: item.summary.coverURL?.absoluteString,
                summary: item.summary.description,
                entries: [],
                categoryName: "18+",
                mediaType: .manhwa,
                isAdult: true,
                context: modelContext,
                existingBooksCount: books.count + savedCount
            )
            savedCount += 1
        }
        selectedIDs.removeAll()
        statusMessage = "Saved \(savedCount) 18+ bookmark(s) (streams online only)."
    }
}

private struct AdultCatalogItem: Identifiable {
    let source: AdultManhwaSourceOption
    let summary: AsuraNovelSummary
    var id: String { "\(source.rawValue)-\(summary.id)" }
}
