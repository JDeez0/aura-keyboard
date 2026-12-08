//
//  KeyboardMetricsFittingTests.swift
//  KeyboardAuraTests
//
//  gh#276: the host gives the first appearance after a cold app launch a
//  216 pt container and later appearances 242 pt. The suggestion band is
//  21.7 pt and the caps total 220.7 pt, so a short container cannot hold both
//  at their designed sizes. `KeyboardMetrics.fittedToHeight` is what gives:
//  padding first, then row spacing, and **never** the caps.
//
//  These pin the arithmetic that decision rests on, because the part that
//  cannot be tested here — whether the host honours the resulting height — has
//  already been wrong six times.
//

import XCTest
@testable import AuraKeyboard

final class KeyboardMetricsFittingTests: XCTestCase {

    private let rowCount = 4

    private var shipped: KeyboardMetrics {
        KeyboardMetrics.metrics(containerWidth: 393, idiom: .phone, isLandscape: false)
    }

    /// The natural grid at 393 pt, for the numbers the device measured against.
    func testTheNaturalGridIsTheMeasuredHeight() {
        XCTAssertEqual(shipped.totalHeight(rowCount: rowCount), 220.73, accuracy: 0.01)
    }

    /// The case that matters: a 216 pt container, a 21.7 pt band, 194.3 pt of
    /// grid budget. It fits — caps included — and the caps are untouched.
    func testAShortContainerFitsWithoutShrinkingCaps() {
        let budget = 216.0 - KeyboardBandHeight.suggestionBarExpanded   // 194.3
        let (fitted, shortfall) = shipped.fittedToHeight(budget, rowCount: rowCount)

        XCTAssertEqual(shortfall, 0, accuracy: 0.001)
        XCTAssertEqual(fitted.totalHeight(rowCount: rowCount), budget, accuracy: 0.001,
                       "the grid must fill exactly the budget, so bar + grid == container")
        XCTAssertEqual(fitted.rowHeight, shipped.rowHeight, accuracy: 0.0001,
                       "a cap must never shrink: the forwarding map is stock-shaped (#219)")
        XCTAssertGreaterThanOrEqual(fitted.rowSpacing, 3.0, "row spacing has a floor")
        XCTAssertLessThan(fitted.rowSpacing, shipped.rowSpacing)
        XCTAssertLessThanOrEqual(fitted.topInset, shipped.topInset)
        XCTAssertLessThanOrEqual(fitted.bottomInset, shipped.bottomInset)
    }

    /// Padding is given up before spacing: the rows move closer only after the
    /// top and bottom insets are gone.
    func testPaddingGoesFirstThenRowSpacing() {
        let budget = shipped.totalHeight(rowCount: rowCount) - 5   // 5 pt to find
        let (fitted, _) = shipped.fittedToHeight(budget, rowCount: rowCount)

        XCTAssertEqual(fitted.rowSpacing, shipped.rowSpacing, accuracy: 0.0001,
                       "5 pt is available from padding alone, so spacing must not move")
        XCTAssertEqual(fitted.bottomInset, 0, accuracy: 0.0001)
    }

    /// A taller container is filled exactly, so the caller never has an
    /// unexplained gap to distribute.
    func testATallerContainerIsFilledExactly() {
        let (fitted, shortfall) = shipped.fittedToHeight(242.4 - 21.7, rowCount: rowCount)
        XCTAssertEqual(shortfall, 0, accuracy: 0.001)
        XCTAssertEqual(fitted.totalHeight(rowCount: rowCount), 220.7, accuracy: 0.001)
        XCTAssertEqual(fitted.rowHeight, shipped.rowHeight, accuracy: 0.0001)
    }

    /// If the container is shorter than the caps alone, the fit reports the
    /// shortfall rather than silently shrinking them.
    func testAContainerShorterThanTheCapsReportsAShortfall() {
        let capsOnly = Double(rowCount) * shipped.rowHeight
        let (fitted, shortfall) = shipped.fittedToHeight(capsOnly - 20, rowCount: rowCount)

        XCTAssertGreaterThan(shortfall, 0)
        XCTAssertEqual(fitted.rowHeight, shipped.rowHeight, accuracy: 0.0001)
        XCTAssertEqual(fitted.rowSpacing, 3.0, accuracy: 0.0001)
        XCTAssertEqual(fitted.topInset, 0, accuracy: 0.0001)
        XCTAssertEqual(fitted.bottomInset, 0, accuracy: 0.0001)
    }

    /// A one-row layout has no spacing to give up.
    func testOneRowHasNoSpacingToYield() {
        let (fitted, shortfall) = shipped.fittedToHeight(30, rowCount: 1)
        XCTAssertEqual(fitted.rowHeight, shipped.rowHeight, accuracy: 0.0001)
        XCTAssertGreaterThanOrEqual(shortfall, 0)
    }
}
