//
//  KeyboardBandHeightTests.swift
//  AuraKeyboardTests
//
//  The reflect card appeared as a clipped sliver above the keys on the device.
//  The cause was arithmetic, not rendering: the root view's height was written
//  as `bar + keyboard` whether or not a card was up, so the view stayed the
//  height of a hidden bar while the constraint chain demanded room for a card
//  several times taller.
//
//  These pin the arithmetic that decides it — and, since 2026-12-07, the LIVE
//  constants it is given (gh#261). They used to be literals in the UIKit
//  classes: `bar = 45` and `keys = 214`, labelled "the shipped geometry", while
//  the shipping code used a 21.7 pt bar and a 220.73 pt grid at 393 pt. Every
//  test here passed against numbers that no longer existed anywhere, which is
//  why the band could flip between 21.7 and 0 without a single failure. A test
//  is only as good as the literals it pins to; pin them to the source.
//

import XCTest
@testable import AuraKeyboard

final class KeyboardBandHeightTests: XCTestCase {

    // The shipped geometry, read from the source rather than copied by hand.
    private let bar = KeyboardBandHeight.suggestionBarExpanded
    private let keys = KeyboardMetrics
        .metrics(containerWidth: 393, idiom: .phone, isLandscape: false)
        .totalHeight(rowCount: 4)
    private let card: CGFloat = 70

    // MARK: gh#261 — pin the live constants

    /// The bar's expanded height. 21.7 is the measured iOS 26 system
    /// suggestion-bar height; the docs and a stale comment said 45, and the
    /// tests agreed with the 45.
    func testTheExpandedBarIsTheFounderChosenBand() {
        // 21.7 is the measured system bar; 27.5 is that plus breathing room,
        // bought with the space the compact profile frees. See the constant.
        XCTAssertEqual(KeyboardBandHeight.suggestionBarExpanded, 27.5)
        XCTAssertEqual(KeyboardBandHeight.suggestionBarHeight(collapsed: false), 27.5)
    }

    /// Collapsed is zero, and the difference is exactly what a user sees as the
    /// top edge of the keyboard sitting lower.
    func testACollapsedBarTakesTheWholeBandAway() {
        XCTAssertEqual(KeyboardBandHeight.suggestionBarCollapsed, 0)
        XCTAssertEqual(KeyboardBandHeight.suggestionBarHeight(collapsed: true), 0)
        XCTAssertEqual(KeyboardBandHeight.suggestionBarExpanded
                       - KeyboardBandHeight.suggestionBarHeight(collapsed: true), 27.5)
    }

    /// The key grid's own total at iPhone 15 portrait width.
    ///
    /// 194.3 since 2026-12-08 (gh#276): the host gives a keyboard extension
    /// **216** on the first appearance after a cold app launch — the stock
    /// keyboard's own keys-only area — and does not re-measure. A design that
    /// does not fit 216 can never look the same twice, so the compact profile
    /// puts band + grid at exactly 216.0 and absorbs any larger container above
    /// the band.
    func testTheKeyGridFitsTheContainersColdLaunchHeight() {
        XCTAssertEqual(keys, 188.5, accuracy: 0.2,
                       "topInset + 4·rowHeight + 3·rowSpacing + bottomInset at 393 pt")
    }

    /// The whole view at the same width: **216.0**, the number the host
    /// actually gives. That equality is the point of the compact profile — if
    /// it drifts, every appearance clips again.
    func testTheWholeBandIsExactlyTheColdLaunchContainer() {
        let total = KeyboardBandHeight.contentHeight(bar: bar, card: nil, keyboard: keys)
        XCTAssertEqual(total, 216.0, accuracy: 0.3,
                       "band + compact grid must equal the 216 pt the host grants")
    }

    /// The caps stay stock-sized: only 2.9% shorter than the measured 43.2.
    func testTheCapsAreAlmostStockHeight() {
        let metrics = KeyboardMetrics.metrics(containerWidth: 393, idiom: .phone,
                                              isLandscape: false)
        XCTAssertEqual(metrics.rowHeight, 41.96, accuracy: 0.05)
        XCTAssertLessThan(43.2 - metrics.rowHeight, 1.5,
                          "the founder's constraint: shorten the keys only a very little")
    }

    /// A 21.7 ↔ 0 flip must change the sum. This is the assertion the old
    /// literals could not make: with `bar = 45` baked in, the flip was invisible
    /// to every test in this file.
    func testExpandingTheBarMakesTheViewTallerByExactlyTheBar() {
        let expanded = KeyboardBandHeight.contentHeight(bar: bar, card: nil, keyboard: keys)
        let collapsed = KeyboardBandHeight.contentHeight(
            bar: KeyboardBandHeight.suggestionBarHeight(collapsed: true),
            card: nil, keyboard: keys)
        XCTAssertEqual(expanded - collapsed, 27.5, accuracy: 0.0001)
    }

    // MARK: The 2026-08 reflect-card regression

    func testWithoutACardTheBandIsTheBar() {
        XCTAssertEqual(KeyboardBandHeight.band(bar: bar, card: nil), bar)
        XCTAssertEqual(KeyboardBandHeight.contentHeight(bar: bar, card: nil, keyboard: keys),
                       bar + keys)
    }

    /// A card is up, so the height must make room for it — anything that still
    /// returns `bar + keyboard` puts the card outside the view, where it is
    /// clipped to whatever fits above the keys.
    func testACardMakesTheKeyboardTallerThanTheBarEverDid() {
        let withCard = KeyboardBandHeight.contentHeight(bar: bar, card: card, keyboard: keys)
        let without = KeyboardBandHeight.contentHeight(bar: bar, card: nil, keyboard: keys)

        XCTAssertGreaterThan(withCard, without,
                             "a card that does not make the keyboard taller is a card the "
                             + "keyboard has no room for, and it will be clipped")
        XCTAssertEqual(withCard, card + KeyboardBandHeight.cardMargins + keys,
                       "must be exactly what the constraint chain asks for: "
                       + "8 + card + 8 + keys")
    }

    /// The bar is HIDDEN while a card is up, so its height must not be added on
    /// top. Getting this wrong is the opposite error and just as visible.
    func testTheHiddenBarIsNotCountedAlongsideTheCard() {
        let h = KeyboardBandHeight.contentHeight(bar: bar, card: card, keyboard: keys)
        XCTAssertEqual(h, card + KeyboardBandHeight.cardMargins + keys)
        XCTAssertNotEqual(h, bar + card + KeyboardBandHeight.cardMargins + keys)
    }

    /// The margins here and the two constraints `presentReflectCard` installs
    /// are the same 8pt twice. If somebody changes one, this says so.
    func testTheMarginsAreTheTwoEightPointGaps() {
        XCTAssertEqual(KeyboardBandHeight.cardMargins, 8 + 8)
    }

    /// A card taller than the whole keyboard still gets its full height — the
    /// view grows instead of the card being squeezed. Whether the SYSTEM grants
    /// that height is a separate question and belongs on the device; what this
    /// pins is that Aura asks for the right number.
    func testAVeryTallCardIsNotSilentlyCapped() {
        let tall: CGFloat = 400
        XCTAssertEqual(KeyboardBandHeight.contentHeight(bar: bar, card: tall, keyboard: keys),
                       tall + KeyboardBandHeight.cardMargins + keys)
    }
}
