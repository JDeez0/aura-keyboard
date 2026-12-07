//
//  CaretStateTests.swift
//  AuraKeyboardTests
//
//  Regression tests for the two bugs found while fixing gh#257 — the ones about
//  what the keyboard knows when the caret is NOT where forward typing left it.
//
//    gh#258  tapBuffer / cachedCorrection survive a host-side caret move, so
//            spatial scoring can be fed a different word's touch points.
//    gh#259  a backspace is silently swallowed when a caret move lands between
//            an autocorrection and the revert.
//
//  Both are controller bugs, and the controller is not in the Linux target. The
//  DECISIONS they depend on were therefore extracted into pure Foundation
//  (`TapTrace`, `TextEditing.revertPlan(precedingText:literal:corrected:)`,
//  `TextEditing.isContiguousChange`) so that the arithmetic can be pinned here
//  and only the wiring is left unverified. Stating that limit is part of the
//  test's value: a green run here is not an on-device confirmation.
//

import XCTest
@testable import AuraKeyboard

final class TapTraceTests: XCTestCase {

    private func point(_ x: Double, _ y: Double) -> TouchDecoder.Point { (x: x, y: y) }

    private func trace(of word: String, at origin: Double = 100) -> TapTrace {
        var trace = TapTrace()
        for (index, character) in word.enumerated() {
            trace.append(point: point(origin + Double(index) * 30, origin),
                         character: character)
        }
        return trace
    }

    // MARK: gh#258 — length is not alignment

    func testATraceOfTheRightLengthForADifferentWordIsNotUsed() {
        // The exact failure: "cat" and "dog" are both three characters, so the
        // old `tapBuffer.count == word.count` test accepted the stale trace and
        // scored "dog" against the coordinates of c-a-t.
        let stale = trace(of: "cat")
        XCTAssertEqual(stale.count, 3)
        XCTAssertFalse(stale.describes(word: "dog"))
        XCTAssertNil(stale.points(describing: "dog"))
    }

    func testATraceThatSpellsTheWordIsUsed() {
        let trace = trace(of: "hello")
        XCTAssertTrue(trace.describes(word: "hello"))
        XCTAssertEqual(trace.points(describing: "hello")?.count, 5)
    }

    func testCharacterOrderMattersNotJustTheLetters() {
        // An anagram is the same length and the same set of characters, and it
        // is still the wrong word: the points belong to a different sequence of
        // finger movements.
        let trace = trace(of: "act")
        XCTAssertFalse(trace.describes(word: "cat"))
    }

    func testAShortTraceDoesNotDescribeALongerWord() {
        let trace = trace(of: "hel")
        XCTAssertFalse(trace.describes(word: "hello"))
    }

    func testATapWithNoSingleCharacterBreaksAlignment() {
        // Shift, emoji, mode keys: no character, so the trace cannot spell
        // anything. Fail-safe: no spatial scoring rather than wrong scoring.
        var trace = trace(of: "ca")
        trace.append(point: point(0, 0), character: nil)
        XCTAssertNil(trace.typedWord)
        XCTAssertFalse(trace.describes(word: "cat"))
    }

    func testRemovingTheLastCharacterFollowsABackspace() {
        var trace = trace(of: "helo")
        trace.removeLast()
        XCTAssertTrue(trace.describes(word: "hel"))
        trace.removeLast()
        trace.removeLast()
        trace.removeLast()
        XCTAssertTrue(trace.isEmpty)
        trace.removeLast()   // must not trap on an empty trace
        XCTAssertTrue(trace.isEmpty)
    }

    func testOverflowingTheCapacityClearsRatherThanTruncating() {
        // A trace longer than any real word has stopped describing the word, so
        // it clears instead of keeping a misleading tail.
        var trace = TapTrace()
        for index in 0..<(TapTrace.capacity + 1) {
            trace.append(point: point(Double(index), 0), character: "a")
        }
        XCTAssertEqual(trace.count, 1)
        XCTAssertTrue(trace.describes(word: "a"))
    }

    // MARK: gh#258 — the cache key must describe what the decision used

    func testTheSameWordTypedInDifferentPlacesHasADifferentFingerprint() {
        // Same letters, different region: different points, different spatial
        // score, so the cached decision must not be reused.
        let left = trace(of: "hello", at: 100)
        let right = trace(of: "hello", at: 900)
        XCTAssertNotEqual(left.fingerprint, right.fingerprint)
    }

    func testTheSameWordAtTheSamePlaceHasTheSameFingerprint() {
        XCTAssertEqual(trace(of: "hello").fingerprint, trace(of: "hello").fingerprint)
    }

    func testFingerprintsOfDifferentWordsDiffer() {
        XCTAssertNotEqual(trace(of: "cat").fingerprint, trace(of: "dog").fingerprint)
    }

    // MARK: The insertion path rewrites one character class

    /// `insertCharacter` passes the key's text through `typographic`, which
    /// rewrites `'` to `’` on any host with smart quotes on — the default. The
    /// trace records the key's own character, so without folding the two every
    /// contraction and possessive would fail alignment and silently lose
    /// spatial scoring. Found by review of the 2026-12-07 merge, not a field
    /// report: nothing corrupts, the prior just stops contributing.
    func testTheTraceMatchesAWordTheInsertionPathMadeTypographic() {
        let typed = trace(of: "don't")
        XCTAssertTrue(typed.describes(word: "don\u{2019}t"),
                      "smart-quote apostrophe must not defeat alignment")
        XCTAssertNotNil(typed.points(describing: "don\u{2019}t"))
        // Still falsifiable: folding quotes does not fold letters.
        XCTAssertFalse(typed.describes(word: "don\u{2019}s"))
    }

    func testOnlyQuoteFormsAreFolded() {
        XCTAssertEqual(TapTrace.folded("\u{2019}"), "'")
        XCTAssertEqual(TapTrace.folded("\u{2018}"), "'")
        XCTAssertEqual(TapTrace.folded("\u{02BC}"), "'")
        XCTAssertEqual(TapTrace.folded("a"), "a")
        XCTAssertEqual(TapTrace.folded("\u{2013}"), "\u{2013}")
    }
}

final class RevertPlanTests: XCTestCase {

    // MARK: gh#259 — a refusal has to be reachable, not silent

    func testDeclinesWhenTheCaretIsNotAfterTheCorrectedWord() {
        // The user corrected "teh" to "the", moved the caret elsewhere, then
        // pressed backspace. A fixed-count delete would erase a different word,
        // so the revert must decline...
        let plan = TextEditing.revertPlan(precedingText: "I saw the cat",
                                          literal: "teh",
                                          corrected: "the")
        XCTAssertNil(plan, "a revert must not fire when the document tail is not the correction")
        // ...and the absence of a plan is what tells the caller to run the
        // ordinary single delete. Before gh#259 the caller returned silently and
        // the backspace did nothing at all.
    }

    func testDeclinesOnAnEmptyDocument() {
        XCTAssertNil(TextEditing.revertPlan(precedingText: "", literal: "teh", corrected: "the"))
    }

    func testReversesASpaceCommittedCorrection() {
        let plan = TextEditing.revertPlan(precedingText: "I saw the ",
                                          literal: "teh",
                                          corrected: "the")
        XCTAssertEqual(plan?.deleteCount, 4)   // "the" + the committing space
        XCTAssertEqual(plan?.insert, "teh")
    }

    func testReversesAPunctuationCommittedCorrection() {
        let plan = TextEditing.revertPlan(precedingText: "I saw the.",
                                          literal: "teh",
                                          corrected: "the")
        XCTAssertEqual(plan?.deleteCount, 4)   // "the" + the mark
        XCTAssertEqual(plan?.insert, "teh")
    }

    func testReversesACorrectionWithNothingAfterIt() {
        let plan = TextEditing.revertPlan(precedingText: "I saw the",
                                          literal: "teh",
                                          corrected: "the")
        XCTAssertEqual(plan?.deleteCount, 3)   // the word only
        XCTAssertEqual(plan?.insert, "teh")
    }

    func testAWordThatMerelyEndsTheSameIsNotTheCorrection() {
        // "bathe" ends with "the" but no commit character follows it, and the
        // count test guards that: the corrected word has to be the whole tail
        // token, not a suffix of a longer word. Here "the" IS the tail of
        // "bathe", which the `.hasSuffix` branch would accept — so this test
        // records the residual risk rather than pretending it is solved.
        //
        // It is acceptable because this branch only fires for a correction the
        // keyboard itself just committed: `pendingRevertibleCorrection` is set
        // by that commit and consumed by the next key event, so the document
        // tail is the correction unless the host rewrote it in between.
        let plan = TextEditing.revertPlan(precedingText: "bathe",
                                          literal: "bath",
                                          corrected: "the")
        XCTAssertEqual(plan?.deleteCount, 3)
        XCTAssertEqual(plan?.insert, "bath")
    }
}

final class DocumentContinuityTests: XCTestCase {

    // MARK: gh#258 — noticing a caret move the keyboard never saw

    func testTypingForwardIsContiguous() {
        XCTAssertTrue(TextEditing.isContiguousChange(previous: "hel", current: "hello"))
    }

    func testBackspaceIsContiguous() {
        XCTAssertTrue(TextEditing.isContiguousChange(previous: "hello", current: "hell"))
    }

    func testNoChangeIsContiguous() {
        XCTAssertTrue(TextEditing.isContiguousChange(previous: "hello", current: "hello"))
    }

    func testACaretJumpIntoAnotherWordIsNotContiguous() {
        // The user was typing "world" after "hello", then tapped back into
        // "hello" and typed "l". The preceding text is no longer explainable as
        // growth or shrinkage of the previous reading.
        XCTAssertFalse(TextEditing.isContiguousChange(previous: "hello wor",
                                                      current: "hello l"))
    }

    func testPastingAtTheCaretIsIndistinguishableFromTyping() {
        // A known, deliberate limit. Text appended at the caret produces exactly
        // the document a fast typist produces, and this process cannot see the
        // difference. The trace's characters are what stops a paste from being
        // *scored*: a pasted word has no taps recorded for it at all.
        XCTAssertTrue(TextEditing.isContiguousChange(previous: "I saw ",
                                                     current: "I saw a much longer sentence"))
    }

    func testAJumpIntoDifferentTextIsNotContiguous() {
        XCTAssertFalse(TextEditing.isContiguousChange(previous: "hello world",
                                                      current: "world hello"))
    }

    func testALongDocumentDoesNotLookDisconnectedWhenTheWindowSlides() {
        // `documentContextBeforeInput` is bounded. Comparing whole strings would
        // report every keystroke of a long message as a caret jump and silently
        // disable spatial scoring for the people who write most; the tail
        // comparison is what keeps that from happening.
        let sentence = String(repeating: "lorem ipsum dolor sit amet ", count: 20)
        let before = String(sentence.suffix(80))
        let after = String((sentence + "x").suffix(80))
        XCTAssertTrue(TextEditing.isContiguousChange(previous: before, current: after))
    }

    func testTheFirstObservationOfAFieldIsContiguous() {
        // `lastSyncedPrecedingText` is nil until the first sync; callers guard
        // on that, and any string compared with "" has to read as a change.
        XCTAssertTrue(TextEditing.isContiguousChange(previous: "", current: "hello"))
        XCTAssertTrue(TextEditing.isContiguousChange(previous: "hello", current: ""))
    }
}
