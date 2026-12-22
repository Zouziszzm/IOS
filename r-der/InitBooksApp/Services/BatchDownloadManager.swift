import Foundation
import InitBooksCore
import SwiftData

/// Coordinates sequential chapter batch downloads with real-time progress and byte-size metrics.
@Observable
@MainActor
public final class BatchDownloadManager {
    public private(set) var isActive = false
    public private(set) var currentTitle = ""
    public private(set) var completedChapters = 0
    public private(set) var totalChapters = 0
    public private(set) var savedBytes = 0
    public private(set) var statusNote: String?

    private var activeTask: Task<Void, Never>?

    public init() {}

    public var progress: Double {
        guard totalChapters > 0 else { return 0 }
        return Double(completedChapters) / Double(totalChapters)
    }

    public func cancel() {
        activeTask?.cancel()
        activeTask = nil
        isActive = false
        statusNote = "Cancelled."
    }

    public func downloadNextNovelChapters(
        count: Int = 10,
        entries: [StoredChapterEntry],
        book: Book,
        context: ModelContext,
        onUpdated: @escaping ([StoredChapterEntry]) -> Void
    ) {
        guard !isActive else { return }
        let targets = entries.indices.filter {
            !entries[$0].isCurrentlyLocked() && entries[$0].content == nil
        }.prefix(count)
        guard !targets.isEmpty else { return }

        isActive = true
        completedChapters = 0
        totalChapters = targets.count
        savedBytes = 0
        statusNote = nil

        activeTask = Task {
            var updated = entries
            for idx in targets {
                if Task.isCancelled { break }
                let entry = updated[idx]
                currentTitle = entry.title
                if let url = URL(string: entry.urlString) {
                    let chapter = AsuraChapter(title: entry.title, url: url, isLocked: false)
                    if let text = try? await AsuraScansService.fetchOpenChapterText(chapter: chapter) {
                        updated[idx].content = text
                        savedBytes += text.utf8.count
                        completedChapters += 1
                    }
                }
            }
            LibraryService.updateChapterEntries(updated, for: book, context: context)
            onUpdated(updated)
            isActive = false
            statusNote = "Saved \(completedChapters) ch (\(formatBytes(savedBytes)))"
        }
    }

    public func downloadNextManhwaChapters(
        count: Int = 5,
        startIndex: Int,
        openEntries: [StoredChapterEntry],
        book: Book,
        onFinished: @escaping () -> Void
    ) {
        guard !isActive else { return }
        let slice = Array(openEntries.dropFirst(startIndex).prefix(count)).filter {
            ManhwaCacheService.savedPanelFiles(bookID: book.id, chapterURLString: $0.urlString).isEmpty
        }
        guard !slice.isEmpty else { return }

        isActive = true
        completedChapters = 0
        totalChapters = slice.count
        savedBytes = 0
        statusNote = nil

        activeTask = Task {
            for entry in slice {
                if Task.isCancelled { break }
                currentTitle = entry.title
                guard let url = URL(string: entry.urlString) else { continue }
                if let panelURLs = try? await ManhwaSourceRouter.fetchPanelURLs(chapterURL: url, title: entry.title) {
                    let bytes = await ManhwaCacheService.saveOptimizedChapterWithBytes(
                        bookID: book.id,
                        chapterURLString: entry.urlString,
                        panelURLs: panelURLs
                    )
                    savedBytes += bytes
                    completedChapters += 1
                }
            }
            isActive = false
            statusNote = "Saved \(completedChapters) ch (\(formatBytes(savedBytes)))"
            onFinished()
        }
    }

    public func formatBytes(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1_048_576 { return "\(bytes / 1024) KB" }
        return String(format: "%.2f MB", Double(bytes) / 1_048_576.0)
    }
}
