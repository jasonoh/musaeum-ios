import Foundation

/// Which Readium navigator a downloaded book opens in, and what that engine's
/// reader may do (`docs/specs/2026-12-09-pdf-original-view-design.md`, PV1–PV5).
///
/// A stored PDF is the **original** of a book the Mac could not lay out (or one
/// downloaded before slice 8), read as its own pages. It never reports a
/// position to the Mac: the Mac's rule is that the original PDF gets none, and
/// the reflow's fraction is the position of record (Mac D5, PV3).
enum ReaderEngine: Equatable {
    case epub
    case pdf

    /// PV5: the publication's own conformance decides; the stored file's
    /// extension breaks a tie when it claims neither. An unknown kind is EPUB,
    /// which is what every book opened as before this rule.
    static func choose(conformsToPDF: Bool, conformsToEPUB: Bool, fileExtension: String) -> ReaderEngine {
        if conformsToPDF { return .pdf }
        if conformsToEPUB { return .epub }
        return fileExtension.lowercased() == "pdf" ? .pdf : .epub
    }

    /// Whether a close or a backgrounding sends `reading.percent` (PV3).
    var reportsPosition: Bool { self == .epub }

    /// Whether the Ask door is offered: it reads the EPUB's section text, and a scan has none (PV4).
    var offersAsk: Bool { self == .epub }

    /// Whether **Aa** is offered: the typography sheet styles reflowable text, not a fixed page (PV4, owner's call 2026-12-09).
    var offersTypography: Bool { self == .epub }

    /// The Mac's fraction is the reflow's coordinate, never the original's, so a PDF opens from the phone's own position only.
    func serverFraction(_ server: Double?) -> Double? {
        self == .epub ? server : nil
    }

    /// The page a PDF opens at, 0-based, from the fraction the phone kept.
    /// Readium gives page P of N the progression (P-1)/N, so rounding finds P
    /// again; anything outside the book clamps to its first or last page.
    static func pdfPageIndex(fraction: Double?, pageCount: Int) -> Int? {
        guard let fraction, pageCount > 0 else { return nil }
        let index = Int((fraction * Double(pageCount)).rounded())
        return min(max(index, 0), pageCount - 1)
    }
}
