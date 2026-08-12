//
//  WordCorrectionDeciderTests.swift
//  AuraKeyboardTests
//
//  Pins the behaviour of the ADDITIVE, frequency-scaled guard (Gboard's model,
//  Ouyang 2017 §4.1) that replaced the old binary two-regime guard:
//    1. ALL lengths corrected when context is decisive (no length floor) —
//       "hiw are" -> "how are", the 3-letter typo the old floor blocked.
//    2. A COMMON valid word survives even in unusual context ("his are" stays
//       "his are") — its large guard makes it unflippable on LM score alone.
//    3. A RARE valid word ("mire") IS corrected to a much more common spatial
//       neighbour ("more") — its guard is small. This is what a binary
//       "never flip a real word" guard wrongly blocked.
//  The guard is supplied to the decider precomputed (`literalGuard:`); its
//  frequency sizing (γ·log(N/(rank+1))) is TapAwareCorrector's job, tested there.
//

import XCTest
@testable import AuraKeyboard

final class WordCorrectionDeciderTests: XCTestCase {

    /// A guard value representative of a COMMON word (top-hundreds of an 82k
    /// lexicon → γ·log(N/rank) ≈ 14-20 with γ=2). Large enough to be inviolable.
    private let commonWordGuard = 20.0
    /// A guard value representative of a RARE word (rank ~38k of 82k → ≈1.6).
    private let rareWordGuard = 1.5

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
        // OOV literal: "hiw" is not a word, guard 0. Even though it fits the taps
        // better than "how", the LM (hiw OOV -20 vs how -3) makes "how" cheaper.
        let decision = WordCorrectionDecider.decide(
            literal: "hiw",
            literalGuard: 0,
            candidates: candidates(literal: "hiw", neighbourWord: "how"),
            previousWord: nil,
            languageModel: lm())
        XCTAssertEqual(decision, .autocorrect("how"))
    }

    func testCommonValidWordIsNotFlippedByContext_theFoundersCase() {
        // "his" is a COMMON word (large guard). "how are" is a much stronger
        // phrase, but a validly-typed common word must survive sloppy context.
        let decision = WordCorrectionDecider.decide(
            literal: "his",
            literalGuard: commonWordGuard,
            candidates: candidates(literal: "his", neighbourWord: "how"),
            previousWord: nil,
            languageModel: lm())
        XCTAssertEqual(decision, .leaveLiteral)
    }

    func testCommonWordGuardHoldsEvenWhenNeighbourFitsTapsPerfectly() {
        // Worst case for a common word: the neighbour also matches the taps and
        // the LM strongly prefers it. The guard must STILL protect the literal.
        let strongLM = BigramLanguageModel(
            unigramLogProbabilities: ["his": -3.0, "how": -0.1],
            bigramLogProbabilities: [:], oovLogProbability: -20.0)
        let decision = WordCorrectionDecider.decide(
            literal: "his",
            literalGuard: commonWordGuard,
            candidates: [.init(word: "his", spatialCost: 2), .init(word: "how", spatialCost: 2)],
            previousWord: nil,
            languageModel: strongLM)
        XCTAssertEqual(decision, .leaveLiteral, "a validly-typed common word is never flipped on LM score alone")
    }

    func testRareValidWordIsCorrectedToACommonNeighbour_mireToMore() {
        // The behaviour the old binary guard wrongly blocked. "mire" IS a word but
        // rare (small guard); "more" is one adjacent key away and far more common.
        // Model: the LM's sparse unigram doesn't know "mire" (OOV floor) but knows
        // "more"; the lexicon still gave "mire" a small guard.
        let lm = BigramLanguageModel(
            unigramLogProbabilities: ["more": -3.0], bigramLogProbabilities: [:],
            oovLogProbability: -20.0)
        let decision = WordCorrectionDecider.decide(
            literal: "mire",
            literalGuard: rareWordGuard,
            // taps fit "mire" (2); "more" is a near-miss (one adjacent-key tap, 3).
            candidates: [.init(word: "mire", spatialCost: 2), .init(word: "more", spatialCost: 3)],
            previousWord: nil,
            languageModel: lm)
        XCTAssertEqual(decision, .autocorrect("more"))
    }

    func testAmbiguousTypoBecomesASuggestionNotAnAutocorrect() {
        // A non-word whose best candidate only modestly beats the literal lands
        // in the suggest band, not silent replacement.
        let flatLM = BigramLanguageModel(
            unigramLogProbabilities: ["you": -3.0], bigramLogProbabilities: [:],
            backoffPenalty: 0, oovLogProbability: -6.5) // OOV floor modestly worse than "you"
        let decision = WordCorrectionDecider.decide(
            literal: "yku",
            literalGuard: 0,
            candidates: [.init(word: "yku", spatialCost: 2), .init(word: "you", spatialCost: 3)],
            previousWord: nil,
            languageModel: flatLM,
            // lmWeight pinned to 1.0 for the arithmetic below (the shipped default
            // is 2.5; this test is about the suggest/correct band boundaries).
            parameters: .init(lmWeight: 1.0, autocorrectMargin: 4.0, suggestMargin: 1.0))
        // Δ = cost(yku) − cost(you) = (2 + 6.5) − (3 + 3.0) = 2.5 → suggest band (1 < Δ ≤ 4).
        XCTAssertEqual(decision, .suggest("you"))
    }

    func testNoLengthFloor_threeLetterTypoCanAutocorrect() {
        // The whole point: length is never a gate. A 3-letter non-word with
        // decisive context autocorrects.
        let decision = WordCorrectionDecider.decide(
            literal: "teh",
            literalGuard: 0,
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
            literalGuard: commonWordGuard,
            candidates: [.init(word: "you", spatialCost: 1), .init(word: "yov", spatialCost: 9)],
            previousWord: nil,
            languageModel: lm())
        XCTAssertEqual(decision, .leaveLiteral)
    }
}
