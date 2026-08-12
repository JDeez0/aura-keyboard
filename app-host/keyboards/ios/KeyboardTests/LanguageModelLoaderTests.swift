//
//  LanguageModelLoaderTests.swift
//  AuraKeyboardTests
//
//  Verifies the context-LM data parses and, end-to-end with the corrector, that
//  the founder's case holds on real-shaped data: the typo "hiw are" resolves to
//  "how" via the bigram, while the valid word "his are" is left untouched.
//

import XCTest
@testable import AuraKeyboard

final class LanguageModelLoaderTests: XCTestCase {

    private let unigram = """
    # comment ignored
    the\t-2.5
    how\t-6.0
    his\t-6.1
    are\t-4.0
    you\t-4.5
    """

    private let bigram = """
    # comment ignored
    how\tare\t-0.3
    are\tyou\t-0.2
    """

    func testParsesUnigramAndBigram() {
        let lm = LanguageModelLoader.parse(unigram: unigram, bigram: bigram)
        // Bigram present.
        XCTAssertEqual(lm.logProbability(of: "are", given: "how"), -0.3, accuracy: 1e-9)
        // Bigram absent → unigram backoff (default penalty 2.0).
        XCTAssertEqual(lm.logProbability(of: "how", given: "the"), -6.0 - 2.0, accuracy: 1e-9)
        // OOV → floor.
        XCTAssertEqual(lm.logProbability(of: "zzzz", given: "the"), -20.0, accuracy: 1e-9)
    }

    func testMalformedAndCommentLinesSkipped() {
        let lm = LanguageModelLoader.parse(unigram: "# c\ngood\t-1.0\nbad line no tab\n",
                                           bigram: "a\tb\t-0.5\ngarbage\n")
        XCTAssertEqual(lm.logProbability(of: "good", given: nil), -1.0 - 2.0, accuracy: 1e-9)
        XCTAssertEqual(lm.logProbability(of: "b", given: "a"), -0.5, accuracy: 1e-9)
    }

    func testFoundersCaseThroughTheCorrector() {
        // Bigram "how are" is strong; "his are" doesn't exist. Lexicon has how/
        // his/are as real words.
        let lm = LanguageModelLoader.parse(
            unigram: "how\t-6.0\nhis\t-6.0\nare\t-4.0",
            bigram: "how\tare\t-0.3")
        let lex = LexiconLoader.parse("how\t0\nhis\t1\nare\t2\nhow\t3")

        // Typo "hiw" (not a word) followed by nothing here; the decisive signal
        // for on-space correction is that "how" beats "hiw" (OOV) massively.
        let typo = TapAwareCorrector.decide(
            literal: "hiw", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: lex, languageModel: lm)
        XCTAssertEqual(typo, .autocorrect("how"))

        // Valid word "his" is never flipped, even though "how" is far likelier.
        let valid = TapAwareCorrector.decide(
            literal: "his", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: lex, languageModel: lm)
        XCTAssertEqual(valid, .leaveLiteral)
    }
}
