import Foundation

/// What the detail screen offers around a PDF's original
/// (`docs/specs/2026-12-09-pdf-original-view-design.md`, PV2 and PV5).
enum OriginalPDFOffer {
    /// PV2: the button under a refusal. The size is shown only when it is the PDF's
    /// own: `fileSizeBytes` sums every book file in the folder, so it is exact only
    /// for a book whose one format is the PDF.
    static func label(formats: [String], fileSizeBytes: Int?) -> String {
        let plain = "Download the original PDF"
        guard formats == ["pdf"], let bytes = fileSizeBytes, bytes > 0 else { return plain }
        return "\(plain) (\(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)))"
    }

    /// PV5's hint: a stored PDF of a book the Mac offers to lay out, which this phone
    /// did not fetch as the original after a refusal (the download record's own mark).
    static func showsReflowHint(storedFileName: String, reflowAvailable: Bool, originalAfterRefusal: Bool) -> Bool {
        (storedFileName as NSString).pathExtension.lowercased() == "pdf" && reflowAvailable && !originalAfterRefusal
    }

    static let reflowHint = "A readable copy is available: remove the download and download it again."
}
