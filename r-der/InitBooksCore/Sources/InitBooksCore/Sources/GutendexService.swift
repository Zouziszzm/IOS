import Foundation

public struct GutendexBook: Identifiable, Sendable, Equatable {
    public let id: Int
    public let title: String
    public let author: String
    public let summary: String
    public let coverURL: URL?
    public let epubURL: URL?
    public let genres: [String]

    public init(
        id: Int,
        title: String,
        author: String,
        summary: String,
        coverURL: URL?,
        epubURL: URL?,
        genres: [String]
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.summary = summary
        self.coverURL = coverURL
        self.epubURL = epubURL
        self.genres = genres
    }
}

/// Open JSON API client for Project Gutenberg EPUBs via Gutendex (`gutendex.com`).
public enum GutendexService {
    private static let apiBase = "https://gutendex.com/books/"

    public static func fetchNovelCatalog(query: String? = nil, page: Int = 1) async throws -> [GutendexBook] {
        var components = URLComponents(string: apiBase)!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "page", value: "\(max(1, page))")
        ]
        if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            items.append(URLQueryItem(name: "search", value: q))
        }
        components.queryItems = items
        guard let url = components.url else { throw SourceFetchError.emptyResponse }

        let force = query != nil || page > 1
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: url, cacheTTL: 600, forceRefresh: force)
        return parseBooksJSON(data)
    }

    public static func parseBooksJSON(_ data: Data) -> [GutendexBook] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["results"] as? [[String: Any]] else { return [] }

        return list.compactMap { item -> GutendexBook? in
            guard let id = item["id"] as? Int,
                  let title = item["title"] as? String, !title.isEmpty else { return nil }

            let authors = item["authors"] as? [[String: Any]] ?? []
            let authorName = (authors.first?["name"] as? String ?? "Project Gutenberg")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let summaries = item["summaries"] as? [String] ?? []
            let summary = summaries.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            let formats = item["formats"] as? [String: String] ?? [:]
            let epubURL = (formats["application/epub+zip"]).flatMap { URL(string: $0) }
            let coverURL = (formats["image/jpeg"]).flatMap { URL(string: $0) }

            let bookshelves = item["bookshelves"] as? [String] ?? []
            let subjects = item["subjects"] as? [String] ?? []
            let rawTags = bookshelves.isEmpty ? subjects : bookshelves
            let genres = Array(rawTags.map {
                $0.replacingOccurrences(of: "Category: ", with: "")
                    .components(separatedBy: " -- ").first ?? $0
            }.prefix(5))

            return GutendexBook(
                id: id,
                title: title,
                author: authorName.isEmpty ? "Project Gutenberg" : authorName,
                summary: summary,
                coverURL: coverURL,
                epubURL: epubURL,
                genres: genres
            )
        }
    }
}
