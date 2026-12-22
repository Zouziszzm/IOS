import Foundation

/// Lightweight EPUB 2/3 parser using ZipArchive and Foundation XMLParser.
public enum EPUBParser {
    public static func parse(url: URL) throws -> ParsedBook {
        guard let data = try? Data(contentsOf: url) else {
            throw BookParserError.unreadableFile
        }
        return try parse(data: data, fallbackTitle: url.deletingPathExtension().lastPathComponent)
    }

    public static func parse(data: Data, fallbackTitle: String) throws -> ParsedBook {
        let archive = try ZipArchive(data: data)
        guard let containerData = try? archive.readEntry(at: "META-INF/container.xml") else {
            throw BookParserError.missingContainer
        }
        guard let opfPath = parseContainerOPFPath(data: containerData),
              let opfData = try? archive.readEntry(at: opfPath) else {
            throw BookParserError.missingOPF
        }

        let opfDir = (opfPath as NSString).deletingLastPathComponent
        let opf = OPFDocumentParser().parse(data: opfData)

        var chapters: [ParsedChapter] = []
        for idref in opf.spineIDRefs {
            guard let href = opf.manifest[idref] else { continue }
            let resolvedPath = opfDir.isEmpty ? href : "\(opfDir)/\(href)"
            let normalizedPath = (resolvedPath as NSString).standardizingPath
            guard let chapterData = try? archive.readEntry(at: normalizedPath),
                  let html = String(data: chapterData, encoding: .utf8) else {
                continue
            }
            let extracted = extractText(fromXHTML: html)
            if !extracted.body.isEmpty {
                let title = extracted.title ?? "Chapter \(chapters.count + 1)"
                chapters.append(ParsedChapter(index: chapters.count, title: title, content: extracted.body))
            }
        }

        guard !chapters.isEmpty else {
            throw BookParserError.emptyContent
        }

        return ParsedBook(
            title: opf.title.isEmpty ? fallbackTitle : opf.title,
            author: opf.author.isEmpty ? "Unknown" : opf.author,
            format: .epub,
            chapters: chapters
        )
    }

    private static func parseContainerOPFPath(data: Data) -> String? {
        final class ContainerDelegate: NSObject, XMLParserDelegate {
            var fullPath: String?
            func parser(_ parser: XMLParser, didStartElement elementName: String,
                        namespaceURI: String?, qualifiedName qName: String?,
                        attributes attributeDict: [String: String] = [:]) {
                if elementName.hasSuffix("rootfile"), let path = attributeDict["full-path"] {
                    fullPath = path
                    parser.abortParsing()
                }
            }
        }
        let delegate = ContainerDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.fullPath
    }

    static func extractText(fromXHTML html: String) -> (title: String?, body: String) {
        var title: String?
        if let range = html.range(of: #"<(h1|h2|title)[^>]*>(.*?)</\1>"#, options: [.regularExpression, .caseInsensitive]) {
            let raw = String(html[range]).replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            let cleaned = decodeHTMLEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty { title = cleaned }
        }

        var bodyHTML = html
        if let bodyRange = html.range(of: #"<body[^>]*>([\s\S]*)</body>"#, options: [.regularExpression, .caseInsensitive]) {
            bodyHTML = String(html[bodyRange])
        }

        let strippedScripts = bodyHTML
            .replacingOccurrences(of: #"<(script|style)[^>]*>[\s\S]*?</\1>"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"</(p|div|h1|h2|h3|h4|li|blockquote|br\s*/?)>"#, with: "\n\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)

        let decoded = decodeHTMLEntities(strippedScripts)
        let lines = decoded
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return (title, lines.joined(separator: "\n\n"))
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&ndash;", with: "–")
            .replacingOccurrences(of: "&hellip;", with: "…")
    }
}

private final class OPFDocumentParser: NSObject, XMLParserDelegate {
    var title = ""
    var author = ""
    var manifest: [String: String] = [:]
    var spineIDRefs: [String] = []

    private var currentElement = ""
    private var buffer = ""

    func parse(data: Data) -> OPFDocumentParser {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return self
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        buffer = ""

        if elementName.hasSuffix("item"),
           let id = attributeDict["id"],
           let href = attributeDict["href"] {
            let mediaType = attributeDict["media-type"] ?? ""
            if mediaType.contains("html") || href.hasSuffix(".xhtml") || href.hasSuffix(".html") {
                manifest[id] = href.removingPercentEncoding ?? href
            }
        } else if elementName.hasSuffix("itemref"),
                  let idref = attributeDict["idref"] {
            spineIDRefs.append(idref)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if elementName.hasSuffix("title"), title.isEmpty, !trimmed.isEmpty {
            title = trimmed
        } else if elementName.hasSuffix("creator"), author.isEmpty, !trimmed.isEmpty {
            author = trimmed
        }
        currentElement = ""
        buffer = ""
    }
}
