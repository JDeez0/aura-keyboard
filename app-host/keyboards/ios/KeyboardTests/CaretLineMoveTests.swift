//
//  CaretLineMoveTests.swift
//  AuraKeyboardTests
//
//  Up/down in trackpad mode has no API behind it — it is computed from the
//  surrounding text (see CaretLineMove). These pin the arithmetic, and pin the
//  cases where the honest answer is "don't move".
//

import XCTest
@testable import AuraKeyboard

final class CaretLineMoveTests: XCTestCase {

    /// `|` marks the caret.
    private func offset(_ lines: Int, _ document: String) -> Int? {
        let parts = document.components(separatedBy: "|")
        precondition(parts.count == 2, "mark the caret with exactly one |")
        return CaretLineMove.offset(lines: lines, before: parts[0], after: parts[1])
    }

    // MARK: Moving

    func testUpKeepsTheColumn() {
        // "abcdef\nghi|jkl" — column 3 on line 2, so land on column 3 of line 1.
        // Back 3 to the line start, 1 over the newline, 3 into the line above.
        XCTAssertEqual(offset(-1, "abcdef\nghi|jkl"), -7)
    }

    func testDownKeepsTheColumn() {
        XCTAssertEqual(offset(1, "abc|def\nghijkl"), 7)
    }

    /// Landing on a shorter line puts the caret at its end, as every editor does.
    func testAShorterTargetLineClampsToItsEnd() {
        // Line above is "ab" (2 long); column 4 clamps to 2.
        XCTAssertEqual(offset(-1, "ab\ncdef|gh"), -5)
    }

    func testMultipleLinesAtOnce() {
        XCTAssertEqual(offset(-2, "aaa\nbbb\ncc|c"), -8)
        XCTAssertEqual(offset(2, "aa|a\nbbb\nccc"), 8)
    }

    func testCaretAtALineStart() {
        XCTAssertEqual(offset(-1, "abc\n|def"), -4)
    }

    func testCaretAtALineEnd() {
        XCTAssertEqual(offset(1, "abc|\ndef"), 4)
    }

    // MARK: Refusing to move

    /// The overwhelmingly common case: a search box or a chat field. iOS does
    /// nothing here either.
    func testSingleLineFieldNeverMoves() {
        XCTAssertNil(offset(-1, "hello wo|rld"))
        XCTAssertNil(offset(1, "hello wo|rld"))
    }

    func testNoLineAboveTheFirstOrBelowTheLast() {
        XCTAssertNil(offset(-1, "ab|c\ndef"))
        XCTAssertNil(offset(1, "abc\nde|f"))
    }

    func testZeroIsNotAMove() {
        XCTAssertNil(offset(0, "abc\nde|f"))
    }

    func testEmptyDocument() {
        XCTAssertNil(offset(-1, "|"))
    }

    /// A truncated context is indistinguishable from the top of the document,
    /// and both mean the same thing: there is nothing to land on, so stay put.
    func testATruncatedContextRefusesRatherThanGuesses() {
        XCTAssertNil(CaretLineMove.offset(lines: -1, before: "no newline here",
                                          after: " and none after"))
    }

    // MARK: UTF-16, because that is what the proxy counts

    /// `adjustTextPosition(byCharacterOffset:)` counts UTF-16 units, so an
    /// emoji above the caret is worth 2, not 1.
    func testEmojiAboveTheCaretCountAsTwoUnits() {
        // Line above is "👍" — one Character, two UTF-16 units. Column 2 lands
        // at its end: back over "ab", the newline, and nothing else.
        XCTAssertEqual(offset(-1, "👍\nab|c"), -3)
    }

    /// The hazard clamping alone would miss: column 1 sits *inside* the
    /// surrogate pair. The caret must land before the emoji, never within it.
    func testALandingInsideAnEmojiIsPulledBackToItsStart() {
        // Caret at column 1 of line 2; line 1 is a single 2-unit emoji.
        XCTAssertEqual(offset(-1, "👍\na|bc"), -4)
    }

    func testAFamilyEmojiIsOneCharacterHoweverManyUnits() {
        // ZWJ sequence: several scalars, one Character — all or nothing.
        let family = "👨‍👩‍👧"
        XCTAssertEqual(offset(-1, "\(family)\nab|c"), -(2 + 1 + family.utf16.count))
    }

    func testEmojiBeforeTheCaretOnTheSameLine() {
        // Column is 3 units ("👍" 2 + "a" 1); the line above is long enough.
        XCTAssertEqual(offset(-1, "abcdef\n👍a|bc"), -7)
    }

    func testBlankLinesAreRealLines() {
        XCTAssertEqual(offset(-1, "abc\n\nde|f"), -3)
    }
}

/// The horizontal half of the same UTF-16 problem: one *character* step is not
/// one *unit* step, and stepping by units walks the caret into the middle of an
/// emoji.
final class CaretCharacterStepTests: XCTestCase {

    private func step(_ characters: Int, before: String, after: String) -> Int {
        CaretLineMove.utf16Offset(characters: characters, before: before, after: after)
    }

    func testPlainTextStepsOneForOne() {
        XCTAssertEqual(step(1, before: "abc", after: "def"), 1)
        XCTAssertEqual(step(-1, before: "abc", after: "def"), -1)
        XCTAssertEqual(step(3, before: "abc", after: "defgh"), 3)
    }

    func testSteppingOverAnEmojiCountsItsUnits() {
        XCTAssertEqual(step(1, before: "", after: "👍abc"), 2)
        XCTAssertEqual(step(-1, before: "abc👍", after: ""), -2)
    }

    func testFlagsAndFamiliesAreWiderStill() {
        XCTAssertEqual(step(1, before: "", after: "🇰🇷x"), 4)
        let family = "👨‍👩‍👧"
        XCTAssertEqual(step(-1, before: family, after: ""), -family.utf16.count)
    }

    func testAMultiStepJumpMeasuresEveryCharacterCrossed() {
        // "a👍b" — 1 + 2 + 1 units.
        XCTAssertEqual(step(3, before: "", after: "a👍b"), 4)
    }

    func testZeroIsZero() {
        XCTAssertEqual(step(0, before: "abc", after: "def"), 0)
    }

    /// At the edge of what the host is willing to show, a plain step is the
    /// only thing left — and the caret is at the document edge regardless.
    func testRunningOutOfContextFallsBackToTheRawStep() {
        XCTAssertEqual(step(5, before: "", after: "ab"), 5)
        XCTAssertEqual(step(-5, before: "ab", after: ""), -5)
    }
}
