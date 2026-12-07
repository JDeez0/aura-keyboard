//
//  CaretCommitTrustTests.swift
//  KeyboardTests
//
//  The 2026-12-07 caret investigation, pinned as arithmetic.
//
//  gh#257 added a mid-word guard that reads `documentContextAfterInput` and
//  treats an EMPTY string as "the caret is at the end of the text". Apple
//  documents no freshness guarantee for that property, third-party keyboards
//  report it truncated at line/paragraph boundaries and out of sync with the
//  caret in some hosts, and the empty string is also exactly what a caret at
//  the end of the document returns. So when the read is stale, the original
//  corruption returns: the fragment is replaced and the rest of the word is
//  stranded after the insertion.
//
//  `TextEditing.commitIsTrustworthy` adds the second, independent signal: the
//  characters Aura itself recorded for the word being typed. These tests pin
//  that rule, the fail-closed direction, and the revert-prefix check that
//  closes KNOWN-9.
//

import XCTest
@testable import AuraKeyboard

final class CaretCommitTrustTests: XCTestCase {

    // MARK: - The typed-tail veto

    func testAnOrdinaryWordMayCommit() {
        XCTAssertTrue(TextEditing.commitIsTrustworthy(currentWord: "definitely",
                                                      typedWord: "definitely",
                                                      followingText: ""))
    }

    func testAStaleEmptyAfterReadCannotResurrectTheOriginalCorruption() {
        // Caret inside "definitely" after "defin", but the host returned nothing
        // after the caret. The gh#257 guard alone would allow the replacement
        // (and strand "itely"). The trace is the word the user actually typed,
        // so it does not describe the fragment.
        XCTAssertFalse(TextEditing.commitIsTrustworthy(currentWord: "defin",
                                                       typedWord: "definitely",
                                                       followingText: ""))
    }

    func testAccurateAfterReadIsStillAVeto() {
        XCTAssertFalse(TextEditing.commitIsTrustworthy(currentWord: "defin",
                                                       typedWord: "defin",
                                                       followingText: "itely"))
    }

    func testNoTraceMeansNotAurasToRewrite() {
        // Paste, dictation, autofill, or the letters that were already there
        // when the caret was moved into them. Fail closed.
        XCTAssertFalse(TextEditing.commitIsTrustworthy(currentWord: "hello",
                                                       typedWord: nil,
                                                       followingText: ""))
        XCTAssertFalse(TextEditing.commitIsTrustworthy(currentWord: "hello",
                                                       typedWord: "",
                                                       followingText: ""))
    }

    func testAPartialTraceIsAVeto() {
        // The user continued a word that was already in the document.
        XCTAssertFalse(TextEditing.commitIsTrustworthy(currentWord: "part",
                                                       typedWord: "t",
                                                       followingText: ""))
    }

    func testSmartQuoteApostrophesDoNotDefeatTheTrace() {
        // `typographic` rewrote the key's straight quote on the way into the
        // document; the trace still holds the key's own character.
        XCTAssertTrue(TextEditing.commitIsTrustworthy(currentWord: "don\u{2019}t",
                                                      typedWord: "don't",
                                                      followingText: ""))
        // Folding is only for quotes: a different letter still fails.
        XCTAssertFalse(TextEditing.commitIsTrustworthy(currentWord: "don\u{2019}s",
                                                       typedWord: "don't",
                                                       followingText: ""))
    }

    // MARK: - The revert prefix check (KNOWN-9)

    func testARevertFiresAtThePositionItWasArmedAt() {
        let plan = TextEditing.revertPlan(precedingText: "i typed the ",
                                          literal: "teh",
                                          corrected: "the",
                                          prefixBeforeWord: "i typed ")
        XCTAssertEqual(plan?.deleteCount, 4)
        XCTAssertEqual(plan?.insert, "teh")
    }

    func testARevertDoesNotFireAfterTheCaretMoved() {
        // Same corrected word, different place in the document: the prefix that
        // preceded it when the revert was armed is not what precedes it now.
        XCTAssertNil(TextEditing.revertPlan(precedingText: "and the maybe ",
                                            literal: "teh",
                                            corrected: "the",
                                            prefixBeforeWord: "i typed "))
    }

    func testARevertStillWorksForASmartQuoteCorrection() {
        // The correction holds a straight quote; the document holds U+2019.
        let plan = TextEditing.revertPlan(precedingText: "i think you\u{2019}re ",
                                          literal: "your",
                                          corrected: "you're",
                                          prefixBeforeWord: "i think ")
        XCTAssertEqual(plan?.deleteCount, 7)
        XCTAssertEqual(plan?.insert, "your")
    }

    func testARevertAfterPunctuationStillWorks() {
        let plan = TextEditing.revertPlan(precedingText: "i typed the.",
                                          literal: "teh",
                                          corrected: "the",
                                          prefixBeforeWord: "i typed ")
        XCTAssertEqual(plan?.deleteCount, 4)
        XCTAssertEqual(plan?.insert, "teh")
    }

    func testTheSuffixOnlyContractIsUnchanged() {
        // Existing callers (and the bar chip) pass no prefix; behaviour must not
        // shift under them.
        XCTAssertNotNil(TextEditing.revertPlan(precedingText: "the ", literal: "teh", corrected: "the"))
        XCTAssertNil(TextEditing.revertPlan(precedingText: "something else", literal: "teh", corrected: "the"))
    }

    // MARK: - Folding primitives

    func testOnlyQuoteFormsAreFolded() {
        XCTAssertEqual(TextEditing.folded("\u{2019}"), "'")
        XCTAssertEqual(TextEditing.folded("\u{2018}"), "'")
        XCTAssertEqual(TextEditing.folded("\u{02BC}"), "'")
        XCTAssertEqual(TextEditing.folded("a"), "a")
        XCTAssertEqual(TextEditing.folded("\u{2013}"), "\u{2013}")
        XCTAssertEqual(TextEditing.folded("you\u{2019}re"), "you're")
    }

    func testFoldedSuffix() {
        XCTAssertTrue(TextEditing.hasFoldedSuffix("you\u{2019}re ", "you're "))
        XCTAssertFalse(TextEditing.hasFoldedSuffix("you", "you're"))
        XCTAssertTrue(TextEditing.hasFoldedSuffix("abc", "abc"))
    }

    // MARK: - What the two signals together decide

    func testTheTwoSignalsTogetherRefuseEveryPathThatScramblesAWord() {
        // Every way a caret can end up inside "definitely" while the fragment
        // "defin" is in front of it:
        let cases: [(typed: String?, after: String)] = [
            ("definitely", ""),          // stale/empty proxy read
            ("definitely", "itely"),     // accurate proxy read
            ("definitelyx", ""),         // caret moved back, then one more key
            (nil, ""),                   // no trace: not ours to rewrite
        ]
        for c in cases {
            XCTAssertFalse(TextEditing.commitIsTrustworthy(currentWord: "defin",
                                                           typedWord: c.typed,
                                                           followingText: c.after),
                           "typed=\(String(describing: c.typed)) after=\(c.after)")
        }
    }
}
