//
//  SpaceCursorDragTests.swift
//  AuraKeyboardTests
//
//  Pins the space-drag caret math: single-step deltas, direction, the vertical
//  suppressor, and the "did the caret move" flag that decides whether a space
//  is still typed on release.
//

import XCTest
@testable import AuraKeyboard

final class SpaceCursorDragTests: XCTestCase {

    func testRightDragMovesCaretTowardEndInSingleSteps() {
        var drag = SpaceCursorDrag(sensitivity: .medium) // 5pt/step
        drag.begin(at: (x: 100, y: 0))
        // Move right by 5pt -> exactly one step toward the end.
        XCTAssertEqual(drag.update(to: (x: 105, y: 0)), 1)
        // Another 5pt -> one more step. Emits the incremental delta, not the total.
        XCTAssertEqual(drag.update(to: (x: 110, y: 0)), 1)
        XCTAssertEqual(drag.appliedOffset, 2)
    }

    func testLeftDragMovesCaretTowardStart() {
        var drag = SpaceCursorDrag(sensitivity: .medium)
        drag.begin(at: (x: 100, y: 0))
        XCTAssertEqual(drag.update(to: (x: 90, y: 0)), -2) // 10pt left = two steps back
        XCTAssertEqual(drag.appliedOffset, -2)
    }

    func testNoDeltaUntilAFullStepIsCrossed() {
        var drag = SpaceCursorDrag(sensitivity: .medium)
        drag.begin(at: (x: 100, y: 0))
        XCTAssertEqual(drag.update(to: (x: 103, y: 0)), 0) // < 5pt, no step yet
        XCTAssertEqual(drag.update(to: (x: 104, y: 0)), 0)
        XCTAssertEqual(drag.update(to: (x: 106, y: 0)), 1) // crosses one step
    }

    func testVerticalStrayPausesMovement() {
        var drag = SpaceCursorDrag(sensitivity: .medium, verticalThreshold: 50)
        drag.begin(at: (x: 100, y: 0))
        // Far enough right for many steps, but the finger is 60pt off vertically.
        XCTAssertEqual(drag.update(to: (x: 200, y: 60)), 0)
        // Back within the vertical gate -> movement resumes to the target.
        XCTAssertEqual(drag.update(to: (x: 120, y: 10)), 4) // 20pt/5 = 4 steps
    }

    func testDidMoveCaretGatesTheSpaceOnRelease() {
        var drag = SpaceCursorDrag(sensitivity: .medium)
        drag.begin(at: (x: 100, y: 0))
        XCTAssertFalse(drag.didMoveCaret) // a plain long-press with no drag: still a space
        _ = drag.update(to: (x: 120, y: 0))
        XCTAssertTrue(drag.didMoveCaret)  // moved -> suppress the space
    }

    func testCustomSensitivity() {
        var drag = SpaceCursorDrag(sensitivity: .custom(points: 2)) // high sensitivity
        drag.begin(at: (x: 100, y: 0))
        XCTAssertEqual(drag.update(to: (x: 106, y: 0)), 3) // 6pt / 2 = 3 steps
    }

    func testNoAnchorNoMovement() {
        var drag = SpaceCursorDrag()
        XCTAssertEqual(drag.update(to: (x: 200, y: 0)), 0) // begin() never called
    }
}
