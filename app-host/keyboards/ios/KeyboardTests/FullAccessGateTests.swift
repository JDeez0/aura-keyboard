//
//  FullAccessGateTests.swift
//  KeyboardTests
//
//  Runs on Linux via `scripts/swift_test.sh` as well as in Xcode on a Mac.
//
//  These pin the two-mode contract from planning/00-v1-scope.md §A.0. If one of
//  them starts failing, the App Store submission requirement has been broken.
//

import XCTest
// The module name must match the Xcode target that compiles the keyboard
// sources. See README.md → "Adding the targets in Xcode".
@testable import AuraKeyboard

final class FullAccessGateTests: XCTestCase {

    private let off = KeyboardCapabilities(hasFullAccess: false)
    private let on = KeyboardCapabilities(hasFullAccess: true)

    // MARK: The App Store requirement

    func testTypingIsFullyFunctionalInBothModes() {
        XCTAssertTrue(off.typingIsFullyFunctional)
        XCTAssertTrue(on.typingIsFullyFunctional)
    }

    func testDocumentContextIsReadableInBothModes() {
        // Reading the proxy is NOT an open-access capability. This is a fact
        // about iOS, and the reason `performsContentAnalysis` is documented as
        // a policy gate rather than a technical one.
        XCTAssertTrue(off.canReadDocumentContext)
        XCTAssertTrue(on.canReadDocumentContext)
    }

    func testSupplementaryLexiconAvailableInBothModes() {
        XCTAssertTrue(off.canRequestSupplementaryLexicon)
        XCTAssertTrue(on.canRequestSupplementaryLexicon)
    }

    // MARK: OS-gated capabilities

    func testSharedContainerRequiresFullAccess() {
        XCTAssertFalse(off.canWriteSharedContainer)
        XCTAssertTrue(on.canWriteSharedContainer)
    }

    func testHapticsRequireFullAccess() {
        XCTAssertFalse(off.canUseHaptics)
        XCTAssertTrue(on.canUseHaptics)
    }

    func testInputClicksRequireFullAccess() {
        // playInputClick() blocks for seconds without Full Access; this gate is
        // what stops the keyboard freezing.
        XCTAssertFalse(off.canPlayInputClicks)
        XCTAssertTrue(on.canPlayInputClicks)
    }

    func testPasteboardRequiresFullAccess() {
        XCTAssertFalse(off.canAccessPasteboard)
        XCTAssertTrue(on.canAccessPasteboard)
    }

    // MARK: Permanent policy

    func testNetworkIsNeverAllowed() {
        // pre-flight/03-privacy-posture.md §2. Full Access would permit network
        // access; Aura declines it in both modes, permanently.
        XCTAssertFalse(off.canUseNetwork)
        XCTAssertFalse(on.canUseNetwork,
                       "the keyboard must never make a network request, even with Full Access")
    }

    // MARK: Product policy

    func testContentAnalysisRequiresFullAccess() {
        XCTAssertFalse(off.performsContentAnalysis)
        XCTAssertTrue(on.performsContentAnalysis)
    }

    func testUpsellShownOnlyWhenFullAccessIsOff() {
        XCTAssertTrue(off.showsFullAccessUpsell)
        XCTAssertFalse(on.showsFullAccessUpsell)
    }
}
