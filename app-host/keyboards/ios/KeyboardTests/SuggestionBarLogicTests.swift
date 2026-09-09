//
//  SuggestionBarLogicTests.swift
//  AuraKeyboardTests
//
//  The suggestion bar's pure logic: next-word prediction, the two bar modes,
//  and the space-commit policy (the wider-net rule: a suggest-band candidate
//  the bar displayed commits on space, but only within the edit-distance cap).
//

import XCTest
@testable import AuraKeyboard

final class NextWordPredictorTests: XCTestCase {

    private func predictor() -> NextWordPredictor {
        NextWordPredictor(
            unigramLogProbabilities: ["the": -1.0, "i": -1.5, "to": -2.0, "a": -2.5,
                                      "t": -0.5],  // junk single letter, must be filtered
            bigramLogProbabilities: [
                BigramLanguageModel.key("how", "are"): -0.4,
                BigramLanguageModel.key("how", "do"): -1.1,
                BigramLanguageModel.key("how", "is"): -1.6,
                BigramLanguageModel.key("how", "much"): -2.0,
            ])
    }

    func testContinuationsRankedByProbability() {
        XCTAssertEqual(predictor().predictions(after: "how", limit: 3),
                       ["are", "do", "is"])
    }

    func testUnknownPreviousBacksOffToUnigramHead() {
        XCTAssertEqual(predictor().predictions(after: "zzz", limit: 2),
                       ["the", "i"])
    }

    func testNilPreviousUsesUnigramHead() {
        XCTAssertEqual(predictor().predictions(after: nil, limit: 2), ["the", "i"])
    }

    func testJunkSingleLettersAreFilteredButIAndASurvive() {
        let head = predictor().predictions(after: nil, limit: 5)
        XCTAssertFalse(head.contains("t"))
        XCTAssertTrue(head.contains("i"))
        XCTAssertTrue(head.contains("a"))
    }

    func testSparseContinuationsAreToppedUpFromTheHead() {
        // "how" has 4 continuations; ask for 6 → head words fill the tail.
        let six = predictor().predictions(after: "how", limit: 6)
        XCTAssertEqual(Array(six.prefix(4)), ["are", "do", "is", "much"])
        XCTAssertEqual(six.count, 6)
    }
}

final class BarCommitPolicyTests: XCTestCase {

    func testAutocorrectDecisionAlwaysCommits() {
        XCTAssertEqual(TapAwareCorrector.barCommitTarget(literal: "teh",
                                                         decision: .autocorrect("the")),
                       "the")
    }

    func testSuggestBandCommitsWithinTheDistanceCap() {
        // The founder's wider-net rule: the bar showed it, space accepts it.
        XCTAssertEqual(TapAwareCorrector.barCommitTarget(literal: "recieve",
                                                         decision: .suggest("receive")),
                       "receive")
    }

    func testSuggestBandDoesNotCommitBeyondTheCap() {
        // "xqzvw" → "quiz" is 4 edits — a guess, not a correction. It may sit
        // in the bar for a tap, but space must not apply it.
        XCTAssertNil(TapAwareCorrector.barCommitTarget(literal: "xqzvw",
                                                       decision: .suggest("quiz")))
    }

    func testLeaveLiteralNeverCommits() {
        XCTAssertNil(TapAwareCorrector.barCommitTarget(literal: "his",
                                                       decision: .leaveLiteral))
    }
}

final class SuggestionComposerTests: XCTestCase {

    private func ranked(_ words: [String]) -> [WordCorrectionDecider.RankedCandidate] {
        words.enumerated().map { .init(word: $0.element, cost: Double($0.offset)) }
    }

    func testCorrectionBarShape_literalLeft_commitCenterBold_runnerUpRight() {
        let bar = SuggestionComposer.correctionBar(
            literal: "teh",
            commitTarget: "the",
            ranked: ranked(["the", "teh", "ten"]),
            completions: [])
        XCTAssertEqual(bar.map(\.text), ["teh", "the", "ten"])
        XCTAssertEqual(bar[0].kind, .literal)
        XCTAssertTrue(bar[1].isDefault, "center slot previews what space will do, bold")
        XCTAssertFalse(bar[0].isDefault)
        XCTAssertFalse(bar[2].isDefault)
    }

    func testNoCommitTargetMeansNothingBold() {
        let bar = SuggestionComposer.correctionBar(
            literal: "his",
            commitTarget: nil,
            ranked: ranked(["his", "him"]),
            completions: ["history"])
        XCTAssertEqual(bar.map(\.text), ["his", "him", "history"])
        XCTAssertTrue(bar.allSatisfy { !$0.isDefault },
                      "a validly-typed word gets no bold slot — nothing will be silently replaced")
    }

    func testCompletionsFillWhenFewCandidates() {
        let bar = SuggestionComposer.correctionBar(
            literal: "th",
            commitTarget: nil,
            ranked: [],
            completions: ["the", "this"])
        XCTAssertEqual(bar.map(\.text), ["th", "the", "this"])
        XCTAssertEqual(bar[1].kind, .completion)
    }

    func testCasingFollowsTheLiteral() {
        let bar = SuggestionComposer.correctionBar(
            literal: "Teh",
            commitTarget: "the",
            ranked: ranked(["the"]),
            completions: [])
        XCTAssertEqual(bar[1].text, "The")
    }

    /// A validly-typed confusable ("were") gets its contraction ("we're") as
    /// a one-tap suggestion — never default, never in the bold commit slot.
    func testContractionSlotIsANonDefaultTapSuggestion() {
        let bar = SuggestionComposer.correctionBar(
            literal: "were",
            commitTarget: nil,
            ranked: [],
            completions: [],
            contraction: "we're")
        XCTAssertEqual(bar.map(\.text), ["were", "we're"])
        XCTAssertTrue(bar.allSatisfy { !$0.isDefault },
                      "a valid word is never silently replaced, not even by its contraction")
        XCTAssertEqual(bar[1].kind, .correction)
    }

    /// The contraction suggestion never displaces a regular completion when
    /// the bar is full — it fills a free slot last.
    func testContractionFillsOnlyAFreeSlot() {
        let bar = SuggestionComposer.correctionBar(
            literal: "were",
            commitTarget: nil,
            ranked: [],
            completions: ["werewolf"],
            contraction: "we're",
            limit: 2)
        XCTAssertEqual(bar.map(\.text), ["were", "werewolf"],
                       "the completion fills the slot; the contraction yields")
    }


    func testPredictionBarPlain() {
        let bar = SuggestionComposer.predictionBar(predictions: ["are", "do", "is"])
        XCTAssertEqual(bar.map(\.text), ["are", "do", "is"])
        XCTAssertTrue(bar.allSatisfy { $0.kind == .prediction })
        XCTAssertTrue(bar.allSatisfy { !$0.isDefault },
                      "predictions are offers — space never auto-applies one")
    }

    func testPredictionBarWithRevertChip() {
        let bar = SuggestionComposer.predictionBar(predictions: ["are", "do"],
                                                   revertLiteral: "wirb")
        XCTAssertEqual(bar.map(\.text), ["wirb", "are", "do"])
        XCTAssertEqual(bar[0].kind, .revertCorrection)
    }

    func testPredictionBarCapitalizesAtSentenceStart() {
        let bar = SuggestionComposer.predictionBar(predictions: ["the", "i"],
                                                   capitalized: true)
        XCTAssertEqual(bar.map(\.text), ["The", "I"])
    }

    // MARK: PredictionContext

    func testContextMidSentenceUsesLastWord() {
        let context = SuggestionComposer.PredictionContext.derive(from: "how are you ")
        XCTAssertEqual(context.previousWord, "you")
        XCTAssertFalse(context.capitalized)
    }

    func testContextAfterSentenceEndResetsAndCapitalizes() {
        let context = SuggestionComposer.PredictionContext.derive(from: "It went well. ")
        XCTAssertNil(context.previousWord, "a period resets the bigram context")
        XCTAssertTrue(context.capitalized)
    }

    func testContextEmptyFieldCapitalizes() {
        let context = SuggestionComposer.PredictionContext.derive(from: "")
        XCTAssertNil(context.previousWord)
        XCTAssertTrue(context.capitalized)
    }

    func testContextAfterCommaKeepsContextAndCase() {
        let context = SuggestionComposer.PredictionContext.derive(from: "well, ")
        XCTAssertEqual(context.previousWord, "well")
        XCTAssertFalse(context.capitalized)
    }
}

final class RankedDecisionTests: XCTestCase {

    func testRankOrderingMatchesDecideAndIncludesLiteral() {
        let lm = BigramLanguageModel(
            unigramLogProbabilities: ["the": -1.0], bigramLogProbabilities: [:],
            oovLogProbability: -20.0)
        let candidates: [WordCorrectionDecider.Candidate] = [
            .init(word: "teh", spatialCost: 2),
            .init(word: "the", spatialCost: 4),
        ]
        let (decision, ranked) = WordCorrectionDecider.rank(
            literal: "teh", literalGuard: 0, candidates: candidates,
            previousWord: nil, languageModel: lm)
        XCTAssertEqual(decision, .autocorrect("the"))
        XCTAssertEqual(ranked.map(\.word), ["the", "teh"], "cheapest first")
        XCTAssertEqual(decision,
                       WordCorrectionDecider.decide(literal: "teh", literalGuard: 0,
                                                    candidates: candidates,
                                                    previousWord: nil, languageModel: lm),
                       "decide() and rank().decision are the same policy")
    }
}
