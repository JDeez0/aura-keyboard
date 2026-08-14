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

/// "por" was corrected to "or" rather than "pot" (founder report 2026-08-14).
/// The cause was candidate TRUNCATION, not scoring: neighbours are collected by
/// edit distance, sorted by frequency, then cut to a fixed limit before any
/// spatial evidence applies — and "pot" is rarer than "or", "pro", "par",
/// "per", "port" and "pop", so it was discarded before it could be scored.
final class CandidatePoolTests: XCTestCase {

    /// Ordered so that six commoner distance-1 neighbours of "por" sit ahead of
    /// "pot", reproducing the truncation exactly.
    private func makeLexicon() -> Lexicon {
        let words = ["or", "pro", "par", "per", "port", "pop", "pour", "pot", "the"]
        return Lexicon(entries: words.enumerated().map { (word: $1, rank: Int32($0)) })
    }

    private func makeModel() -> BigramLanguageModel {
        BigramLanguageModel(unigramLogProbabilities: [
            "or": -1.0, "pro": -3.0, "par": -4.0, "per": -3.5, "port": -4.0,
            "pop": -4.5, "pour": -5.0, "pot": -5.5, "the": -1.0,
        ], bigramLogProbabilities: [:])
    }

    func testKeepsTheSpatiallyPlausibleCandidateInThePool() {
        let ranked = TapAwareCorrector.rankedDecide(
            literal: "por", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: makeLexicon(), languageModel: makeModel()).ranked
        XCTAssertTrue(ranked.contains { $0.word == "pot" },
                      "a frequency-sorted cut must not drop the adjacent-key candidate")
    }

    func testDoesNotDropTheLeadingLetterTheUserTyped() {
        let decision = TapAwareCorrector.decide(
            literal: "por", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: makeLexicon(), languageModel: makeModel())
        if case .autocorrect(let word) = decision {
            XCTAssertNotEqual(word, "or", "three typed letters starting with p must not become \"or\"")
        }
    }

    func testAdjacentKeySubstitutionBeatsADistantOne() {
        // "por": r->t is one key away, r->p is not. Same distance, same length.
        let lexicon = Lexicon(entries: [("pot", 5), ("pop", 0), ("the", 1)].map {
            (word: $0.0, rank: Int32($0.1))
        })
        let ranked = TapAwareCorrector.rankedDecide(
            literal: "por", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: lexicon,
            languageModel: BigramLanguageModel(
                unigramLogProbabilities: ["pot": -4.0, "pop": -4.0, "the": -1.0],
                bigramLogProbabilities: [:])).ranked
        let pot = ranked.first { $0.word == "pot" }?.cost
        let pop = ranked.first { $0.word == "pop" }?.cost
        XCTAssertNotNil(pot); XCTAssertNotNil(pop)
        XCTAssertLessThan(pot!, pop!, "r and t are neighbours; r and p are not")
    }
}
