import Foundation

/// Central registry of integrated and unverified candidate sources for r-der.
public enum SourceRegistry {
    /// All known general, manhwa, manhua, metadata, and adult-oriented source entries.
    public static let allSources: [ManhwaSource] = generalAndManhwaCandidates + adultCandidates

    /// Sources that currently have an adapter wired into `ManhwaSourceRouter`.
    public static var implementedSources: [ManhwaSource] {
        allSources.filter(\.isAdapterImplemented)
    }

    /// Non-adult sources in the registry.
    public static var generalSources: [ManhwaSource] {
        allSources.filter { !$0.isAdult }
    }

    /// Adult-oriented sources in the registry (gated behind 18+ mode).
    public static var adultSources: [ManhwaSource] {
        allSources.filter(\.isAdult)
    }

    /// Looks up a registered source by URL host (case-insensitive, ignoring `www.` prefix).
    public static func source(forHost host: String?) -> ManhwaSource? {
        guard let normalized = normalizeHost(host) else { return nil }
        return allSources.first { source in
            guard let sourceHost = normalizeHost(source.baseURL?.host) else { return false }
            return sourceHost == normalized
        }
    }

    /// Returns all sources matching a given category.
    public static func sources(forCategory category: SourceCategory) -> [ManhwaSource] {
        allSources.filter { $0.category == category }
    }

    /// Returns all sources declaring support for a given comic type.
    public static func sources(supporting comicType: ComicType) -> [ManhwaSource] {
        allSources.filter { $0.supportedComicTypes.contains(comicType) }
    }

    private static func normalizeHost(_ host: String?) -> String? {
        guard let host = host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") {
            return String(host.dropFirst(4))
        }
        return host
    }

    static func entry(
        id: String,
        name: String,
        url: String?,
        category: SourceCategory,
        types: [ComicType],
        isAdult: Bool = false,
        implemented: Bool = false,
        notes: String? = nil
    ) -> ManhwaSource {
        ManhwaSource(
            id: id,
            name: name,
            baseURL: url.flatMap { URL(string: $0) },
            category: category,
            supportedComicTypes: types,
            isAdult: isAdult,
            isAdapterImplemented: implemented,
            capabilities: SourceCapabilities(
                search: implemented,
                seriesListing: implemented,
                chapterListing: implemented,
                reader: implemented,
                metadata: category == .metadata || id == "mangadex",
                authorizedDownloads: false
            ),
            verification: SourceVerification(status: .unverified, lastChecked: nil, notes: notes)
        )
    }
}
