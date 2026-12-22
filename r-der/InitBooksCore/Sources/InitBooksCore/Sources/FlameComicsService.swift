import Foundation

/// Open Next.js client for FlameComics (`flamecomics.xyz`, zero Cloudflare gate).
public enum FlameComicsService {
    private static let baseURL = "https://flamecomics.xyz"
    private static let cdnBase = "https://cdn.flamecomics.xyz/uploads/images/series"

    public static func fetchManhwaCatalog(page: Int = 1, pageSize: Int = 40) async throws -> [AsuraNovelSummary] {
        guard let browseURL = URL(string: "\(baseURL)/browse") else { throw SourceFetchError.emptyResponse }
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: browseURL, cacheTTL: 600)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }

        var latestByID: [Int: String] = [:]
        if let homeURL = URL(string: baseURL),
           let homeData = try? await RateLimitedHTTPClient.shared.fetchData(url: homeURL, cacheTTL: 600),
           let homeHTML = String(data: homeData, encoding: .utf8) {
            latestByID = parseHomepageLatestChapters(homeHTML)
        }

        let all = parseCatalogHTML(html).map { item -> AsuraNovelSummary in
            guard item.latestChapter == nil,
                  let sid = Int(item.seriesURL.lastPathComponent),
                  let ch = latestByID[sid] else { return item }
            return AsuraNovelSummary(
                title: item.title,
                description: item.description,
                coverURL: item.coverURL,
                seriesURL: item.seriesURL,
                status: item.status,
                genres: item.genres,
                latestChapter: ch
            )
        }
        let start = max(0, (page - 1) * pageSize)
        guard start < all.count else { return [] }
        let end = min(all.count, start + pageSize)
        return Array(all[start..<end])
    }

    /// Parses latest chapter numbers per `series_id` from FlameComics homepage `latestEntries`.
    public static func parseHomepageLatestChapters(_ html: String) -> [Int: String] {
        guard let nextData = extractNextData(from: html),
              let props = nextData["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let latestEntries = pageProps["latestEntries"] as? [String: Any],
              let blocks = latestEntries["blocks"] as? [[String: Any]] else { return [:] }

        var result: [Int: String] = [:]
        for block in blocks {
            guard let seriesList = block["series"] as? [[String: Any]] else { continue }
            for s in seriesList {
                guard let sid = s["series_id"] as? Int,
                      let chapters = s["chapters"] as? [[String: Any]] else { continue }
                let maxCh = chapters.compactMap { ch -> Double? in
                    guard let raw = ch["chapter"] as? String else { return nil }
                    return Double(raw)
                }.max()
                if let maxCh {
                    result[sid] = maxCh.rounded() == maxCh ? String(Int(maxCh)) : String(format: "%g", maxCh)
                }
            }
        }
        return result
    }

    public static func fetchSeriesDetail(seriesURL: URL) async throws -> (description: String, latestChapter: String?) {
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: seriesURL, cacheTTL: 600)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        return parseSeriesDetailHTML(html)
    }

    public static func parseSeriesDetailHTML(_ html: String) -> (description: String, latestChapter: String?) {
        guard let nextData = extractNextData(from: html),
              let props = nextData["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any] else { return ("", nil) }
        let series = pageProps["series"] as? [String: Any]
        let rawDesc = series?["description"] as? String ?? ""
        let desc = rawDesc.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let chapters = pageProps["chapters"] as? [[String: Any]] ?? []
        let maxCh = chapters.compactMap { ch -> Double? in
            guard let raw = ch["chapter"] as? String else { return nil }
            return Double(raw)
        }.max()
        let latest = maxCh.map { $0.rounded() == $0 ? String(Int($0)) : String(format: "%g", $0) }
            ?? (chapters.isEmpty ? nil : "\(chapters.count)")
        return (desc, latest)
    }

    public static func parseCatalogHTML(_ html: String) -> [AsuraNovelSummary] {
        guard let nextData = extractNextData(from: html),
              let props = nextData["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let series = pageProps["series"] as? [[String: Any]] else { return [] }

        return series.compactMap { item -> AsuraNovelSummary? in
            guard let id = item["series_id"] as? Int,
                  let title = item["title"] as? String,
                  let seriesURL = URL(string: "\(baseURL)/series/\(id)") else { return nil }

            let rawDesc = item["description"] as? String ?? ""
            let desc = rawDesc.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let status = (item["status"] as? String ?? "ongoing").lowercased()
            let genres = item["categories"] as? [String] ?? []
            let coverName = item["cover"] as? String ?? ""
            let coverURL = coverName.isEmpty ? nil : URL(string: "\(cdnBase)/\(id)/\(coverName)")
            var latestChapter: String?
            if let count = item["chapter_count"] as? Int, count > 0 {
                latestChapter = "\(count)"
            } else if let chStr = item["last_chapter"] as? String ?? item["latest_chapter"] as? String, !chStr.isEmpty {
                latestChapter = chStr.replacingOccurrences(of: ".00", with: "")
            }

            return AsuraNovelSummary(
                title: title,
                description: desc,
                coverURL: coverURL,
                seriesURL: seriesURL,
                status: status,
                genres: genres,
                latestChapter: latestChapter
            )
        }
    }

    public static func fetchChapters(seriesURL: URL) async throws -> [StoredChapterEntry] {
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: seriesURL, cacheTTL: 600)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        return parseSeriesChaptersHTML(html, seriesID: seriesURL.lastPathComponent)
    }

    public static func parseSeriesChaptersHTML(_ html: String, seriesID: String) -> [StoredChapterEntry] {
        guard let nextData = extractNextData(from: html),
              let props = nextData["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let chapters = pageProps["chapters"] as? [[String: Any]] else { return [] }

        let ascending = chapters.reversed()
        return ascending.compactMap { ch -> StoredChapterEntry? in
            guard let token = ch["token"] as? String, !token.isEmpty else { return nil }
            let num = (ch["chapter"] as? String ?? "?").replacingOccurrences(of: ".00", with: "")
            let title = (ch["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let display = title.isEmpty ? "ch \(num)" : "ch \(num) — \(title)"
            return StoredChapterEntry(
                title: display,
                urlString: "\(baseURL)/series/\(seriesID)/\(token)",
                content: nil,
                isLocked: false
            )
        }
    }

    public static func fetchPanelURLs(chapterURL: URL) async throws -> [URL] {
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: chapterURL, cacheTTL: 604_800)
        guard let html = String(data: data, encoding: .utf8) else { throw SourceFetchError.emptyResponse }
        return parseChapterPanelsHTML(html, chapterURL: chapterURL)
    }

    public static func parseChapterPanelsHTML(_ html: String, chapterURL: URL) -> [URL] {
        let comps = chapterURL.pathComponents.filter { $0 != "/" }
        guard comps.count >= 3 else { return [] }
        let seriesID = comps[1]
        let token = comps[2]

        guard let nextData = extractNextData(from: html),
              let props = nextData["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let chapter = pageProps["chapter"] as? [String: Any],
              let images = chapter["images"] as? [String: [String: Any]] else { return [] }

        let sortedKeys = images.keys.sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }
        return sortedKeys.compactMap { key in
            guard let name = images[key]?["name"] as? String else { return nil }
            return URL(string: "\(cdnBase)/\(seriesID)/\(token)/\(name)")
        }
    }

    private static func extractNextData(from html: String) -> [String: Any]? {
        let pattern = #"<script id="__NEXT_DATA__"[^>]*>([\s\S]*?)</script>"#
        let ns = html as NSString
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              let extracted = match.safeCapture(1, in: ns),
              let data = extracted.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return json
    }
}
