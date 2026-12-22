import InitBooksCore
import SwiftData
import SwiftUI

public struct ReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppSettings.self) private var settings

    public let book: Book

    @Query private var allBookmarks: [BookBookmark]

    @State private var chapters: [ParsedChapter] = []
    @State private var storedEntries: [StoredChapterEntry] = []
    @State private var chapterIndex = 0
    @State private var isMovingForward = true
    @State private var showControls = false
    @State private var showChaptersSheet = false
    @State private var showBookmarksSheet = false
    @State private var isSyncing = false
    @State private var isFetchingChapter = false
    @State private var syncStatus: String?
    @State private var pendingScrollLine: Int?
    @State private var visibleLineIndices: Set<Int> = []
    @State private var loadError: String?
    @State private var tracker = SessionTracker()
    @State private var downloadManager = BatchDownloadManager()

    private let highlightPurple = Color(hex: "#C4B5FD")

    public init(book: Book) {
        self.book = book
    }

    private var bookBookmarks: [BookBookmark] {
        allBookmarks
            .filter { $0.bookID == book.id }
            .sorted { ($0.chapterIndex, $0.lineIndex) < ($1.chapterIndex, $1.lineIndex) }
    }

    private var currentLines: [String] {
        guard chapters.indices.contains(chapterIndex) else { return [] }
        return chapters[chapterIndex].content
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var readPercentage: Int {
        guard !currentLines.isEmpty else { return 0 }
        let currentMax = visibleLineIndices.max() ?? 0
        let pct = Double(currentMax + 1) / Double(currentLines.count) * 100.0
        return min(100, max(0, Int(pct.rounded())))
    }

    public var body: some View {
        let theme = settings.readerTheme
        ZStack {
            theme.background.ignoresSafeArea()

            if let loadError {
                VStack(spacing: 12) {
                    Text(loadError)
                        .font(TerminalTheme.mono(13))
                        .foregroundStyle(TerminalTheme.accentOrange)
                    Button("Close") { dismiss() }
                        .font(TerminalTheme.mono(13, weight: .bold))
                }
                .padding()
            } else if chapters.indices.contains(chapterIndex) {
                readerScrollContent(theme: theme)
            }

            if !showControls && loadError == nil {
                bottomProgressOverlay(theme: theme)
            }

            if showControls {
                VStack(spacing: 0) {
                    controlsOverlay
                }
                .overlay(alignment: .top) {
                    DownloadVisualizerView(manager: downloadManager)
                        .padding(.horizontal, 16)
                        .padding(.top, 60)
                }
            }
        }
        .sheet(isPresented: $showChaptersSheet) {
            ReaderChaptersSheet(
                bookTitle: book.title,
                chapters: chapters,
                storedEntries: storedEntries,
                currentChapterIndex: chapterIndex,
                maxReadChapterIndex: max(book.lastChapterIndex, chapterIndex),
                canSync: book.sourceURLString != nil,
                isSyncing: isSyncing,
                syncStatus: syncStatus,
                onSelectChapter: { idx in
                    isMovingForward = idx >= chapterIndex
                    withAnimation(.easeInOut(duration: 0.25)) { chapterIndex = idx }
                    visibleLineIndices.removeAll()
                    updateProgress()
                    showChaptersSheet = false
                },
                onSync: { Task { await syncRemoteChapters() } },
                onClose: { showChaptersSheet = false }
            )
        }
        .sheet(isPresented: $showBookmarksSheet) {
            ReaderBookmarksSheet(
                bookmarks: bookBookmarks,
                onSelectBookmark: { bm in
                    isMovingForward = bm.chapterIndex >= chapterIndex
                    pendingScrollLine = bm.lineIndex
                    withAnimation(.easeInOut(duration: 0.25)) { chapterIndex = bm.chapterIndex }
                    showBookmarksSheet = false
                },
                onDeleteBookmark: { bm in
                    modelContext.delete(bm)
                    try? modelContext.save()
                },
                onClose: { showBookmarksSheet = false }
            )
        }
        .onAppear {
            loadBook()
            tracker.start(bookID: book.id)
        }
        .onChange(of: chapterIndex) { _, _ in
            Task { await fetchCurrentChapterIfNeeded() }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background || newPhase == .inactive {
                tracker.pause()
            } else if newPhase == .active {
                tracker.recordActivity()
            }
        }
        .onDisappear { saveAndCloseSession() }
    }

    private func readerScrollContent(theme: ReaderTheme) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    Text(chapters[chapterIndex].title)
                        .font(readerFont(size: settings.readerFontSize + 3, weight: .bold))
                        .foregroundStyle(theme.foreground)
                        .padding(.bottom, 4)

                    if isFetchingChapter && currentLines.isEmpty {
                        Text("loading chapter...")
                            .font(TerminalTheme.mono(12))
                            .foregroundStyle(TerminalTheme.dimText)
                    }

                    ForEach(Array(currentLines.enumerated()), id: \.offset) { idx, line in
                        let isBookmarked = bookBookmarks.contains { $0.chapterIndex == chapterIndex && $0.lineIndex == idx }
                        Text(line)
                            .font(readerFont(size: settings.readerFontSize))
                            .foregroundStyle(theme.foreground.opacity(0.92))
                            .underline(isBookmarked, color: highlightPurple)
                            .background(isBookmarked ? highlightPurple.opacity(0.12) : Color.clear)
                            .lineSpacing(6)
                            .id(idx)
                            .onAppear {
                                visibleLineIndices.insert(idx)
                            }
                            .onDisappear {
                                visibleLineIndices.remove(idx)
                            }
                            .onLongPressGesture(minimumDuration: 0.35) {
                                toggleBookmark(lineIndex: idx, snippet: line)
                            }
                    }

                    if hasUnsavedAheadChapters && !isFetchingChapter {
                        VStack(alignment: .leading, spacing: 8) {
                            DownloadVisualizerView(manager: downloadManager)
                            Button(downloadManager.isActive ? "downloading..." : "download next 10 chapters") {
                                startBatchDownload()
                            }
                            .font(TerminalTheme.mono(12, weight: .bold))
                            .foregroundStyle(TerminalTheme.accentOrange)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.accentOrange, lineWidth: 1))
                            .buttonStyle(.plain)
                            .disabled(downloadManager.isActive)
                        }
                        .padding(.top, 16)
                    }
                }
                .padding(.horizontal, settings.readerMargin)
                .padding(.top, 28)
                .padding(.bottom, 84)
            }
            .id(chapterIndex)
            .transition(.asymmetric(
                insertion: .modifier(
                    active: PageFlipModifier(angle: isMovingForward ? 55 : -55, opacity: 0),
                    identity: PageFlipModifier(angle: 0, opacity: 1)
                ),
                removal: .modifier(
                    active: PageFlipModifier(angle: isMovingForward ? -55 : 55, opacity: 0),
                    identity: PageFlipModifier(angle: 0, opacity: 1)
                )
            ))
            .onChange(of: pendingScrollLine) { _, target in
                if let target {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        withAnimation { proxy.scrollTo(target, anchor: .center) }
                        pendingScrollLine = nil
                    }
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 1).onChanged { _ in tracker.recordActivity() }
            )
            .onTapGesture {
                tracker.recordActivity()
                withAnimation(.easeInOut(duration: 0.15)) { showControls.toggle() }
            }
        }
    }

    private func bottomProgressOverlay(theme: ReaderTheme) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Text("\(readPercentage)%")
                .font(TerminalTheme.mono(11, weight: .semibold))
                .foregroundStyle(TerminalTheme.dimText)
                .padding(.horizontal, 18)
                .padding(.bottom, 4)

            Rectangle()
                .fill(.ultraThinMaterial)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black.opacity(0.55), location: 0.45),
                            .init(color: .black, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 58)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private var controlsOverlay: some View {
        VStack {
            HStack(spacing: 14) {
                Button {
                    saveAndCloseSession()
                    dismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text("back")
                            .font(TerminalTheme.mono(13, weight: .semibold))
                    }
                    .foregroundStyle(TerminalTheme.accentOrange)
                }
                Spacer()
                if book.sourceURLString != nil {
                    Button(downloadManager.isActive ? "saving..." : "save 10") {
                        startBatchDownload()
                    }
                    .font(TerminalTheme.mono(11, weight: .semibold))
                    .foregroundStyle(TerminalTheme.accentOrange)
                    .disabled(downloadManager.isActive)
                }
                Button("chapters") { showChaptersSheet = true }
                    .font(TerminalTheme.mono(12))
                    .foregroundStyle(TerminalTheme.primaryText)
                Button("bookmarks") { showBookmarksSheet = true }
                    .font(TerminalTheme.mono(12))
                    .foregroundStyle(highlightPurple)
                Text(tracker.isPaused ? "[paused]" : TimeFormatter.format(tracker.elapsedSeconds, mode: .exact))
                    .font(TerminalTheme.mono(11))
                    .foregroundStyle(TerminalTheme.dimText)
            }
            .padding()
            .background(TerminalTheme.background.opacity(0.95))

            Spacer()

            VStack(spacing: 12) {
                HStack {
                    Button {
                        if chapterIndex > 0 {
                            isMovingForward = false
                            withAnimation(.easeInOut(duration: 0.25)) { chapterIndex -= 1 }
                            visibleLineIndices.removeAll()
                            updateProgress()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 12, weight: .semibold))
                            Text("prev")
                        }
                    }
                    .disabled(chapterIndex == 0)

                    Spacer()
                    Text("ch \(chapterIndex + 1)/\(max(1, chapters.count)) · \(readPercentage)%")
                        .foregroundStyle(TerminalTheme.dimText)
                    Spacer()

                    Button {
                        if chapterIndex + 1 < chapters.count {
                            isMovingForward = true
                            withAnimation(.easeInOut(duration: 0.25)) { chapterIndex += 1 }
                            visibleLineIndices.removeAll()
                            updateProgress()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("next")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .disabled(chapterIndex + 1 >= chapters.count)
                }
                .font(TerminalTheme.mono(13, weight: .semibold))

                HStack(spacing: 12) {
                    Button {
                        settings.readerUseSerif.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            TermCheckbox(isChecked: settings.readerUseSerif, accentColor: TerminalTheme.accentOrange)
                            Text(settings.readerUseSerif ? "serif" : "mono")
                                .font(TerminalTheme.mono(12))
                                .foregroundStyle(TerminalTheme.primaryText)
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    ForEach(ReaderTheme.allCases) { option in
                        Button(option.label) { settings.readerTheme = option }
                            .font(TerminalTheme.mono(11, weight: settings.readerTheme == option ? .bold : .regular))
                            .foregroundStyle(settings.readerTheme == option ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                            .buttonStyle(.plain)
                    }
                }

                HStack {
                    Text("size")
                        .font(TerminalTheme.mono(12))
                        .foregroundStyle(TerminalTheme.primaryText)
                    Spacer()
                    stepControl("-") { if settings.readerFontSize > 12 { settings.readerFontSize -= 1 } }
                    stepControl("+") { if settings.readerFontSize < 26 { settings.readerFontSize += 1 } }
                    Text("\(Int(settings.readerFontSize))")
                        .font(TerminalTheme.mono(12, weight: .semibold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                        .frame(width: 28, alignment: .trailing)
                }

                HStack {
                    Text("margin")
                        .font(TerminalTheme.mono(12))
                        .foregroundStyle(TerminalTheme.primaryText)
                    Spacer()
                    stepControl("-") { if settings.readerMargin > 8 { settings.readerMargin -= 2 } }
                    stepControl("+") { if settings.readerMargin < 48 { settings.readerMargin += 2 } }
                    Text("\(Int(settings.readerMargin))")
                        .font(TerminalTheme.mono(12, weight: .semibold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                        .frame(width: 28, alignment: .trailing)
                }
            }
            .padding()
            .foregroundStyle(TerminalTheme.primaryText)
            .background(TerminalTheme.background.opacity(0.95))
        }
    }

    private func stepControl(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(TerminalTheme.mono(13, weight: .bold))
                .foregroundStyle(TerminalTheme.dimText)
                .frame(width: 24, height: 24)
                .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func readerFont(size: Double, weight: Font.Weight = .regular) -> Font {
        settings.readerUseSerif
            ? TerminalTheme.serif(size, weight: weight)
            : TerminalTheme.mono(size, weight: weight)
    }

    private func toggleBookmark(lineIndex: Int, snippet: String) {
        if let existing = bookBookmarks.first(where: { $0.chapterIndex == chapterIndex && $0.lineIndex == lineIndex }) {
            modelContext.delete(existing)
        } else {
            let title = chapters.indices.contains(chapterIndex) ? chapters[chapterIndex].title : "Chapter \(chapterIndex + 1)"
            modelContext.insert(BookBookmark(
                bookID: book.id,
                chapterIndex: chapterIndex,
                chapterTitle: title,
                lineIndex: lineIndex,
                snippet: snippet
            ))
        }
        try? modelContext.save()
    }

    private var hasUnsavedAheadChapters: Bool {
        let openEntries = storedEntries.filter { !$0.isCurrentlyLocked() }
        guard openEntries.indices.contains(chapterIndex) else { return false }
        let nextSlice = openEntries.dropFirst(chapterIndex + 1)
        return nextSlice.contains { $0.content == nil }
    }

    private func loadBook() {
        if let entries = LibraryService.loadChapterEntries(for: book.id) {
            storedEntries = entries
            let openEntries = entries.filter { !$0.isCurrentlyLocked() }
            if !openEntries.isEmpty {
                chapters = openEntries.enumerated().map { idx, entry in
                    ParsedChapter(index: idx, title: entry.title, content: entry.content ?? "")
                }
                chapterIndex = min(max(0, book.lastChapterIndex), chapters.count - 1)
                Task { await fetchCurrentChapterIfNeeded() }
                return
            }
        }

        let url = LibraryService.fileURL(for: book)
        do {
            let parsed = (book.format == .epub) ? try EPUBParser.parse(url: url) : try TXTParser.parse(url: url)
            chapters = parsed.chapters
            chapterIndex = min(max(0, book.lastChapterIndex), max(0, chapters.count - 1))
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func fetchCurrentChapterIfNeeded() async {
        let openEntries = storedEntries.filter { !$0.isCurrentlyLocked() }
        guard openEntries.indices.contains(chapterIndex) else { return }
        let target = openEntries[chapterIndex]
        guard target.content == nil, let url = URL(string: target.urlString) else { return }

        isFetchingChapter = true
        defer { isFetchingChapter = false }

        do {
            let chapter = AsuraChapter(title: target.title, url: url, isLocked: false)
            let text = try await AsuraScansService.fetchOpenChapterText(chapter: chapter)
            if let idx = storedEntries.firstIndex(where: { $0.urlString == target.urlString }) {
                storedEntries[idx].content = text
                LibraryService.updateChapterEntries(storedEntries, for: book, context: modelContext)
                chapters[chapterIndex] = ParsedChapter(index: chapterIndex, title: target.title, content: text)
            }
        } catch {
            syncStatus = "failed to fetch chapter: \(error.localizedDescription)"
        }
    }

    private func startBatchDownload() {
        downloadManager.downloadNextNovelChapters(
            count: 10,
            entries: storedEntries,
            book: book,
            context: modelContext
        ) { updated in
            storedEntries = updated
            loadBook()
        }
    }

    private func syncRemoteChapters() async {
        guard let urlStr = book.sourceURLString, let url = URL(string: urlStr) else { return }
        isSyncing = true
        syncStatus = nil
        defer { isSyncing = false }

        do {
            let series = try await AsuraScansService.fetchSeries(url: url, forceRefresh: true)
            var updated: [StoredChapterEntry] = []
            let existingByURL = Dictionary(storedEntries.map { ($0.urlString, $0) }, uniquingKeysWith: { first, _ in first })

            for ch in series.chapters {
                if ch.isCurrentlyLocked() {
                    updated.append(StoredChapterEntry(title: ch.title, urlString: ch.url.absoluteString, content: nil, isLocked: true, unlocksAt: ch.unlocksAt))
                } else if let cached = existingByURL[ch.url.absoluteString], cached.content != nil {
                    updated.append(cached)
                } else {
                    let text = try? await AsuraScansService.fetchOpenChapterText(chapter: ch)
                    updated.append(StoredChapterEntry(title: ch.title, urlString: ch.url.absoluteString, content: text, isLocked: false))
                }
            }
            LibraryService.saveChapterEntries(updated, for: book.id)
            storedEntries = updated
            loadBook()
            await NotificationService.scheduleUnlockNotifications(for: book.title, entries: updated)
            syncStatus = "Synced \(updated.filter { $0.content != nil }.count) open chapters."
        } catch {
            syncStatus = error.localizedDescription
        }
    }

    private func updateProgress() {
        guard !chapters.isEmpty else { return }
        book.lastChapterIndex = chapterIndex
        book.progress = Double(chapterIndex + 1) / Double(chapters.count)
        if chapterIndex + 1 == chapters.count { book.isFinished = true }
        try? modelContext.save()
    }

    private func saveAndCloseSession() {
        updateProgress()
        let words = chapters.indices.contains(chapterIndex) ? chapters[chapterIndex].wordCount / 4 : 0
        tracker.stopAndPersist(
            book: book,
            pagesRead: max(1, Int(tracker.elapsedSeconds / 90)),
            wordsRead: words,
            context: modelContext,
            thresholdSeconds: settings.dailyGoalSeconds
        )
    }
}

private struct PageFlipModifier: ViewModifier {
    let angle: Double
    let opacity: Double
    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .opacity(opacity)
    }
}
