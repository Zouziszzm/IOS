import InitBooksCore
import SwiftData
import SwiftUI

/// Novels-only AsuraScans browser with grid/list toggle, website filters, search, and orange-border selection.
public struct AsuraCatalogBrowserView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var books: [Book]

    public let mediaType: MediaType
    public let onChallenge: (URL) -> Void

    @State private var novels: [AsuraNovelSummary] = []
    @State private var selectedIDs: Set<String> = []
    @State private var expandedIDs: Set<String> = []
    @State private var scheduledNotifyIDs: Set<String> = []

    @State private var isGridMode = true
    @State private var showFilters = false
    @State private var showURLInput = false
    @State private var showDebug = false
    @State private var debugLogs: [String] = []
    @State private var selectedStatus = "all"
    @State private var selectedGenre = "all"
    @State private var searchQuery = ""
    @State private var customSeriesURL = ""
    @FocusState private var isSearchFocused: Bool

    @State private var isLoading = false
    @State private var statusMessage: String?
    @State private var cooldownUntil: Date?
    @State private var externalFallbackURL: URL?
    @State private var popupNovel: AsuraNovelSummary?
    @State private var inspectedSeries: AsuraSeries?

    private let statuses = ["all", "ongoing", "completed", "hiatus"]

    public init(
        mediaType: MediaType = .novel,
        onChallenge: @escaping (URL) -> Void
    ) {
        self.mediaType = mediaType
        self.onChallenge = onChallenge
    }

    private var availableGenres: [String] {
        let all = Set(novels.flatMap(\.genres))
        return ["all"] + all.sorted()
    }

    private var filteredNovels: [AsuraNovelSummary] {
        novels.filter { novel in
            let matchesStatus = selectedStatus == "all" || novel.status == selectedStatus
            let matchesGenre = selectedGenre == "all" || novel.genres.contains(selectedGenre)
            let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchesSearch = q.isEmpty
                || novel.title.localizedCaseInsensitiveContains(q)
                || novel.description.localizedCaseInsensitiveContains(q)
            return matchesStatus && matchesGenre && matchesSearch
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            toolbarRow
            if showFilters { filterBar }
            if showURLInput { urlInputBar }
            if showDebug { debugPanel }

            if let cooldownUntil {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let remaining = max(0, Int(cooldownUntil.timeIntervalSince(timeline.date)))
                    if remaining > 0 {
                        Text("cooldown active: \(TimeFormatter.format(TimeInterval(remaining), mode: .exact))")
                            .font(TerminalTheme.mono(11, weight: .semibold))
                            .foregroundStyle(TerminalTheme.accentOrange)
                    }
                }
            }

            if let statusMessage {
                VStack(alignment: .leading, spacing: 6) {
                    Text(statusMessage)
                        .font(TerminalTheme.mono(11))
                        .foregroundStyle(TerminalTheme.accentOrange)
                    if let externalFallbackURL {
                        Button("open in Safari") {
                            onChallenge(externalFallbackURL)
                        }
                        .font(TerminalTheme.mono(11, weight: .bold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                        .buttonStyle(.plain)
                    }
                }
            }

            if !selectedIDs.isEmpty {
                multiSelectBar
            }

            if isLoading && novels.isEmpty {
                Spacer()
                Text("loading novels...")
                    .font(TerminalTheme.mono(12))
                    .foregroundStyle(TerminalTheme.dimText)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else if filteredNovels.isEmpty {
                Spacer()
                Text(searchQuery.isEmpty ? "no novels found" : "no novels matching '\(searchQuery)'")
                    .font(TerminalTheme.mono(12))
                    .foregroundStyle(TerminalTheme.dimText)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    if isGridMode {
                        gridContent
                    } else {
                        listContent
                    }
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
        .onTapGesture { isSearchFocused = false }
        .task {
            if novels.isEmpty { await loadCatalog(force: false) }
        }
        .sheet(item: $popupNovel) { novel in
            AsuraNovelPopupView(
                novel: novel,
                isSelected: selectedIDs.contains(novel.id),
                onToggleSelect: { toggleSelection(novel.id) },
                onOpenChapters: {
                    let url = novel.seriesURL
                    popupNovel = nil
                    Task { await openSeries(url: url) }
                },
                onClose: { popupNovel = nil }
            )
        }
        .sheet(item: Binding(
            get: { inspectedSeries.map { SeriesWrapper(series: $0) } },
            set: { inspectedSeries = $0?.series }
        )) { wrapper in
            AsuraSeriesDetailView(
                series: wrapper.series,
                scheduledNotifyIDs: $scheduledNotifyIDs,
                onImportAllOpen: {
                    Task { await importFullSeries(wrapper.series) }
                },
                onImportChapter: { chapter in
                    Task { await importSingleChapter(series: wrapper.series, chapter: chapter) }
                }
            )
        }
    }

    private var toolbarRow: some View {
        HStack(spacing: 8) {
            TextField("search novels...", text: $searchQuery)
                .font(TerminalTheme.mono(12))
                .foregroundStyle(TerminalTheme.primaryText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($isSearchFocused)
                .padding(8)
                .overlay(CornerBracketsShape(length: 6).stroke(TerminalTheme.border, lineWidth: 1))
                .onSubmit { isSearchFocused = false }

            if isSearchFocused {
                Button {
                    isSearchFocused = false
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 13))
                        .foregroundStyle(TerminalTheme.dimText)
                        .padding(7)
                        .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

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

            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showFilters.toggle() }
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 13))
                    .foregroundStyle(showFilters ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                    .padding(7)
                    .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showURLInput.toggle() }
            } label: {
                Image(systemName: "link")
                    .font(.system(size: 13))
                    .foregroundStyle(showURLInput ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                    .padding(7)
                    .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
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
                    .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                Task { await loadCatalog(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13))
                    .foregroundStyle(TerminalTheme.dimText)
                    .padding(7)
                    .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
        }
    }

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(statuses, id: \.self) { status in
                        Button(status) { selectedStatus = status }
                            .font(TerminalTheme.mono(11, weight: selectedStatus == status ? .bold : .regular))
                            .foregroundStyle(selectedStatus == status ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .overlay(CornerBracketsShape(length: 4).stroke(
                                selectedStatus == status ? TerminalTheme.accentOrange : TerminalTheme.border,
                                lineWidth: 1
                            ))
                            .buttonStyle(.plain)
                    }
                }
            }
            if availableGenres.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(availableGenres, id: \.self) { genre in
                            Button(genre.lowercased()) { selectedGenre = genre }
                                .font(TerminalTheme.mono(10, weight: selectedGenre == genre ? .bold : .regular))
                                .foregroundStyle(selectedGenre == genre ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .overlay(CornerBracketsShape(length: 4).stroke(
                                    selectedGenre == genre ? TerminalTheme.accentOrange : TerminalTheme.border,
                                    lineWidth: 1
                                ))
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var debugPanel: some View {
        TermCard(title: "debug", comment: "\(debugLogs.count) events") {
            VStack(alignment: .leading, spacing: 4) {
                Text("endpoint: \(AsuraScansService.novelsCatalogURL.absoluteString)")
                    .font(TerminalTheme.mono(10, weight: .semibold))
                    .foregroundStyle(TerminalTheme.accentOrange)
                    .lineLimit(2)

                if debugLogs.isEmpty {
                    Text("no requests logged yet")
                        .font(TerminalTheme.mono(10))
                        .foregroundStyle(TerminalTheme.dimText)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(debugLogs.reversed(), id: \.self) { line in
                                Text(line)
                                    .font(TerminalTheme.mono(10))
                                    .foregroundStyle(line.contains("FAILED") || line.contains("ERROR") ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxHeight: 110)
                }
            }
        }
    }

    private var urlInputBar: some View {
        HStack(spacing: 8) {
            TextField("paste novel series url...", text: $customSeriesURL)
                .font(TerminalTheme.mono(11))
                .foregroundStyle(TerminalTheme.primaryText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(7)
                .overlay(CornerBracketsShape(length: 6).stroke(TerminalTheme.border, lineWidth: 1))

            Button("open") {
                if let url = URL(string: customSeriesURL.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    Task { await openSeries(url: url) }
                }
            }
            .font(TerminalTheme.mono(11, weight: .semibold))
            .foregroundStyle(TerminalTheme.accentOrange)
            .disabled(isLoading)
        }
    }

    private var multiSelectBar: some View {
        HStack {
            Text("\(selectedIDs.count) selected")
                .font(TerminalTheme.mono(12, weight: .semibold))
                .foregroundStyle(TerminalTheme.primaryText)
            Spacer()
            Button("clear") { selectedIDs.removeAll() }
                .font(TerminalTheme.mono(12))
                .foregroundStyle(TerminalTheme.dimText)

            Button("+ import \(selectedIDs.count)") {
                Task { await batchImportSelected() }
            }
            .font(TerminalTheme.mono(12, weight: .bold))
            .foregroundStyle(TerminalTheme.accentOrange)
            .disabled(isLoading)
        }
        .padding(8)
        .overlay(CornerBracketsShape(length: 6).stroke(TerminalTheme.accentOrange.opacity(0.7), lineWidth: 1))
    }

    private var gridContent: some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(filteredNovels) { novel in
                let isSelected = selectedIDs.contains(novel.id)
                Button {
                    popupNovel = novel
                } label: {
                    AsyncImage(url: novel.coverURL) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            Rectangle().fill(TerminalTheme.border.opacity(0.35))
                        }
                    }
                    .frame(height: 150)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(isSelected ? TerminalTheme.accentOrange : TerminalTheme.border.opacity(0.5), lineWidth: isSelected ? 2 : 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var listContent: some View {
        VStack(spacing: 8) {
            ForEach(filteredNovels) { novel in
                let isSelected = selectedIDs.contains(novel.id)
                let isExpanded = expandedIDs.contains(novel.id)
                HStack(alignment: .top, spacing: 10) {
                    AsyncImage(url: novel.coverURL) { phase in
                        if case .success(let image) = phase { image.resizable().scaledToFill() }
                        else { Rectangle().fill(TerminalTheme.border.opacity(0.35)) }
                    }
                    .frame(width: 46, height: 66)
                    .clipShape(RoundedRectangle(cornerRadius: 3))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(novel.title)
                            .font(TerminalTheme.mono(13, weight: .semibold))
                            .foregroundStyle(TerminalTheme.primaryText)
                            .lineLimit(1)

                        if !novel.description.isEmpty {
                            Text(novel.description)
                                .font(TerminalTheme.mono(11))
                                .foregroundStyle(TerminalTheme.dimText)
                                .lineLimit(isExpanded ? nil : 2)

                            HStack(spacing: 12) {
                                Button(isExpanded ? "less" : "more") {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        if isExpanded { expandedIDs.remove(novel.id) } else { expandedIDs.insert(novel.id) }
                                    }
                                }
                                .font(TerminalTheme.mono(10, weight: .semibold))
                                .foregroundStyle(TerminalTheme.accentOrange)

                                Button("chapters") {
                                    Task { await openSeries(url: novel.seriesURL) }
                                }
                                .font(TerminalTheme.mono(10, weight: .semibold))
                                .foregroundStyle(TerminalTheme.dimText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(8)
                .contentShape(Rectangle())
                .onTapGesture { toggleSelection(novel.id) }
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(isSelected ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: isSelected ? 1.5 : 1)
                )
            }
        }
    }

    private func toggleSelection(_ id: String) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
    }

    private func loadCatalog(force: Bool) async {
        isLoading = true
        statusMessage = nil
        externalFallbackURL = nil
        defer {
            isLoading = false
            Task { debugLogs = await RateLimitedHTTPClient.shared.getLogs() }
        }
        do {
            novels = mediaType == .manhwa
                ? try await AsuraScansService.fetchManhwaCatalog(forceRefresh: force)
                : try await AsuraScansService.fetchNovelCatalog(forceRefresh: force)
            cooldownUntil = nil
            if novels.isEmpty {
                statusMessage = "failed to fetch: 0 items parsed from response"
            }
        } catch SourceFetchError.rateLimited(let host, let until) {
            cooldownUntil = until
            statusMessage = "failed to fetch: Rate-limited on \(host)."
            externalFallbackURL = mediaType == .manhwa ? AsuraScansService.manhwaCatalogURL : AsuraScansService.novelsCatalogURL
        } catch SourceFetchError.challengeDetected(let url) {
            cooldownUntil = await RateLimitedHTTPClient.shared.cooldownUntil(for: url.host ?? "asurascans.com")
            statusMessage = "failed to fetch: \(SourceFetchError.challengeDetected(url: url).localizedDescription)"
            externalFallbackURL = url
        } catch {
            statusMessage = "failed to fetch: \(error.localizedDescription)"
        }
    }

    private func openSeries(url: URL) async {
        isLoading = true
        statusMessage = nil
        defer { isLoading = false }
        do {
            inspectedSeries = try await AsuraScansService.fetchSeries(url: url)
        } catch SourceFetchError.challengeDetected(let blockedURL) {
            statusMessage = "Chapters require opening in Safari."
            externalFallbackURL = blockedURL
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func importSingleChapter(series: AsuraSeries, chapter: AsuraChapter) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let text = try await AsuraScansService.fetchOpenChapterText(chapter: chapter)
            _ = try LibraryService.importTextBook(
                title: "\(series.title) — \(chapter.title)",
                author: "AsuraScans",
                text: text,
                categoryName: "asura",
                coverURLString: series.coverURL?.absoluteString,
                summary: series.description,
                context: modelContext,
                existingBooksCount: books.count
            )
            statusMessage = "Saved \(chapter.title)"
        } catch SourceFetchError.challengeDetected(let url) {
            onChallenge(url)
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func importFullSeries(_ series: AsuraSeries) async {
        isLoading = true
        defer { isLoading = false }
        var entries: [StoredChapterEntry] = []

        for chapter in series.chapters {
            if chapter.isCurrentlyLocked() {
                entries.append(StoredChapterEntry(
                    title: chapter.title,
                    urlString: chapter.url.absoluteString,
                    content: nil,
                    isLocked: true,
                    unlocksAt: chapter.unlocksAt
                ))
                if let unlocksAt = chapter.unlocksAt {
                    await NotificationService.scheduleChapterUnlockNotification(
                        novelTitle: series.title,
                        chapterTitle: chapter.title,
                        unlocksAt: unlocksAt,
                        chapterID: chapter.id
                    )
                }
            } else {
                entries.append(StoredChapterEntry(
                    title: chapter.title,
                    urlString: chapter.url.absoluteString,
                    content: nil,
                    isLocked: false
                ))
            }
        }

        _ = try? LibraryService.importAsuraNovel(
            title: series.title,
            seriesURLString: series.url.absoluteString,
            coverURLString: series.coverURL?.absoluteString,
            summary: series.description,
            entries: entries,
            categoryName: mediaType == .manhwa ? "manhwa" : "asura",
            mediaType: mediaType,
            context: modelContext,
            existingBooksCount: books.count
        )
        let openCount = entries.filter { !$0.isLocked }.count
        await NotificationService.scheduleUnlockNotifications(for: series.title, entries: entries)
        statusMessage = "Added \(series.title) (\(openCount) open, \(entries.count - openCount) locked)"
    }

    private func batchImportSelected() async {
        let targets = novels.filter { selectedIDs.contains($0.id) }
        guard !targets.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }

        var importedCount = 0
        for (idx, novel) in targets.enumerated() {
            statusMessage = "adding \(idx + 1)/\(targets.count): \(novel.title)..."
            do {
                let series = try await AsuraScansService.fetchSeries(url: novel.seriesURL)
                var entries: [StoredChapterEntry] = []

                for chapter in series.chapters {
                    if chapter.isCurrentlyLocked() {
                        entries.append(StoredChapterEntry(
                            title: chapter.title,
                            urlString: chapter.url.absoluteString,
                            content: nil,
                            isLocked: true,
                            unlocksAt: chapter.unlocksAt
                        ))
                        if let unlocksAt = chapter.unlocksAt {
                            await NotificationService.scheduleChapterUnlockNotification(
                                novelTitle: novel.title,
                                chapterTitle: chapter.title,
                                unlocksAt: unlocksAt,
                                chapterID: chapter.id
                            )
                        }
                    } else {
                        entries.append(StoredChapterEntry(
                            title: chapter.title,
                            urlString: chapter.url.absoluteString,
                            content: nil,
                            isLocked: false
                        ))
                    }
                }

                _ = try LibraryService.importAsuraNovel(
                    title: novel.title,
                    seriesURLString: novel.seriesURL.absoluteString,
                    coverURLString: novel.coverURL?.absoluteString,
                    summary: novel.description,
                    entries: entries,
                    categoryName: mediaType == .manhwa ? "manhwa" : "asura",
                    mediaType: mediaType,
                    context: modelContext,
                    existingBooksCount: books.count + importedCount
                )
                importedCount += 1
            } catch SourceFetchError.challengeDetected {
                _ = try? LibraryService.importAsuraNovel(
                    title: novel.title,
                    seriesURLString: novel.seriesURL.absoluteString,
                    coverURLString: novel.coverURL?.absoluteString,
                    summary: novel.description,
                    entries: [],
                    categoryName: mediaType == .manhwa ? "manhwa" : "asura",
                    mediaType: mediaType,
                    context: modelContext,
                    existingBooksCount: books.count + importedCount
                )
                importedCount += 1
            } catch {
                statusMessage = "failed to fetch: \(error.localizedDescription)"
                return
            }
        }
        selectedIDs.removeAll()
        statusMessage = "Added \(importedCount) novel(s). Chapters load on open or in batches of 10."
    }
}

private struct SeriesWrapper: Identifiable {
    let series: AsuraSeries
    var id: String { series.url.absoluteString }
}
