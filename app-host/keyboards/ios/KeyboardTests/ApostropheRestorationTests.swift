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

/// With smart quotes on, the keyboard types U+2019 — including in the
/// contractions it just inserted. Every lookup must fold that back, or a word
/// Aura itself produced reads as out-of-vocabulary and becomes a target.
final class TypographicApostropheTests: XCTestCase {

    private func makeLexicon() -> Lexicon {
        Lexicon(entries: ["you", "your", "you're", "were", "we're", "it's"]
            .enumerated().map { (word: $1, rank: Int32($0)) })
    }

    func testCurlyApostropheStillMatchesTheLexicon() {
        let lexicon = makeLexicon()
        XCTAssertNotNil(lexicon.rank(of: "you\u{2019}re"))
        XCTAssertEqual(lexicon.rank(of: "you\u{2019}re"), lexicon.rank(of: "you're"))
        XCTAssertTrue(lexicon.contains("we\u{2019}re"))
    }

    func testCurlyFormIsNotTreatedAsAMisspelling() {
        // The literal is a known word, so the absolute rule protects it.
        let lexicon = makeLexicon()
        let decision = TapAwareCorrector.decide(
            literal: "you\u{2019}re", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: lexicon, languageModel: UniformLanguageModel())
        guard case .leaveLiteral = decision else {
            return XCTFail("a contraction Aura typed must not be corrected: \(decision)")
        }
    }

    func testWordBoundaryTreatsBothApostrophes() {
        XCTAssertEqual(TextEditing.currentWord(before: "we\u{2019}re"), "we\u{2019}re")
        XCTAssertEqual(TextEditing.currentWord(before: "we're"), "we're")
    }
}
