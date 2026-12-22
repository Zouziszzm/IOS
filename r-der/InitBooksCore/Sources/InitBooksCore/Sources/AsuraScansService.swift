import Foundation

public struct AsuraNovelSummary: Identifiable, Hashable, Sendable {
    public var id: String { seriesURL.absoluteString }
    public let title: String
    public let description: String
    public let coverURL: URL?
    public let seriesURL: URL
    public let status: String
    public let genres: [String]
    public let latestChapter: String?
    public let latestUnlockedChapter: String?

    public var numericLatestChapter: Double? {
        latestChapter?.numericChapterValue
    }

    public var hasLockedChapters: Bool {
        latestUnlockedChapter != nil
    }

    public init(
        title: String,
        description: String,
        coverURL: URL?,
        seriesURL: URL,
        status: String = "",
        genres: [String] = [],
        latestChapter: String? = nil,
        latestUnlockedChapter: String? = nil
    ) {
        self.title = title
        self.description = description
        self.coverURL = coverURL
        self.seriesURL = seriesURL
        self.status = status
        self.genres = genres
        self.latestChapter = latestChapter
        self.latestUnlockedChapter = latestUnlockedChapter
    }
}

public struct AsuraChapter: Identifiable, Sendable, Equatable {
    public var id: String { url.absoluteString }
    public let title: String
    public let url: URL
    public let isLocked: Bool
    public let unlocksAt: Date?

    public init(title: String, url: URL, isLocked: Bool, unlocksAt: Date? = nil) {
        self.title = title
        self.url = url
        self.isLocked = isLocked
        self.unlocksAt = unlocksAt
    }

    public func isCurrentlyLocked(now: Date = Date()) -> Bool {
        guard isLocked else { return false }
        if let unlocksAt {
            return now < unlocksAt
        }
        return true
    }
}

public struct AsuraSeries: Sendable, Equatable {
    public let title: String
    public let description: String
    public let coverURL: URL?
    public let url: URL
    public let chapters: [AsuraChapter]

    public init(title: String, description: String = "", coverURL: URL? = nil, url: URL, chapters: [AsuraChapter]) {
        self.title = title
        self.description = description
        self.coverURL = coverURL
        self.url = url
        self.chapters = chapters
    }
}

/// On-demand AsuraScans client with strict caching, lock awareness, and zero background polling.
public enum AsuraScansService {
    public static let baseURL = URL(string: "https://asurascans.com")!
    public static let novelsCatalogURL = URL(string: "https://asurascans.com/novels")!
    public static let manhwaCatalogURL = URL(string: "https://asurascans.com/comics")!

    public static func fetchNovelCatalog(page: Int = 1, forceRefresh: Bool = false) async throws -> [AsuraNovelSummary] {
        let targetURL: URL
        if page > 1, let paged = URL(string: "https://asurascans.com/novels?page=\(page)") {
            targetURL = paged
        } else {
            targetURL = novelsCatalogURL
        }
        let data = try await RateLimitedHTTPClient.shared.fetchData(
            url: targetURL,
            cacheTTL: 1200, // 20-minute catalog cooldown
            forceRefresh: forceRefresh
        )
        guard let html = String(data: data, encoding: .utf8), !html.isEmpty else {
            throw SourceFetchError.emptyResponse
        }
        return parseNovelCatalogHTML(html, baseURL: targetURL)
    }

    public static func fetchManhwaCatalog(page: Int = 1, forceRefresh: Bool = false) async throws -> [AsuraNovelSummary] {
        let targetURL: URL
        if page > 1, let paged = URL(string: "https://asurascans.com/comics?page=\(page)") {
            targetURL = paged
        } else {
            targetURL = manhwaCatalogURL
        }
        let data = try await RateLimitedHTTPClient.shared.fetchData(
            url: targetURL,
            cacheTTL: 1200,
            forceRefresh: forceRefresh
        )
        guard let html = String(data: data, encoding: .utf8), !html.isEmpty else {
            throw SourceFetchError.emptyResponse
        }
        return parseManhwaCatalogHTML(html, baseURL: targetURL)
    }

    public static func fetchManhwaPanelURLs(chapter: AsuraChapter) async throws -> [URL] {
        if chapter.isCurrentlyLocked() {
            throw SourceFetchError.lockedChapter(unlocksAt: chapter.unlocksAt)
        }
        let data = try await RateLimitedHTTPClient.shared.fetchData(
            url: chapter.url,
            cacheTTL: 604_800
        )
        guard let html = String(data: data, encoding: .utf8), !html.isEmpty else {
            throw SourceFetchError.emptyResponse
        }
        let urls = parseManhwaPanelURLs(html, baseURL: chapter.url)
        guard !urls.isEmpty else {
            throw SourceFetchError.emptyResponse
        }
        return urls
    }

    public static func fetchSeries(url: URL, forceRefresh: Bool = false) async throws -> AsuraSeries {
        let data = try await RateLimitedHTTPClient.shared.fetchData(
            url: url,
            cacheTTL: 1200, // 20-minute metadata cooldown
            forceRefresh: forceRefresh
        )
        guard let html = String(data: data, encoding: .utf8), !html.isEmpty else {
            throw SourceFetchError.emptyResponse
        }
        return parseSeriesHTML(html, seriesURL: url)
    }

    public static func fetchOpenChapterText(chapter: AsuraChapter) async throws -> String {
        if chapter.isCurrentlyLocked() {
            throw SourceFetchError.lockedChapter(unlocksAt: chapter.unlocksAt)
        }
        // Cache downloaded chapters for 7 days so re-reading makes 0 network calls.
        let data = try await RateLimitedHTTPClient.shared.fetchData(
            url: chapter.url,
            cacheTTL: 604_800
        )
        guard let html = String(data: data, encoding: .utf8) else {
            throw SourceFetchError.emptyResponse
        }
        let extracted = EPUBParser.extractText(fromXHTML: html).body
        guard !extracted.isEmpty else {
            throw SourceFetchError.emptyResponse
        }
        return extracted
    }

    /// Parses AsuraScans `/novels` Astro payload, `<article>` cards, or rendered DOM links.
    public static func parseNovelCatalogHTML(_ html: String, baseURL: URL) -> [AsuraNovelSummary] {
        let astroNovels = parseAstroSeries(from: html, baseURL: baseURL, pathPrefix: "/novels/")
        if !astroNovels.isEmpty {
            return astroNovels
        }
        let domNovels = parseRenderedLinks(from: html, baseURL: baseURL, pathPrefix: "/novels/")
        if !domNovels.isEmpty {
            return domNovels
        }

        let cardPattern = #"<article[^>]*>([\s\S]*?)</article>"#
        guard let cardRegex = try? NSRegularExpression(pattern: cardPattern, options: [.caseInsensitive]) else {
            return []
        }
        let nsHTML = html as NSString
        let matches = cardRegex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        var seen = Set<String>()
        var novels: [AsuraNovelSummary] = []

        for match in matches {
            guard let block = match.safeCapture(1, in: nsHTML) else { continue }
            let lower = block.lowercased()
            let isComic = lower.contains("manhwa") || lower.contains("manhua") || lower.contains("manga") || lower.contains("comic")
            let isNovel = lower.contains("novel") || lower.contains("ebook")
            if isComic && !isNovel { continue }
            if !isNovel { continue }

            guard let href = firstCapture(in: block, pattern: #"href=["']([^"']+)["']"#),
                  let seriesURL = URL(string: href, relativeTo: baseURL)?.absoluteURL else {
                continue
            }
            guard seen.insert(seriesURL.absoluteString).inserted else { continue }

            let title = stripTags(firstCapture(in: block, pattern: #"<h[234][^>]*>([\s\S]*?)</h[234]>"#)
                ?? firstCapture(in: block, pattern: #"title=["']([^"']+)["']"#)
                ?? seriesURL.lastPathComponent)
            let desc = stripTags(firstCapture(in: block, pattern: #"<p[^>]*>([\s\S]*?)</p>"#) ?? "")
            let imgSrc = firstCapture(in: block, pattern: #"(?:data-src|src)=["']([^"']+)["']"#)
            let coverURL = imgSrc.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }

            guard !title.isEmpty else { continue }
            novels.append(AsuraNovelSummary(
                title: title,
                description: desc,
                coverURL: coverURL,
                seriesURL: seriesURL
            ))
        }
        return novels
    }

    /// Parses AsuraScans `/comics` Astro payload or rendered DOM links for manhwa series.
    public static func parseManhwaCatalogHTML(_ html: String, baseURL: URL) -> [AsuraNovelSummary] {
        for prefix in ["/comics/", "/comic/", "/series/"] {
            let astro = parseAstroSeries(from: html, baseURL: baseURL, pathPrefix: prefix)
            if !astro.isEmpty { return astro }
        }
        for prefix in ["/comics/", "/comic/", "/series/"] {
            let dom = parseRenderedLinks(from: html, baseURL: baseURL, pathPrefix: prefix)
            if !dom.isEmpty { return dom }
        }
        return []
    }

    /// Fallback parser for rendered WKWebView DOM `<a href="...">` cards.
    private static func parseRenderedLinks(from html: String, baseURL: URL, pathPrefix: String) -> [AsuraNovelSummary] {
        let escaped = NSRegularExpression.escapedPattern(for: pathPrefix)
        let pattern = #"<a[^>]+href=["']("# + escaped + #"[^"'/?#]+)["'][^>]*>([\s\S]*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let ns = html as NSString
        var seen = Set<String>()
        var results: [AsuraNovelSummary] = []

        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            guard let href = match.safeCapture(1, in: ns),
                  let inner = match.safeCapture(2, in: ns) else { continue }
            guard !href.contains("/chapter"),
                  let seriesURL = URL(string: href, relativeTo: baseURL)?.absoluteURL,
                  seen.insert(seriesURL.absoluteString).inserted else { continue }

            let imgSrc = firstCapture(in: inner, pattern: #"(?:data-src|src)=["']([^"']+)["']"#)
            let coverURL = imgSrc.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }
            let rawTitle = firstCapture(in: inner, pattern: #"<(?:h[2-4]|span|p)[^>]*>([\s\S]*?)</(?:h[2-4]|span|p)>"#) ?? inner
            let title = stripTags(rawTitle)
            let fallbackTitle = seriesURL.lastPathComponent.replacingOccurrences(of: "-", with: " ").capitalized
            results.append(AsuraNovelSummary(
                title: title.isEmpty ? fallbackTitle : title,
                description: "",
                coverURL: coverURL,
                seriesURL: seriesURL
            ))
        }
        return results
    }

    /// Extracts ordered panel image URLs from a manhwa chapter page.
    public static func parseManhwaPanelURLs(_ html: String, baseURL: URL) -> [URL] {
        let pattern = #"<img[^>]+(?:data-src|src)=["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let ns = html as NSString
        var seen = Set<String>()
        var urls: [URL] = []
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            guard let raw = match.safeCapture(1, in: ns) else { continue }
            let lower = raw.lowercased()
            if lower.contains("logo") || lower.contains("avatar") || lower.contains("icon") { continue }
            if let url = URL(string: raw, relativeTo: baseURL)?.absoluteURL, seen.insert(url.absoluteString).inserted {
                urls.append(url)
            }
        }
        return urls
    }

    private static func parseAstroNovels(from html: String, baseURL: URL) -> [AsuraNovelSummary] {
        parseAstroSeries(from: html, baseURL: baseURL, pathPrefix: "/novels/")
    }

    private static func parseAstroSeries(from html: String, baseURL: URL, pathPrefix: String) -> [AsuraNovelSummary] {
        let decoded = html
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&#39;", with: "'")

        let escapedPrefix = NSRegularExpression.escapedPattern(for: pathPrefix)
        guard let urlRegex = try? NSRegularExpression(pattern: #""public_url":\[0,"("# + escapedPrefix + #"[^"/]+)"\]"#) else {
            return []
        }
        let nsText = decoded as NSString
        let matches = urlRegex.matches(in: decoded, range: NSRange(location: 0, length: nsText.length))
        var seen = Set<String>()
        var results: [AsuraNovelSummary] = []

        for match in matches {
            guard let rawPath = match.safeCapture(1, in: nsText) else { continue }
            guard let seriesURL = URL(string: rawPath, relativeTo: baseURL)?.absoluteURL,
                  seen.insert(seriesURL.absoluteString).inserted else { continue }

            // Look back up to 8000 chars before `public_url` for this series' fields (handles long descriptions + recent_chapters).
            let endLoc = match.range.location
            let startLoc = max(0, endLoc - 8000)
            var block = nsText.substring(with: NSRange(location: startLoc, length: endLoc - startLoc))
            if let lastBoundary = block.range(of: #""public_url":[0,"#, options: .backwards) {
                block = String(block[lastBoundary.upperBound...])
            }

            // Use the first `"title":[0,"..."]` in the block (before `recent_chapters`).
            let parts = block.components(separatedBy: "\"recent_chapters\"")
            let mainSection = parts.first ?? block
            let recentSection = parts.count > 1 ? parts.dropFirst().joined(separator: "\"recent_chapters\"") : ""
            guard let rawTitle = firstCapture(in: mainSection, pattern: #""title":\[0,"((?:[^"\\]|\\.)*)"\]"#) else {
                continue
            }
            let title = stripTags(unescapeJSON(rawTitle))
            guard !title.isEmpty else { continue }

            let rawDesc = firstCapture(in: mainSection, pattern: #""description":\[0,"((?:[^"\\]|\\.)*)"\]"#) ?? ""
            let rawCover = firstCapture(in: mainSection, pattern: #""cover_url":\[0,"((?:[^"\\]|\\.)*)"\]"#) ?? ""
            let status = (firstCapture(in: mainSection, pattern: #""status":\[0,"([^"]*)"\]"#) ?? "").lowercased()
            let genresSection = firstCapture(in: mainSection, pattern: #""genres":\[1,(\[[\s\S]*?\]\])"#) ?? ""
            let genres = parseGenres(from: genresSection)
            let chapterInfo = parseAstroChapterCounts(mainSection: mainSection, recentSection: recentSection)

            results.append(AsuraNovelSummary(
                title: title,
                description: stripTags(unescapeJSON(rawDesc)),
                coverURL: rawCover.isEmpty ? nil : URL(string: unescapeJSON(rawCover), relativeTo: baseURL)?.absoluteURL,
                seriesURL: seriesURL,
                status: status,
                genres: genres,
                latestChapter: chapterInfo.latest,
                latestUnlockedChapter: chapterInfo.latestUnlocked
            ))
        }
        return results
    }

    private static func parseAstroChapterCounts(
        mainSection: String,
        recentSection: String
    ) -> (latest: String?, latestUnlocked: String?) {
        var maxAll: Double?
        if let countStr = firstCapture(
            in: mainSection,
            pattern: #""(?:chapter_count|total_chapters|latest_chapter)":\[0,"?(\d+(?:\.\d+)?)"?\]"#
        ), let val = Double(countStr) {
            maxAll = val
        }

        var maxUnlocked: Double?
        var hasLocked = false

        if !recentSection.isEmpty,
           let chRegex = try? NSRegularExpression(
               pattern: #""(?:number|chapter|name|title)":\[0,"?(?:Chapter\s*)?(\d+(?:\.\d+)?)"?\]"#,
               options: [.caseInsensitive]
           ) {
            let ns = recentSection as NSString
            let matches = chRegex.matches(in: recentSection, range: NSRange(location: 0, length: ns.length))
            for (idx, match) in matches.enumerated() {
                guard let numStr = match.safeCapture(1, in: ns),
                      let num = Double(numStr) else { continue }
                let nextLoc = (idx + 1 < matches.count) ? matches[idx + 1].range.location : ns.length
                let sliceStart = match.range.location
                let sliceLen = min(ns.length - sliceStart, max(match.range.length + 120, nextLoc - sliceStart))
                let window = ns.substring(with: NSRange(location: sliceStart, length: sliceLen)).lowercased()
                let isLocked = window.contains("\"is_locked\":[0,true]")
                    || window.contains("\"early_access\":[0,true]")
                    || window.contains("\"locked\":[0,true]")
                    || window.range(of: #""unlock_at":\[0,"[^"]+""#, options: .regularExpression) != nil

                if let currentMax = maxAll {
                    maxAll = max(currentMax, num)
                } else {
                    maxAll = num
                }

                if isLocked {
                    hasLocked = true
                } else if let currentUnlocked = maxUnlocked {
                    maxUnlocked = max(currentUnlocked, num)
                } else {
                    maxUnlocked = num
                }
            }
        }

        guard let total = maxAll, total > 0 else { return (nil, nil) }
        let latestStr = formatChapterNumber(total)
        if hasLocked, let unlocked = maxUnlocked, unlocked < total {
            return (latestStr, formatChapterNumber(unlocked))
        }
        return (latestStr, nil)
    }

    private static func formatChapterNumber(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%g", value)
    }

    private static func parseGenres(from raw: String) -> [String] {
        var results: [String] = []
        for pattern in [#""name":\[0,"([^"]+)"\]"#, #"\[0,"([^"]+)"\]"#] {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let ns = raw as NSString
                let items = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
                    .compactMap { $0.safeCapture(1, in: ns) }
                if !items.isEmpty {
                    results = items
                    break
                }
            }
        }
        return results
    }

    private static func unescapeJSON(_ s: String) -> String {
        s.replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\n", with: " ")
            .replacingOccurrences(of: "\\/", with: "/")
    }

    public static func parseSeriesHTML(_ html: String, seriesURL: URL, now: Date = Date()) -> AsuraSeries {
        let title = stripTags(firstCapture(in: html, pattern: #"<h1[^>]*>([\s\S]*?)</h1>"#)
            ?? seriesURL.lastPathComponent.replacingOccurrences(of: "-", with: " ").capitalized)
        let desc = stripTags(firstCapture(in: html, pattern: #"<(?:div|p)[^>]*class=["'][^"']*(?:synopsis|summary|description)[^"']*["'][^>]*>([\s\S]*?)</(?:div|p)>"#) ?? "")
        let coverSrc = firstCapture(in: html, pattern: #"<img[^>]+class=["'][^"']*cover[^"']*["'][^>]+(?:data-src|src)=["']([^"']+)["']"#)
        let coverURL = coverSrc.flatMap { URL(string: $0, relativeTo: seriesURL)?.absoluteURL }

        let pattern = #"<a[^>]+href=["']([^"']*chapter[^"']*)["'][^>]*>([\s\S]*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return AsuraSeries(title: title, description: desc, coverURL: coverURL, url: seriesURL, chapters: [])
        }

        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        var seen = Set<String>()
        var chapters: [AsuraChapter] = []

        for match in matches {
            guard let href = match.safeCapture(1, in: nsHTML),
                  let inner = match.safeCapture(2, in: nsHTML) else { continue }
            guard let url = URL(string: href, relativeTo: seriesURL)?.absoluteURL else { continue }
            guard seen.insert(url.absoluteString).inserted else { continue }

            let plain = stripTags(inner)
            let isLocked = inner.localizedCaseInsensitiveContains("lock")
                || inner.localizedCaseInsensitiveContains("early access")
                || inner.localizedCaseInsensitiveContains("timer")
            let unlocksAt = parseUnlockDate(from: plain, now: now)

            chapters.append(AsuraChapter(
                title: plain.isEmpty ? url.lastPathComponent : plain,
                url: url,
                isLocked: isLocked,
                unlocksAt: unlocksAt
            ))
        }

        let ordered = chapters.sorted { a, b in
            let numA = chapterNumber(from: a)
            let numB = chapterNumber(from: b)
            switch (numA, numB) {
            case let (x?, y?) where x != y:
                return x < y
            default:
                return false
            }
        }
        return AsuraSeries(title: title, description: desc, coverURL: coverURL, url: seriesURL, chapters: ordered)
    }

    private static func chapterNumber(from chapter: AsuraChapter) -> Double? {
        let target = chapter.url.path + " " + chapter.title
        guard let regex = try? NSRegularExpression(pattern: #"(?:chapter[-/\s]*)(\d+(?:\.\d+)?)"#, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = target as NSString
        guard let match = regex.firstMatch(in: target, range: NSRange(location: 0, length: ns.length)),
              let numStr = match.safeCapture(1, in: ns) else { return nil }
        return Double(numStr)
    }

    private static func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let nsText = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: nsText.length)) else { return nil }
        return match.safeCapture(1, in: nsText)
    }

    private static func stripTags(_ text: String) -> String {
        text
            .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseUnlockDate(from text: String, now: Date) -> Date? {
        let lower = text.lowercased()
        var seconds: TimeInterval = 0
        if let hMatch = lower.range(of: #"(\d+)\s*h"#, options: .regularExpression),
           let hVal = Double(lower[hMatch].filter(\.isNumber)) {
            seconds += hVal * 3600
        }
        if let mMatch = lower.range(of: #"(\d+)\s*m"#, options: .regularExpression),
           let mVal = Double(lower[mMatch].filter(\.isNumber)) {
            seconds += mVal * 60
        }
        return seconds > 0 ? now.addingTimeInterval(seconds) : nil
    }
}
