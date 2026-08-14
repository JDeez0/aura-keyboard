import XCTest
@testable import AuraKeyboard

/// "youre" was being corrected to "your" every time (founder report,
/// 2026-08-14). Both are one edit away, and "your" is the more frequent, so
/// frequency decided it — even though every letter the user typed is present,
/// in order, in "you're". A dropped apostrophe is not a typo.
final class ApostropheRestorationTests: XCTestCase {

    private func makeLexicon() -> Lexicon {
        // Rank order deliberately mirrors the real lexicon, where "your" (30)
        // outranks "you're" (139) — the whole reason frequency got it wrong.
        let words = ["you", "your", "were", "its", "cant", "well", "lets",
                     "you're", "they're", "we're", "it's", "can't", "we'll",
                     "let's", "don't", "i'm", "they're"]
        return Lexicon(entries: words.enumerated().map {
            (word: $1, rank: Int32($0))
        })
    }

    func testRestoresContractionWhenStrippedFormIsNotAWord() {
        let lexicon = makeLexicon()
        XCTAssertEqual(lexicon.apostropheRestoration(of: "youre"), "you're")
        XCTAssertEqual(lexicon.apostropheRestoration(of: "theyre"), "they're")
        XCTAssertEqual(lexicon.apostropheRestoration(of: "im"), "i'm")
    }

    func testLeavesAlonePairsWhereTheStrippedFormIsItselfAWord() {
        // its/it's, were/we're, cant/can't, well/we'll, lets/let's: the typed
        // spelling is valid English, so the absolute rule owns the outcome and
        // restoration must not fire. Choosing between these needs CONTEXT, not
        // a spelling table.
        let lexicon = makeLexicon()
        for word in ["its", "were", "cant", "well", "lets"] {
            XCTAssertNil(lexicon.apostropheRestoration(of: word),
                         "\(word) is a real word and must be left as typed")
        }
    }

    func testIsCaseInsensitiveOnLookup() {
        XCTAssertEqual(makeLexicon().apostropheRestoration(of: "Youre"), "you're")
    }

    func testUnknownSpellingsRestoreToNothing() {
        XCTAssertNil(makeLexicon().apostropheRestoration(of: "qwertyu"))
    }
}
