import XCTest
@testable import AuraKeyboard
@testable import AuraSignalKit

/// The redesign the founder asked for in his own words: "understand context
/// and interject based on context, regardless of the other parameters".
///
/// The `mustStillFire` cases are the point of this file. Every one of them was
/// SILENT under the old gate chain, and each is silent again the moment
/// context is allowed to veto content.
final class EscalationJudgeTests: XCTestCase {

    /// The rule the interview actually compiles for the most common
    /// description ("I send long angry messages late at night"): a
    /// conjunction, with harshness carrying its own second threshold.
    private func interviewRule() -> FlagRule {
        .all([
            .when(Condition(.hostility, .absolute, .atLeast, 0.85)),
            .when(Condition(.messageLength, .absolute, .atLeast, 500)),
            .any([.when(Condition(.hourOfDay, .absolute, .atLeast, 23)),
                  .when(Condition(.hourOfDay, .absolute, .atMost, 2))]),
        ])
    }

    private func evidence(length: Int, hour: Double? = nil,
                          corrections: Double? = nil) -> Evidence {
        var absolute: [SignalKind: Double] = [.messageLength: Double(length)]
        if let hour { absolute[.hourOfDay] = hour }
        if let corrections { absolute[.correctionRate] = corrections }
        return Evidence(absolute: absolute, personal: [:])
    }

    // MARK: The complaint, reproduced and fixed

    /// A furious 180-character message at 2pm. Under the old chain the rule
    /// evaluated `.no` (not long, not late) and the message was discarded
    /// before its score was compared to anything at all.
    func testContentFiresWhenEveryContextualConditionIsFalse() {
        let verdict = EscalationJudge.judge(
            JudgeInput(contentScore: 0.88,
                       evidence: evidence(length: 180, hour: 14),
                       rule: interviewRule()),
            baseThreshold: 0.78)
        XCTAssertTrue(verdict.interject, "content must not need circumstance's permission")
        XCTAssertEqual(verdict.reason, .clearedBar)
    }

    /// The same message, now WITH the context the user named: the bar comes
    /// down, so a score that would not have cleared it does.
    func testNamedContextLowersTheBar() {
        let quiet = EscalationJudge.judge(
            JudgeInput(contentScore: 0.74,
                       evidence: evidence(length: 180, hour: 14),
                       rule: interviewRule()),
            baseThreshold: 0.78)
        XCTAssertFalse(quiet.interject)

        let inContext = EscalationJudge.judge(
            JudgeInput(contentScore: 0.74,
                       evidence: evidence(length: 600, hour: 23.5),
                       rule: interviewRule()),
            baseThreshold: 0.78)
        XCTAssertTrue(inContext.interject, "long and late should make Aura readier, not gate it")
        XCTAssertLessThan(inContext.bar, quiet.bar)
    }

    /// Relief is capped: naming four signals must not collapse the bar into
    /// a detector of its own.
    func testContextReliefIsCapped() {
        let everything = FlagRule.all([
            .when(Condition(.messageLength, .absolute, .atLeast, 100)),
            .when(Condition(.hourOfDay, .absolute, .atLeast, 0)),
            .when(Condition(.dayOfWeek, .absolute, .atLeast, 1)),
            .when(Condition(.correctionRate, .absolute, .atLeast, 1)),
        ])
        var absolute: [SignalKind: Double] = [
            .messageLength: 900, .hourOfDay: 23, .dayOfWeek: 6, .correctionRate: 20,
        ]
        absolute[.composeDuration] = 900
        let relief = EscalationJudge.contextRelief(
            for: JudgeInput(contentScore: 0.5,
                            evidence: Evidence(absolute: absolute, personal: [:]),
                            matchedKeywordCue: true,
                            rule: everything))
        XCTAssertLessThanOrEqual(
            relief,
            EscalationJudge.maximumContextRelief + EscalationJudge.reliefKeywordCue + 1e-9)
    }

    /// The bar never falls below the floor, whatever the context claims.
    func testTheAbsoluteFloorHolds() {
        let verdict = EscalationJudge.judge(
            JudgeInput(contentScore: 0.59,
                       evidence: evidence(length: 900, hour: 2),
                       matchedKeywordCue: true,
                       moment: .sending,
                       rule: interviewRule()),
            baseThreshold: EscalationJudge.absoluteFloor)
        XCTAssertGreaterThanOrEqual(verdict.bar, EscalationJudge.absoluteFloor)
        XCTAssertFalse(verdict.interject)
    }

    // MARK: The override band

    func testNothingSuppressesAnAlmostCertainScore() {
        let verdict = EscalationJudge.judge(
            JudgeInput(contentScore: 0.97,
                       evidence: evidence(length: 20, hour: 14),
                       personalFloor: 0.99,          // a very hot writer
                       rule: interviewRule(),
                       feedbackBias: NudgeFeedbackBias.maximum),
            baseThreshold: 0.95)
        XCTAssertTrue(verdict.interject)
        XCTAssertEqual(verdict.reason, .contentOverride)
        XCTAssertFalse(verdict.requiresStreak, "certainty does not wait for a second opinion")
    }

    // MARK: The two moments

    func testTheSendGestureLowersTheBarAndNeedsNoStreak() {
        let drafting = EscalationJudge.judge(
            JudgeInput(contentScore: 0.75, evidence: evidence(length: 120), moment: .drafting),
            baseThreshold: 0.78)
        let sending = EscalationJudge.judge(
            JudgeInput(contentScore: 0.75, evidence: evidence(length: 120), moment: .sending),
            baseThreshold: 0.78)
        XCTAssertTrue(drafting.requiresStreak)
        XCTAssertFalse(sending.requiresStreak)
        XCTAssertLessThan(sending.bar, drafting.bar)
        XCTAssertTrue(sending.interject)
        XCTAssertFalse(drafting.interject)
    }

    // MARK: The bars that may only rise

    func testThePersonalFloorOnlyEverRaises() {
        let hot = EscalationJudge.judge(
            JudgeInput(contentScore: 0.80, evidence: evidence(length: 300), personalFloor: 0.90),
            baseThreshold: 0.78)
        XCTAssertFalse(hot.interject, "someone whose ordinary writing runs hot is not interrupted")

        let calm = EscalationJudge.judge(
            JudgeInput(contentScore: 0.80, evidence: evidence(length: 300), personalFloor: 0.10),
            baseThreshold: 0.78)
        XCTAssertTrue(calm.interject, "a low personal floor must not drag the bar down")
        XCTAssertGreaterThanOrEqual(calm.bar, EscalationJudge.absoluteFloor)
    }

    func testFeedbackBiasQuietsButCannotSilence() {
        let biased = EscalationJudge.judge(
            JudgeInput(contentScore: 0.80, evidence: evidence(length: 300),
                       feedbackBias: NudgeFeedbackBias.maximum),
            baseThreshold: 0.78)
        XCTAssertFalse(biased.interject)

        // ...but the override band is still reachable.
        let severe = EscalationJudge.judge(
            JudgeInput(contentScore: 0.96, evidence: evidence(length: 300),
                       feedbackBias: NudgeFeedbackBias.maximum),
            baseThreshold: 0.78)
        XCTAssertTrue(severe.interject)
    }

    func testNoEvidenceMeansSilence() {
        let verdict = EscalationJudge.judge(
            JudgeInput(contentScore: 0.99, hasEnoughEvidence: false),
            baseThreshold: 0.78)
        XCTAssertFalse(verdict.interject)
        XCTAssertEqual(verdict.reason, .noEvidence)
    }

    /// An unconfigured keyboard still behaves: the length modulator that
    /// shipped before any of this survives when there is no rule.
    func testAnUnansweredInterviewStillGetsTheGenericModulator() {
        let short = EscalationJudge.judge(
            JudgeInput(contentScore: 0.75, evidence: evidence(length: 50)),
            baseThreshold: 0.78)
        let long = EscalationJudge.judge(
            JudgeInput(contentScore: 0.75, evidence: evidence(length: 900)),
            baseThreshold: 0.78)
        XCTAssertLessThan(long.bar, short.bar)
    }

    /// Hostility is the detector. If its rule condition were read as context
    /// it would become a second bar on the same number — the exact bug.
    func testTheHostilityConditionIsNotReadAsContext() {
        let rule = FlagRule.when(Condition(.hostility, .absolute, .atLeast, 0.85))
        var absolute: [SignalKind: Double] = [.messageLength: 100]
        absolute[.hostility] = 0.99
        let relief = EscalationJudge.contextRelief(
            for: JudgeInput(contentScore: 0.99,
                            evidence: Evidence(absolute: absolute, personal: [:]),
                            rule: rule))
        XCTAssertEqual(relief, 0, accuracy: 1e-9)
    }
}

/// The two taps on the card, as one bounded number.
final class NudgeFeedbackBiasTests: XCTestCase {

    func testNotThisTimeRaisesAndHelpfulGivesBack() {
        var bias = NudgeFeedbackBias()
        bias.recordNotThisTime()
        let afterOne = bias.offset
        XCTAssertGreaterThan(afterOne, 0)
        bias.recordHelpful()
        XCTAssertLessThan(bias.offset, afterOne)
        XCTAssertGreaterThan(bias.offset, 0, "praise gives back less than a complaint took")
    }

    func testItIsBoundedBothWays() {
        var bias = NudgeFeedbackBias()
        for _ in 0..<100 { bias.recordNotThisTime() }
        XCTAssertEqual(bias.offset, NudgeFeedbackBias.maximum, accuracy: 1e-9)
        for _ in 0..<100 { bias.recordHelpful() }
        XCTAssertEqual(bias.offset, 0, accuracy: 1e-9,
                       "the user can never make Aura louder than the bar they chose")
    }

    func testItRoundTrips() throws {
        var bias = NudgeFeedbackBias()
        bias.recordNotThisTime()
        let data = try JSONEncoder().encode(bias)
        XCTAssertEqual(try JSONDecoder().decode(NudgeFeedbackBias.self, from: data), bias)
    }
}
