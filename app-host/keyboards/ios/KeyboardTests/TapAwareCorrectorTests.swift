//
//  TapAwareCorrectorTests.swift
//  AuraKeyboardTests
//
//  End-to-end (still pure) autocorrect decisions through the whole pipeline:
//  candidate generation → spatial/edit scoring → two-regime context decider.
//

import XCTest
@testable import AuraKeyboard

final class TapAwareCorrectorTests: XCTestCase {

    private func lexicon() -> Lexicon {
        // Frequency-sorted (rank = line index): common words first.
        let words = ["the", "you", "how", "are", "doing", "today", "his", "and",
                     "your", "this", "that", "with", "what", "for", "not"]
        let text = words.enumerated().map { "\($0.element)\t\($0.offset)" }.joined(separator: "\n")
        return LexiconLoader.parse(text)
    }

    private func lm(_ pairs: [(String, String, Double)] = [], unigram: [String: Double] = [:]) -> BigramLanguageModel {
        var bg: [String: Double] = [:]
        for (a, b, p) in pairs { bg[BigramLanguageModel.key(a, b)] = p }
        return BigramLanguageModel(unigramLogProbabilities: unigram, bigramLogProbabilities: bg,
                                   backoffPenalty: 0, oovLogProbability: -20.0)
    }

    func testShortNonWordTypoCorrectedTaplessViaContext() {
        // "teh" is not a word; "the" is one transposition away and very common.
        // No taps → edit-distance proxy; the LM (the >> OOV) drives the fix.
        let decision = TapAwareCorrector.decide(
            literal: "teh", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: lexicon(),
            languageModel: lm(unigram: ["the": -1.0]))
        XCTAssertEqual(decision, .autocorrect("the"))
    }

    func testValidRealWordSurvivesOddContext_foundersRule() {
        // "his" IS a word. Even if "how" is far more likely in context, a
        // validly-typed word is not flipped. ("his are" stays "his are".)
        let decision = TapAwareCorrector.decide(
            literal: "his", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: lexicon(),
            languageModel: lm(unigram: ["how": -0.1, "his": -5.0]))
        XCTAssertEqual(decision, .leaveLiteral)
    }

    func testNonLetterInputIsLeftAlone() {
        XCTAssertEqual(
            TapAwareCorrector.decide(literal: "v1.2", taps: nil, keyboard: nil, previousWord: nil,
                                     lexicon: lexicon(), languageModel: lm()),
            .leaveLiteral)
        XCTAssertEqual(
            TapAwareCorrector.decide(literal: "@user", taps: nil, keyboard: nil, previousWord: nil,
                                     lexicon: lexicon(), languageModel: lm()),
            .leaveLiteral)
    }

    func testCorrectlyTypedCommonWordUntouched() {
        let decision = TapAwareCorrector.decide(
            literal: "today", taps: nil, keyboard: nil, previousWord: "doing",
            lexicon: lexicon(), languageModel: lm(unigram: ["today": -3.0]))
        XCTAssertEqual(decision, .leaveLiteral)
    }

    func testTapsDriveSpatialScoring() {
        // A one-row strip so we can synthesize real taps: t y u i o p a s d f
        var frames: [Character: LayoutRect] = [:]
        for (i, ch) in Array("tyuiopasdf").enumerated() {
            frames[ch] = LayoutRect(x: Double(i) * 20, y: 0, width: 20, height: 30)
        }
        let kb = SpatialWordScorer.Keyboard(keyFrames: frames)
        func center(_ c: Character) -> TouchDecoder.Point {
            let f = frames[c]!; return (x: f.x + f.width / 2, y: f.y + f.height / 2)
        }
        // Lexicon where "sad" and "sap" both exist; taps land on s-a-d.
        let lex = LexiconLoader.parse("sad\t0\nsap\t1\ndad\t2")
        let taps = [center("s"), center("a"), center("d")]
        let decision = TapAwareCorrector.decide(
            literal: "sad", taps: taps, keyboard: kb, previousWord: nil,
            lexicon: lex, languageModel: UniformLanguageModel())
        // Taps match "sad" exactly and it's a valid word → keep it.
        XCTAssertEqual(decision, .leaveLiteral)
    }

    func testContractionTypoCorrectedButValidWordProtected() {
        // "dont" isn't a word -> corrected to "don't" (regime A). Uses a real LM
        // where "don't" has a unigram and "dont" is OOV.
        let lm = LanguageModelLoader.parse(unigram: "don't\t-3.0", bigram: "")
        let lex = LexiconLoader.parse("don't\t0\ndo\t1\nnot\t2")
        XCTAssertEqual(
            TapAwareCorrector.decide(literal: "dont", taps: nil, keyboard: nil, previousWord: nil,
                                     lexicon: lex, languageModel: lm),
            .autocorrect("don't"))

        // "its" IS a valid word -> NOT flipped to "it's" even though it's is a
        // candidate (its vs it's is a homophone; regime B protects the typed word).
        let lm2 = LanguageModelLoader.parse(unigram: "it's\t-2.0\nits\t-4.0", bigram: "")
        let lex2 = LexiconLoader.parse("it's\t0\nits\t1")
        XCTAssertEqual(
            TapAwareCorrector.decide(literal: "its", taps: nil, keyboard: nil, previousWord: nil,
                                     lexicon: lex2, languageModel: lm2),
            .leaveLiteral)
    }

    /// The ABSOLUTE rule (founder, after "Fable"→"table"): a real word is never
    /// auto-corrected, no matter how much more common a neighbour is. The
    /// neighbour may be OFFERED (suggest band / bar), never committed — and the
    /// wider-net space commit refuses valid literals too.
    func testRealWordIsNeverAutocorrected_fableStaysFable() {
        // "table" vastly more common than "fable", one adjacent-key edit away —
        // the exact founder report.
        let lm = LanguageModelLoader.parse(unigram: "table\t-3.0\nfable\t-12.0", bigram: "")
        let lex = LexiconLoader.parse("table\t0\nfable\t30000")
        let (decision, _) = TapAwareCorrector.rankedDecide(
            literal: "fable", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: lex, languageModel: lm)
        if case .autocorrect = decision {
            XCTFail("a valid word must never be auto-corrected; got \(decision)")
        }
        XCTAssertNil(TapAwareCorrector.barCommitTarget(literal: "fable",
                                                       decision: decision,
                                                       literalIsKnownWord: true),
                     "space must never overrule a valid word")
    }
}
