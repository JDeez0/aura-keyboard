//
//  ContextLanguageModelTests.swift
//  AuraKeyboardTests
//
//  Pins the context model that makes all-length correction possible: bigram
//  lookup, unigram backoff, the OOV floor, and — the point of the whole thing —
//  that context can separate two words edit distance treats as equally close.
//

import XCTest
@testable import AuraKeyboard

final class ContextLanguageModelTests: XCTestCase {

    // "how are" is common; "his are" is not. Both "how" and "his" are one edit
    // from "hiw", so ONLY context can pick the right one — this is exactly the
    // short-word case the length floor couldn't handle.
    private func model() -> BigramLanguageModel {
        BigramLanguageModel(
            unigramLogProbabilities: [
                "how": -3.0, "his": -3.2, "you": -2.5, "are": -2.8, "the": -1.0
            ],
            bigramLogProbabilities: [
                BigramLanguageModel.key("how", "are"): -0.5,   // "how are" — very likely
                BigramLanguageModel.key("his", "are"): -8.0,   // "his are" — very unlikely
            ],
            backoffPenalty: 2.0,
            oovLogProbability: -20.0
        )
    }

    func testContextSeparatesShortConfusables() {
        let m = model()
        // Given the NEXT word "are" as the following context is not this API, but
        // given a previous word, P(are | how) >> P(are | his): the bigram encodes
        // that "how are" is a real phrase and "his are" is not.
        let howAre = m.logProbability(of: "are", given: "how")
        let hisAre = m.logProbability(of: "are", given: "his")
        XCTAssertGreaterThan(howAre, hisAre)
    }

    func testBackoffToUnigramWhenBigramMissing() {
        let m = model()
        // No bigram for ("the","how") → back off to unigram P(how) minus penalty.
        let backed = m.logProbability(of: "how", given: "the")
        XCTAssertEqual(backed, -3.0 - 2.0, accuracy: 1e-9)
    }

    func testUnigramWhenNoPreviousWord() {
        let m = model()
        XCTAssertEqual(m.logProbability(of: "you", given: nil), -2.5 - 2.0, accuracy: 1e-9)
    }

    func testOOVFloor() {
        let m = model()
        XCTAssertEqual(m.logProbability(of: "zzzq", given: "the"), -20.0, accuracy: 1e-9)
        XCTAssertEqual(m.logProbability(of: "zzzq", given: nil), -20.0, accuracy: 1e-9)
    }

    func testCaseInsensitive() {
        let m = model()
        XCTAssertEqual(m.logProbability(of: "Are", given: "How"),
                       m.logProbability(of: "are", given: "how"), accuracy: 1e-9)
    }

    func testUniformModelIsFlat() {
        let m = UniformLanguageModel()
        XCTAssertEqual(m.logProbability(of: "anything", given: "whatever"), 0)
    }
}
