import XCTest
@testable import InitBooksCore

final class SourceServiceTests: XCTestCase {
    func testOPDSParsingExtractsEPUBEntries() {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <entry>
            <id>urn:uuid:123</id>
            <title>Persuasion</title>
            <author><name>Jane Austen</name></author>
            <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="/ebooks/persuasion.epub"/>
          </entry>
        </feed>
        """
        let entries = OPDSCatalogService.parseOPDS(
            data: Data(xml.utf8),
            baseURL: URL(string: "https://standardebooks.org")!
        )
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.title, "Persuasion")
        XCTAssertEqual(entries.first?.author, "Jane Austen")
        XCTAssertEqual(entries.first?.epubURL?.absoluteString, "https://standardebooks.org/ebooks/persuasion.epub")
    }

    func testAsuraSeriesParsingDetectsOpenAndTimerLockedChapters() {
        let now = Date()
        let html = """
        <html><body>
          <h1>Solo Leveling</h1>
          <a href="/series/solo/chapter-11"><span class="lock">Locked 2h 30m</span> Chapter 11</a>
          <a href="/series/solo/chapter-10">Chapter 10</a>
        </body></html>
        """
        let series = AsuraScansService.parseSeriesHTML(
            html,
            seriesURL: URL(string: "https://asuracomic.net/series/solo")!,
            now: now
        )
        XCTAssertEqual(series.title, "Solo Leveling")
        XCTAssertEqual(series.chapters.count, 2)
        XCTAssertFalse(series.chapters[0].isCurrentlyLocked(now: now))
        XCTAssertTrue(series.chapters[1].isCurrentlyLocked(now: now))
        XCTAssertNotNil(series.chapters[1].unlocksAt)
    }

    func testAsuraNovelCatalogParsingExcludesManhwaAndExtractsCoversAndDescriptions() {
        let html = """
        <html><body>
          <article class="card">
            <span class="badge">Manhwa</span>
            <a href="/series/comic-1"><h3>Some Manhwa</h3></a>
            <img src="https://cdn.example.com/comic.jpg" />
            <p>Comic synopsis.</p>
          </article>
          <article class="card">
            <span class="badge">Novel</span>
            <a href="/series/novel-1"><h3>Star-Embracing Swordmaster</h3></a>
            <img data-src="/covers/star.jpg" />
            <p>A young boy in the slums hears a voice from a sword.</p>
          </article>
        </body></html>
        """
        let novels = AsuraScansService.parseNovelCatalogHTML(
            html,
            baseURL: URL(string: "https://asurascans.com/browse?type=novel")!
        )
        XCTAssertEqual(novels.count, 1)
        XCTAssertEqual(novels.first?.title, "Star-Embracing Swordmaster")
        XCTAssertEqual(novels.first?.coverURL?.absoluteString, "https://asurascans.com/covers/star.jpg")
        XCTAssertEqual(novels.first?.description, "A young boy in the slums hears a voice from a sword.")
    }

    func testAsuraAstroNovelsPayloadParsing() {
        let html = """
        <astro-island props="{&quot;title&quot;:[0,&quot;Reverend Insanity&quot;],&quot;description&quot;:[0,&quot;&lt;p&gt;Fang Yuan seeks eternal life.&lt;/p&gt;&quot;],&quot;cover_url&quot;:[0,&quot;https://cdn.asurascans.com/covers/ri.webp&quot;],&quot;status&quot;:[0,&quot;hiatus&quot;],&quot;genres&quot;:[1,[[0,&quot;Action&quot;],[0,&quot;Dark Fantasy&quot;]]],&quot;public_url&quot;:[0,&quot;/novels/reverend-insanity-a2cee785&quot;]}"></astro-island>
        """
        let novels = AsuraScansService.parseNovelCatalogHTML(
            html,
            baseURL: URL(string: "https://asurascans.com/novels")!
        )
        XCTAssertEqual(novels.count, 1)
        XCTAssertEqual(novels.first?.title, "Reverend Insanity")
        XCTAssertEqual(novels.first?.description, "Fang Yuan seeks eternal life.")
        XCTAssertEqual(novels.first?.status, "hiatus")
        XCTAssertEqual(novels.first?.genres, ["Action", "Dark Fantasy"])
        XCTAssertEqual(novels.first?.coverURL?.absoluteString, "https://cdn.asurascans.com/covers/ri.webp")
        XCTAssertEqual(novels.first?.seriesURL.absoluteString, "https://asurascans.com/novels/reverend-insanity-a2cee785")
    }

    func testCloudflareChallengeDetection() {
        let challengeHTML = "<html><head><title>Just a moment...</title></head><body><script>window._cf_chl_opt={};</script></body></html>"
        XCTAssertTrue(RateLimitedHTTPClient.isChallengePage(data: Data(challengeHTML.utf8)))
        let normalHTML = "<html><head><title>Novels | Asura Scans</title></head><body></body></html>"
        XCTAssertFalse(RateLimitedHTTPClient.isChallengePage(data: Data(normalHTML.utf8)))
    }

    func testManhwaCatalogAndPanelURLParsing() {
        let html = """
        <astro-island props="{&quot;title&quot;:[0,&quot;Nano Machine&quot;],&quot;description&quot;:[0,&quot;Nanomachines in murim.&quot;],&quot;cover_url&quot;:[0,&quot;https://cdn.asurascans.com/covers/nano.webp&quot;],&quot;status&quot;:[0,&quot;ongoing&quot;],&quot;genres&quot;:[1,[[0,&quot;Action&quot;]]],&quot;public_url&quot;:[0,&quot;/comics/nano-machine&quot;]}"></astro-island>
        """
        let items = AsuraScansService.parseManhwaCatalogHTML(html, baseURL: URL(string: "https://asurascans.com/comics")!)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.title, "Nano Machine")

        let chapterHTML = """
        <html><body>
          <img src="/images/logo.webp" />
          <img src="https://cdn.asurascans.com/chapters/nano/01.webp" />
          <img data-src="https://cdn.asurascans.com/chapters/nano/02.webp" />
        </body></html>
        """
        let panels = AsuraScansService.parseManhwaPanelURLs(chapterHTML, baseURL: URL(string: "https://asurascans.com")!)
        XCTAssertEqual(panels.count, 2)
    }

    func testLockedChapterThrowsBeforeNetworkCall() async {
        let locked = AsuraChapter(
            title: "Chapter 11",
            url: URL(string: "https://asuracomic.net/series/solo/chapter-11")!,
            isLocked: true,
            unlocksAt: Date().addingTimeInterval(3600)
        )
        do {
            _ = try await AsuraScansService.fetchOpenChapterText(chapter: locked)
            XCTFail("Expected lockedChapter error")
        } catch let err as SourceFetchError {
            if case .lockedChapter = err {
                // expected
            } else {
                XCTFail("Unexpected SourceFetchError: \(err)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testMangaDexJSONParsing() {
        let catalogJSON = """
        {
          "data": [{
            "id": "m1",
            "attributes": {
              "title": { "en": "Solo Leveling" },
              "description": { "en": "Weakest hunter." },
              "status": "completed",
              "tags": [{ "attributes": { "name": { "en": "Action" } } }]
            },
            "relationships": [{ "type": "cover_art", "attributes": { "fileName": "cover.jpg" } }]
          }]
        }
        """.data(using: .utf8)!
        let list = MangaDexService.parseMangaListJSON(catalogJSON)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].title, "Solo Leveling")
        XCTAssertEqual(list[0].coverURL?.absoluteString, "https://uploads.mangadex.org/covers/m1/cover.jpg.256.jpg")

        let feedJSON = """
        {
          "data": [
            { "id": "ext1", "attributes": { "chapter": "1", "title": "Ext", "pages": 0, "externalUrl": "https://example.com" } },
            { "id": "ch1", "attributes": { "chapter": "1", "title": "Awakening", "pages": 25 } }
          ]
        }
        """.data(using: .utf8)!
        let chapters = MangaDexService.parseChapterFeedJSON(feedJSON)
        XCTAssertEqual(chapters.count, 1)
        XCTAssertEqual(chapters[0].title, "ch 1 — Awakening")
        XCTAssertEqual(chapters[0].urlString, "https://api.mangadex.org/at-home/server/ch1")

        let atHomeJSON = """
        {
          "baseUrl": "https://cdn.mangadex.network",
          "chapter": { "hash": "abc123", "dataSaver": ["1.jpg", "2.jpg"] }
        }
        """.data(using: .utf8)!
        let panels = MangaDexService.parseAtHomeJSON(atHomeJSON)
        XCTAssertEqual(panels.count, 2)
        XCTAssertEqual(panels[0].absoluteString, "https://cdn.mangadex.network/data-saver/abc123/1.jpg")
    }

    func testFlameComicsAndWeebCentralParsing() {
        let fcHTML = """
        <script id="__NEXT_DATA__" type="application/json">{"props":{"pageProps":{"series":[{"series_id":165,"title":"30 Years","description":"<p>Action</p>","status":"Ongoing","categories":["Action"],"cover":"thumb.webp"}]}}}</script>
        """
        let fcList = FlameComicsService.parseCatalogHTML(fcHTML)
        XCTAssertEqual(fcList.count, 1)
        XCTAssertEqual(fcList[0].title, "30 Years")
        XCTAssertEqual(fcList[0].coverURL?.absoluteString, "https://cdn.flamecomics.xyz/uploads/images/series/165/thumb.webp")

        let wcHTML = """
        <article><a href="https://weebcentral.com/series/01ABC/Overgeared"><h2 class="title">Overgeared</h2></a><img src="https://cdn.weebcentral.com/cover.jpg"></article>
        """
        let wcList = WeebCentralService.parseCatalogHTML(wcHTML)
        XCTAssertEqual(wcList.count, 1)
        XCTAssertEqual(wcList[0].title, "Overgeared")
        XCTAssertEqual(wcList[0].seriesURL.absoluteString, "https://weebcentral.com/series/01ABC/Overgeared")
    }

    func testAdultManhwaServiceParsing() {
        let toonilyHTML = """
        <a href="https://toonily.com/serie/sample-uncensored/"><img data-src="https://data.tnlycdn.com/c.jpg" alt="Sample Uncensored"></a>
        """
        let toonily = AdultManhwaService.parseToonilyCatalogHTML(toonilyHTML)
        XCTAssertEqual(toonily.count, 1)
        XCTAssertTrue(toonily[0].genres.contains("Uncensored"))

        let m18HTML = """
        <a href="/webtoon/quiet-cat-raw"><img src="/cover.jpg" alt="Quiet Cat"></a>
        """
        let m18 = AdultManhwaService.parseManhwa18CatalogHTML(m18HTML)
        XCTAssertEqual(m18.count, 1)
        XCTAssertEqual(m18[0].seriesURL.absoluteString, "https://manhwa18.cc/webtoon/quiet-cat-raw")
        XCTAssertTrue(m18[0].genres.contains("Uncensored"))

        let panelHTML = """
        <img src="https://manhwa18.cc/images/search-loading.gif">
        <img data-src="https://data.tnlycdn.com/chapters/01.jpg">
        """
        let panels = AdultManhwaService.parsePanelURLsHTML(panelHTML)
        XCTAssertEqual(panels.count, 1)
        XCTAssertEqual(panels[0].absoluteString, "https://data.tnlycdn.com/chapters/01.jpg")
    }

    func testChapterCountAndLockedExtractionAndDeduplication() {
        let asuraHTML = """
        <astro-island props="{&quot;title&quot;:[0,&quot;Solo Max&quot;],&quot;description&quot;:[0,&quot;Test&quot;],&quot;status&quot;:[0,&quot;ongoing&quot;],&quot;recent_chapters&quot;:[1,[{&quot;chapter&quot;:[0,145],&quot;is_locked&quot;:[0,true]},{&quot;chapter&quot;:[0,142],&quot;is_locked&quot;:[0,false]}]],&quot;public_url&quot;:[0,&quot;/comics/solo-max&quot;]}"></astro-island>
        """
        let asuraItems = AsuraScansService.parseManhwaCatalogHTML(asuraHTML, baseURL: URL(string: "https://asurascans.com/comics")!)
        XCTAssertEqual(asuraItems.count, 1)
        XCTAssertEqual(asuraItems[0].latestChapter, "145")
        XCTAssertEqual(asuraItems[0].latestUnlockedChapter, "142")

        let fcHTML = """
        <script id="__NEXT_DATA__" type="application/json">{"props":{"pageProps":{"series":[{"series_id":10,"title":"Flame Test","status":"Ongoing","categories":["Action"],"chapter_count":88}]}}}</script>
        """
        let fcItems = FlameComicsService.parseCatalogHTML(fcHTML)
        XCTAssertEqual(fcItems.count, 1)
        XCTAssertEqual(fcItems[0].latestChapter, "88")
        XCTAssertNil(fcItems[0].latestUnlockedChapter)

        let mdJSON = """
        {"data":[{"id":"m1","attributes":{"title":{"en":"MD Test"},"lastChapter":"210","status":"completed","tags":[]},"relationships":[]}]}
        """.data(using: .utf8)!
        let mdItems = MangaDexService.parseMangaListJSON(mdJSON)
        XCTAssertEqual(mdItems.count, 1)
        XCTAssertEqual(mdItems[0].latestChapter, "210")

        let wcDupHTML = """
        <article><a href="https://weebcentral.com/series/01ABC/Dup"><h2>Dup</h2></a></article>
        <article><a href="https://weebcentral.com/series/01ABC/Dup"><h2>Dup</h2></a></article>
        """
        let wcItems = WeebCentralService.parseCatalogHTML(wcDupHTML)
        XCTAssertEqual(wcItems.count, 1)

        let wcTagsHTML = """
        <article>
          <a href="https://weebcentral.com/series/01XYZ/Tagged"><h2>Tagged Series</h2></a>
          <div>Ongoing</div>
          <section>Tag(s): <span>Action,</span> <span>Fantasy</span></section>
          <div>Chapter 55</div>
        </article>
        """
        let wcTagged = WeebCentralService.parseCatalogHTML(wcTagsHTML)
        XCTAssertEqual(wcTagged.count, 1)
        XCTAssertEqual(wcTagged[0].genres, ["Action", "Fantasy"])
        XCTAssertEqual(wcTagged[0].latestChapter, "55")

        let mdBatchJSON = """
        {"data":[{"id":"ch1","attributes":{"chapter":"115"},"relationships":[{"id":"m1","type":"manga"}]}]}
        """.data(using: .utf8)!
        let mdBatch = MangaDexService.parseBatchChaptersJSON(mdBatchJSON)
        XCTAssertEqual(mdBatch["m1"], "115")

        let fcHomeHTML = """
        <script id="__NEXT_DATA__" type="application/json">{"props":{"pageProps":{"latestEntries":{"blocks":[{"series":[{"series_id":159,"chapters":[{"chapter":"66.00"}]}]}]}}}}</script>
        """
        let fcLatest = FlameComicsService.parseHomepageLatestChapters(fcHomeHTML)
        XCTAssertEqual(fcLatest[159], "66")

        let fcDetailHTML = """
        <script id="__NEXT_DATA__" type="application/json">{"props":{"pageProps":{"series":{"description":"<p>Hero returns.</p>"},"chapters":[{"chapter":"42.00"},{"chapter":"41.00"}]}}}</script>
        """
        let fcDetail = FlameComicsService.parseSeriesDetailHTML(fcDetailHTML)
        XCTAssertEqual(fcDetail.description, "Hero returns.")
        XCTAssertEqual(fcDetail.latestChapter, "42")

        let wcDetailHTML = """
        <li><strong>Description</strong><p class="whitespace-pre-wrap">Grid &amp; Satisfy story.</p></li>
        <a href="/chapters/01M9MARJMNEVP6PFHQ6N1TQ865"><span class="">Chapter 352</span></a>
        """
        let wcDetail = WeebCentralService.parseSeriesDetailHTML(wcDetailHTML)
        XCTAssertEqual(wcDetail.description, "Grid & Satisfy story.")
        XCTAssertEqual(wcDetail.latestChapter, "352")

        let toonilyDetailHTML = """
        <div class="summary__content show-more"><p>&#8216;Sonidor&#8217; dreams.</p></div>
        <a href="https://toonily.com/serie/sample/chapter-78/">Ch 78</a>
        """
        let tDetail = AdultManhwaService.parseSeriesDetailHTML(toonilyDetailHTML, seriesURL: URL(string: "https://toonily.com/serie/sample/")!)
        XCTAssertEqual(tDetail.description, "‘Sonidor’ dreams.")
        XCTAssertEqual(tDetail.latestChapter, "78")
    }

    func testGutendexAtomOPDSAndNumericChapterSorting() {
        XCTAssertEqual(MediaType.allCases.first, .manhwa)
        XCTAssertEqual("145".numericChapterValue, 145)
        XCTAssertEqual("ch 145.5".numericChapterValue, 145.5)
        XCTAssertTrue(("100".numericChapterValue ?? 0) > ("20".numericChapterValue ?? 0))

        let gutendexJSON = """
        {"results":[{"id":1342,"title":"Pride and Prejudice","authors":[{"name":"Austen, Jane"}],"summaries":["A classic novel."],"bookshelves":["Category: Fiction"],"formats":{"application/epub+zip":"https://www.gutenberg.org/ebooks/1342.epub3.images","image/jpeg":"https://www.gutenberg.org/cache/epub/1342/pg1342.cover.medium.jpg"}}]}
        """.data(using: .utf8)!
        let books = GutendexService.parseBooksJSON(gutendexJSON)
        XCTAssertEqual(books.count, 1)
        XCTAssertEqual(books[0].title, "Pride and Prejudice")
        XCTAssertEqual(books[0].author, "Austen, Jane")
        XCTAssertEqual(books[0].summary, "A classic novel.")
        XCTAssertEqual(books[0].epubURL?.absoluteString, "https://www.gutenberg.org/ebooks/1342.epub3.images")
        XCTAssertEqual(books[0].genres, ["Fiction"])

        let atomXML = """
        <feed xmlns="http://www.w3.org/2005/Atom" xmlns:media="http://search.yahoo.com/mrss/">
          <entry>
            <id>https://standardebooks.org/ebooks/test</id>
            <title>Sample Atom Book</title>
            <author><name>Author Name</name></author>
            <summary type="text">Atom summary text.</summary>
            <category scheme="https://standardebooks.org/vocab/subjects" term="Travel"/>
            <media:thumbnail url="https://standardebooks.org/cover.jpg"/>
            <link href="https://standardebooks.org/book.epub" rel="enclosure" type="application/epub+zip"/>
            <link href="https://standardebooks.org/book_adv.epub" rel="enclosure" type="application/epub+zip"/>
          </entry>
        </feed>
        """
        let entries = OPDSCatalogService.parseOPDS(data: Data(atomXML.utf8), baseURL: URL(string: "https://standardebooks.org")!)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].summary, "Atom summary text.")
        XCTAssertEqual(entries[0].coverURL?.absoluteString, "https://standardebooks.org/cover.jpg")
        XCTAssertEqual(entries[0].epubURL?.absoluteString, "https://standardebooks.org/book.epub")
        XCTAssertEqual(entries[0].genres, ["Travel"])
    }
}
