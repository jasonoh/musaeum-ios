import Foundation

/// The button beside the Ask composer: **Send** while nothing is streaming, **Stop** while an
/// answer is. Stop is the other half of *asking again cancels* (AC24): without it, the only way to
/// end an answer was to dismiss the sheet. A question typed during an answer stays in the field,
/// so Stop never discards a draft, and Send comes back once the answer has settled.
enum AskComposerButton: Equatable {
    case send(enabled: Bool)
    case stop

    static func make(draft: String, answering: Bool) -> AskComposerButton {
        if answering { return .stop }
        let blank = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return .send(enabled: !blank && AskLimits.questionNotice(draft) == nil)
    }
}
