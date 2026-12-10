import PDFKit
import ReadiumShared
import UIKit
import XCTest

@testable import Musaeum

/// PV1–PV5 of `docs/specs/2026-12-09-pdf-original-view-design.md`: which engine a
/// stored file opens in, and what a reader over the original PDF may do.
final class ReaderEngineTests: XCTestCase {
    // MARK: AC1 — the choice

    func testAPDFPublicationOpensInThePDFEngineWhateverItsName() {
        XCTAssertEqual(ReaderEngine.choose(conformsToPDF: true, conformsToEPUB: false, fileExtension: "epub"), .pdf)
    }

    func testAnEPUBPublicationOpensInTheEPUBEngineWhateverItsName() {
        XCTAssertEqual(ReaderEngine.choose(conformsToPDF: false, conformsToEPUB: true, fileExtension: "pdf"), .epub)
    }

    /// Today's behaviour for anything else: every book opened as EPUB before this rule.
    func testAnUnknownKindIsEPUB() {
        XCTAssertEqual(ReaderEngine.choose(conformsToPDF: false, conformsToEPUB: false, fileExtension: "zip"), .epub)
    }

    func testAnUnknownKindStoredAsPDFIsPDFInAnyCase() {
        XCTAssertEqual(ReaderEngine.choose(conformsToPDF: false, conformsToEPUB: false, fileExtension: "PDF"), .pdf)
    }

    // MARK: AC5, AC7 — what the original may do

    /// PV3 / Mac D5: the original PDF gets no position on the Mac.
    func testOnlyAnEPUBReportsItsPosition() {
        XCTAssertTrue(ReaderEngine.epub.reportsPosition)
        XCTAssertFalse(ReaderEngine.pdf.reportsPosition)
    }

    /// The Mac's fraction is the reflow's; a PDF must not open at it.
    func testAPDFOpensFromThePhonesPositionAlone() {
        XCTAssertEqual(ReaderEngine.epub.serverFraction(0.42), 0.42)
        XCTAssertNil(ReaderEngine.pdf.serverFraction(0.42))
    }

    func testAPDFOffersNeitherAskNorTypography() {
        XCTAssertTrue(ReaderEngine.epub.offersAsk)
        XCTAssertTrue(ReaderEngine.epub.offersTypography)
        XCTAssertFalse(ReaderEngine.pdf.offersAsk)
        XCTAssertFalse(ReaderEngine.pdf.offersTypography)
    }

    // MARK: AC6 — the page it reopens at

    /// Readium gives page P of N the progression (P-1)/N; every page must come back as itself.
    func testEveryPagesFractionReopensAtThatPage() {
        for count in [1, 3, 7, 212, 999] {
            for page in 1...count {
                let fraction = Double(page - 1) / Double(count)
                XCTAssertEqual(ReaderEngine.pdfPageIndex(fraction: fraction, pageCount: count), page - 1, "page \(page) of \(count)")
            }
        }
    }

    func testAFractionOutsideTheBookClampsAndNoneOpensAtTheStart() {
        XCTAssertEqual(ReaderEngine.pdfPageIndex(fraction: 1.4, pageCount: 3), 2)
        XCTAssertEqual(ReaderEngine.pdfPageIndex(fraction: -0.2, pageCount: 3), 0)
        XCTAssertNil(ReaderEngine.pdfPageIndex(fraction: nil, pageCount: 3))
        XCTAssertNil(ReaderEngine.pdfPageIndex(fraction: 0.5, pageCount: 0))
    }

    // MARK: AC1, AC8 — a real PDF, opened the way the reader opens it

    func testARealPDFOpensAsPDFWithItsPagesAndOutline() async throws {
        let url = try Self.makePDF(pages: 3, outline: ["Plates", "Index"])
        defer { try? FileManager.default.removeItem(at: url) }

        let publication = try await ReaderModel.open(fileURL: url)
        let engine = ReaderEngine.choose(
            conformsToPDF: publication.conforms(to: .pdf),
            conformsToEPUB: publication.conforms(to: .epub),
            fileExtension: "bin"
        )
        XCTAssertEqual(engine, .pdf)
        let positions = try await publication.positions().get()
        XCTAssertEqual(positions.count, 3)
        let toc = try await publication.tableOfContents().get()
        XCTAssertEqual(ReaderTocEntry.flatten(toc).map(\.title), ["Plates", "Index"])
    }

    /// A small PDF with `pages` pages and a flat outline, written to a temporary file.
    private static func makePDF(pages: Int, outline: [String]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 400)
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for index in 1...pages {
                context.beginPage()
                ("Page \(index)" as NSString).draw(at: CGPoint(x: 40, y: 40), withAttributes: nil)
            }
        }
        // Pages moved into a fresh document: written straight back from `PDFDocument(data:)`, iOS PDFKit drops the outline.
        let rendered = try XCTUnwrap(PDFDocument(data: data))
        let document = PDFDocument()
        for index in 0..<rendered.pageCount {
            if let page = rendered.page(at: index) { document.insert(page, at: index) }
        }
        let root = PDFOutline()
        for (index, title) in outline.enumerated() {
            let item = PDFOutline()
            item.label = title
            if let page = document.page(at: min(index + 1, pages - 1)) {
                item.destination = PDFDestination(page: page, at: CGPoint(x: 0, y: 400))
            }
            root.insertChild(item, at: index)
        }
        document.outlineRoot = root
        XCTAssertTrue(document.write(to: url))
        return url
    }
}
