//
//  CaretStepTests.swift
//  AuraKeyboardTests
//
//  One *character* step is not one *unit* step. Stepping by units walks the
//  caret into the middle of an emoji.
//

import XCTest
@testable import AuraKeyboard

final class CaretStepTests: XCTestCase {

    private func step(_ characters: Int, before: String, after: String) -> Int {
        CaretStep.utf16Offset(characters: characters, before: before, after: after)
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

    /// At the edge of what the host will show there is nothing left to measure,
    /// and the caret is against the end of the document regardless.
    func testRunningOutOfContextFallsBackToTheRawStep() {
        XCTAssertEqual(step(5, before: "", after: "ab"), 5)
        XCTAssertEqual(step(-5, before: "ab", after: ""), -5)
    }

    /// Accented text that decomposes still moves one whole character at a time.
    func testCombiningMarksTravelWithTheirBaseLetter() {
        let decomposed = "e\u{0301}"           // e + combining acute
        XCTAssertEqual(decomposed.count, 1)
        XCTAssertEqual(step(1, before: "", after: decomposed + "x"), 2)
    }
}
