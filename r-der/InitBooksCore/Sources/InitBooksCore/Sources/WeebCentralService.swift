import Foundation

/// Open HTML client for WeebCentral (`weebcentral.com`, zero Cloudflare gate).
public enum WeebCentralService {
    private static let baseURL = "https://weebcentral.com"

    public static func fetchManhwaCatalog(
        query: String? = nil,
        limit: Int = 32,
        offset: Int = 0,
        statuses: [String] = [],
        sort: ManhwaSortOption = .popular
    ) async throws -> [AsuraNovelSummary] {
        var components = URLComponents(string: "\(baseURL)/search/data")!
        let sortParam: String
        let orderParam: String
        switch sort {
        case .popular, .chaptersHigh, .chaptersLow:
            sortParam = "Popularity"
            orderParam = "Descending"
        case .latest:
            sortParam = "Latest Updates"
            orderParam = "Descending"
        case .title:
            sortParam = "Alphabet"
            orderParam = "Ascending"
        }
        var items = [
            URLQueryItem(name: "limit", value: "\(limit)"),
            URLQueryItem(name: "offset", value: "\(max(0, offset))"),
            URLQueryItem(name: "included_type", value: "Manhwa"),
            URLQueryItem(name: "sort", value: sortParam),
            URLQueryItem(name: "order", value: orderParam),
            URLQueryItem(name: "display_mode", value: "Minimal Display")
        ]
        for status in statuses where status != "all" {
            items.append(URLQueryItem(name: "included_status", value: status.capitalized))
        }
        if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            items.append(URLQueryItem(name: "text", value: q))
        }
        components.queryItems = items
        guard let url = components.url else { throw SourceFetchError.emptyResponse }

        let force = query != nil || offset > 0 || !statuses.isEmpty || sort != .popular
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: url, cacheTTL: 300, forceRefresh: force)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        return parseCatalogHTML(html)
    }

    public static func parseCatalogHTML(_ html: String) -> [AsuraNovelSummary] {
        let articlePattern = #"<article[^>]*>([\s\S]*?)</article>"#
        guard let regex = try? NSRegularExpression(pattern: articlePattern) else { return [] }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var seen = Set<String>()

        return matches.compactMap { match -> AsuraNovelSummary? in
            guard let block = match.safeCapture(1, in: ns),
                  let urlStr = firstMatch(in: block, pattern: #"href="(https://weebcentral\.com/series/[^"]+)""#),
                  let seriesURL = URL(string: urlStr),
                  seen.insert(seriesURL.absoluteString).inserted else { return nil }
            let rawTitle = firstMatch(in: block, pattern: #"<h2[^>]*>([\s\S]*?)</h2>"#)
                ?? firstMatch(in: block, pattern: #"data-tip="([^"]+)""#)
                ?? "Untitled"
            let title = rawTitle.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let coverStr = firstMatch(in: block, pattern: #"<img[^>]+src="([^"]+)""#)
            let comps = seriesURL.pathComponents.filter { $0 != "/" }
            let fallbackCover = comps.count >= 2 ? URL(string: "https://temp.compsci88.com/cover/fallback/\(comps[1]).jpg") : nil
            let coverURL = coverStr.flatMap { URL(string: $0) } ?? fallbackCover
            let status = (firstMatch(in: block, pattern: #"<div>(Ongoing|Completed|Hiatus|Cancelled)</div>"#) ?? "ongoing").lowercased()
            let tagsSection = firstMatch(in: block, pattern: #"Tag\(s\):([\s\S]*?)</section>"#) ?? ""
            let tagSource = tagsSection.isEmpty ? block : tagsSection
            let genres = allMatches(in: tagSource, pattern: #"<span>([^<,]+),?</span>"#)
                .filter { !$0.isEmpty && $0 != "Tag(s):" }
            let latestChapter = firstMatch(in: block, pattern: #"(?:Chapter|Ch\.?)\s*(\d+(?:\.\d+)?)"#)

            return AsuraNovelSummary(
                title: title,
                description: "",
                coverURL: coverURL,
                seriesURL: seriesURL,
                status: status,
                genres: genres,
                latestChapter: latestChapter
            )
        }
    }

    public static func fetchSeriesDetail(seriesURL: URL) async throws -> (description: String, latestChapter: String?) {
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: seriesURL, cacheTTL: 600)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        var detail = parseSeriesDetailHTML(html)
        if detail.latestChapter == nil, let chapters = try? await fetchChapters(seriesURL: seriesURL), !chapters.isEmpty {
            let maxNum = chapters.compactMap { extractChapterNumber(from: $0.title) }.max()
            detail.latestChapter = maxNum.map { $0.rounded() == $0 ? String(Int($0)) : String(format: "%g", $0) } ?? "\(chapters.count)"
        }
        return detail
    }

    public static func parseSeriesDetailHTML(_ html: String) -> (description: String, latestChapter: String?) {
        let rawDesc = firstMatch(in: html, pattern: #"<strong>\s*Description\s*</strong>[\s\S]{0,250}?<p[^>]*>([\s\S]*?)</p>"#)
            ?? firstMatch(in: html, pattern: #"<meta\s+name="description"\s+content="([^"]+)""#)
            ?? ""
        let desc = decodeHTMLEntities(
            rawDesc.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        )

        let chapterMatches = allMatches(in: html, pattern: #"href="/chapters/[A-Z0-9]+"[\s\S]{0,500}?<span class="">\s*([^<]+?)\s*</span>"#)
        let maxNum = chapterMatches.compactMap { extractChapterNumber(from: $0) }.max()
        let latest = maxNum.map { $0.rounded() == $0 ? String(Int($0)) : String(format: "%g", $0) }
        return (desc, latest)
    }

    private static func extractChapterNumber(from text: String) -> Double? {
        guard let numStr = firstMatch(in: text, pattern: #"(?:Chapter|Episode|Ch\.?|Ep\.?)\s*#?(\d+(?:\.\d+)?)"#)
                ?? firstMatch(in: text, pattern: #"(\d+(?:\.\d+)?)"#) else { return nil }
        return Double(numStr)
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&ldquo;", with: "“")
            .replacingOccurrences(of: "&rdquo;", with: "”")
            .replacingOccurrences(of: "&rsquo;", with: "’")
            .replacingOccurrences(of: "&hellip;", with: "…")
    }

    public static func fetchChapters(seriesURL: URL) async throws -> [StoredChapterEntry] {
        let comps = seriesURL.pathComponents.filter { $0 != "/" }
        guard comps.count >= 2,
              let listURL = URL(string: "\(baseURL)/series/\(comps[1])/full-chapter-list") else {
            throw SourceFetchError.emptyResponse
        }
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: listURL, cacheTTL: 600)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        return parseChapterListHTML(html)
    }

    public static func parseChapterListHTML(_ html: String) -> [StoredChapterEntry] {
        let pattern = #"href="(/chapters/[A-Z0-9]+)"[\s\S]{0,700}?<span class="">\s*([^<]+?)\s*</span>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))

        let parsed: [StoredChapterEntry] = matches.compactMap { match in
            guard let path = match.safeCapture(1, in: ns),
                  let title = match.safeCapture(2, in: ns)?.trimmingCharacters(in: .whitespacesAndNewlines) else {
                return nil
            }
            return StoredChapterEntry(
                title: title,
                urlString: "\(baseURL)\(path)",
                content: nil,
                isLocked: false
            )
        }
        return parsed.reversed()
    }

    public static func fetchPanelURLs(chapterURL: URL) async throws -> [URL] {
        guard let imagesURL = URL(string: "\(chapterURL.absoluteString)/images?is_prev=False&current_page=1&reading_style=long_strip") else {
            throw SourceFetchError.emptyResponse
        }
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: imagesURL, cacheTTL: 604_800)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        return parsePanelImagesHTML(html)
    }

    public static func parsePanelImagesHTML(_ html: String) -> [URL] {
        let pattern = #"<img[^>]+src="([^"]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = html as NSString
        return regex.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap {
            guard let urlStr = $0.safeCapture(1, in: ns) else { return nil }
            return URL(string: urlStr)
        }
    }

    private static func firstMatch(in text: String, pattern: String) -> String? {
        let ns = text as NSString
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return match.safeCapture(1, in: ns)
    }

    private static func allMatches(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            $0.safeCapture(1, in: ns)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
