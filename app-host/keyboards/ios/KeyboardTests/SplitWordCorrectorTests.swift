import XCTest
@testable import AuraKeyboard

/// Both behaviours here came from founder reports on 2026-08-14, and both are
/// cases edit distance against a single word structurally cannot reach.
final class SplitWordCorrectorTests: XCTestCase {

    /// A small but realistic lexicon: rank order matters, since ties are broken
    /// by combined frequency.
    private func makeLexicon() -> Lexicon {
        let words = ["the", "this", "that", "is", "in", "it", "a",
                     "working", "work", "word", "world", "some", "awesome",
                     "went", "wont", "want", "with", "witty", "her", "here",
                     "well", "we", "you", "your", "you're", "they're", "its",
                     "it's", "were", "we're", "cant", "can't", "and", "for",
                     "thin", "thing", "king", "his", "sin", "now", "know"]
        return Lexicon(entries: words.enumerated().map {
            (word: $1, rank: Int32($0))
        })
    }

    // MARK: The reported cases

    func testDropsTheStrayLetterTypedInsteadOfSpace() {
        // "thisnworking" — the n landed where the space was meant.
        let split = SplitWordCorrector.split(literal: "thisnworking", lexicon: makeLexicon())
        XCTAssertEqual(split?.text, "this working")
        XCTAssertTrue(split?.droppedCharacter == true)
    }

    func testRecoversAMissingSpaceWithoutDroppingAnything() {
        let split = SplitWordCorrector.split(literal: "thisworking", lexicon: makeLexicon())
        XCTAssertEqual(split?.text, "this working")
        XCTAssertFalse(split?.droppedCharacter == true)
    }

    func testSplitsWhenBothHalvesAreAlsoMisspelled() {
        // Neither "thsi" nor "workign" is a word: exact splitting cannot see
        // this, fuzzy splitting must.
        let lexicon = makeLexicon()
        XCTAssertNil(SplitWordCorrector.split(literal: "thsinworkign", lexicon: lexicon))
        XCTAssertEqual(
            SplitWordCorrector.fuzzySplit(literal: "thsinworkign", lexicon: lexicon)?.text,
            "this working")
    }

    func testPreservesLeadingCapital() {
        XCTAssertEqual(
            SplitWordCorrector.splitPreservingCase(literal: "Thisnworking", lexicon: makeLexicon()),
            "This working")
    }

    // MARK: Not splitting things that should be left alone

    func testDoesNotSplitAWordThatIsMerelyMisspelled() {
        // "awsome" contains "aw"+"some", but a two-letter half is exactly the
        // false positive the minimum-part-length guard exists to stop.
        XCTAssertNil(SplitWordCorrector.split(literal: "awsome", lexicon: makeLexicon()))
    }

    func testDoesNotSplitShortTokens() {
        // Long enough to contain two words ("the"+"sin") but under the length
        // floor, where an ordinary typo is the likelier explanation.
        XCTAssertNil(SplitWordCorrector.split(literal: "thesin", lexicon: makeLexicon()))
    }

    func testFuzzySplitRefusesWhenTheHalvesAreTooFarGone() {
        // Beyond the edit budget on both sides: rewriting this much is
        // guessing, not correcting.
        XCTAssertNil(SplitWordCorrector.fuzzySplit(literal: "xqzvbnmwptr", lexicon: makeLexicon()))
    }
}

/// The length prior: how many keys you pressed is evidence about how long the
/// word is. Founder report 2026-08-14 — five taps meaning "would" were
/// corrected to the four-letter "wild".
final class LengthPriorTests: XCTestCase {

    private func makeLexicon() -> Lexicon {
        // "wild" ranks ahead of "would" so frequency alone would pick it —
        // the length prior has to be what overturns that.
        let words = ["the", "wild", "would", "some", "awesome", "world"]
        return Lexicon(entries: words.enumerated().map { (word: $1, rank: Int32($0)) })
    }

    /// "wild" is deliberately the MORE probable of the pair, so the language
    /// model pulls toward the wrong answer and only the length prior can
    /// overturn it. A typo is out of vocabulary and floors at oovLogProbability.
    private func makeModel() -> BigramLanguageModel {
        BigramLanguageModel(unigramLogProbabilities: [
            "wild": -2.0, "would": -3.0, "some": -2.0, "awesome": -5.0,
            "the": -1.0, "world": -4.0,
        ], bigramLogProbabilities: [:])
    }

    func testPrefersTheSameLengthWordOverADroppedLetter() {
        // "woild": one substitution from "would" (5), one deletion from "wild" (4).
        let decision = TapAwareCorrector.decide(
            literal: "woild", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: makeLexicon(), languageModel: makeModel())
        switch decision {
        case .autocorrect(let word), .suggest(let word):
            XCTAssertEqual(word, "would", "five typed letters should not become a four-letter word")
        case .leaveLiteral:
            XCTFail("expected a correction for an out-of-vocabulary token")
        }
    }

    func testStillCorrectsWhenTheLongerWordIsGenuinelyRight() {
        // The prior is a soft preference, not a veto: "awsome" -> "awesome"
        // adds a letter and must still win over the shorter "some".
        let decision = TapAwareCorrector.decide(
            literal: "awsome", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: makeLexicon(), languageModel: makeModel())
        switch decision {
        case .autocorrect(let word), .suggest(let word):
            XCTAssertEqual(word, "awesome")
        case .leaveLiteral:
            XCTFail("expected a correction for an out-of-vocabulary token")
        }
    }
}
