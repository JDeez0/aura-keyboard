//
//  SpaceCursorDragTests.swift
//  AuraKeyboardTests
//
//  Pins the space-drag caret math: the half-second arming that separates a
//  space from a trackpad, single-step deltas on both axes, and the "did the
//  caret move" flag that decides whether a space is still typed on release.
//

import XCTest
@testable import AuraKeyboard

final class SpaceCursorDragTests: XCTestCase {

    /// Touch down and hold past the arming delay without moving — the state a
    /// drag actually starts from.
    private func armed(sensitivity: SpaceCursorDrag.Sensitivity = .medium,
                       at point: TouchDecoder.Point = (x: 100, y: 100))
        -> SpaceCursorDrag {
        var drag = SpaceCursorDrag(sensitivity: sensitivity)
        drag.begin(at: point, at: 0)
        _ = drag.update(to: point, at: 0.5)
        XCTAssertTrue(drag.isArmed)
        return drag
    }

    // MARK: Arming — the half-second hold

    func testNothingMovesBeforeTheHoldCompletes() {
        var drag = SpaceCursorDrag(sensitivity: .medium)
        drag.begin(at: (x: 100, y: 100), at: 0)
        // Well past a step's worth of travel, but only 0.2s in.
        XCTAssertEqual(drag.update(to: (x: 112, y: 100), at: 0.2), .none)
        XCTAssertFalse(drag.isArmed)
        XCTAssertFalse(drag.didMoveCaret)
    }

    func testHoldingStillForTheDurationArms() {
        var drag = SpaceCursorDrag(sensitivity: .medium)
        drag.begin(at: (x: 100, y: 100), at: 0)
        XCTAssertEqual(drag.update(to: (x: 100, y: 100), at: 0.49), .none)
        XCTAssertFalse(drag.isArmed)
        _ = drag.update(to: (x: 100, y: 100), at: 0.5)
        XCTAssertTrue(drag.isArmed)
    }

    /// A fast swipe across the space bar is not a trackpad gesture, and must
    /// not become one when the finger happens to still be down at 0.5s.
    func testTravellingBeforeTheHoldAbandonsTheGestureForGood() {
        var drag = SpaceCursorDrag(sensitivity: .medium)
        drag.begin(at: (x: 100, y: 100), at: 0)
        XCTAssertEqual(drag.update(to: (x: 140, y: 100), at: 0.1), .none)
        // Still down a second later, back near the anchor: stays disarmed.
        XCTAssertEqual(drag.update(to: (x: 100, y: 100), at: 1.0), .none)
        XCTAssertFalse(drag.isArmed)
        XCTAssertFalse(drag.arm(at: (x: 100, y: 100)))
    }

    /// The timer arms in real use; the caller re-anchors wherever the finger is.
    func testArmingReanchorsSoTravelIsMeasuredFromThere() {
        var drag = SpaceCursorDrag(sensitivity: .medium)
        drag.begin(at: (x: 100, y: 100), at: 0)
        XCTAssertTrue(drag.arm(at: (x: 108, y: 100)))
        XCTAssertEqual(drag.update(to: (x: 108, y: 100), at: 0.6), .none)
        XCTAssertEqual(drag.update(to: (x: 113, y: 100), at: 0.7).characters, 1)
    }

    // MARK: Horizontal — characters

    func testRightDragMovesCaretTowardEndInSingleSteps() {
        var drag = armed() // 5pt/step
        XCTAssertEqual(drag.update(to: (x: 105, y: 100), at: 0.6).characters, 1)
        // Emits the incremental delta, not the running total.
        XCTAssertEqual(drag.update(to: (x: 110, y: 100), at: 0.7).characters, 1)
        XCTAssertEqual(drag.appliedOffset, 2)
    }

    func testLeftDragMovesCaretTowardStart() {
        var drag = armed()
        XCTAssertEqual(drag.update(to: (x: 90, y: 100), at: 0.6).characters, -2)
        XCTAssertEqual(drag.appliedOffset, -2)
    }

    func testNoDeltaUntilAFullStepIsCrossed() {
        var drag = armed()
        XCTAssertEqual(drag.update(to: (x: 103, y: 100), at: 0.6), .none)
        XCTAssertEqual(drag.update(to: (x: 104, y: 100), at: 0.7), .none)
        XCTAssertEqual(drag.update(to: (x: 106, y: 100), at: 0.8).characters, 1)
    }

    func testCustomSensitivity() {
        var drag = armed(sensitivity: .custom(points: 2))
        XCTAssertEqual(drag.update(to: (x: 106, y: 100), at: 0.6).characters, 3)
    }

    // MARK: Vertical — lines

    func testDownwardTravelMovesByLines() {
        var drag = armed() // 22pt/line
        XCTAssertEqual(drag.update(to: (x: 100, y: 122), at: 0.6).lines, 1)
        XCTAssertEqual(drag.update(to: (x: 100, y: 144), at: 0.7).lines, 1)
        XCTAssertEqual(drag.appliedLineOffset, 2)
    }

    func testUpwardTravelMovesLinesNegative() {
        var drag = armed()
        XCTAssertEqual(drag.update(to: (x: 100, y: 56), at: 0.6).lines, -2)
    }

    /// A line is much coarser than a character, so ordinary horizontal drift
    /// across the space bar must not shift lines.
    func testSmallVerticalDriftDoesNotChangeLines() {
        var drag = armed()
        let move = drag.update(to: (x: 140, y: 112), at: 0.6)
        XCTAssertEqual(move.characters, 8)
        XCTAssertEqual(move.lines, 0)
    }

    func testBothAxesMoveTogether() {
        var drag = armed()
        let move = drag.update(to: (x: 115, y: 122), at: 0.6)
        XCTAssertEqual(move, SpaceCursorDrag.Move(characters: 3, lines: 1))
    }

    // MARK: Release

    /// Holding the space bar a beat too long and letting go must still type a
    /// space — a press may never vanish.
    func testArmingAloneDoesNotSuppressTheSpace() {
        let drag = armed()
        XCTAssertTrue(drag.isArmed)
        XCTAssertFalse(drag.didMoveCaret)
    }

    func testDidMoveCaretGatesTheSpaceOnRelease() {
        var drag = armed()
        XCTAssertFalse(drag.didMoveCaret)
        _ = drag.update(to: (x: 120, y: 100), at: 0.6)
        XCTAssertTrue(drag.didMoveCaret)
    }

    func testAVerticalOnlyMoveAlsoSuppressesTheSpace() {
        var drag = armed()
        _ = drag.update(to: (x: 100, y: 122), at: 0.6)
        XCTAssertTrue(drag.didMoveCaret)
    }

    func testNoAnchorNoMovement() {
        var drag = SpaceCursorDrag()
        XCTAssertEqual(drag.update(to: (x: 200, y: 0), at: 1.0), .none)
    }

    func testEndDisarms() {
        var drag = armed()
        drag.end()
        XCTAssertFalse(drag.isArmed)
        XCTAssertEqual(drag.update(to: (x: 200, y: 100), at: 1.0), .none)
    }
}
