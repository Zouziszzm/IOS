import Foundation

public struct OPDSEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let author: String
    public let summary: String
    public let coverURL: URL?
    public let epubURL: URL?
    public let genres: [String]

    public init(
        id: String,
        title: String,
        author: String,
        summary: String = "",
        coverURL: URL? = nil,
        epubURL: URL?,
        genres: [String] = []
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

/// Parses standard Atom/OPDS catalogs (e.g. Standard Ebooks).
public enum OPDSCatalogService {
    public static let defaultCatalogURL = URL(string: "https://standardebooks.org/feeds/atom/new-releases")!

    public static func fetchCatalog(url: URL = defaultCatalogURL) async throws -> [OPDSEntry] {
        let data = try await RateLimitedHTTPClient.shared.fetchData(url: url, cacheTTL: 1800)
        return parseOPDS(data: data, baseURL: url)
    }

    public static func parseOPDS(data: Data, baseURL: URL) -> [OPDSEntry] {
        let delegate = OPDSParserDelegate(baseURL: baseURL)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.entries
    }
}

private final class OPDSParserDelegate: NSObject, XMLParserDelegate {
    let baseURL: URL
    var entries: [OPDSEntry] = []

    private var inEntry = false
    private var currentElement = ""
    private var buffer = ""
    private var entryID = ""
    private var title = ""
    private var author = ""
    private var summary = ""
    private var coverURL: URL?
    private var epubURL: URL?
    private var genres: [String] = []

    init(baseURL: URL) {
        self.baseURL = baseURL
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        buffer = ""

        if elementName == "entry" {
            inEntry = true
            entryID = UUID().uuidString
            title = ""
            author = ""
            summary = ""
            coverURL = nil
            epubURL = nil
            genres = []
        } else if inEntry, elementName == "link",
                  let href = attributeDict["href"],
                  let type = attributeDict["type"] {
            if type.contains("epub"), epubURL == nil {
                epubURL = URL(string: href, relativeTo: baseURL)?.absoluteURL
            } else if let rel = attributeDict["rel"], rel.contains("image"), coverURL == nil {
                coverURL = URL(string: href, relativeTo: baseURL)?.absoluteURL
            }
        } else if inEntry, elementName == "media:thumbnail",
                  let urlStr = attributeDict["url"], coverURL == nil {
            coverURL = URL(string: urlStr, relativeTo: baseURL)?.absoluteURL
        } else if inEntry, elementName == "category",
                  let term = attributeDict["term"], !term.isEmpty,
                  attributeDict["scheme"]?.contains("subjects") == true {
            genres.append(term)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inEntry { buffer += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        guard inEntry else { return }
        let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "id":
            if !trimmed.isEmpty { entryID = trimmed }
        case "title":
            if !trimmed.isEmpty { title = trimmed }
        case "name":
            if !trimmed.isEmpty { author = trimmed }
        case "summary":
            if !trimmed.isEmpty { summary = trimmed }
        case "entry":
            if !title.isEmpty {
                entries.append(OPDSEntry(
                    id: entryID,
                    title: title,
                    author: author.isEmpty ? "Unknown" : author,
                    summary: summary,
                    coverURL: coverURL,
                    epubURL: epubURL,
                    genres: genres
                ))
            }
            inEntry = false
        default:
            break
        }
        buffer = ""
    }
}
