import XCTest

@testable import Musaeum

final class AskComposerButtonTests: XCTestCase {
    func testAQuestionTypedWhileIdleCanBeSent() {
        XCTAssertEqual(AskComposerButton.make(draft: "Who is Ada?", answering: false), .send(enabled: true))
    }

    func testABlankOrWhitespaceDraftCannotBeSent() {
        XCTAssertEqual(AskComposerButton.make(draft: "", answering: false), .send(enabled: false))
        XCTAssertEqual(AskComposerButton.make(draft: "  \n ", answering: false), .send(enabled: false))
    }

    func testAQuestionOverTheMacsCapCannotBeSent() {
        XCTAssertEqual(
            AskComposerButton.make(draft: String(repeating: "x", count: 12_000), answering: false), .send(enabled: false))
    }

    /// The reader may type the next question while an answer streams; the button is still Stop,
    /// not a Send that would cancel the answer without saying so.
    func testWhileAnsweringTheButtonIsStopEvenWithADraftTyped() {
        XCTAssertEqual(AskComposerButton.make(draft: "and then?", answering: true), .stop)
        XCTAssertEqual(AskComposerButton.make(draft: "", answering: true), .stop)
    }
}
