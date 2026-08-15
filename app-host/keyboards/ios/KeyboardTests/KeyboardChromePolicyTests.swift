//
//  KeyboardChromePolicyTests.swift
//  AuraKeyboardTests
//
//  Until 2026-08-15 the chrome decision lived in a UIKit file excluded from the
//  Linux package, so the single most-reverted choice in the product — and the
//  one the founder confirmed perfect on 2026-08-15 — had no test anywhere.
//  These pin it.
//

import XCTest
@testable import AuraKeyboard

/// The chrome decision itself. Until 2026-08-15 this lived in a UIKit file
/// excluded from the Linux package, so the single most-reverted choice in the
/// product — and the one the founder confirmed perfect on 2026-08-15 — had no
/// test anywhere. These pin it.
final class KeyboardChromePolicyTests: XCTestCase {


    private func env(os26: Bool, reduceTransparency: Bool = false,
                     useSystemChromeBackground: Bool = true) -> KeyboardChromePolicy.Environment {
        .init(isOS26OrLater: os26, reduceTransparency: reduceTransparency,
              useSystemChromeBackground: useSystemChromeBackground)
    }

    // MARK: The shipped behaviour — every one of these is the confirmed-good result

    /// The founder's device: iOS 26, Reduce Transparency ON. The veil, not the
    /// opaque colour — the system draws its own opaque surface under RT and we
    /// ride it. Getting this backwards is what the 2026-08-12 pass fixed.
    func testOS26RidesTheSystemSurfaceEvenUnderReduceTransparency() {
        XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: true, reduceTransparency: true)),
                       .tintedVeil)
    }

    func testOS26WithTransparencyAllowedIsAlsoTheVeil() {
        XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: true)), .tintedVeil)
    }

    /// The pre-26 fallback: nothing is drawn behind us, so Reduce Transparency
    /// has to be honoured by painting the calibrated colour ourselves.
    func testPreOS26UnderReduceTransparencyIsOpaque() {
        XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: false, reduceTransparency: true)),
                       .opaque)
    }

    func testPreOS26WithTransparencyAllowedIsTheVeil() {
        XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: false)), .tintedVeil)
    }

    func testThePreOS26KillSwitchForcesOpaque() {
        XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: false, useSystemChromeBackground: false)),
                       .opaque)
    }

    // MARK: The host does not enter into it — measured 2026-08-15

    /// Strategy C wanted this to depend on whether the host draws the
    /// Liquid-Glass wrapper. Captured in Notes and in Spotify: identical
    /// geometry, identical view chain, and Spotify's own pixels measured
    /// (47,47,47) against the system strip's (49,49,49). There is no signal to
    /// read and nothing to read it for. See KeyboardChromePolicy's file header.
    func testTheHostIsNotAnInput() {
        let fields = Mirror(reflecting: KeyboardChromePolicy.Environment(
            isOS26OrLater: true, reduceTransparency: false)).children.compactMap(\.label)
        XCTAssertEqual(Set(fields),
                       ["isOS26OrLater", "reduceTransparency", "useSystemChromeBackground"],
                       "a host-dependent input came back; re-read the 2026-08-15 measurements first")
    }
}
