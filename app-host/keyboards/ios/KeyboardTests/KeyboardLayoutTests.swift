//
//  KeyboardLayoutTests.swift
//  KeyboardTests
//
//  UIKit-free: the solver works in `LayoutRect` (plain Doubles), not CGRect,
//  precisely so these run on Linux via `scripts/swift_test.sh` as well as in
//  Xcode on a Mac.
//

import XCTest
// The module name must match the Xcode target that compiles the keyboard
// sources. See README.md → "Adding the targets in Xcode".
@testable import AuraKeyboard

final class KeyboardLayoutTests: XCTestCase {

    private let epsilon = 0.0001

    private func makeContext(globe: Bool = true, pad: Bool = false) -> KeyboardLayoutProvider.Context {
        KeyboardLayoutProvider.Context(needsInputModeSwitchKey: globe,
                                       returnKeyTitle: "return",
                                       returnKeyIsAccent: false,
                                       showsDismissKey: pad)
    }

    // MARK: Layout structure

    func testLettersLayoutHasFourRows() {
        let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(), context: makeContext())
        XCTAssertEqual(layout.page, .letters)
        XCTAssertEqual(layout.rows.count, 4)
        XCTAssertEqual(layout.rows[0].keys.count, 10)          // qwertyuiop
        XCTAssertEqual(layout.rows[1].keys.count, 9)           // asdfghjkl
        XCTAssertEqual(layout.rows[2].keys.count, 9)           // shift + zxcvbnm + delete
    }

    func testHomeRowIsInset() {
        let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(), context: makeContext())
        XCTAssertEqual(layout.rows[1].leadingPadWeight, 0.5, accuracy: epsilon)
        XCTAssertEqual(layout.rows[1].trailingPadWeight, 0.5, accuracy: epsilon)
    }

    func testLowercaseAndUppercaseLabels() {
        let lower = KeyboardLayoutProvider.layout(
            for: KeyboardMode(page: .letters, shift: .lowercased), context: makeContext())
        let upper = KeyboardLayoutProvider.layout(
            for: KeyboardMode(page: .letters, shift: .uppercased), context: makeContext())

        XCTAssertEqual(lower.rows[0].keys[0].label, .text("q"))
        XCTAssertEqual(upper.rows[0].keys[0].label, .text("Q"))
        XCTAssertEqual(upper.rows[0].keys[0].action, .insert("Q"))
    }

    func testShiftAndCapsLockUseDifferentSymbols() {
        func shiftKey(_ state: ShiftState) -> KeySpec {
            KeyboardLayoutProvider.layout(for: KeyboardMode(page: .letters, shift: state),
                                          context: makeContext()).rows[2].keys[0]
        }
        XCTAssertEqual(shiftKey(.lowercased).label, .symbol(.shift))
        XCTAssertEqual(shiftKey(.uppercased).label, .symbol(.shiftFilled))
        XCTAssertEqual(shiftKey(.capsLocked).label, .symbol(.capsLock))
    }

    func testShiftToggleReusesTheSameViewStructure() {
        // This is what makes a case switch allocation-free in KeyboardView.
        let lower = KeyboardLayoutProvider.layout(
            for: KeyboardMode(page: .letters, shift: .lowercased), context: makeContext())
        let upper = KeyboardLayoutProvider.layout(
            for: KeyboardMode(page: .letters, shift: .uppercased), context: makeContext())
        XCTAssertEqual(lower.structureSignature, upper.structureSignature)
    }

    func testPageSwitchChangesStructureSignature() {
        let letters = KeyboardLayoutProvider.layout(for: KeyboardMode(page: .letters),
                                                    context: makeContext())
        let numbers = KeyboardLayoutProvider.layout(for: KeyboardMode(page: .numbers),
                                                    context: makeContext())
        XCTAssertNotEqual(letters.structureSignature, numbers.structureSignature)
    }

    // MARK: The globe key (App Store requirement)

    func testGlobeKeyPresentWhenNeeded() {
        let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(), context: makeContext(globe: true))
        let actions = layout.rows[3].keys.map { $0.action }
        XCTAssertTrue(actions.contains(.nextInputMode))
    }

    func testGlobeKeyOmittedWhenNotNeeded() {
        let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(), context: makeContext(globe: false))
        let actions = layout.rows[3].keys.map { $0.action }
        XCTAssertFalse(actions.contains(.nextInputMode))
    }

    func testSpaceAbsorbsTheGlobeKeysWidth() {
        let withGlobe = KeyboardLayoutProvider.spaceWeight(context: makeContext(globe: true))
        let withoutGlobe = KeyboardLayoutProvider.spaceWeight(context: makeContext(globe: false))
        XCTAssertEqual(withoutGlobe - withGlobe, 1.0, accuracy: epsilon)
    }

    func testEveryPageHasAGlobeAndABackspace() {
        for page in KeyboardPage.allCases {
            let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(page: page),
                                                       context: makeContext(globe: true))
            let allActions = layout.rows.flatMap { $0.keys.map { $0.action } }
            XCTAssertTrue(allActions.contains(.nextInputMode), "\(page) is missing the globe key")
            XCTAssertTrue(allActions.contains(.backspace), "\(page) is missing backspace")
            XCTAssertTrue(allActions.contains(.space), "\(page) is missing space")
            XCTAssertTrue(allActions.contains(.newline), "\(page) is missing return")
        }
    }

    // MARK: Accessibility

    func testEveryKeyHasANonEmptyAccessibilityLabel() {
        for page in KeyboardPage.allCases {
            let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(page: page),
                                                       context: makeContext())
            for row in layout.rows {
                for key in row.keys {
                    XCTAssertFalse(key.accessibilityLabel.isEmpty,
                                   "\(key.id) has no VoiceOver label")
                }
            }
        }
    }

    func testPunctuationGetsSpokenNames() {
        XCTAssertEqual(KeyboardLayoutProvider.accessibilityName(for: "?"), "Question mark")
        XCTAssertEqual(KeyboardLayoutProvider.accessibilityName(for: "€"), "Euro sign")
        XCTAssertEqual(KeyboardLayoutProvider.accessibilityName(for: "a"), "a")
    }

    // MARK: Key IDs

    func testKeyIDsAreUniqueWithinAPage() {
        for page in KeyboardPage.allCases {
            let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(page: page),
                                                       context: makeContext())
            let ids = layout.rows.flatMap { $0.keys.map { $0.id } }
            XCTAssertEqual(ids.count, Set(ids).count, "duplicate key ids on \(page)")
        }
    }

    // MARK: Solver arithmetic

    func testSolverProducesOneRectPerKey() {
        let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(), context: makeContext())
        let metrics = KeyboardMetrics.metrics(containerWidth: 390, idiom: .phone, isLandscape: false)
        let frames = KeyboardLayoutSolver.solve(
            layout: layout,
            in: LayoutRect(x: 0, y: 0, width: 390, height: 260),
            metrics: metrics)

        XCTAssertEqual(frames.count, layout.rows.count)
        for (index, row) in layout.rows.enumerated() {
            XCTAssertEqual(frames[index].count, row.keys.count)
        }
    }

    func testSolverFillsTheAvailableWidthExactly() {
        let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(), context: makeContext())
        let width = 390.0
        let metrics = KeyboardMetrics.metrics(containerWidth: width, idiom: .phone, isLandscape: false)
        let frames = KeyboardLayoutSolver.solve(
            layout: layout,
            in: LayoutRect(x: 0, y: 0, width: width, height: 260),
            metrics: metrics)

        // Row 0 has no pads, so its first key starts at the inset and its last
        // key ends at width - inset.
        XCTAssertEqual(frames[0].first!.x, metrics.horizontalInset, accuracy: 0.001)
        XCTAssertEqual(frames[0].last!.maxX, width - metrics.horizontalInset, accuracy: 0.001)
    }

    func testSolverRespectsPaddingWeights() {
        let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(), context: makeContext())
        let width = 390.0
        let metrics = KeyboardMetrics.metrics(containerWidth: width, idiom: .phone, isLandscape: false)
        let frames = KeyboardLayoutSolver.solve(
            layout: layout,
            in: LayoutRect(x: 0, y: 0, width: width, height: 260),
            metrics: metrics)

        // The home row (index 1) is inset relative to the top row.
        XCTAssertGreaterThan(frames[1].first!.x, frames[0].first!.x)
        XCTAssertLessThan(frames[1].last!.maxX, frames[0].last!.maxX)
    }

    func testSolverKeepsKeysNonOverlappingAndOrdered() {
        let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(), context: makeContext())
        let metrics = KeyboardMetrics.metrics(containerWidth: 320, idiom: .phone, isLandscape: false)
        let frames = KeyboardLayoutSolver.solve(
            layout: layout,
            in: LayoutRect(x: 0, y: 0, width: 320, height: 240),
            metrics: metrics)

        for row in frames {
            for index in 1..<row.count {
                XCTAssertGreaterThanOrEqual(row[index].x, row[index - 1].maxX - 0.001,
                                            "keys overlap")
            }
        }
    }

    func testWideKeysAreWiderThanStandardKeys() {
        let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(), context: makeContext())
        let metrics = KeyboardMetrics.metrics(containerWidth: 390, idiom: .phone, isLandscape: false)
        let frames = KeyboardLayoutSolver.solve(
            layout: layout,
            in: LayoutRect(x: 0, y: 0, width: 390, height: 260),
            metrics: metrics)

        let letterWidth = frames[0][0].width
        let shiftWidth = frames[2][0].width          // weight 1.5
        XCTAssertGreaterThan(shiftWidth, letterWidth)

        let spaceIndex = layout.rows[3].keys.firstIndex { $0.action == .space }!
        XCTAssertGreaterThan(frames[3][spaceIndex].width, letterWidth * 3)
    }

    func testZeroWidthDoesNotProduceNaNOrNegativeFrames() {
        let layout = KeyboardLayoutProvider.layout(for: KeyboardMode(), context: makeContext())
        let metrics = KeyboardMetrics.metrics(containerWidth: 0, idiom: .phone, isLandscape: false)
        let frames = KeyboardLayoutSolver.solve(
            layout: layout,
            in: LayoutRect(x: 0, y: 0, width: 0, height: 0),
            metrics: metrics)
        for row in frames {
            for rect in row {
                XCTAssertFalse(rect.width.isNaN)
                XCTAssertGreaterThanOrEqual(rect.width, 0)
            }
        }
    }

    // MARK: Metrics

    func testMetricsScaleWithContainerWidth() {
        let narrow = KeyboardMetrics.metrics(containerWidth: 320, idiom: .phone, isLandscape: false)
        let wide = KeyboardMetrics.metrics(containerWidth: 430, idiom: .phone, isLandscape: false)
        XCTAssertLessThan(narrow.keySpacing, wide.keySpacing)
        XCTAssertLessThanOrEqual(narrow.rowHeight, wide.rowHeight)
    }

    func testLandscapePhoneIsShorterThanPortrait() {
        let portrait = KeyboardMetrics.metrics(containerWidth: 390, idiom: .phone, isLandscape: false)
        let landscape = KeyboardMetrics.metrics(containerWidth: 844, idiom: .phone, isLandscape: true)
        XCTAssertLessThan(landscape.totalHeight(rowCount: 4), portrait.totalHeight(rowCount: 4))
    }

    func testPadIsTallerThanPhone() {
        let phone = KeyboardMetrics.metrics(containerWidth: 390, idiom: .phone, isLandscape: false)
        let pad = KeyboardMetrics.metrics(containerWidth: 820, idiom: .pad, isLandscape: false)
        XCTAssertGreaterThan(pad.rowHeight, phone.rowHeight)
    }

    func testExtremeWidthsAreClamped() {
        let tiny = KeyboardMetrics.metrics(containerWidth: 100, idiom: .phone, isLandscape: false)
        let huge = KeyboardMetrics.metrics(containerWidth: 4000, idiom: .phone, isLandscape: false)
        XCTAssertGreaterThan(tiny.rowHeight, 20)
        XCTAssertLessThan(huge.rowHeight, 120)
    }

    func testTotalHeightIsSumOfRowsAndGaps() {
        let metrics = KeyboardMetrics(horizontalInset: 3, topInset: 5, bottomInset: 5,
                                      rowSpacing: 10, keySpacing: 6, rowHeight: 40)
        // 5 + 4*40 + 3*10 + 5
        XCTAssertEqual(metrics.totalHeight(rowCount: 4), 200, accuracy: 0.001)
    }
}
