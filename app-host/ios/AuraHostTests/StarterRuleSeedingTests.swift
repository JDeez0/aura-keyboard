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
//  Seeding a rule was the first fix. It is GONE as of 2026-08-15 — the founder
//  asked that a fresh install go straight to the interview instead, which is a
//  better answer to the same problem: a rule the user actually answered for is
//  theirs, and being theirs is what licenses the nudge quoting it back.
//
//  These tests survive the change because none of them was ever about seeding.
//  They are about the thing that decides the outcome either way: what
//  KeyboardConfig an empty rule list produces versus a populated one. That is
//  the assertion that would have caught the original bug, and it still guards
//  the new path — an interview the user abandons leaves the same empty list.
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

    /// The marker that recorded whether seeding had happened is gone with the
    /// mechanism. A document written while it existed must still decode.
    func testADocumentCarryingTheRetiredSeedMarkerStillDecodes() throws {
        let legacy = Data(#"{"furthestStep":"welcome","starterRuleSeededAt":123456}"#.utf8)
        XCTAssertNoThrow(try JSONDecoder().decode(OnboardingState.self, from: legacy))
    }

    /// A minimal document from any older build must still decode.
    func testAMinimalLegacyDocumentStillDecodes() throws {
        let legacy = Data(#"{"furthestStep":"welcome"}"#.utf8)
        XCTAssertNoThrow(try JSONDecoder().decode(OnboardingState.self, from: legacy))
    }

    // MARK: The copy a rule Aura wrote is allowed to use

    /// `content-and-voice.md` §4: "Rung 1 requires the user to have written a
    /// rule … A user who has not written a rule can only be spoken to at rung
    /// 2." `defaultBotMessage` is rung 1 — "You set this one up for moments
    /// like this" — and for a rule Aura seeded that is false, in exactly the
    /// direction the voice strategy depends on being true.
    func testTheSeededRuleDoesNotClaimTheUserWroteIt() {
        let seeded = Rule.seeded(now: now).botMessage.value
        XCTAssertNotEqual(seeded, Rule.defaultBotMessage.value)
        for claim in ["you set this", "you asked", "your rule", "you wrote", "your words"] {
            XCTAssertFalse(seeded.lowercased().contains(claim),
                           "seeded nudge copy claims authorship: \(claim)")
        }
    }

    /// §7B `nudge.fact.6`, verbatim, and inside §2.1's keyboard-nudge caps.
    func testTheSeededCopyIsTheApprovedRungTwoString() {
        let seeded = Rule.seeded(now: now).botMessage.value
        XCTAssertEqual(seeded, "Want to sit with this for a minute?")
        XCTAssertLessThanOrEqual(seeded.count, 48, "over the one-line character cap")
        XCTAssertLessThanOrEqual(seeded.split(separator: " ").count, 9, "over the word cap")
        XCTAssertEqual(seeded.filter { ".!?".contains($0) }.count, 1, "must be one sentence")
    }

    /// §3's forbidden constructions — the ones that assert a state rather than
    /// report a fact or offer a choice.
    func testTheSeededCopyAvoidsTheForbiddenConstructions() {
        let seeded = Rule.seeded(now: now).botMessage.value.lowercased()
        for banned in ["you seem", "you sound", "you look", "you appear", "you feel",
                      "are you sure", "are you okay", "think twice", "think about it",
                      "do you really", "is this really", "consider whether"] {
            XCTAssertFalse(seeded.contains(banned), "forbidden construction: \(banned)")
        }
    }

    /// Everything else about the seeded rule matches the starter, so the config
    /// assertions above hold for the rule that is actually seeded. Compared
    /// field by field rather than by value equality: `Rule` and `Trigger` each
    /// mint a fresh id, so two calls are never `==`.
    func testSeededDiffersFromStarterOnlyInItsCopy() {
        let starter = Rule.starter(now: now)
        let seeded = Rule.seeded(now: now)
        XCTAssertNotEqual(starter.botMessage, seeded.botMessage)

        XCTAssertEqual(starter.name, seeded.name)
        XCTAssertEqual(starter.isEnabled, seeded.isEnabled)
        XCTAssertEqual(starter.trigger.sensitivity, seeded.trigger.sensitivity)
        XCTAssertEqual(starter.trigger.minimumMessageLength, seeded.trigger.minimumMessageLength)
        XCTAssertEqual(starter.trigger.cooldown, seeded.trigger.cooldown)
        XCTAssertEqual(starter.trigger.effectiveThreshold, seeded.trigger.effectiveThreshold)
        XCTAssertEqual(starter.shield.apps.isEmpty, seeded.shield.apps.isEmpty)
        XCTAssertEqual(starter.canShield, seeded.canShield)

        // Exactly how AppModel.pushKeyboardConfig builds it: the prompt comes
        // from the first enabled rule, not from `derive`'s default.
        let rules = [seeded]
        let prompt = rules.first(where: \.isEnabled)?.botMessage ?? KeyboardConfig.defaultPrompt
        let config = KeyboardConfig.derive(from: rules, prompt: prompt)
        XCTAssertTrue(config.isContentAnalysisEnabled)
        XCTAssertEqual(config.lowestThreshold, 0.78, accuracy: 0.0001)
        XCTAssertEqual(config.nudgePrompt.value, Rule.seededBotMessage.value,
                       "the card must show the seeded rule's rung-2 copy")
    }

    // MARK: Multiple rules

    /// The interview can produce more than one rule now ("there's something
    /// else"), and every one of them has to reach the keyboard. Taking only the
    /// first silently ignored everything someone said after the first answer.
    func testEveryWatchRuleReachesTheKeyboard() {
        var long = Rule.seeded(now: now)
        long.watchConfig = RuleConfig(
            describedAs: "long ones",
            watches: [Watch(signal: .messageLength, scale: .absolute, threshold: 500)])

        var late = Rule.seeded(now: now)
        late.watchConfig = RuleConfig(
            describedAs: "late ones",
            watches: [Watch(signal: .hourOfDay, scale: .absolute, threshold: 0)],
            hours: Interview.HourWindow(start: 23, end: 2))

        let config = KeyboardConfig.derive(from: [long, late])
        let rule = config.flagRule
        XCTAssertNotNil(rule)

        // Either reason alone is enough — they are separate things the user
        // asked to be caught, so the join is OR.
        XCTAssertTrue(rule!.fires(Evidence(absolute: [.messageLength: 900, .hourOfDay: 14])))
        XCTAssertTrue(rule!.fires(Evidence(absolute: [.messageLength: 20, .hourOfDay: 23.5])))
        XCTAssertFalse(rule!.fires(Evidence(absolute: [.messageLength: 20, .hourOfDay: 14])))
    }

    func testASingleWatchRuleIsNotWrappedPointlessly() {
        var only = Rule.seeded(now: now)
        only.watchConfig = RuleConfig(
            describedAs: "long ones",
            watches: [Watch(signal: .messageLength, scale: .absolute, threshold: 500)])
        XCTAssertEqual(KeyboardConfig.derive(from: [only]).flagRule,
                       only.watchConfig!.compile())
    }

    func testNoWatchConfigMeansNoRuleRatherThanAnEmptyOne() {
        XCTAssertNil(KeyboardConfig.derive(from: [Rule.seeded(now: now)]).flagRule,
                     "a rule with no interview behind it must not become a rule that fires")
    }
}
