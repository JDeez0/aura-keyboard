import XCTest
@testable import AuraKeyboard

/// The shipped bigram table contains no contractions at all — its SymSpell
/// source has none — while "were", "your" and "its" have 74-247 entries each.
/// Every contraction therefore fell back to `unigram − backoff` and lost every
/// context comparison to its apostrophe-less twin (measured 2026-08-14).
/// A contraction attaches leftward like the first word of its expansion.
final class ContractionContextTests: XCTestCase {

    /// Mirrors the real tables: bigrams for the twins, none for contractions.
    private func makeModel() -> BigramLanguageModel {
        BigramLanguageModel(
            unigramLogProbabilities: [
                "we're": -6.5, "were": -5.8, "we": -4.0,
                "you're": -6.4, "your": -5.0, "you": -3.8,
                "it's": -5.5, "its": -5.2, "it": -3.5,
                "think": -6.0, "that": -4.0, "know": -5.0, "of": -3.0,
            ],
            bigramLogProbabilities: [
                BigramLanguageModel.key("think", "we"): -1.2,
                BigramLanguageModel.key("think", "were"): -7.8,
                BigramLanguageModel.key("we", "were"): -0.2,
                BigramLanguageModel.key("that", "you"): -1.1,
                BigramLanguageModel.key("that", "your"): -1.6,
                BigramLanguageModel.key("know", "it"): -1.3,
                BigramLanguageModel.key("know", "its"): -1.7,
                BigramLanguageModel.key("of", "your"): -1.0,
                BigramLanguageModel.key("of", "its"): -1.2,
                BigramLanguageModel.key("of", "it"): -4.5,
                BigramLanguageModel.key("of", "you"): -4.8,
            ])
    }

    private func prefers(_ model: BigramLanguageModel,
                         _ a: String, over b: String, after previous: String) -> Bool {
        model.logProbability(of: a, given: previous)
            > model.logProbability(of: b, given: previous)
    }

    func testContractionWinsWhereItShould() {
        let model = makeModel()
        XCTAssertTrue(prefers(model, "we're", over: "were", after: "think"))
        XCTAssertTrue(prefers(model, "you're", over: "your", after: "that"))
        XCTAssertTrue(prefers(model, "it's", over: "its", after: "know"))
    }

    func testTwinStillWinsWhereItShould() {
        // The guard that matters: the fix must not simply flip the bias the
        // other way. "we were", "of your" and "of its" are all correct as
        // typed and must stay.
        let model = makeModel()
        XCTAssertTrue(prefers(model, "were", over: "we're", after: "we"))
        XCTAssertTrue(prefers(model, "your", over: "you're", after: "of"))
        XCTAssertTrue(prefers(model, "its", over: "it's", after: "of"))
    }

    func testHeadDerivation() {
        // Regular: the part before the apostrophe.
        XCTAssertEqual(BigramLanguageModel.contractionHead(of: "we're"), "we")
        XCTAssertEqual(BigramLanguageModel.contractionHead(of: "that's"), "that")
        XCTAssertEqual(BigramLanguageModel.contractionHead(of: "you've"), "you")
        // Negations contract the auxiliary, so the head is what precedes "n't".
        XCTAssertEqual(BigramLanguageModel.contractionHead(of: "didn't"), "did")
        XCTAssertEqual(BigramLanguageModel.contractionHead(of: "haven't"), "have")
        // Three stems are not words in their own right.
        XCTAssertEqual(BigramLanguageModel.contractionHead(of: "won't"), "will")
        XCTAssertEqual(BigramLanguageModel.contractionHead(of: "can't"), "can")
        XCTAssertEqual(BigramLanguageModel.contractionHead(of: "shan't"), "shall")
        // Not a contraction.
        XCTAssertNil(BigramLanguageModel.contractionHead(of: "hello"))
    }

    func testFallbackIsOnlyUsedWhenNoDirectBigramExists() {
        // A real entry for the contraction itself must always win over the
        // approximation, so a better table silently improves the result.
        let model = BigramLanguageModel(
            unigramLogProbabilities: ["we're": -6.5, "we": -4.0, "think": -6.0],
            bigramLogProbabilities: [
                BigramLanguageModel.key("think", "we're"): -0.5,
                BigramLanguageModel.key("think", "we"): -9.9,
            ])
        XCTAssertEqual(model.logProbability(of: "we're", given: "think"), -0.5)
    }
}
