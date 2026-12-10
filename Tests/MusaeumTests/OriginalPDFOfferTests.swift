import XCTest

@testable import Musaeum

/// PV2's button label and PV5's hint (`docs/specs/2026-12-09-pdf-original-view-design.md`, AC3 and AC9).
final class OriginalPDFOfferTests: XCTestCase {
    func testTheSizeIsShownWhenTheBookIsOnlyAPDF() {
        XCTAssertEqual(
            OriginalPDFOffer.label(formats: ["pdf"], fileSizeBytes: 212_000_000),
            "Download the original PDF (212 MB)"
        )
    }

    /// `fileSizeBytes` sums every file in the folder, so beside another format it is not the PDF's size.
    func testNoSizeWhenTheBookHasAnotherFormatOrNoSize() {
        XCTAssertEqual(OriginalPDFOffer.label(formats: ["pdf", "mobi"], fileSizeBytes: 5_000_000), "Download the original PDF")
        XCTAssertEqual(OriginalPDFOffer.label(formats: ["pdf"], fileSizeBytes: nil), "Download the original PDF")
        XCTAssertEqual(OriginalPDFOffer.label(formats: ["pdf"], fileSizeBytes: 0), "Download the original PDF")
    }

    /// The pre-slice-8 download: a PDF of a book the Mac would lay out.
    func testTheHintShowsOnAStoredPDFOfAReflowableBook() {
        XCTAssertTrue(OriginalPDFOffer.showsReflowHint(storedFileName: "b.pdf", reflowAvailable: true, originalAfterRefusal: false))
        XCTAssertTrue(OriginalPDFOffer.showsReflowHint(storedFileName: "b.PDF", reflowAvailable: true, originalAfterRefusal: false))
    }

    /// The scan: `reflow.available` is true for it too, so only the download's own mark can tell.
    func testTheHintIsNotShownOnAnOriginalFetchedAfterARefusal() {
        XCTAssertFalse(OriginalPDFOffer.showsReflowHint(storedFileName: "b.pdf", reflowAvailable: true, originalAfterRefusal: true))
    }

    func testTheHintIsNotShownOnAnEPUBOrABookWithNoReflow() {
        XCTAssertFalse(OriginalPDFOffer.showsReflowHint(storedFileName: "b.epub", reflowAvailable: true, originalAfterRefusal: false))
        XCTAssertFalse(OriginalPDFOffer.showsReflowHint(storedFileName: "b.pdf", reflowAvailable: false, originalAfterRefusal: false))
    }
}
