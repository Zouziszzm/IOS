import Foundation

/// Rich series metadata returned on-demand from a source's series page or API.
public struct ManhwaSeriesDetail: Sendable, Equatable {
    public let description: String
    public let latestChapter: String?
    public let latestUnlockedChapter: String?

    public init(description: String, latestChapter: String?, latestUnlockedChapter: String? = nil) {
        self.description = description
        self.latestChapter = latestChapter
        self.latestUnlockedChapter = latestUnlockedChapter
    }
}

/// Routes manhwa chapter/panel/series requests to the matching source service.
public enum ManhwaSourceRouter {
    public static func fetchSeriesDetail(seriesURL: URL) async throws -> ManhwaSeriesDetail {
        switch seriesURL.host {
        case "api.mangadex.org":
            let detail = try await MangaDexService.fetchSeriesDetail(mangaID: seriesURL.lastPathComponent)
            return ManhwaSeriesDetail(description: detail.description, latestChapter: detail.latestChapter)
        case "flamecomics.xyz":
            let detail = try await FlameComicsService.fetchSeriesDetail(seriesURL: seriesURL)
            return ManhwaSeriesDetail(description: detail.description, latestChapter: detail.latestChapter)
        case "weebcentral.com":
            let detail = try await WeebCentralService.fetchSeriesDetail(seriesURL: seriesURL)
            return ManhwaSeriesDetail(description: detail.description, latestChapter: detail.latestChapter)
        case "toonily.com", "manhwa18.cc":
            let detail = try await AdultManhwaService.fetchSeriesDetail(seriesURL: seriesURL)
            return ManhwaSeriesDetail(description: detail.description, latestChapter: detail.latestChapter)
        default:
            let series = try await AsuraScansService.fetchSeries(url: seriesURL)
            let now = Date()
            var maxAll: Double?
            var maxUnlocked: Double?
            var hasLocked = false
            for ch in series.chapters {
                let target = ch.url.path + " " + ch.title
                let num: Double? = {
                    guard let regex = try? NSRegularExpression(pattern: #"(?:chapter[-/\s]*)(\d+(?:\.\d+)?)"#, options: [.caseInsensitive]),
                          let m = regex.firstMatch(in: target, range: NSRange(location: 0, length: (target as NSString).length)),
                          let s = m.safeCapture(1, in: target as NSString) else { return nil }
                    return Double(s)
                }()
                if let num { maxAll = max(maxAll ?? num, num) }
                if ch.isCurrentlyLocked(now: now) {
                    hasLocked = true
                } else if let num {
                    maxUnlocked = max(maxUnlocked ?? num, num)
                }
            }
            let fmt: (Double) -> String = { $0.rounded() == $0 ? String(Int($0)) : String(format: "%g", $0) }
            let latest = maxAll.map(fmt) ?? (series.chapters.isEmpty ? nil : "\(series.chapters.count)")
            let unlocked: String? = (hasLocked && maxUnlocked != nil && maxAll != nil && maxUnlocked! < maxAll!) ? fmt(maxUnlocked!) : nil
            return ManhwaSeriesDetail(description: series.description, latestChapter: latest, latestUnlockedChapter: unlocked)
        }
    }

    public static func fetchChapters(seriesURL: URL) async throws -> [StoredChapterEntry] {
        switch seriesURL.host {
        case "api.mangadex.org":
            return try await MangaDexService.fetchChapters(mangaID: seriesURL.lastPathComponent)
        case "flamecomics.xyz":
            return try await FlameComicsService.fetchChapters(seriesURL: seriesURL)
        case "weebcentral.com":
            return try await WeebCentralService.fetchChapters(seriesURL: seriesURL)
        case "toonily.com", "manhwa18.cc":
            return try await AdultManhwaService.fetchChapters(seriesURL: seriesURL)
        default:
            let series = try await AsuraScansService.fetchSeries(url: seriesURL)
            return series.chapters.map {
                StoredChapterEntry(
                    title: $0.title,
                    urlString: $0.url.absoluteString,
                    content: nil,
                    isLocked: $0.isCurrentlyLocked(),
                    unlocksAt: $0.unlocksAt
                )
            }
        }
    }

    public static func fetchPanelURLs(chapterURL: URL, title: String = "") async throws -> [URL] {
        switch chapterURL.host {
        case "api.mangadex.org":
            return try await MangaDexService.fetchPanelURLs(atHomeURL: chapterURL)
        case "flamecomics.xyz":
            return try await FlameComicsService.fetchPanelURLs(chapterURL: chapterURL)
        case "weebcentral.com":
            return try await WeebCentralService.fetchPanelURLs(chapterURL: chapterURL)
        case "toonily.com", "manhwa18.cc":
            return try await AdultManhwaService.fetchPanelURLs(chapterURL: chapterURL)
        default:
            let chapter = AsuraChapter(title: title, url: chapterURL, isLocked: false)
            return try await AsuraScansService.fetchManhwaPanelURLs(chapter: chapter)
        }
    }
}
