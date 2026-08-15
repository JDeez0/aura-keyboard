//
//  HostChromeProbeTests.swift
//  AuraKeyboardTests
//
//  The probe is a hypothesis about geometry we have not measured yet, so these
//  tests pin the two things that are NOT hypotheses: the arithmetic, and the
//  direction it fails in. Every threshold assertion here is expected to be
//  revisited once a device capture from a glass host and a bare host exists —
//  and when it is, these are what say whether the numbers moved.
//

import XCTest
@testable import AuraKeyboard

final class HostChromeProbeTests: XCTestCase {

    /// An iPhone-shaped keyboard filling its window edge to edge, which is what
    /// a host with no Liquid-Glass wrapper is expected to produce.
    private func edgeToEdge(width: Double = 393, height: Double = 291) -> HostChromeProbe.Geometry {
        HostChromeProbe.Geometry(
            viewMinXInWindow: 0, viewMinYInWindow: 0,
            viewWidth: width, viewHeight: height,
            windowWidth: width, windowHeight: height,
            screenWidth: width,
            safeAreaTop: 0, safeAreaLeft: 0, safeAreaRight: 0, safeAreaBottom: 0,
            layoutMarginTop: 0, layoutMarginLeft: 0, layoutMarginRight: 0)
    }

    // MARK: The arithmetic

    func testHorizontalInsetTakesTheLargerSide() {
        var g = edgeToEdge()
        g.viewMinXInWindow = 4
        g.viewWidth = 393 - 4 - 9      // 9pt on the right, 4 on the left
        XCTAssertEqual(HostChromeProbe.horizontalInset(g), 9, accuracy: 0.001)
    }

    func testWindowNarrowerThanScreenIsNilWithoutAScreen() {
        var g = edgeToEdge()
        g.screenWidth = nil
        XCTAssertNil(HostChromeProbe.windowNarrowerThanScreen(g))
    }

    func testWindowNarrowerThanScreenMeasuresTheDifference() {
        var g = edgeToEdge()
        g.screenWidth = 393
        g.windowWidth = 385
        XCTAssertEqual(HostChromeProbe.windowNarrowerThanScreen(g)!, 8, accuracy: 0.001)
    }

    // MARK: The reading

    func testEdgeToEdgeReadsAsABareHost() {
        XCTAssertEqual(HostChromeProbe.verdict(for: edgeToEdge()), .bareHost)
    }

    func testASideInsetReadsAsTheSystemWrapper() {
        var g = edgeToEdge()
        g.viewMinXInWindow = 6
        g.viewWidth = 393 - 12
        XCTAssertEqual(HostChromeProbe.verdict(for: g), .systemWrapper)
    }

    func testATopInsetAloneReadsAsTheSystemWrapper() {
        var g = edgeToEdge()
        g.viewMinYInWindow = 5
        XCTAssertEqual(HostChromeProbe.verdict(for: g), .systemWrapper)
    }

    func testANarrowedWindowAloneReadsAsTheSystemWrapper() {
        var g = edgeToEdge(width: 381)
        g.screenWidth = 393
        XCTAssertEqual(HostChromeProbe.verdict(for: g), .systemWrapper)
    }

    /// Sub-point differences are layout arithmetic on a 3x screen, not a
    /// reserved strip.
    func testSubPointInsetsAreNoise() {
        var g = edgeToEdge()
        g.viewMinXInWindow = 0.333
        g.viewWidth = 393 - 0.333
        XCTAssertEqual(HostChromeProbe.verdict(for: g), .bareHost)
    }

    // MARK: The direction it fails in

    func testNoWindowYetIsUnknownNotBare() {
        var g = edgeToEdge()
        g.windowWidth = 0
        g.viewWidth = 0
        XCTAssertEqual(HostChromeProbe.verdict(for: g), .unknown,
                       "a layout pass before there is a window must not claim a bare host")
    }

    func testAViewWiderThanItsWindowIsUnknown() {
        var g = edgeToEdge()
        g.viewWidth = g.windowWidth + 40
        XCTAssertEqual(HostChromeProbe.verdict(for: g), .unknown,
                       "if the conversion is not measuring what the probe assumes, say nothing")
    }

    // MARK: The log line

    /// The capture is read by eye across two hosts, so the fields have to be
    /// all there and in a fixed order.
    func testDescriptionCarriesEveryFieldTheCaptureNeeds() {
        let text = HostChromeProbe.description(of: edgeToEdge())
        for field in ["verdict=", "view=", "win=", "screenW=", "safe=", "margin=", "hInset="] {
            XCTAssertTrue(text.contains(field), "missing \(field) in: \(text)")
        }
    }

    func testDescriptionCarriesNothingButGeometry() {
        // Nothing in Geometry can hold text; this pins that the description
        // does not start interpolating something else later.
        let text = HostChromeProbe.description(of: edgeToEdge())
        XCTAssertFalse(text.contains("\n"))
        XCTAssertTrue(text.allSatisfy { $0.isASCII })
    }
}

/// The chrome decision itself. Until 2026-08-15 this lived in a UIKit file
/// excluded from the Linux package, so the single most-reverted choice in the
/// product — and the one the founder confirmed perfect on 2026-08-15 — had no
/// test anywhere. These pin it.
final class KeyboardChromePolicyTests: XCTestCase {

    override func tearDown() {
        KeyboardChromePolicy.adaptiveToHost = false
        super.tearDown()
    }

    private func env(os26: Bool, reduceTransparency: Bool = false,
                     useSystemChromeBackground: Bool = true,
                     host: HostChromeProbe.Verdict = .unknown) -> KeyboardChromePolicy.Environment {
        .init(isOS26OrLater: os26, reduceTransparency: reduceTransparency,
              useSystemChromeBackground: useSystemChromeBackground, hostSurface: host)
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

    // MARK: The host verdict changes nothing while the flag is off

    func testHostVerdictIsInertUntilEnabled() {
        XCTAssertFalse(KeyboardChromePolicy.adaptiveToHost,
                       "must ship off until a device capture proves the probe works")
        for host: HostChromeProbe.Verdict in [.systemWrapper, .bareHost, .unknown] {
            XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: true, host: host)),
                           .tintedVeil,
                           "\(host) changed the paint with the flag off")
            XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: true, reduceTransparency: true, host: host)),
                           .tintedVeil)
        }
    }

    // MARK: What turning it on would do

    func testEnabledOnlyBareHostGoesOpaque() {
        KeyboardChromePolicy.adaptiveToHost = true
        XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: true, host: .bareHost)), .opaque)
        XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: true, host: .systemWrapper)), .tintedVeil)
    }

    /// The whole safety argument in one assertion: an unsure probe must leave
    /// the Liquid-Glass rendering exactly as it is. A wrong `bareHost` in Notes
    /// paints an opaque slab inside the system's rounded container — the seam
    /// bug this project already fixed once. A wrong `systemWrapper` in Spotify
    /// is merely today's behaviour.
    func testEnabledUnknownStillRidesTheSystemSurface() {
        KeyboardChromePolicy.adaptiveToHost = true
        XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: true, host: .unknown)), .tintedVeil)
    }

    /// Adapting to the host is an iOS 26 concern only — pre-26 there is no
    /// wrapper to be present or absent, and the existing branch must not be
    /// disturbed by the flag.
    func testEnabledDoesNotChangeThePreOS26Branches() {
        KeyboardChromePolicy.adaptiveToHost = true
        XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: false, host: .bareHost)), .tintedVeil)
        XCTAssertEqual(KeyboardChromePolicy.paint(for: env(os26: false, reduceTransparency: true, host: .bareHost)),
                       .opaque)
    }
}
