//
//  RuleEvaluationTests.swift
//  AuraHostTests
//
//  Rule evaluation is a pure function, so every gate and every precedence rule is
//  reachable here without a device.
//

import XCTest
@testable import AuraHost
import AuraSignalKit

final class RuleEvaluationTests: XCTestCase {

    private let evaluator = RuleEvaluator()

    // MARK: Firing

    func testFiresWhenSustainedElevationCrossesThreshold() {
        let rule = Fixture.rule(trigger: Fixture.trigger(sensitivity: .balanced, minimumLength: 60))
        let signals = Fixture.burst(count: 2, score: 0.9, length: 200)

        let decisions = evaluator.evaluate(rules: [rule], newSignals: signals, context: Fixture.context())

        guard let firing = decisions.first?.firing else {
            return XCTFail("expected a firing, got \(decisions)")
        }
        XCTAssertEqual(firing.rule.id, rule.id)
        // Was `peakScore == 0.9` and `messageLengthAtPeak == 200`. Neither number exists
        // any more: the signal carries the band 0.9 falls in and the bucket 200 falls in
        // (privacy audit B1, B2). The assertion is the same claim at the resolution the
        // product now stores.
        XCTAssertEqual(firing.digest.peakLevel, .high)
        XCTAssertEqual(firing.digest.sampleCount, 2)
        XCTAssertEqual(firing.digest.lengthBucketAtPeak, .long)
    }

    func testDigestHourComesFromThePeakSampleNotFromNow() {
        let peakAt = Fixture.now.addingTimeInterval(-3)
        let rule = Fixture.rule(trigger: Fixture.trigger(sustain: .immediate))
        let signals = [Fixture.signal(at: peakAt, score: 0.95)]

        let firing = evaluator
            .evaluate(rules: [rule], newSignals: signals, context: Fixture.context())
            .first?.firing

        XCTAssertEqual(firing?.digest.hourOfDay, Fixture.calendar.component(.hour, from: peakAt))
    }

    // MARK: Evidence gates

    func testBelowThresholdDoesNotFire() {
        let rule = Fixture.rule(trigger: Fixture.trigger(sensitivity: .balanced))   // 0.78
        let signals = Fixture.burst(count: 3, score: 0.69)

        XCTAssertEqual(reason(of: evaluator.evaluate(rules: [rule], newSignals: signals, context: Fixture.context())),
                       .belowThreshold)
    }

    func testShortMessagesAreReportedAsTooShortNotAsBelowThreshold() {
        let rule = Fixture.rule(trigger: Fixture.trigger(minimumLength: 200))
        let signals = Fixture.burst(count: 3, score: 0.99, length: 20)

        XCTAssertEqual(reason(of: evaluator.evaluate(rules: [rule], newSignals: signals, context: Fixture.context())),
                       .messageTooShort)
    }

    func testSingleSpikeIsNotSustained() {
        let rule = Fixture.rule(trigger: Fixture.trigger(sustain: SustainCondition(requiredSamples: 3, window: 30)))
        let signals = Fixture.burst(count: 2, score: 0.95)

        XCTAssertEqual(reason(of: evaluator.evaluate(rules: [rule], newSignals: signals, context: Fixture.context())),
                       .notSustained)
    }

    func testSamplesOutsideTheSustainWindowDoNotCount() {
        let rule = Fixture.rule(trigger: Fixture.trigger(sustain: SustainCondition(requiredSamples: 2, window: 10)))
        // Two elevated samples, but 60s apart — outside a 10s window.
        let old = Fixture.signal(at: Fixture.now.addingTimeInterval(-60), score: 0.95)
        let new = Fixture.signal(at: Fixture.now, score: 0.95)

        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: [new],
            context: Fixture.context(recent: [old])
        )
        XCTAssertEqual(reason(of: decisions), .notSustained)
    }

    /// Guards the re-read problem: the keyboard rewrites its whole rolling buffer on
    /// every emit, so the host sees the same burst repeatedly. Without this rule a single
    /// angry message would fire a rule on every pass.
    func testDoesNotRefireOnAlreadySeenSignals() {
        let rule = Fixture.rule(trigger: Fixture.trigger(sustain: .default))
        let burst = Fixture.burst(count: 2, score: 0.95)

        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: [Fixture.signal(at: Fixture.now.addingTimeInterval(1), score: 0.1, length: 200)],
            context: Fixture.context(recent: burst)
        )
        XCTAssertEqual(reason(of: decisions), .noFreshEvidence)
    }

    func testNoNewSignalsProducesNoDecisions() {
        let rule = Fixture.rule()
        XCTAssertTrue(evaluator.evaluate(rules: [rule], newSignals: [], context: Fixture.context()).isEmpty)
    }

    // MARK: Suppression precedence

    func testDisabledRuleIsReportedAsDisabledEvenWhenEverythingElseWouldSuppress() {
        let rule = Fixture.rule(enabled: false)
        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: Fixture.burst(count: 2, score: 0.99),
            context: Fixture.context(pauseUntil: Fixture.now.addingTimeInterval(3600))
        )
        XCTAssertEqual(reason(of: decisions), .ruleDisabled)
    }

    func testGlobalPauseBeatsSnooze() {
        let rule = Fixture.rule()
        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: Fixture.burst(count: 2, score: 0.99),
            context: Fixture.context(
                snoozed: [rule.id: Fixture.now.addingTimeInterval(600)],
                pauseUntil: Fixture.now.addingTimeInterval(600)
            )
        )
        XCTAssertEqual(reason(of: decisions), .globallyPaused)
    }

    func testExpiredPauseDoesNotSuppress() {
        let rule = Fixture.rule()
        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: Fixture.burst(count: 2, score: 0.99),
            context: Fixture.context(pauseUntil: Fixture.now.addingTimeInterval(-1))
        )
        XCTAssertNotNil(decisions.first?.firing)
    }

    func testActiveLockoutSuppressesItsOwnRule() {
        let rule = Fixture.rule()
        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: Fixture.burst(count: 2, score: 0.99),
            context: Fixture.context(active: [rule.id])
        )
        XCTAssertEqual(reason(of: decisions), .alreadyActive)
    }

    func testCooldownSuppresses() {
        let rule = Fixture.rule(trigger: Fixture.trigger(cooldown: 900))
        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: Fixture.burst(count: 2, score: 0.99),
            context: Fixture.context(lastFired: [rule.id: Fixture.now.addingTimeInterval(-899)])
        )
        XCTAssertEqual(reason(of: decisions), .withinCooldown)
    }

    func testCooldownBoundaryIsInclusiveOfExpiry() {
        let rule = Fixture.rule(trigger: Fixture.trigger(cooldown: 900))
        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: Fixture.burst(count: 2, score: 0.99),
            context: Fixture.context(lastFired: [rule.id: Fixture.now.addingTimeInterval(-900)])
        )
        XCTAssertNotNil(decisions.first?.firing, "a cooldown of exactly N seconds should be over after N seconds")
    }

    // MARK: Active hours

    func testOutsideActiveHoursSuppresses() {
        // Fixture.now is 12:30 UTC. This window is 22:00–04:00.
        let rule = Fixture.rule(trigger: Fixture.trigger(activeHours: .lateNight))
        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: Fixture.burst(count: 2, score: 0.99),
            context: Fixture.context()
        )
        XCTAssertEqual(reason(of: decisions), .outsideActiveHours)
    }

    func testWrappingWindowIncludesTimesAfterMidnight() {
        let atOneAM = Fixture.now.addingTimeInterval(-11.5 * 3600)   // 01:00 UTC
        let rule = Fixture.rule(trigger: Fixture.trigger(activeHours: .lateNight))
        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: Fixture.burst(count: 2, endingAt: atOneAM, score: 0.99),
            context: Fixture.context(now: atOneAM)
        )
        XCTAssertNotNil(decisions.first?.firing)
    }

    func testEmptyWindowMeansAlways() {
        let window = TimeWindow(startMinute: 600, endMinute: 600)
        XCTAssertTrue(window.contains(Fixture.now, calendar: Fixture.calendar))
    }

    // MARK: Thresholds

    func testThresholdOverrideBeatsSensitivity() {
        let rule = Fixture.rule(trigger: Fixture.trigger(sensitivity: .gentle, threshold: 0.5))
        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: Fixture.burst(count: 2, score: 0.6),
            context: Fixture.context()
        )
        XCTAssertNotNil(decisions.first?.firing, "0.6 clears the 0.5 override even though gentle is 0.85")
    }

    func testScoreExactlyOnThresholdFires() {
        let rule = Fixture.rule(trigger: Fixture.trigger(threshold: 0.78, sustain: .immediate))
        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: [Fixture.signal(score: 0.78)],
            context: Fixture.context()
        )
        XCTAssertNotNil(decisions.first?.firing)
    }

    func testSensitivityOrderingIsMonotonic() {
        XCTAssertGreaterThan(Sensitivity.gentle.threshold, Sensitivity.balanced.threshold)
        XCTAssertGreaterThan(Sensitivity.balanced.threshold, Sensitivity.strict.threshold)
    }

    // MARK: Quantisation

    /// **The test that keeps the two halves of the design in step.**
    ///
    /// `SignalLevel`'s band edges live in `AuraSignalKit`, which cannot see `Sensitivity`
    /// (it is a host-app type, and the keyboard must be able to quantise without linking
    /// the host). So the three thresholds are written down twice, and this is what stops
    /// them drifting: every shipping sensitivity must land *exactly* on a band edge, which
    /// is the entire justification for quantising to four bands rather than three.
    ///
    /// The Android analogue is `SensitivityBandTest.bandEdgesMatchSensitivityThresholds`.
    func testBandEdgesMatchSensitivityThresholds() {
        XCTAssertEqual(SignalLevel.watchful.lowerBound, Sensitivity.strict.threshold)
        XCTAssertEqual(SignalLevel.elevated.lowerBound, Sensitivity.balanced.threshold)
        XCTAssertEqual(SignalLevel.high.lowerBound, Sensitivity.gentle.threshold)
        XCTAssertNil(SignalLevel.calm.lowerBound, "calm is the open-below band")

        // …and the mapping a rule goes through is exact for all three, in both directions.
        for sensitivity in Sensitivity.allCases {
            let band = SignalLevel.atLeast(forThreshold: sensitivity.threshold)
            XCTAssertEqual(band.lowerBound, sensitivity.threshold,
                           "\(sensitivity) does not sit on a band edge")
            XCTAssertEqual(SignalLevel(quantising: sensitivity.threshold), band,
                           "a score exactly on \(sensitivity)'s threshold must land in its own band")
        }
    }

    /// The rounding direction, stated as a test rather than only as a comment: a rule's
    /// bar rounds *up* to the next representable one, never down, so a quantised signal
    /// can never fire a rule on less evidence than the user asked for.
    func testAThresholdBetweenBandsRoundsUpNotDown() {
        XCTAssertEqual(SignalLevel.atLeast(forThreshold: 0.62), .elevated)
        XCTAssertEqual(SignalLevel.atLeast(forThreshold: 0.0), .calm, "no bar means every band fires")
        XCTAssertEqual(SignalLevel.atLeast(forThreshold: 1.0), .high,
                       "nothing above 0.85 is representable; .high is the strictest bar there is")

        XCTAssertEqual(LengthBucket.atLeast(forMinimumCharacters: 60), .medium)
        XCTAssertEqual(LengthBucket.atLeast(forMinimumCharacters: 120), .long)
        XCTAssertEqual(LengthBucket.atLeast(forMinimumCharacters: 0), .short)
    }

    /// The starter rule is the configuration that matters most — it is the only rule most
    /// users will ever have — so pin what it quantises to. These are the values Android
    /// picked by hand for its own starter rule (`Sensitivity.BALANCED`, `LengthBucket.MEDIUM`
    /// — matching `Trigger`'s own default, "a couple of sentences", not the stricter `.long`
    /// the starter rule used to require), reached here from iOS's existing numbers, which is
    /// the check that the two ports really do describe the same product.
    func testTheStarterRuleQuantisesToTheSameBarsAsAndroids() {
        let starter = Rule.starter(now: Fixture.now).trigger
        XCTAssertEqual(SignalLevel.atLeast(forThreshold: starter.effectiveThreshold), .elevated)
        XCTAssertEqual(LengthBucket.atLeast(forMinimumCharacters: starter.minimumMessageLength), .medium)
    }

    // MARK: Pooling

    /// Regression test for the failure mode schema v2 introduced and this evaluator's
    /// multiset pool exists to prevent.
    ///
    /// A 15-minute timestamp plus two small enums means a burst of identical samples
    /// shares one fingerprint. The pool used to be a `Dictionary` keyed on fingerprint —
    /// a set union — which would have collapsed the burst to one element and made
    /// `SustainCondition`'s sample count permanently unsatisfiable. The starter rule uses
    /// `.default` (two samples), so this would have meant no rule ever firing again.
    func testABurstOfIdenticalSamplesStillCountsAsMoreThanOne() {
        let bucketed = AuraSignal.create(at: Fixture.now, level: .high,
                                         lengthBucket: .long, source: .unknown)
        XCTAssertEqual(Set([bucketed, bucketed].map(\.fingerprint)).count, 1,
                       "precondition: identical samples share a fingerprint by design")

        let rule = Fixture.rule(trigger: Fixture.trigger(sustain: SustainCondition(requiredSamples: 3, window: 30)))
        let decisions = evaluator.evaluate(
            rules: [rule],
            newSignals: [bucketed, bucketed, bucketed],
            context: Fixture.context(now: Fixture.now.addingTimeInterval(5))
        )
        XCTAssertEqual(decisions.first?.firing?.digest.sampleCount, 3)
    }

    /// The other half of the multiset rule: the overlap between the freshly-read buffer
    /// and the new-signal subset must not double-count. `InterventionCoordinator` passes
    /// the whole buffer as `recentSignals` and a subset of it as `newSignals`.
    func testOverlapBetweenRecentAndNewIsNotDoubleCounted() {
        let burst = Fixture.burst(count: 2, score: 0.95)
        let pool = RuleEvaluator.mergedPool(recent: burst, new: burst)
        XCTAssertEqual(pool.count, 2)

        let partial = RuleEvaluator.mergedPool(recent: burst, new: [burst[1]])
        XCTAssertEqual(partial.count, 2)
    }

    // MARK: Multiple rules

    func testEachRuleGetsItsOwnDecision() {
        let strict = Fixture.rule(name: "strict", trigger: Fixture.trigger(sensitivity: .strict, sustain: .immediate))
        let gentle = Fixture.rule(name: "gentle", trigger: Fixture.trigger(sensitivity: .gentle, sustain: .immediate))

        let decisions = evaluator.evaluate(
            rules: [strict, gentle],
            newSignals: [Fixture.signal(score: 0.60)],
            context: Fixture.context()
        )

        XCTAssertEqual(decisions.count, 2)
        XCTAssertNotNil(decisions[0].firing, "0.60 clears strict's 0.55")
        XCTAssertEqual(reason(of: [decisions[1]]), .belowThreshold, "0.60 does not clear gentle's 0.85")
    }

    // MARK: Helpers

    private func reason(of decisions: [RuleDecision]) -> SuppressionReason? {
        guard case .suppressed(_, let reason)? = decisions.first else { return nil }
        return reason
    }
}
