import XCTest

@testable import Musaeum

final class PDFOpeningReportTests: XCTestCase {
    /// The report seen on every reopen at a later page: page 1, before the page asked for.
    func testAPageOneReportWhileAwaitingALaterPageIsStray() {
        XCTAssertTrue(PDFOpeningReport.isStray(position: 1, awaitedPage: 3))
    }

    /// Opened at page 1 (or with no position at all), page 1 is the real page.
    func testPageOneIsRealWhenTheOpenAskedForPageOneOrNothing() {
        XCTAssertFalse(PDFOpeningReport.isStray(position: 1, awaitedPage: 1))
        XCTAssertFalse(PDFOpeningReport.isStray(position: 1, awaitedPage: nil))
    }

    /// The page asked for, arriving first, is recorded.
    func testTheAwaitedPageItselfIsRecorded() {
        XCTAssertFalse(PDFOpeningReport.isStray(position: 3, awaitedPage: 3))
    }
}
