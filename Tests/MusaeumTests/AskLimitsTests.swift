import XCTest

@testable import Musaeum

final class AskLimitsTests: XCTestCase {
    func testAStringAtTheCapIsKeptWholeAndOneOverIsCutToIt() {
        let atCap = String(repeating: "x", count: 500)
        XCTAssertEqual(AskLimits.prefix(atCap, units: 500), atCap)
        XCTAssertEqual(AskLimits.prefix(atCap + "y", units: 500), atCap)
    }

    /// An emoji is two UTF-16 units; a cut through its middle would send the Mac half a character.
    func testTheCutNeverSplitsASurrogatePair() {
        XCTAssertEqual(AskLimits.prefix("a😀bcd", units: 2), "a")
        XCTAssertEqual(AskLimits.prefix("a😀bcd", units: 3), "a😀")
    }

    /// Measured as sent: the whitespace a question is trimmed of does not count against it.
    func testAQuestionAtTheCapWithSurroundingWhitespaceHasNoNotice() {
        XCTAssertNil(AskLimits.questionNotice("  " + String(repeating: "x", count: 10_000) + "\n"))
    }

    func testAQuestionOneOverTheCapSaysByHowMuch() {
        XCTAssertEqual(
            AskLimits.questionNotice(String(repeating: "x", count: 10_001)),
            "Questions can be up to 10,000 characters; this one is 10,001.")
    }
}
