//
//  StarterRuleSeedingTests.swift
//  AuraHostTests
//
//  2026-08-15. The keyboard's flagging pipeline was measured healthy end to end
//  — the model separates escalating from neutral text at its calibrated 0.78
//  operating point, and the suppression gates pass ordinary typed English — and
//  it still never fired, because the HOST switched it off.
//
//  `KeyboardConfig.derive(from:)` reads the ENABLED rule list, and an empty one
//  deliberately returns `isContentAnalysisEnabled: false`,
//  `minimumMessageLength: Int.max / 2` and `lowestThreshold: 1.0`. Any one of
//  those is sufficient to guarantee silence. A fresh document has no rules,
//  nothing seeded one, and onboarding's create-a-rule step has a Skip button —
//  so the default state of the product was "flagging never fires", with nothing
//  telling the user.
//
//  `AppModel.seedStarterRuleIfNeeded()` fixes that, but `AppModel` imports
//  SwiftUI and cannot build on Linux (docs/swift-on-linux.md). What CAN be
//  tested here is the part that actually decides the outcome: what config a
//  document with the starter rule produces versus one without. That is the
//  assertion that would have caught the bug.
//

import XCTest
@testable import AuraHost
import AuraSignalKit

final class StarterRuleSeedingTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: The bug

    /// The state the app shipped in. All three kill switches, named.
    func testAnEmptyRuleListSwitchesFlaggingOff() {
        let config = KeyboardConfig.derive(from: [])
        XCTAssertFalse(config.isContentAnalysisEnabled)
        XCTAssertGreaterThan(config.minimumMessageLength, 1_000_000_000)
        XCTAssertEqual(config.lowestThreshold, 1.0)
    }

    /// A rule that exists but is switched off is the same as none — deliberately.
    func testADisabledRuleIsTheSameAsNoRule() {
        var rule = Rule.starter(now: now)
        rule.isEnabled = false
        XCTAssertFalse(KeyboardConfig.derive(from: [rule]).isContentAnalysisEnabled)
    }

    // MARK: The fix

    /// The whole point: one seeded starter rule produces a LIVE config.
    func testTheStarterRuleProducesALiveConfig() {
        let config = KeyboardConfig.derive(from: [Rule.starter(now: now)])
        XCTAssertTrue(config.isContentAnalysisEnabled)
        XCTAssertEqual(config.minimumMessageLength, 60,
                       "a couple of sentences, per Trigger's own default")
        XCTAssertEqual(config.lowestThreshold, 0.78, accuracy: 0.0001,
                       "balanced sensitivity is the model's own calibrated operating point")
    }

    /// The threshold is not a number chosen here. `.balanced` is defined as the
    /// classifier's calibrated operating point, and the keyboard's NudgePolicy
    /// floor is below it, so the host's value is the one that applies.
    func testTheSeededThresholdIsTheModelsOwnOperatingPoint() {
        XCTAssertEqual(Sensitivity.balanced.threshold, 0.78, accuracy: 0.0001)
        XCTAssertGreaterThanOrEqual(Sensitivity.balanced.threshold, 0.60,
                                    "below the NudgePolicy floor the host value would be clamped away")
    }

    /// Nudge-only by construction. The starter rule carries no apps, so it
    /// cannot lock anything — which also means it needs no Screen Time
    /// entitlement to be useful on day one.
    func testTheStarterRuleCannotShield() {
        let rule = Rule.starter(now: now)
        XCTAssertTrue(rule.isEnabled)
        XCTAssertFalse(rule.canShield)
        XCTAssertTrue(rule.shield.apps.isEmpty)
    }

    // MARK: Seeding exactly once

    /// The marker is what makes seeding safe. "Are there no rules?" cannot tell
    /// a fresh install from a list the user deliberately emptied, and silently
    /// recreating a deleted rule would be worse than shipping none — so the
    /// fact of having seeded is recorded, not inferred.
    func testTheSeedMarkerDefaultsToNilAndRoundTrips() throws {
        XCTAssertNil(OnboardingState().starterRuleSeededAt)

        var state = OnboardingState()
        state.starterRuleSeededAt = now
        let decoded = try JSONDecoder().decode(
            OnboardingState.self, from: try JSONEncoder().encode(state))
        XCTAssertEqual(decoded.starterRuleSeededAt, now)
    }

    /// A document written before the field existed must still decode, and must
    /// read as "never seeded" so it seeds on next launch — which is exactly
    /// what an existing install carrying an empty rule list needs.
    func testADocumentWrittenBeforeTheFieldStillDecodes() throws {
        let legacy = Data(#"{"furthestStep":"welcome"}"#.utf8)
        let decoded = try JSONDecoder().decode(OnboardingState.self, from: legacy)
        XCTAssertNil(decoded.starterRuleSeededAt)
    }
}
