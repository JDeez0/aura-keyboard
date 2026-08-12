//
//  AutocorrectDiagnosticTests.swift
//  AuraKeyboardTests
//
//  2026-08-11 root-cause diagnostic for "autocorrect isn't correcting my typos"
//  (founder typed "hiw are yku doing tiday", nothing corrected). Runs the real
//  engine against the founder's exact words to prove which gate blocks each one,
//  rather than reasoning about it. Delete once the fixes land.
//

import XCTest
@testable import AuraKeyboard

final class AutocorrectDiagnosticTests: XCTestCase {

    // A lexicon containing the correct targets, so the ONLY thing that can block
    // a correction is the engine's own gates (length floor, rank advantage), not
    // a missing word.
    private func engine() -> LexiconSuggestionEngine {
        let words = ["the", "you", "how", "are", "doing", "today", "his", "and",
                     "to", "of", "that", "this", "with", "your", "what", "for"]
        let text = words.enumerated().map { "\($0.element)\t\($0.offset)" }.joined(separator: "\n")
        return LexiconSuggestionEngine(lexicon: LexiconLoader.parse(text))
    }

    func testFoundersExactWords() {
        let e = engine()
        // The four-character floor: 3-letter typos are never corrected, even
        // with the target sitting in the lexicon.
        XCTAssertEqual(LexiconSuggestionEngine.minimumLengthForAutocorrect, 4)
        XCTAssertNil(e.autocorrection(for: "hiw"),
                     "hiw->how blocked: 3 chars < the 4-char floor")
        XCTAssertNil(e.autocorrection(for: "yku"),
                     "yku->you blocked: 3 chars < the 4-char floor")

        // The 5-letter typo CAN be corrected — proving the engine itself works
        // when the word clears the floor and the target is present.
        XCTAssertEqual(e.autocorrection(for: "tiday")?.text, "today",
                       "tiday->today should work (5 chars, target in lexicon)")
    }

    func testLoweringTheFloorWouldRecoverTheShortTypos() {
        // The fix direction: with the target present, hiw and yku are single
        // edits from how/you — a lower, better-gated floor recovers them. This
        // documents what a length-3 typo looks like to the neighbour search.
        let lex = LexiconLoader.parse("how\t0\nyou\t1\nhis\t2\nhow\t3")
        XCTAssertTrue(lex.contains("how"))
        XCTAssertTrue(lex.contains("you"))
        // "hiw" is one substitution from "how"; the neighbour search finds it —
        // only the length floor stops it from being offered.
        let neighbours = lex.neighbours(of: "hiw", maxDistance: 1, limit: 3)
        XCTAssertTrue(neighbours.contains { $0.word == "how" },
                      "the neighbour search DOES find how for hiw; the floor is what blocks it")
    }
}
