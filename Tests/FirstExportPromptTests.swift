import XCTest
import ReadiumShared
@testable import Leafmark

final class FirstExportPromptTests: XCTestCase {
    private func book(id: String, contentKey: String?, title: String = "Frankenstein") -> Book {
        Book(id: id, contentKey: contentKey, fileName: "\(id).epub", title: title,
             addedAt: Date(timeIntervalSinceReferenceDate: 0))
    }

    private var sample: Book { book(id: "sample", contentKey: LibraryStore.frankensteinSampleContentKey) }

    private func prompt(
        _ books: [Book],
        isPro: Bool = false,
        hasUsedFreeExport: Bool = false,
        hasCheckedEntitlements: Bool = true,
        isDismissed: Bool = false
    ) -> Book? {
        FirstExportPrompt.sampleToOpen(
            in: books, isPro: isPro, hasUsedFreeExport: hasUsedFreeExport,
            hasCheckedEntitlements: hasCheckedEntitlements, isDismissed: isDismissed
        )
    }

    func testShownToFreeReaderWithUnusedExport() {
        XCTAssertEqual(prompt([sample])?.id, "sample")
    }

    func testHiddenForPro() {
        XCTAssertNil(prompt([sample], isPro: true))
    }

    func testHiddenAfterTheFreeExportIsUsed() {
        XCTAssertNil(prompt([sample], hasUsedFreeExport: true))
    }

    func testHiddenUntilEntitlementsAreChecked() {
        XCTAssertNil(prompt([sample], hasCheckedEntitlements: false),
                     "購入済みの人に起動直後だけ見えるのを防ぐ")
    }

    func testHiddenAfterDismissal() {
        XCTAssertNil(prompt([sample], isDismissed: true))
    }

    func testHiddenWhenTheSampleIsGone() {
        XCTAssertNil(prompt([]))
        XCTAssertNil(prompt([book(id: "other", contentKey: "other-key", title: "Meditations")]))
    }

    func testSampleIsFoundByContentNotByTitle() {
        let books = [
            book(id: "other-edition", contentKey: "other-key"),
            book(id: "no-key", contentKey: nil),
            sample,
        ]
        XCTAssertEqual(prompt(books)?.id, "sample", "同じ題名の別の版は開かない")
    }

    // MARK: - Opening position

    private func openedHref(from locatorJSON: String?) throws -> String {
        var book = sample
        book.locatorJSON = locatorJSON
        let json = try XCTUnwrap(FirstExportPrompt.positionedForHighlighting(book).locatorJSON)
        return try makeLocator(json: json).href.string
    }

    func testUnreadSampleOpensAtTheStory() throws {
        XCTAssertEqual(try openedHref(from: nil), FirstExportPrompt.storyStartHref)
    }

    func testFrontMatterPositionMovesToTheStory() throws {
        for href in FirstExportPrompt.frontMatterHrefs {
            XCTAssertEqual(try openedHref(from: locatorJSON(href: href, progression: 0.001)),
                           FirstExportPrompt.storyStartHref)
        }
    }

    func testReadingPositionIsKept() {
        for href in ["introduction", "letter-1", "chapter-10"] {
            var book = sample
            book.locatorJSON = locatorJSON(href: "epub/text/\(href).xhtml", progression: 0.4)
            XCTAssertEqual(FirstExportPrompt.positionedForHighlighting(book), book, "\(href) の位置は動かさない")
        }
    }

    func testPositionHrefsExistInTheBundledFile() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "sample-frankenstein", withExtension: "epub"))
        let publication = try await ReadiumContext.openPublication(at: url)
        let hrefs = publication.readingOrder.map(\.href)
        XCTAssertEqual(Array(hrefs.prefix(2)), FirstExportPrompt.frontMatterHrefs)
        XCTAssertTrue(hrefs.contains(FirstExportPrompt.storyStartHref))
        // ナビゲーターが使う変換でも移動先が見つかること。
        let locator = try makeLocator(json: XCTUnwrap(FirstExportPrompt.positionedForHighlighting(sample).locatorJSON))
        XCTAssertNotNil(publication.readingOrder.firstWithHREF(locator.href))
    }

    /// Fails when the bundled EPUB is replaced. Readers who installed the old
    /// file keep the old key, so add the new key instead of swapping it.
    func testContentKeyMatchesTheBundledFile() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "sample-frankenstein", withExtension: "epub"))
        XCTAssertEqual(try LibraryStore.contentKey(forFileAt: url), LibraryStore.frankensteinSampleContentKey)
    }

    @MainActor
    func testEntitlementsAreUncheckedUntilLoaded() async {
        let store = StoreManager()
        XCTAssertFalse(store.hasCheckedEntitlements)
        await store.load()
        XCTAssertTrue(store.hasCheckedEntitlements)
    }
}
