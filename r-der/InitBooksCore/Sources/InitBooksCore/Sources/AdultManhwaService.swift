import Foundation

/// Open HTML client for 18+ / uncensored manhwa sources (Toonily & Manhwa18).
public enum AdultManhwaService {
    private static let toonilyBase = "https://toonily.com"
    private static let manhwa18Base = "https://manhwa18.cc"

    public static func fetchToonilyCatalog(query: String? = nil, page: Int = 1) async throws -> [AsuraNovelSummary] {
        let urlStr: String
        if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty,
           let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlStr = page > 1 ? "\(toonilyBase)/search?q=\(encoded)&page=\(page)" : "\(toonilyBase)/search?q=\(encoded)"
        } else {
            urlStr = page > 1 ? "\(toonilyBase)/page/\(page)/" : "\(toonilyBase)/"
        }
        guard let url = URL(string: urlStr) else { throw SourceFetchError.emptyResponse }
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: url, cacheTTL: 300, forceRefresh: query != nil || page > 1)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        return parseToonilyCatalogHTML(html)
    }

    public static func parseToonilyCatalogHTML(_ html: String) -> [AsuraNovelSummary] {
        let pattern = #"href="(https://toonily\.com/serie/[^"/]+/)"[\s\S]{0,600}?(?:data-src|src)="([^"]+)"[\s\S]{0,300}?alt="([^"]+)""#
        let fallbackPattern = #"href="(https://toonily\.com/serie/([^"/]+)/)""#
        var seen = Set<String>()
        var results: [AsuraNovelSummary] = []

        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = html as NSString
            for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                guard let urlStr = match.safeCapture(1, in: ns),
                      !seen.contains(urlStr), let seriesURL = URL(string: urlStr) else { continue }
                seen.insert(urlStr)
                let cover = match.safeCapture(2, in: ns).flatMap { URL(string: $0) }
                let title = (match.safeCapture(3, in: ns) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let tags = title.localizedCaseInsensitiveContains("uncensored") ? ["Uncensored"] : []
                results.append(AsuraNovelSummary(title: title, description: "", coverURL: cover, seriesURL: seriesURL, status: "ongoing", genres: tags))
            }
        }
        if results.isEmpty, let regex = try? NSRegularExpression(pattern: fallbackPattern) {
            let ns = html as NSString
            for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                guard let urlStr = match.safeCapture(1, in: ns),
                      !seen.contains(urlStr), let seriesURL = URL(string: urlStr) else { continue }
                seen.insert(urlStr)
                let slug = (match.safeCapture(2, in: ns) ?? "").replacingOccurrences(of: "-", with: " ").capitalized
                results.append(AsuraNovelSummary(title: slug, description: "", coverURL: nil, seriesURL: seriesURL, status: "ongoing", genres: []))
            }
        }
        return results
    }

    public static func fetchManhwa18Catalog(query: String? = nil, page: Int = 1) async throws -> [AsuraNovelSummary] {
        let urlStr: String
        if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty,
           let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlStr = page > 1 ? "\(manhwa18Base)/search?q=\(encoded)&page=\(page)" : "\(manhwa18Base)/search?q=\(encoded)"
        } else {
            urlStr = page > 1 ? "\(manhwa18Base)/webtoons?page=\(page)" : "\(manhwa18Base)/webtoons"
        }
        guard let url = URL(string: urlStr) else { throw SourceFetchError.emptyResponse }
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: url, cacheTTL: 300, forceRefresh: query != nil || page > 1)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        return parseManhwa18CatalogHTML(html)
    }

    public static func parseManhwa18CatalogHTML(_ html: String) -> [AsuraNovelSummary] {
        let pattern = #"href="(/webtoon/[^"/]+)"[\s\S]{0,600}?(?:data-src|src)="([^"]+)"[\s\S]{0,300}?alt="([^"]+)""#
        let fallbackPattern = #"href="(/webtoon/([^"/]+))""#
        var seen = Set<String>()
        var results: [AsuraNovelSummary] = []

        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = html as NSString
            for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                guard let path = match.safeCapture(1, in: ns) else { continue }
                let fullStr = "\(manhwa18Base)\(path)"
                guard !seen.contains(fullStr), let seriesURL = URL(string: fullStr) else { continue }
                seen.insert(fullStr)
                let rawCover = match.safeCapture(2, in: ns) ?? ""
                let cover = URL(string: rawCover.hasPrefix("http") ? rawCover : "\(manhwa18Base)\(rawCover)")
                let title = (match.safeCapture(3, in: ns) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let isUncensored = title.localizedCaseInsensitiveContains("uncensored") || path.localizedCaseInsensitiveContains("raw")
                let tags = isUncensored ? ["Uncensored"] : []
                results.append(AsuraNovelSummary(title: title, description: "", coverURL: cover, seriesURL: seriesURL, status: "ongoing", genres: tags))
            }
        }
        if results.isEmpty, let regex = try? NSRegularExpression(pattern: fallbackPattern) {
            let ns = html as NSString
            for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                guard let path = match.safeCapture(1, in: ns) else { continue }
                let fullStr = "\(manhwa18Base)\(path)"
                guard !seen.contains(fullStr), let seriesURL = URL(string: fullStr) else { continue }
                seen.insert(fullStr)
                let slug = (match.safeCapture(2, in: ns) ?? "").replacingOccurrences(of: "-", with: " ").capitalized
                let tags = path.localizedCaseInsensitiveContains("raw") ? ["Uncensored"] : []
                results.append(AsuraNovelSummary(title: slug, description: "", coverURL: nil, seriesURL: seriesURL, status: "ongoing", genres: tags))
            }
        }
        return results
    }

    public static func fetchSeriesDetail(seriesURL: URL) async throws -> (description: String, latestChapter: String?) {
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: seriesURL, cacheTTL: 300)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        return parseSeriesDetailHTML(html, seriesURL: seriesURL)
    }

    public static func parseSeriesDetailHTML(_ html: String, seriesURL: URL) -> (description: String, latestChapter: String?) {
        let descPattern: String
        let chapters: [StoredChapterEntry]
        if seriesURL.host == "toonily.com" {
            descPattern = #"class="summary__content[^"]*"[\s\S]{0,200}?<p[^>]*>([\s\S]*?)</p>"#
            chapters = parseToonilyChaptersHTML(html, seriesURL: seriesURL)
        } else {
            descPattern = #"<meta\s+name="description"\s+content="([^"]+)""#
            chapters = parseManhwa18ChaptersHTML(html, seriesPath: seriesURL.path)
        }

        var desc = ""
        let ns = html as NSString
        if let regex = try? NSRegularExpression(pattern: descPattern, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
           let raw = match.safeCapture(1, in: ns) {
            desc = raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "&#8216;", with: "‘")
                .replacingOccurrences(of: "&#8217;", with: "’")
                .replacingOccurrences(of: "&#8220;", with: "“")
                .replacingOccurrences(of: "&#8221;", with: "”")
                .replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let maxNum = chapters.compactMap { entry -> Double? in
            let pattern = #"(\d+(?:\.\d+)?)"#
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let m = regex.firstMatch(in: entry.title, range: NSRange(location: 0, length: (entry.title as NSString).length)),
                  let s = m.safeCapture(1, in: entry.title as NSString) else { return nil }
            return Double(s)
        }.max()
        let latest = maxNum.map { $0.rounded() == $0 ? String(Int($0)) : String(format: "%g", $0) }
            ?? (chapters.isEmpty ? nil : "\(chapters.count)")
        return (desc, latest)
    }

    public static func fetchChapters(seriesURL: URL) async throws -> [StoredChapterEntry] {
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: seriesURL, cacheTTL: 300)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        if seriesURL.host == "toonily.com" {
            return parseToonilyChaptersHTML(html, seriesURL: seriesURL)
        }
        return parseManhwa18ChaptersHTML(html, seriesPath: seriesURL.path)
    }

    public static func parseToonilyChaptersHTML(_ html: String, seriesURL: URL) -> [StoredChapterEntry] {
        let escaped = NSRegularExpression.escapedPattern(for: seriesURL.absoluteString)
        let pattern = "href=\"(\(escaped)chapter-[^\"]+/)\""
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = html as NSString
        var seen = Set<String>()
        var entries: [StoredChapterEntry] = []
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            guard let urlStr = match.safeCapture(1, in: ns), !seen.contains(urlStr) else { continue }
            seen.insert(urlStr)
            let slug = URL(string: urlStr)?.lastPathComponent ?? "chapter"
            entries.append(StoredChapterEntry(title: slug.replacingOccurrences(of: "-", with: " "), urlString: urlStr, content: nil, isLocked: false))
        }
        return entries.reversed()
    }

    public static func parseManhwa18ChaptersHTML(_ html: String, seriesPath: String) -> [StoredChapterEntry] {
        let escaped = NSRegularExpression.escapedPattern(for: seriesPath)
        let pattern = "href=\"(\(escaped)/chapter-[^\"]+)\""
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = html as NSString
        var seen = Set<String>()
        var entries: [StoredChapterEntry] = []
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            guard let path = match.safeCapture(1, in: ns) else { continue }
            let full = "\(manhwa18Base)\(path)"
            guard !seen.contains(full) else { continue }
            seen.insert(full)
            let slug = URL(string: full)?.lastPathComponent ?? "chapter"
            entries.append(StoredChapterEntry(title: slug.replacingOccurrences(of: "-", with: " "), urlString: full, content: nil, isLocked: false))
        }
        return entries.reversed()
    }

    public static func fetchPanelURLs(chapterURL: URL) async throws -> [URL] {
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: chapterURL, cacheTTL: 300)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        return parsePanelURLsHTML(html)
    }

    public static func parsePanelURLsHTML(_ html: String) -> [URL] {
        let pattern = #"(?:data-src|src)="(https://[^"]+\.(?:jpg|jpeg|png|webp)(?:\?[^"]*)?)""#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = html as NSString
        var seen = Set<String>()
        return regex.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard let urlStr = match.safeCapture(1, in: ns) else { return nil }
            let lower = urlStr.lowercased()
            guard !lower.contains("avatar"), !lower.contains("logo"), !lower.contains("loading"), !lower.contains("banner"), !seen.contains(urlStr) else {
                return nil
            }
            seen.insert(urlStr)
            return URL(string: urlStr)
        }
    }
}
