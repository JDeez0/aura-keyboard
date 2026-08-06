//
//  KeyboardModeMachineTests.swift
//  KeyboardTests
//
//  UIKit-free by design, so this runs on Linux via `scripts/swift_test.sh` as
//  well as in Xcode on a Mac.
//

import XCTest
// The module name must match the Xcode target that compiles the keyboard
// sources. See README.md → "Adding the targets in Xcode".
@testable import AuraKeyboard

final class KeyboardModeMachineTests: XCTestCase {

    // MARK: Shift

    func testShiftTapGoesToOneShotUppercase() {
        var machine = KeyboardModeMachine(mode: KeyboardMode(), autocapitalization: .none)
        machine.handle(.shiftTapped(at: 0))
        XCTAssertEqual(machine.mode.shift, .uppercased)
    }

    func testSecondSlowShiftTapReturnsToLowercase() {
        var machine = KeyboardModeMachine(mode: KeyboardMode(), autocapitalization: .none)
        machine.handle(.shiftTapped(at: 0))
        machine.handle(.shiftTapped(at: 5))
        XCTAssertEqual(machine.mode.shift, .lowercased)
    }

    func testDoubleTapLocksCaps() {
        var machine = KeyboardModeMachine(mode: KeyboardMode(), autocapitalization: .none)
        machine.handle(.shiftTapped(at: 0))
        machine.handle(.shiftTapped(at: 0.2))
        XCTAssertEqual(machine.mode.shift, .capsLocked)
    }

    func testDoubleTapBoundaryIsExclusiveAboveInterval() {
        var machine = KeyboardModeMachine(mode: KeyboardMode(), autocapitalization: .none)
        machine.handle(.shiftTapped(at: 0))
        machine.handle(.shiftTapped(at: KeyboardModeMachine.doubleTapInterval + 0.01))
        XCTAssertEqual(machine.mode.shift, .lowercased)
    }

    func testCapsLockSurvivesTyping() {
        var machine = KeyboardModeMachine(mode: KeyboardMode(), autocapitalization: .none)
        machine.handle(.shiftTapped(at: 0))
        machine.handle(.shiftTapped(at: 0.1))
        machine.handle(.characterInserted("A"))
        machine.handle(.characterInserted("B"))
        XCTAssertEqual(machine.mode.shift, .capsLocked)
    }

    func testTapFromCapsLockReturnsToLowercase() {
        var machine = KeyboardModeMachine(mode: KeyboardMode(page: .letters, shift: .capsLocked),
                                          autocapitalization: .none)
        machine.handle(.shiftTapped(at: 10))
        XCTAssertEqual(machine.mode.shift, .lowercased)
    }

    func testOneShotShiftIsConsumedByOneCharacter() {
        var machine = KeyboardModeMachine(mode: KeyboardMode(), autocapitalization: .none)
        machine.handle(.shiftTapped(at: 0))
        machine.handle(.characterInserted("H"))
        XCTAssertEqual(machine.mode.shift, .lowercased)
    }

    // MARK: Pages

    func testPageSwitching() {
        var machine = KeyboardModeMachine(autocapitalization: .none)
        machine.handle(.pageRequested(.numbers))
        XCTAssertEqual(machine.mode.page, .numbers)
        machine.handle(.pageRequested(.symbols))
        XCTAssertEqual(machine.mode.page, .symbols)
        machine.handle(.pageRequested(.letters))
        XCTAssertEqual(machine.mode.page, .letters)
    }

    func testSpaceReturnsFromNumbersToLetters() {
        var machine = KeyboardModeMachine(autocapitalization: .none)
        machine.handle(.pageRequested(.numbers))
        machine.handle(.spaceInserted)
        XCTAssertEqual(machine.mode.page, .letters)
    }

    func testSpaceOnLettersPageKeepsLetters() {
        var machine = KeyboardModeMachine(autocapitalization: .none)
        machine.handle(.spaceInserted)
        XCTAssertEqual(machine.mode.page, .letters)
    }

    func testLeavingLettersDropsStaleOneShotShift() {
        var machine = KeyboardModeMachine(autocapitalization: .none)
        machine.handle(.shiftTapped(at: 0))
        machine.handle(.pageRequested(.numbers))
        XCTAssertEqual(machine.mode.shift, .lowercased)
    }

    // MARK: Sentence detection

    func testIsAtSentenceStart() {
        XCTAssertTrue(KeyboardModeMachine.isAtSentenceStart(""))
        XCTAssertTrue(KeyboardModeMachine.isAtSentenceStart("   "))
        XCTAssertTrue(KeyboardModeMachine.isAtSentenceStart("Hi.\n"))
        XCTAssertTrue(KeyboardModeMachine.isAtSentenceStart("Hi. "))
        XCTAssertTrue(KeyboardModeMachine.isAtSentenceStart("Hi!  "))
        XCTAssertTrue(KeyboardModeMachine.isAtSentenceStart("Really? "))

        XCTAssertFalse(KeyboardModeMachine.isAtSentenceStart("Hi"))
        XCTAssertFalse(KeyboardModeMachine.isAtSentenceStart("Hi."))
        XCTAssertFalse(KeyboardModeMachine.isAtSentenceStart("Hi there "))
        XCTAssertFalse(KeyboardModeMachine.isAtSentenceStart("3.14 "))
    }

    func testAutocapitalizationStyles() {
        XCTAssertFalse(KeyboardModeMachine.shouldAutocapitalize(precedingText: "", style: .none))
        XCTAssertTrue(KeyboardModeMachine.shouldAutocapitalize(precedingText: "abc", style: .allCharacters))
        XCTAssertTrue(KeyboardModeMachine.shouldAutocapitalize(precedingText: "hello ", style: .words))
        XCTAssertFalse(KeyboardModeMachine.shouldAutocapitalize(precedingText: "hello", style: .words))
    }

    // MARK: Autocapitalization integration

    func testSentenceAutocapitalizationShiftsAfterTerminator() {
        var machine = KeyboardModeMachine(autocapitalization: .sentences)
        machine.handle(.contextChanged(precedingText: "Hi. "))
        XCTAssertEqual(machine.mode.shift, .uppercased)
        machine.handle(.contextChanged(precedingText: "Hi. T"))
        XCTAssertEqual(machine.mode.shift, .lowercased)
    }

    func testAutocapitalizationDoesNotOverrideManualShift() {
        // Regression: textDidChange fires immediately after a shift tap. If
        // autocapitalization ran unconditionally it would undo the user's tap.
        var machine = KeyboardModeMachine(autocapitalization: .sentences)
        machine.handle(.contextChanged(precedingText: "hello wor"))
        XCTAssertEqual(machine.mode.shift, .lowercased)
        machine.handle(.shiftTapped(at: 1))
        machine.handle(.contextChanged(precedingText: "hello wor"))
        XCTAssertEqual(machine.mode.shift, .uppercased, "manual shift must survive a context change")
    }

    func testManualShiftIsReleasedAfterTyping() {
        var machine = KeyboardModeMachine(autocapitalization: .sentences)
        machine.handle(.shiftTapped(at: 1))
        machine.handle(.characterInserted("W"))
        machine.handle(.contextChanged(precedingText: "hello W"))
        XCTAssertEqual(machine.mode.shift, .lowercased)
    }

    func testAutocapitalizationNeverOverridesCapsLock() {
        var machine = KeyboardModeMachine(autocapitalization: .sentences)
        machine.handle(.shiftTapped(at: 0))
        machine.handle(.shiftTapped(at: 0.1))
        machine.handle(.characterInserted("A"))
        machine.handle(.contextChanged(precedingText: "A"))
        XCTAssertEqual(machine.mode.shift, .capsLocked)
    }

    func testAllCharactersStyleLocksCaps() {
        let machine = KeyboardModeMachine(autocapitalization: .allCharacters)
        XCTAssertEqual(machine.mode.shift, .capsLocked)
    }

    func testKeyboardWillAppearForcesAutocapitalization() {
        var machine = KeyboardModeMachine(autocapitalization: .sentences)
        machine.handle(.shiftTapped(at: 0))
        machine.handle(.keyboardWillAppear(precedingText: "already typed text"))
        XCTAssertEqual(machine.mode.shift, .lowercased,
                       "a fresh appearance re-derives shift from the document")
    }

    func testEmptyFieldStartsShifted() {
        var machine = KeyboardModeMachine(autocapitalization: .sentences)
        machine.handle(.keyboardWillAppear(precedingText: ""))
        XCTAssertEqual(machine.mode.shift, .uppercased)
    }
}
