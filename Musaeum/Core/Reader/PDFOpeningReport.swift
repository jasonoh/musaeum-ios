import Foundation

/// Readium's PDF navigator, opened at a page other than the first, reports **page 1 once** before
/// it reports the page it was given (`reader page=1 of=3`, then `page=3 of=3`, on every such open
/// in `docs/evidence/pdf-original/`). Recorded as it stands, that report made page 1 the stored
/// position for an instant, and a close in that window reopened the book on page 1.
///
/// The rule drops that one report and nothing else: only the **first** report of an open, only
/// when it says page 1, and only when the open asked for a later page. Any first report clears it,
/// so if Readium ever stops sending the stray page 1, a later real visit to page 1 is still recorded.
enum PDFOpeningReport {
    /// - Parameters:
    ///   - position: the report's 1-based page (`Locator.locations.position`).
    ///   - awaitedPage: the 1-based page the open asked for, while this is the open's first
    ///     report; `nil` once any report has arrived, or when the open asked for no page.
    static func isStray(position: Int?, awaitedPage: Int?) -> Bool {
        guard let awaitedPage, awaitedPage > 1 else { return false }
        return position == 1
    }
}
