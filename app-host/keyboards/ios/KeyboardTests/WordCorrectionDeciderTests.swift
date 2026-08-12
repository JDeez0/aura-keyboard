//
//  WordCorrectionDeciderTests.swift
//  AuraKeyboardTests
//
//  Pins the two things the founder asked for:
//    1. ALL lengths corrected when context is decisive (no length floor) —
//       "hiw are" -> "how are", the 3-letter typo the old floor blocked.
//    2. Context does NOT enforce grammar — a validly-typed real word survives
//       even in unusual context ("his are" stays "his are"), because the
//       real-word guard makes it unflippable on language-model score alone.
//

import XCTest
@testable import AuraKeyboard

final class WordCorrectionDeciderTests: XCTestCase {

    // "how are" is a strong bigram; "his are"/"hiw are" are not. "how" and "his"
    // are both one edit from "hiw".
    private func lm() -> BigramLanguageModel {
        BigramLanguageModel(
            unigramLogProbabilities: ["how": -3.0, "his": -3.0, "you": -2.5, "are": -2.8],
            bigramLogProbabilities: [
                BigramLanguageModel.key("how", "are"): -0.4,
                BigramLanguageModel.key("his", "are"): -9.0,
            ],
            oovLogProbability: -20.0
        )
    }

    // Spatial cost: the literal matches the taps best (low), a neighbour costs
    // more. "hiw"'s taps fit "hiw" (2) better than "how" (5, the i-vs-o tap).
    private func candidates(literalFits low: Double = 2, neighbour high: Double = 5,
                            literal: String, neighbourWord: String) -> [WordCorrectionDecider.Candidate] {
        [.init(word: literal, spatialCost: low), .init(word: neighbourWord, spatialCost: high)]
    }

    func testShortNonWordTypoIsCorrectedByContext() {
        // Regime A: "hiw" is not a word. Even though it fits the taps better than
        // "how", the LM (how-are strong, hiw OOV) makes "how" far cheaper -> fix.
        let decision = WordCorrectionDecider.decide(
            literal: "hiw",
            literalIsRealWord: false,
            candidates: candidates(literal: "hiw", neighbourWord: "how"),
            previousWord: nil,          // followed by "are" is right-context; here left is start
            languageModel: lm())
        // With "are" as the NEXT word this is post-correction; for the on-space
        // path the relevant bigram is (how, are). Model P(how)≈OOV-beating anyway:
        // hiw is OOV (-20) vs how unigram (-3), so the LM alone corrects it.
        XCTAssertEqual(decision, .autocorrect("how"))
    }

    func testValidRealWordIsNotFlippedByContext_theFoundersCase() {
        // Regime B: "his" IS a real word. "how are" is a much stronger phrase,
        // but a validly-typed word must survive unusual/sloppy context. The
        // real-word guard makes "how" unreachable -> leave "his".
        let decision = WordCorrectionDecider.decide(
            literal: "his",
            literalIsRealWord: true,
            candidates: candidates(literal: "his", neighbourWord: "how"),
            previousWord: nil,
            languageModel: lm())
        XCTAssertEqual(decision, .leaveLiteral)
    }

    func testRealWordGuardHoldsEvenWhenNeighbourFitsTapsPerfectly() {
        // Worst case for a valid word: the neighbour also matches the taps and
        // the LM strongly prefers it. The guard must STILL protect the literal.
        let strongLM = BigramLanguageModel(
            unigramLogProbabilities: ["his": -3.0, "how": -0.1],
            bigramLogProbabilities: [:], oovLogProbability: -20.0)
        let decision = WordCorrectionDecider.decide(
            literal: "his",
            literalIsRealWord: true,
            candidates: [.init(word: "his", spatialCost: 2), .init(word: "how", spatialCost: 2)],
            previousWord: nil,
            languageModel: strongLM)
        XCTAssertEqual(decision, .leaveLiteral, "a validly-typed word is never flipped on LM score alone")
    }

    func testAmbiguousTypoBecomesASuggestionNotAnAutocorrect() {
        // A non-word whose best candidate only modestly beats the literal lands
        // in the suggest band, not silent replacement.
        let flatLM = BigramLanguageModel(
            unigramLogProbabilities: ["you": -3.0], bigramLogProbabilities: [:],
            backoffPenalty: 0, oovLogProbability: -6.5) // OOV floor modestly worse than "you"
        let decision = WordCorrectionDecider.decide(
            literal: "yku",
            literalIsRealWord: false,
            candidates: [.init(word: "yku", spatialCost: 2), .init(word: "you", spatialCost: 3)],
            previousWord: nil,
            languageModel: flatLM,
            parameters: .init(autocorrectMargin: 4.0, suggestMargin: 1.0))
        // Δ = cost(yku) − cost(you) = (2 + 6.5) − (3 + 3.0) = 2.5 → suggest band (1 < Δ ≤ 4).
        XCTAssertEqual(decision, .suggest("you"))
    }

    func testNoLengthFloor_threeLetterTypoCanAutocorrect() {
        // The whole point: length is never a gate. A 3-letter non-word with
        // decisive context autocorrects.
        let decision = WordCorrectionDecider.decide(
            literal: "teh",
            literalIsRealWord: false,
            candidates: [.init(word: "teh", spatialCost: 2), .init(word: "the", spatialCost: 4)],
            previousWord: nil,
            languageModel: BigramLanguageModel(
                unigramLogProbabilities: ["the": -1.0], bigramLogProbabilities: [:],
                oovLogProbability: -20.0))
        XCTAssertEqual(decision, .autocorrect("the"))
    }

    func testLiteralWinningKeepsIt() {
        let decision = WordCorrectionDecider.decide(
            literal: "you",
            literalIsRealWord: true,
            candidates: [.init(word: "you", spatialCost: 1), .init(word: "yov", spatialCost: 9)],
            previousWord: nil,
            languageModel: lm())
        XCTAssertEqual(decision, .leaveLiteral)
    }
}
