import XCTest
@testable import Leafmark

final class ReviewRequesterTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUp() {
        super.setUp()
        suiteName = "ReviewRequesterTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    private func days(_ count: Double) -> Date {
        now.addingTimeInterval(count * 24 * 60 * 60)
    }

    // MARK: - Book opens

    func testAsksOnThirdDistinctBook() {
        XCTAssertFalse(ReviewRequester.recordBookOpen(bookID: "a", defaults: defaults, now: now))
        XCTAssertFalse(ReviewRequester.recordBookOpen(bookID: "b", defaults: defaults, now: now))
        XCTAssertTrue(ReviewRequester.recordBookOpen(bookID: "c", defaults: defaults, now: now))
    }

    func testReopeningTheSameBookDoesNotCount() {
        for _ in 0 ..< 5 {
            XCTAssertFalse(
                ReviewRequester.recordBookOpen(bookID: "a", defaults: defaults, now: now)
            )
        }
    }

    // MARK: - Highlights and reading progress

    func testAsksOnTenthHighlight() {
        XCTAssertFalse(
            ReviewRequester.recordHighlightCreated(totalCount: 9, defaults: defaults, now: now)
        )
        XCTAssertTrue(
            ReviewRequester.recordHighlightCreated(totalCount: 10, defaults: defaults, now: now)
        )
    }

    func testAsksOnlyNearTheEndOfABook() {
        XCTAssertFalse(ReviewRequester.recordReadingProgress(nil, defaults: defaults, now: now))
        XCTAssertFalse(ReviewRequester.recordReadingProgress(0.5, defaults: defaults, now: now))
        XCTAssertFalse(ReviewRequester.recordReadingProgress(0.89, defaults: defaults, now: now))
        XCTAssertTrue(ReviewRequester.recordReadingProgress(0.9, defaults: defaults, now: now))
        XCTAssertTrue(ReviewRequester.recordReadingProgress(1.0, defaults: defaults, now: now))
    }

    // MARK: - Purchase

    func testPurchaseAsksAtTheNextBookCloseOnlyOnce() {
        XCTAssertFalse(ReviewRequester.recordBookClosed(defaults: defaults, now: now), "購入前は出さない")
        XCTAssertEqual(ReviewRequester.trigger(defaults: defaults), .other)

        ReviewRequester.recordPurchaseCompleted(defaults: defaults)
        XCTAssertEqual(ReviewRequester.trigger(defaults: defaults), .purchase)
        XCTAssertTrue(ReviewRequester.recordBookClosed(defaults: defaults, now: now))

        ReviewRequester.markRequested(defaults: defaults, now: now)
        XCTAssertEqual(ReviewRequester.trigger(defaults: defaults), .other)
        XCTAssertFalse(ReviewRequester.recordBookClosed(defaults: defaults, now: days(30)),
                       "1 回の購入で依頼するのは 1 回だけ")
    }

    func testPurchaseRespectsTheCooldownAndWaitsForALaterClose() {
        ReviewRequester.markRequested(defaults: defaults, now: now)
        ReviewRequester.recordPurchaseCompleted(defaults: defaults)

        XCTAssertFalse(ReviewRequester.recordBookClosed(defaults: defaults, now: days(5)))
        XCTAssertEqual(ReviewRequester.trigger(defaults: defaults), .purchase, "間隔の制限中は持ち越す")
        XCTAssertTrue(ReviewRequester.recordBookClosed(defaults: defaults, now: days(21)))
    }

    func testPurchaseRespectsTheAnnualLimit() {
        for index in 0 ..< ReviewRequester.maxAttemptsPerYear {
            ReviewRequester.markRequested(defaults: defaults, now: days(Double(index) * 30))
        }
        ReviewRequester.recordPurchaseCompleted(defaults: defaults)

        XCTAssertFalse(ReviewRequester.recordBookClosed(defaults: defaults, now: days(200)))
        XCTAssertEqual(ReviewRequester.trigger(defaults: defaults), .purchase, "年間上限の制限中も購入は持ち越す")
        XCTAssertNil(ReviewRequester.bookClosed(milestoneReached: false, defaults: defaults,
                                                now: days(365).addingTimeInterval(-1)),
                     "365 日に 1 秒足りなければ 0 日目の試行がまだ数えられる")
        XCTAssertEqual(ReviewRequester.trigger(defaults: defaults), .purchase)
        XCTAssertEqual(ReviewRequester.bookClosed(milestoneReached: false, defaults: defaults, now: days(365)),
                       .purchase, "365 日目に 0 日目の試行が外れ、持ち越した購入で依頼する")
        XCTAssertEqual(ReviewRequester.trigger(defaults: defaults), .other)
    }

    // MARK: - Closing a book

    func testPurchaseWinsTheTriggerOverAReadingMilestoneAndIsCleared() {
        XCTAssertTrue(ReviewRequester.recordHighlightCreated(totalCount: 10, defaults: defaults, now: now))
        ReviewRequester.recordPurchaseCompleted(defaults: defaults)

        XCTAssertEqual(ReviewRequester.bookClosed(milestoneReached: true, defaults: defaults, now: now), .purchase)
        XCTAssertEqual(ReviewRequester.trigger(defaults: defaults), .other, "依頼したら購入の保留は消える")
        XCTAssertFalse(ReviewRequester.canAsk(defaults: defaults, now: now), "試行が記録される")
    }

    func testReadingMilestoneAloneReportsOther() {
        XCTAssertTrue(ReviewRequester.recordReadingProgress(0.95, defaults: defaults, now: now))

        XCTAssertEqual(ReviewRequester.bookClosed(milestoneReached: true, defaults: defaults, now: now), .other)
        XCTAssertFalse(ReviewRequester.canAsk(defaults: defaults, now: now), "試行が記録される")
    }

    func testNeitherMilestoneNorPurchaseRequestsNothingAndRecordsNoAttempt() {
        XCTAssertNil(ReviewRequester.bookClosed(milestoneReached: false, defaults: defaults, now: now))
        XCTAssertTrue(ReviewRequester.canAsk(defaults: defaults, now: now), "依頼しないときは試行を記録しない")
        XCTAssertNil(ReviewRequester.bookClosed(milestoneReached: false, defaults: defaults, now: days(1)))
        XCTAssertTrue(ReviewRequester.canAsk(defaults: defaults, now: days(1)))
    }

    // MARK: - Rate limiting

    func testCooldownBlocksASecondAskAndThenExpires() {
        ReviewRequester.markRequested(defaults: defaults, now: now)

        XCTAssertFalse(ReviewRequester.canAsk(defaults: defaults, now: days(20)))
        XCTAssertTrue(ReviewRequester.canAsk(defaults: defaults, now: days(21)))
    }

    func testMilestonesRespectTheCooldown() {
        _ = ReviewRequester.recordBookOpen(bookID: "a", defaults: defaults, now: now)
        _ = ReviewRequester.recordBookOpen(bookID: "b", defaults: defaults, now: now)
        XCTAssertTrue(ReviewRequester.recordBookOpen(bookID: "c", defaults: defaults, now: now))
        ReviewRequester.markRequested(defaults: defaults, now: now)

        // A different milestone reached moments later must not ask again.
        XCTAssertFalse(
            ReviewRequester.recordHighlightCreated(totalCount: 20, defaults: defaults, now: now)
        )
        XCTAssertTrue(
            ReviewRequester.recordHighlightCreated(
                totalCount: 20,
                defaults: defaults,
                now: days(21)
            )
        )
    }

    func testStopsAfterTheAnnualLimit() {
        for index in 0 ..< ReviewRequester.maxAttemptsPerYear {
            let date = days(Double(index) * 30)
            XCTAssertTrue(ReviewRequester.canAsk(defaults: defaults, now: date))
            ReviewRequester.markRequested(defaults: defaults, now: date)
        }

        XCTAssertFalse(ReviewRequester.canAsk(defaults: defaults, now: days(200)))
    }

    func testAttemptsOlderThanAYearStopCounting() {
        for index in 0 ..< ReviewRequester.maxAttemptsPerYear {
            ReviewRequester.markRequested(defaults: defaults, now: days(Double(index) * 30))
        }
        XCTAssertFalse(ReviewRequester.canAsk(defaults: defaults, now: days(200)))

        // 366 days after the first attempt, only that one has aged out, which
        // is enough to free a slot.
        XCTAssertTrue(ReviewRequester.canAsk(defaults: defaults, now: days(366)))
    }

    // MARK: - Migration from the pre-1.14 one-shot flag

    func testLegacyOneShotFlagBecomesASingleAttempt() {
        defaults.set(true, forKey: "reviewRequester.hasRequested")

        // The install already saw a prompt, so the cooldown applies from now,
        // but it is no longer locked out forever.
        XCTAssertFalse(ReviewRequester.canAsk(defaults: defaults, now: now))
        XCTAssertTrue(ReviewRequester.canAsk(defaults: defaults, now: days(21)))
        XCTAssertFalse(defaults.bool(forKey: "reviewRequester.hasRequested"))
    }
}
