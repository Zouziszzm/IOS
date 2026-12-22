import Foundation

/// High-level classification of a comic/manhwa source.
public enum SourceCategory: String, Codable, Sendable, CaseIterable {
    case scanlation
    case aggregator
    case community
    case reader
    case metadata
}

/// Format or regional comic category supported by a source or release.
public enum ComicType: String, Codable, Sendable, CaseIterable {
    case manga
    case manhwa
    case manhua
    case webtoon
    case comic
    case unknown
}

/// Content maturity rating, tracked independently from edition censorship.
public enum ContentRating: String, Codable, Sendable, CaseIterable {
    case general
    case mature
    case explicit
    case unknown
}

/// Release edition type, tracked independently from content rating.
public enum Edition: String, Codable, Sendable, CaseIterable {
    case censored
    case uncensored
    case raw
    case unknown
}

/// Manual verification state for a candidate source.
public enum SourceVerificationStatus: String, Codable, Sendable, CaseIterable {
    case verified
    case unverified
    case offline
}

/// Feature flags describing what a source adapter or site supports.
public struct SourceCapabilities: Codable, Sendable, Equatable {
    public var search: Bool
    public var seriesListing: Bool
    public var chapterListing: Bool
    public var reader: Bool
    public var metadata: Bool
    public var authorizedDownloads: Bool

    public init(
        search: Bool = false,
        seriesListing: Bool = false,
        chapterListing: Bool = false,
        reader: Bool = false,
        metadata: Bool = false,
        authorizedDownloads: Bool = false
    ) {
        self.search = search
        self.seriesListing = seriesListing
        self.chapterListing = chapterListing
        self.reader = reader
        self.metadata = metadata
        self.authorizedDownloads = authorizedDownloads
    }
}

/// Verification audit state for a candidate source.
public struct SourceVerification: Codable, Sendable, Equatable {
    public var status: SourceVerificationStatus
    public var lastChecked: Date?
    public var notes: String?

    public init(
        status: SourceVerificationStatus = .unverified,
        lastChecked: Date? = nil,
        notes: String? = nil
    ) {
        self.status = status
        self.lastChecked = lastChecked
        self.notes = notes
    }
}

/// Descriptor for a registered or candidate comic/manhwa source in r-der.
public struct ManhwaSource: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let baseURL: URL?
    public let category: SourceCategory
    public let supportedComicTypes: [ComicType]
    public let languages: [String]
    public let isAdult: Bool
    public let isAdapterImplemented: Bool
    public var capabilities: SourceCapabilities
    public var verification: SourceVerification

    public init(
        id: String,
        name: String,
        baseURL: URL?,
        category: SourceCategory,
        supportedComicTypes: [ComicType],
        languages: [String] = ["en"],
        isAdult: Bool = false,
        isAdapterImplemented: Bool = false,
        capabilities: SourceCapabilities = SourceCapabilities(),
        verification: SourceVerification = SourceVerification()
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.category = category
        self.supportedComicTypes = supportedComicTypes
        self.languages = languages
        self.isAdult = isAdult
        self.isAdapterImplemented = isAdapterImplemented
        self.capabilities = capabilities
        self.verification = verification
    }
}

/// Represents a specific release variant of a chapter/title, keeping rating and edition separate.
public struct ReleaseVariant: Codable, Sendable, Equatable {
    public let sourceID: String
    public let titleID: String
    public let chapterID: String
    public let comicType: ComicType
    public let language: String
    public let contentRating: ContentRating
    public let edition: Edition

    public init(
        sourceID: String,
        titleID: String,
        chapterID: String,
        comicType: ComicType,
        language: String,
        contentRating: ContentRating,
        edition: Edition
    ) {
        self.sourceID = sourceID
        self.titleID = titleID
        self.chapterID = chapterID
        self.comicType = comicType
        self.language = language
        self.contentRating = contentRating
        self.edition = edition
    }
}

/// Sort order supported across multi-source manhwa and novel catalog browsers.
public enum ManhwaSortOption: String, CaseIterable, Identifiable, Sendable {
    case popular = "popular"
    case latest = "latest"
    case chaptersHigh = "chapters ↓"
    case chaptersLow = "chapters ↑"
    case title = "a-z"

    public var id: String { rawValue }
}

/// Minimum chapter / lock filter chips for multi-source browsing.
public enum ManhwaChapterFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "all ch"
    case min20 = "20+ ch"
    case min50 = "50+ ch"
    case min100 = "100+ ch"
    case unlockedOnly = "unlocked"

    public var id: String { rawValue }

    public var minCount: Double? {
        switch self {
        case .min20: return 20
        case .min50: return 50
        case .min100: return 100
        case .all, .unlockedOnly: return nil
        }
    }
}

public extension String {
    /// Extracts the leading numeric chapter value from strings like "145", "ch 145.5", etc.
    var numericChapterValue: Double? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = Double(trimmed) { return direct }
        guard let regex = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)"#),
              let match = regex.firstMatch(in: self, range: NSRange(location: 0, length: (self as NSString).length)),
              let captured = match.safeCapture(1, in: self as NSString) else { return nil }
        return Double(captured)
    }
}

extension NSTextCheckingResult {
    /// Safely returns the substring for capture group `index`, or `nil` if out of bounds or not matched.
    func safeCapture(_ index: Int, in nsString: NSString) -> String? {
        guard index >= 0, index < numberOfRanges else { return nil }
        let r = range(at: index)
        guard r.location != NSNotFound, NSMaxRange(r) <= nsString.length else { return nil }
        return nsString.substring(with: r)
    }
}
