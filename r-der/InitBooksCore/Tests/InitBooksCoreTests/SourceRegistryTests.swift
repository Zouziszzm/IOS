import XCTest
@testable import InitBooksCore

final class SourceRegistryTests: XCTestCase {
    func testAllSourcesHaveUniqueIDsAndNonEmptyNames() {
        let all = SourceRegistry.allSources
        XCTAssertFalse(all.isEmpty)

        let uniqueIDs = Set(all.map(\.id))
        XCTAssertEqual(uniqueIDs.count, all.count, "Source IDs must be unique")

        for source in all {
            XCTAssertFalse(source.id.isEmpty)
            XCTAssertFalse(source.name.isEmpty)
            XCTAssertFalse(source.supportedComicTypes.isEmpty)
            XCTAssertEqual(source.verification.status, .unverified)
        }
    }

    func testImplementedSourcesMatchRoutedAdapters() {
        let implementedIDs = Set(SourceRegistry.implementedSources.map(\.id))
        XCTAssertEqual(implementedIDs, ["mangadex", "asura-scans", "flame-comics", "weeb-central", "toonily", "manhwa18"])
    }

    func testHostLookupIgnoresWWWAndCase() {
        let mangaHere = SourceRegistry.source(forHost: "MANGAHERE.CC")
        XCTAssertEqual(mangaHere?.id, "mangahere")

        let asura = SourceRegistry.source(forHost: "www.asuracomic.net")
        XCTAssertEqual(asura?.id, "asura-scans")

        XCTAssertNil(SourceRegistry.source(forHost: nil))
        XCTAssertNil(SourceRegistry.source(forHost: "unknown.example.com"))
    }

    func testAdultAndGeneralPartitioning() {
        let general = SourceRegistry.generalSources
        let adult = SourceRegistry.adultSources

        XCTAssertEqual(general.count + adult.count, SourceRegistry.allSources.count)
        XCTAssertTrue(general.allSatisfy { !$0.isAdult })
        XCTAssertTrue(adult.allSatisfy(\.isAdult))
    }

    func testReleaseVariantKeepsRatingAndEditionIndependent() {
        let variant = ReleaseVariant(
            sourceID: "madaradex",
            titleID: "title-1",
            chapterID: "ch-1",
            comicType: .manhwa,
            language: "en",
            contentRating: .explicit,
            edition: .censored
        )
        XCTAssertEqual(variant.contentRating, .explicit)
        XCTAssertEqual(variant.edition, .censored)
    }
}
