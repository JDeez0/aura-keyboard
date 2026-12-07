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

    // MARK: gh#254 — a guessed half must not land on a name

    /// "embarass" resolved to "emma ross": the left half "emba" is one edit from
    /// "emma", the right half "rass" one edit from "ross". Both are real words
    /// in the lexicon, both are names, and both had to be GUESSED AT. The user
    /// typed a misspelling, not two proper nouns — twice over (split + guess) a
    /// name is the least likely reading, and leaving the token uncorrected is
    /// strictly better than mangling it.
    func testAFuzzyHalfResolvedToAProperNounIsRefused() {
        var words = ["emma", "ross", "embarrass", "the", "this"]
        words += ["maintain", "anne", "maintenance", "and", "in"]
        let lexicon = Lexicon(entries: words.enumerated().map {
            (word: $1, rank: Int32($0))
        })
        XCTAssertNil(SplitWordCorrector.fuzzySplit(literal: "embarass", lexicon: lexicon))
        XCTAssertNil(SplitWordCorrector.fuzzySplit(literal: "maintainance", lexicon: lexicon))
    }

    /// The exception that keeps this from being a blanket ban: a half the user
    /// typed EXACTLY is their own characters, so it may be a name. Only the
    /// guessed side is refused.
    func testAnExactHalfMayStillBeAProperNoun() {
        // "paris" is typed exactly; the guessed side is "trip". Nothing here
        // depends on the name being capitalised — the splitter works in lower
        // case and `splitPreservingCase` re-cases only the first half.
        var words = ["paris", "trip", "paristrip"]
        words += ["and", "the", "this"]
        let lexicon = Lexicon(entries: words.enumerated().map {
            (word: $1, rank: Int32($0))
        })
        XCTAssertEqual(SplitWordCorrector.split(literal: "paristrip", lexicon: lexicon)?.text,
                       "paris trip")
    }

    func testFuzzySplitRefusesWhenTheHalvesAreTooFarGone() {
        // Beyond the edit budget on both sides: rewriting this much is
        // guessing, not correcting.
        XCTAssertNil(SplitWordCorrector.fuzzySplit(literal: "xqzvbnmwptr", lexicon: makeLexicon()))
    }
}

/// The 2026-08-25 widening (founder: n-for-space "was always meant to be a
/// space"): two-letter very-common halves, apostrophe-restored halves,
/// evidence-tiered length floors, and the confident space-slip that may beat
/// single-word correction.
final class SplitWideningTests: XCTestCase {

    private func makeLexicon() -> Lexicon {
        // Rank order matters: the first entries are "very common" (rank <=
        // 300 in the real lexicon); "qi" is deliberately given a rank beyond
        // the very-common gate.
        var entries: [(word: String, rank: Int32)] = [
            "it", "so", "ok", "see", "what", "here", "i'm", "working",
            "works", "hoping", "somewhat", "the", "and", "you",
        ].enumerated().map { (word: $1, rank: Int32($0)) }
        entries.append((word: "qi", rank: 400))
        return Lexicon(entries: entries)
    }

    private func makeModel() -> BigramLanguageModel {
        BigramLanguageModel(unigramLogProbabilities: ["somewhat": -4.0, "the": -1.0],
                            bigramLogProbabilities: [:])
    }

    func testTwoLetterVeryCommonLeftHalfSplits() {
        let split = SplitWordCorrector.split(literal: "itnworking", lexicon: makeLexicon())
        XCTAssertEqual(split?.text, "it working")
    }

    func testTwoLetterLeftHalfMustBeVeryCommon() {
        // "qi" is a word, but at rank 400 a two-letter half proves nothing.
        XCTAssertNil(SplitWordCorrector.split(literal: "qinworking", lexicon: makeLexicon()))
    }

    func testRestoredContractionHalfCarriesItsCapital() {
        XCTAssertEqual(
            SplitWordCorrector.splitPreservingCase(literal: "imnhere", lexicon: makeLexicon()),
            "I'm here")
    }

    func testSpaceRowStrayRelaxesTheFloorToSix() {
        // Same shape, same length: the n (space row) splits, the x does not.
        XCTAssertEqual(SplitWordCorrector.split(literal: "itnsee", lexicon: makeLexicon())?.text,
                       "it see")
        XCTAssertNil(SplitWordCorrector.split(literal: "itxsee", lexicon: makeLexicon()))
    }

    func testConfidentSpaceSlipBeatsTheSingleWordReading() {
        // "sonwhat" is two edits from "somewhat", and single-word correction
        // used to win by running first. A dropped space-row letter between
        // two of the most common words in the language is the likelier
        // reading, and must pre-empt.
        let decision = TapAwareCorrector.decide(
            literal: "sonwhat", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: makeLexicon(), languageModel: makeModel())
        XCTAssertEqual(decision, .autocorrect("so what"))
    }

    func testTapAtTheBottomOfNIsEvidence() {
        // Five letters is under every rank-based floor — only the tap's own
        // position can justify the split.
        let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        var frames: [Character: LayoutRect] = [:]
        for (r, row) in rows.enumerated() {
            for (i, ch) in Array(row).enumerated() {
                frames[ch] = LayoutRect(x: Double(i) * 26, y: Double(r) * 50,
                                        width: 26, height: 42)
            }
        }
        let keyboard = SpatialWordScorer.Keyboard(keyFrames: frames)
        func tap(_ ch: Character, low: Bool = false) -> TouchDecoder.Point {
            let f = frames[ch]!
            return (x: f.x + f.width / 2, y: f.y + f.height * (low ? 0.95 : 0.5))
        }
        let lexicon = makeLexicon()
        let model = makeModel()

        // "sonok" with the n tapped at the bottom edge: "so ok".
        let evidenced = TapAwareCorrector.decide(
            literal: "sonok",
            taps: [tap("s"), tap("o"), tap("n", low: true), tap("o"), tap("k")],
            keyboard: keyboard, previousWord: nil, lexicon: lexicon, languageModel: model)
        XCTAssertEqual(evidenced, .autocorrect("so ok"))

        // The same word with a center tap on n stays under the length floor.
        let centered = TapAwareCorrector.decide(
            literal: "sonok",
            taps: [tap("s"), tap("o"), tap("n"), tap("o"), tap("k")],
            keyboard: keyboard, previousWord: nil, lexicon: lexicon, languageModel: model)
        XCTAssertNotEqual(centered, .autocorrect("so ok"))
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
