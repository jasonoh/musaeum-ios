import Foundation

/// The Mac's caps on what an ask carries (`../musaeum-macos/docs/rest-api.md`, `POST /api/ai/ask`),
/// in **UTF-16 code units**, the unit the Mac measures in. Over any of them the Mac answers a 400,
/// which the sheet could only show as a generic bad request.
///
/// What the reader typed is never cut: a question over its cap is refused here, with a sentence
/// that says by how much. What the book supplied is cut on the way out: a highlight past 50,000
/// units (the Mac cuts it much shorter itself and says so in the disclosure line, so nothing it
/// would have sent is lost) and a contents label past 500.
enum AskLimits {
    static let question = 10_000
    static let selection = 50_000
    static let label = 500

    /// The longest prefix of `text` within `units` UTF-16 units, cut at a scalar boundary so an
    /// emoji's surrogate pair is never split.
    static func prefix(_ text: String, units: Int) -> String {
        guard text.utf16.count > units else { return text }
        var count = 0
        var cut = text.unicodeScalars.startIndex
        for index in text.unicodeScalars.indices {
            let width = text.unicodeScalars[index].utf16.count
            if count + width > units { break }
            count += width
            cut = text.unicodeScalars.index(after: index)
        }
        return String(text.unicodeScalars[..<cut])
    }

    /// The sentence shown under the composer when a question is over the Mac's cap; `nil` when it
    /// is within it. Measured as sent: trimmed of surrounding whitespace.
    static func questionNotice(_ draft: String) -> String? {
        let units = draft.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count
        guard units > question else { return nil }
        let english = Locale(identifier: "en_US")
        return "Questions can be up to \(question.formatted(.number.locale(english))) characters; "
            + "this one is \(units.formatted(.number.locale(english)))."
    }
}
