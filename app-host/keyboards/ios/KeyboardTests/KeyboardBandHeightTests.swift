//
//  KeyboardBandHeightTests.swift
//  AuraKeyboardTests
//
//  The reflect card appeared as a clipped sliver above the keys on the device.
//  The cause was arithmetic, not rendering: the root view's height was written
//  as `bar + keyboard` whether or not a card was up, so the view stayed the
//  height of a hidden 45pt bar while the constraint chain demanded room for a
//  card several times taller. These pin the arithmetic that decides it.
//

import XCTest
@testable import AuraKeyboard

final class KeyboardBandHeightTests: XCTestCase {

    // Representative of the shipped geometry: bar 45, keys ~214, and a reflect
    // card carrying a couple of lines of the user's own prompt.
    private let bar: CGFloat = 45
    private let keys: CGFloat = 214
    private let card: CGFloat = 180

    func testWithoutACardTheBandIsTheBar() {
        XCTAssertEqual(KeyboardBandHeight.band(bar: bar, card: nil), bar)
        XCTAssertEqual(KeyboardBandHeight.contentHeight(bar: bar, card: nil, keyboard: keys),
                       bar + keys)
    }

    /// THE REGRESSION. A card is up, so the height must make room for it —
    /// anything that still returns `bar + keyboard` puts the card outside the
    /// view, where it is clipped to whatever fits above the keys.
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
    /// top. Getting this wrong is the opposite error and just as visible — the
    /// keyboard would stand 45pt taller than its own contents.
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
