import InitBooksCore
import SafariServices
import SwiftData
import SwiftUI

/// Vertical webtoon panel reader with frosted progress overlay, HEIC offline saving, and session tracking.
public struct ManhwaReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppSettings.self) private var settings

    public let book: Book

    @State private var entries: [StoredChapterEntry] = []
    @State private var chapterIndex = 0
    @State private var panelURLs: [URL] = []
    @State private var localPanels: [URL] = []
    @State private var showControls = false
    @State private var showChapters = false
    @State private var isLoading = false
    @State private var isSavingBatch = false
    @State private var statusMessage: String?
    @State private var challengeURL: URL?
    @State private var safariURL: URL?
    @State private var visiblePanelIndices: Set<Int> = []
    @State private var tracker = SessionTracker()
    @State private var downloadManager = BatchDownloadManager()
    @State private var prefetchedChapterURL: String?
    @State private var prefetchedPanelURLs: [URL] = []
    @State private var prefetchTask: Task<Void, Never>?

    public init(book: Book) {
        self.book = book
    }

    private var openEntries: [StoredChapterEntry] {
        entries.filter { !$0.isCurrentlyLocked() }
    }

    private var readPercentage: Int {
        let totalPanels = localPanels.isEmpty ? panelURLs.count : localPanels.count
        guard totalPanels > 0 else { return 0 }
        let currentMax = visiblePanelIndices.max() ?? 0
        let pct = Double(currentMax + 1) / Double(totalPanels) * 100.0
        return min(100, max(0, Int(pct.rounded())))
    }

    public var body: some View {
        ZStack {
            TerminalTheme.background.ignoresSafeArea()

            ScrollViewReader { scrollProxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        Color.clear.frame(height: 0).id("manhwa-top")
                        if isLoading && panelURLs.isEmpty && localPanels.isEmpty {
                            Text("loading panels...")
                                .font(TerminalTheme.mono(12))
                                .foregroundStyle(TerminalTheme.dimText)
                                .padding(.top, 80)
                    } else if let challengeURL {
                        VStack(spacing: 12) {
                            Text("Chapter requires browser verification.")
                                .font(TerminalTheme.mono(12))
                                .foregroundStyle(TerminalTheme.accentOrange)
                            Button("open in Safari") {
                                safariURL = challengeURL
                            }
                            .font(TerminalTheme.mono(12, weight: .bold))
                            .foregroundStyle(TerminalTheme.primaryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.accentOrange, lineWidth: 1))
                        }
                        .padding(.top, 80)
                    } else if openEntries.isEmpty {
                        VStack(spacing: 12) {
                            Text(book.title)
                                .font(TerminalTheme.mono(14, weight: .bold))
                                .foregroundStyle(TerminalTheme.primaryText)
                                .multilineTextAlignment(.center)
                            Text("No chapters cached locally.")
                                .font(TerminalTheme.mono(12))
                                .foregroundStyle(TerminalTheme.dimText)
                            if let src = book.sourceURLString, let url = URL(string: src) {
                                Button("open in Safari") {
                                    safariURL = url
                                }
                                .font(TerminalTheme.mono(12, weight: .bold))
                                .foregroundStyle(TerminalTheme.primaryText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.accentOrange, lineWidth: 1))
                            }
                            Button("close") {
                                saveAndClose()
                                dismiss()
                            }
                            .font(TerminalTheme.mono(11))
                            .foregroundStyle(TerminalTheme.dimText)
                            .padding(.top, 4)
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 100)
                    } else if !localPanels.isEmpty {
                        ForEach(Array(localPanels.enumerated()), id: \.offset) { idx, fileURL in
                            localPanelImage(fileURL)
                                .id("local-\(chapterIndex)-\(idx)")
                                .onAppear { visiblePanelIndices.insert(idx) }
                                .onDisappear { visiblePanelIndices.remove(idx) }
                        }
                    } else {
                        ForEach(Array(panelURLs.enumerated()), id: \.offset) { idx, url in
                            RemoteImageView(url: url, contentMode: .fit, placeholderMinHeight: 320)
                                .frame(maxWidth: .infinity)
                                .id("remote-\(chapterIndex)-\(idx)-\(url.absoluteString)")
                                .onAppear { visiblePanelIndices.insert(idx) }
                                .onDisappear { visiblePanelIndices.remove(idx) }
                        }
                    }

                    if !openEntries.isEmpty, chapterIndex + 1 < openEntries.count, !isLoading {
                        Button {
                            switchToChapter(chapterIndex + 1, proxy: scrollProxy)
                        } label: {
                            HStack(spacing: 6) {
                                Text("next: \(openEntries[chapterIndex + 1].title)")
                                    .lineLimit(1)
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .font(TerminalTheme.mono(12, weight: .bold))
                            .foregroundStyle(TerminalTheme.accentOrange)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .padding(.horizontal, 12)
                            .overlay(CornerBracketsShape(length: 6).stroke(TerminalTheme.accentOrange, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                        .padding(.top, 20)
                        .padding(.bottom, 72)
                    }
                    }
                }
                .simultaneousGesture(DragGesture(minimumDistance: 1).onChanged { _ in tracker.recordActivity() })
                .onTapGesture {
                    tracker.recordActivity()
                    withAnimation(.easeInOut(duration: 0.15)) { showControls.toggle() }
                }
                .onChange(of: chapterIndex) { _, _ in
                    scrollProxy.scrollTo("manhwa-top", anchor: .top)
                }
                .overlay(alignment: .bottomTrailing) {
                    if !panelURLs.isEmpty || !localPanels.isEmpty {
                        Button {
                            withAnimation(.easeOut(duration: 0.25)) {
                                scrollProxy.scrollTo("manhwa-top", anchor: .top)
                            }
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(TerminalTheme.accentOrange)
                                .padding(10)
                                .background(TerminalTheme.background.opacity(0.9))
                                .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.accentOrange, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 16)
                        .padding(.bottom, showControls ? 72 : 44)
                        .accessibilityLabel("Scroll to top")
                    }
                }
            }

            if !showControls {
                frostedBottomProgress
            }

            if showControls {
                controlsOverlay
                    .overlay(alignment: .top) {
                        DownloadVisualizerView(manager: downloadManager)
                            .padding(.horizontal, 16)
                            .padding(.top, 60)
                    }
            }
        }
        .sheet(item: Binding(
            get: { safariURL.map { ManhwaSafariItem(url: $0) } },
            set: { safariURL = $0?.url }
        )) { item in
            ManhwaSafariView(url: item.url)
        }
        .sheet(isPresented: $showChapters) {
            ReaderChaptersSheet(
                bookTitle: book.title,
                chapters: [],
                storedEntries: entries,
                currentChapterIndex: chapterIndex,
                maxReadChapterIndex: max(book.lastChapterIndex, chapterIndex),
                canSync: book.sourceURLString != nil,
                isSyncing: false,
                syncStatus: statusMessage,
                onSelectChapter: { idx in
                    showChapters = false
                    switchToChapter(idx)
                },
                onSync: { Task { await syncMangaDexChapters() } },
                onClose: { showChapters = false }
            )
        }
        .onAppear {
            entries = LibraryService.loadChapterEntries(for: book.id) ?? []
            chapterIndex = min(max(0, book.lastChapterIndex), max(0, openEntries.count - 1))
            tracker.start(bookID: book.id)
            Task {
                if book.isAdult && entries.isEmpty, let src = book.sourceURLString, let url = URL(string: src) {
                    isLoading = true
                    entries = (try? await ManhwaSourceRouter.fetchChapters(seriesURL: url)) ?? []
                    isLoading = false
                    chapterIndex = min(max(0, book.lastChapterIndex), max(0, openEntries.count - 1))
                }
                await loadCurrentChapter()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive { tracker.pause() }
            else if phase == .active { tracker.recordActivity() }
        }
        .onDisappear { saveAndClose() }
    }

    @ViewBuilder
    private func localPanelImage(_ url: URL) -> some View {
        if let data = try? Data(contentsOf: url), let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
        }
    }

    private var frostedBottomProgress: some View {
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
            HStack(spacing: 12) {
                Button {
                    saveAndClose()
                    dismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                        Text("back")
                    }
                    .font(TerminalTheme.mono(13, weight: .semibold))
                    .foregroundStyle(TerminalTheme.accentOrange)
                }
                Spacer()
                if !book.isAdult {
                    Button(downloadManager.isActive ? "saving..." : "save 5") {
                        downloadManager.downloadNextManhwaChapters(
                            count: 5,
                            startIndex: chapterIndex,
                            openEntries: openEntries,
                            book: book
                        ) {
                            Task { await loadCurrentChapter() }
                        }
                    }
                    .font(TerminalTheme.mono(11, weight: .semibold))
                    .foregroundStyle(TerminalTheme.accentOrange)
                    .disabled(downloadManager.isActive)
                }

                Button("chapters") { showChapters = true }
                    .font(TerminalTheme.mono(12))
                    .foregroundStyle(TerminalTheme.primaryText)
            }
            .padding()
            .background(TerminalTheme.background.opacity(0.95))

            Spacer()

            HStack {
                Button {
                    if chapterIndex > 0 {
                        switchToChapter(chapterIndex - 1)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                        Text("prev")
                    }
                }
                .disabled(chapterIndex == 0)

                Spacer()
                Text("ch \(chapterIndex + 1)/\(max(1, openEntries.count)) · \(readPercentage)%")
                    .foregroundStyle(TerminalTheme.dimText)
                Spacer()

                Button {
                    if chapterIndex + 1 < openEntries.count {
                        switchToChapter(chapterIndex + 1)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("next")
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    }
                }
                .disabled(chapterIndex + 1 >= openEntries.count)
            }
            .font(TerminalTheme.mono(13, weight: .semibold))
            .foregroundStyle(TerminalTheme.primaryText)
            .padding()
            .background(TerminalTheme.background.opacity(0.95))
        }
    }

    private func switchToChapter(_ newIndex: Int, proxy: ScrollViewProxy? = nil) {
        guard openEntries.indices.contains(newIndex) else { return }
        chapterIndex = newIndex
        visiblePanelIndices.removeAll()
        panelURLs = []
        localPanels = []
        proxy?.scrollTo("manhwa-top", anchor: .top)
        Task { await loadCurrentChapter() }
    }

    private func loadCurrentChapter() async {
        guard openEntries.indices.contains(chapterIndex) else { return }
        let targetIndex = chapterIndex
        let entry = openEntries[targetIndex]
        panelURLs = []
        localPanels = ManhwaCacheService.savedPanelFiles(bookID: book.id, chapterURLString: entry.urlString)
        if !localPanels.isEmpty {
            startNextChapterPrefetch(from: targetIndex)
            return
        }

        if prefetchedChapterURL == entry.urlString, !prefetchedPanelURLs.isEmpty {
            panelURLs = prefetchedPanelURLs
            startNextChapterPrefetch(from: targetIndex)
            return
        }

        guard let url = URL(string: entry.urlString) else { return }
        isLoading = true
        challengeURL = nil
        defer { isLoading = false }
        do {
            let fetched = try await ManhwaSourceRouter.fetchPanelURLs(chapterURL: url, title: entry.title)
            if chapterIndex == targetIndex {
                panelURLs = fetched
                startNextChapterPrefetch(from: targetIndex)
            }
        } catch SourceFetchError.challengeDetected(let blocked) {
            challengeURL = blocked
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func startNextChapterPrefetch(from currentIndex: Int) {
        prefetchTask?.cancel()
        let nextIndex = currentIndex + 1
        guard openEntries.indices.contains(nextIndex) else { return }
        let nextEntry = openEntries[nextIndex]
        guard ManhwaCacheService.savedPanelFiles(bookID: book.id, chapterURLString: nextEntry.urlString).isEmpty,
              let nextURL = URL(string: nextEntry.urlString) else { return }

        prefetchTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            guard let urls = try? await ManhwaSourceRouter.fetchPanelURLs(chapterURL: nextURL, title: nextEntry.title),
                  !urls.isEmpty,
                  !Task.isCancelled else { return }
            prefetchedChapterURL = nextEntry.urlString
            prefetchedPanelURLs = urls
            await RemoteImagePrefetcher.prefetch(urls: urls, maxCount: 6)
        }
    }

    private func syncMangaDexChapters() async {
        guard let src = book.sourceURLString, let url = URL(string: src) else { return }
        guard let fresh = try? await ManhwaSourceRouter.fetchChapters(seriesURL: url), !fresh.isEmpty else { return }
        LibraryService.saveChapterEntries(fresh, for: book.id)
        entries = fresh
        await NotificationService.scheduleUnlockNotifications(for: book.title, entries: fresh)
        await loadCurrentChapter()
    }

    private func saveNext5Chapters() async {
        isSavingBatch = true
        defer { isSavingBatch = false }
        var saved = 0
        for idx in chapterIndex..<min(openEntries.count, chapterIndex + 5) {
            let entry = openEntries[idx]
            guard ManhwaCacheService.savedPanelFiles(bookID: book.id, chapterURLString: entry.urlString).isEmpty,
                  let url = URL(string: entry.urlString) else { continue }
            if let urls = try? await ManhwaSourceRouter.fetchPanelURLs(chapterURL: url, title: entry.title) {
                _ = await ManhwaCacheService.saveOptimizedChapter(bookID: book.id, chapterURLString: entry.urlString, panelURLs: urls)
                saved += 1
            }
        }
        statusMessage = "Compressed & saved \(saved) chapter(s)."
        await loadCurrentChapter()
    }

    private func saveAndClose() {
        prefetchTask?.cancel()
        if !openEntries.isEmpty {
            book.lastChapterIndex = chapterIndex
            book.progress = Double(chapterIndex + 1) / Double(openEntries.count)
            try? modelContext.save()
        }
        tracker.stopAndPersist(
            book: book,
            pagesRead: max(1, (visiblePanelIndices.max() ?? 0) / 3),
            wordsRead: 0,
            context: modelContext,
            thresholdSeconds: settings.dailyGoalSeconds
        )
    }
}

private struct ManhwaSafariItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

private struct ManhwaSafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
