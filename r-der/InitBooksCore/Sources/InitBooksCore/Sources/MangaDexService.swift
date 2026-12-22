import Foundation

/// Public REST API client for MangaDex Korean manhwa (open, no anti-bot gate).
public enum MangaDexService {
    private static let apiBase = "https://api.mangadex.org"
    private static let uploadsBase = "https://uploads.mangadex.org"

    public static func fetchManhwaCatalog(
        query: String? = nil,
        limit: Int = 40,
        offset: Int = 0,
        statuses: [String] = [],
        sort: ManhwaSortOption = .popular
    ) async throws -> [AsuraNovelSummary] {
        var components = URLComponents(string: "\(apiBase)/manga")!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: "\(limit)"),
            URLQueryItem(name: "offset", value: "\(max(0, offset))"),
            URLQueryItem(name: "originalLanguage[]", value: "ko"),
            URLQueryItem(name: "hasAvailableChapters", value: "true"),
            URLQueryItem(name: "includes[]", value: "cover_art")
        ]
        switch sort {
        case .popular, .chaptersHigh, .chaptersLow:
            items.append(URLQueryItem(name: "order[followedCount]", value: "desc"))
        case .latest:
            items.append(URLQueryItem(name: "order[latestUploadedChapter]", value: "desc"))
        case .title:
            items.append(URLQueryItem(name: "order[title]", value: "asc"))
        }
        for status in statuses where status != "all" {
            items.append(URLQueryItem(name: "status[]", value: status.lowercased()))
        }
        if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            items.append(URLQueryItem(name: "title", value: q))
        }
        components.queryItems = items
        guard let url = components.url else { throw SourceFetchError.emptyResponse }

        let force = query != nil || offset > 0 || !statuses.isEmpty || sort != .popular
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: url, cacheTTL: 300, forceRefresh: force)
        let parsed = parseMangaListJSONWithChapterIDs(data)
        return await enrichMissingChapterNumbers(parsed)
    }

    public static func fetchAdultManhwaCatalog(
        query: String? = nil,
        limit: Int = 40,
        offset: Int = 0
    ) async throws -> [AsuraNovelSummary] {
        var components = URLComponents(string: "\(apiBase)/manga")!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: "\(limit)"),
            URLQueryItem(name: "offset", value: "\(max(0, offset))"),
            URLQueryItem(name: "originalLanguage[]", value: "ko"),
            URLQueryItem(name: "contentRating[]", value: "erotica"),
            URLQueryItem(name: "contentRating[]", value: "pornographic"),
            URLQueryItem(name: "hasAvailableChapters", value: "true"),
            URLQueryItem(name: "includes[]", value: "cover_art"),
            URLQueryItem(name: "order[followedCount]", value: "desc")
        ]
        if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            items.append(URLQueryItem(name: "title", value: q))
        }
        components.queryItems = items
        guard let url = components.url else { throw SourceFetchError.emptyResponse }

        let data = try await RateLimitedHTTPClient.shared.fetchData(url: url, cacheTTL: 300, forceRefresh: query != nil || offset > 0)
        let parsed = parseMangaListJSONWithChapterIDs(data)
        return await enrichMissingChapterNumbers(parsed)
    }

    public static func parseMangaListJSON(_ data: Data) -> [AsuraNovelSummary] {
        parseMangaListJSONWithChapterIDs(data).map(\.summary)
    }

    private struct ParsedMangaEntry {
        let mangaID: String
        let latestChapterUUID: String?
        let summary: AsuraNovelSummary
    }

    private static func parseMangaListJSONWithChapterIDs(_ data: Data) -> [ParsedMangaEntry] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["data"] as? [[String: Any]] else { return [] }

        return list.compactMap { item -> ParsedMangaEntry? in
            guard let id = item["id"] as? String,
                  let attrs = item["attributes"] as? [String: Any],
                  let seriesURL = URL(string: "\(apiBase)/manga/\(id)") else { return nil }

            let title = extractTitle(attrs: attrs) ?? "Untitled"
            let descMap = attrs["description"] as? [String: String] ?? [:]
            let desc = descMap["en"] ?? descMap.values.first ?? ""
            let status = (attrs["status"] as? String ?? "ongoing").lowercased()

            let tags = (attrs["tags"] as? [[String: Any]] ?? []).compactMap { tag -> String? in
                let tAttrs = tag["attributes"] as? [String: Any]
                let name = tAttrs?["name"] as? [String: String]
                return name?["en"]
            }

            var coverURL: URL?
            if let rels = item["relationships"] as? [[String: Any]] {
                for rel in rels where (rel["type"] as? String) == "cover_art" {
                    if let rAttrs = rel["attributes"] as? [String: Any],
                       let fileName = rAttrs["fileName"] as? String {
                        coverURL = URL(string: "\(uploadsBase)/covers/\(id)/\(fileName).256.jpg")
                        break
                    }
                }
            }

            let rawLastCh = (attrs["lastChapter"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let latestChapter: String? = (rawLastCh?.isEmpty == false) ? rawLastCh : nil
            let latestChapterUUID = attrs["latestUploadedChapter"] as? String

            let summary = AsuraNovelSummary(
                title: title,
                description: desc,
                coverURL: coverURL,
                seriesURL: seriesURL,
                status: status,
                genres: tags,
                latestChapter: latestChapter
            )
            return ParsedMangaEntry(mangaID: id, latestChapterUUID: latestChapterUUID, summary: summary)
        }
    }

    /// Resolves `latestUploadedChapter` UUIDs in a single `/chapter?ids[]=` call for series with nil `lastChapter`.
    private static func enrichMissingChapterNumbers(_ entries: [ParsedMangaEntry]) async -> [AsuraNovelSummary] {
        let missingIDs = entries.compactMap { entry -> String? in
            guard entry.summary.latestChapter == nil, let uuid = entry.latestChapterUUID, !uuid.isEmpty else { return nil }
            return uuid
        }
        guard !missingIDs.isEmpty else { return entries.map(\.summary) }

        var components = URLComponents(string: "\(apiBase)/chapter")!
        var qItems = missingIDs.prefix(100).map { URLQueryItem(name: "ids[]", value: $0) }
        qItems.append(URLQueryItem(name: "limit", value: "100"))
        components.queryItems = qItems

        guard let url = components.url,
              let data = try? await RateLimitedHTTPClient.shared.fetchData(url: url, cacheTTL: 300) else {
            return entries.map(\.summary)
        }
        let chapterByManga = parseBatchChaptersJSON(data)
        return entries.map { entry in
            guard entry.summary.latestChapter == nil, let ch = chapterByManga[entry.mangaID] else {
                return entry.summary
            }
            return AsuraNovelSummary(
                title: entry.summary.title,
                description: entry.summary.description,
                coverURL: entry.summary.coverURL,
                seriesURL: entry.summary.seriesURL,
                status: entry.summary.status,
                genres: entry.summary.genres,
                latestChapter: ch,
                latestUnlockedChapter: entry.summary.latestUnlockedChapter
            )
        }
    }

    public static func parseBatchChaptersJSON(_ data: Data) -> [String: String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["data"] as? [[String: Any]] else { return [:] }
        var result: [String: String] = [:]
        for item in list {
            guard let attrs = item["attributes"] as? [String: Any],
                  let ch = (attrs["chapter"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !ch.isEmpty,
                  let rels = item["relationships"] as? [[String: Any]] else { continue }
            for rel in rels where (rel["type"] as? String) == "manga" {
                if let mangaID = rel["id"] as? String {
                    result[mangaID] = ch
                }
            }
        }
        return result
    }

    public static func fetchSeriesDetail(mangaID: String) async throws -> (description: String, latestChapter: String?) {
        guard let url = URL(string: "\(apiBase)/manga/\(mangaID)") else { throw SourceFetchError.emptyResponse }
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: url, cacheTTL: 300)
        var desc = ""
        var lastCh: String?
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let item = root["data"] as? [String: Any],
           let attrs = item["attributes"] as? [String: Any] {
            let descMap = attrs["description"] as? [String: String] ?? [:]
            desc = descMap["en"] ?? descMap.values.first ?? ""
            if let lc = (attrs["lastChapter"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !lc.isEmpty {
                lastCh = lc
            }
        }
        if lastCh == nil {
            var comp = URLComponents(string: "\(apiBase)/manga/\(mangaID)/feed")!
            comp.queryItems = [
                URLQueryItem(name: "translatedLanguage[]", value: "en"),
                URLQueryItem(name: "order[chapter]", value: "desc"),
                URLQueryItem(name: "limit", value: "1")
            ]
            if let feedURL = comp.url,
               let feedData = try? await RateLimitedHTTPClient.shared.fetchData(url: feedURL, cacheTTL: 300),
               let feedRoot = try? JSONSerialization.jsonObject(with: feedData) as? [String: Any],
               let first = (feedRoot["data"] as? [[String: Any]])?.first,
               let attrs = first["attributes"] as? [String: Any],
               let ch = (attrs["chapter"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !ch.isEmpty {
                lastCh = ch
            }
        }
        return (desc, lastCh)
    }

    public static func fetchChapters(mangaID: String) async throws -> [StoredChapterEntry] {
        var components = URLComponents(string: "\(apiBase)/manga/\(mangaID)/feed")!
        components.queryItems = [
            URLQueryItem(name: "translatedLanguage[]", value: "en"),
            URLQueryItem(name: "order[chapter]", value: "asc"),
            URLQueryItem(name: "limit", value: "200")
        ]
        guard let url = components.url else { throw SourceFetchError.emptyResponse }

        let data = try await RateLimitedHTTPClient.shared.fetchData(url: url, cacheTTL: 300)
        return parseChapterFeedJSON(data)
    }

    public static func parseChapterFeedJSON(_ data: Data) -> [StoredChapterEntry] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["data"] as? [[String: Any]] else { return [] }

        var seenNumbers = Set<String>()
        var entries: [StoredChapterEntry] = []

        for item in list {
            guard let id = item["id"] as? String,
                  let attrs = item["attributes"] as? [String: Any] else { continue }
            let pages = attrs["pages"] as? Int ?? 0
            let externalUrl = attrs["externalUrl"] as? String
            guard pages > 0, externalUrl == nil || externalUrl?.isEmpty == true else { continue }

            let chNum = attrs["chapter"] as? String ?? "?"
            guard !seenNumbers.contains(chNum) else { continue }
            seenNumbers.insert(chNum)

            let chTitle = (attrs["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let display = chTitle.isEmpty ? "ch \(chNum)" : "ch \(chNum) — \(chTitle)"
            entries.append(StoredChapterEntry(
                title: display,
                urlString: "\(apiBase)/at-home/server/\(id)",
                content: nil,
                isLocked: false
            ))
        }
        return entries
    }

    public static func fetchPanelURLs(atHomeURL: URL) async throws -> [URL] {
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: atHomeURL, cacheTTL: 600)
        return parseAtHomeJSON(data)
    }

    public static func parseAtHomeJSON(_ data: Data) -> [URL] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let baseUrl = root["baseUrl"] as? String,
              let chapter = root["chapter"] as? [String: Any],
              let hash = chapter["hash"] as? String else { return [] }

        let saver = chapter["dataSaver"] as? [String] ?? []
        let full = chapter["data"] as? [String] ?? []
        let useSaver = !saver.isEmpty
        let files = useSaver ? saver : full
        let qualityPath = useSaver ? "data-saver" : "data"

        return files.compactMap { URL(string: "\(baseUrl)/\(qualityPath)/\(hash)/\($0)") }
    }

    private static func extractTitle(attrs: [String: Any]) -> String? {
        let titleMap = attrs["title"] as? [String: String] ?? [:]
        if let en = titleMap["en"], !en.isEmpty { return en }
        if let alt = attrs["altTitles"] as? [[String: String]] {
            for entry in alt {
                if let en = entry["en"], !en.isEmpty { return en }
            }
        }
        return titleMap["ko-ro"] ?? titleMap.values.first
    }
}
