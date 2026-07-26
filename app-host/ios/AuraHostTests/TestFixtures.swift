//
//  TestFixtures.swift
//  AuraHostTests
//
//  Builders. Every test in this target runs with no device, no App Group, no Screen Time
//  entitlement and no network — which is the whole reason the protocol seams in Core
//  exist.
//

import Foundation
@testable import AuraHost
import AuraSignalKit

enum Fixture {

    /// A fixed instant in UTC: **Saturday 2027-01-16, 12:30:00Z**.
    ///
    /// Chosen deliberately. Under `FixedClock.utcCalendar` (Monday-first) the containing
    /// week runs Mon 2027-01-11 → Mon 2027-01-18, so this instant sits 5½ days after the
    /// week's start and 1½ days before its end. Both week boundaries are therefore far
    /// enough away that an off-by-a-few-hours bug in the insights arithmetic shows up as
    /// a failure rather than passing by luck.
    static let now = Date(timeIntervalSince1970: 1_800_102_600)

    static var calendar: Calendar { FixedClock.utcCalendar }

    static func clock(_ at: Date = Fixture.now) -> FixedClock {
        FixedClock(now: at, calendar: calendar)
    }

    // MARK: Signals

    /// A signal, described in the units a *rule* is written in.
    ///
    /// `score` and `length` are quantised here rather than passed through, because
    /// `AuraSignal` has carried neither since schema v2 (privacy audit B1, B2). The
    /// arguments are kept in those units on purpose: a test that says `score: 0.69` against
    /// a rule at `sensitivity: .balanced` states the case it is testing far better than
    /// `level: .watchful` does, and the quantisation it goes through is the same one the
    /// keyboard performs.
    ///
    /// The timestamp is **not** rounded — this is the memberwise initialiser, matching
    /// Android's own fixtures. `SignalSchemaTests` covers the rounding contract directly,
    /// on `AuraSignal.create`, which is what production uses.
    static func signal(
        at: Date = Fixture.now,
        score: Double = 0.9,
        source: String = "nb-v0",
        length: Int = 200
    ) -> AuraSignal {
        AuraSignal(
            timestamp: at,
            level: SignalLevel(quantising: score),
            lengthBucket: LengthBucket(containing: length),
            source: SignalSourceTag(unsafeTrusted: source)
        )
    }

    /// A burst of `count` samples ending at `at`, spaced `spacing` apart.
    static func burst(
        count: Int,
        endingAt at: Date = Fixture.now,
        spacing: TimeInterval = 3,
        score: Double = 0.9,
        length: Int = 200
    ) -> [AuraSignal] {
        (0..<count).map { index in
            signal(
                at: at.addingTimeInterval(-Double(count - 1 - index) * spacing),
                score: score,
                length: length
            )
        }
    }

    // MARK: Rules

    static func trigger(
        description: String = "When I'm writing something I'll regret",
        sensitivity: Sensitivity = .balanced,
        threshold: Double? = nil,
        minimumLength: Int = 60,
        sustain: SustainCondition = .default,
        cooldown: TimeInterval = 15 * 60,
        activeHours: TimeWindow? = nil
    ) -> Trigger {
        Trigger(
            userDescription: UserAuthoredText(literal: description),
            sensitivity: sensitivity,
            thresholdOverride: threshold,
            minimumMessageLength: minimumLength,
            sustain: sustain,
            cooldown: cooldown,
            activeHours: activeHours
        )
    }

    static func rule(
        id: RuleID = RuleID(),
        name: String = "Heated messages",
        enabled: Bool = true,
        trigger: Trigger? = nil,
        shield: ShieldConfig? = nil,
        botMessage: String = "Nothing has to be sent right now.",
        createdAt: Date = Fixture.now
    ) -> Rule {
        Rule(
            id: id,
            name: UserAuthoredText(literal: name),
            isEnabled: enabled,
            trigger: trigger ?? Fixture.trigger(),
            shield: shield ?? ShieldConfig(),
            botMessage: UserAuthoredText(literal: botMessage),
            createdAt: createdAt,
            updatedAt: createdAt
        )
    }

    // MARK: Selections

    static func token(_ seed: String) -> OpaqueToken {
        OpaqueToken(archived: Data(seed.utf8))
    }

    static func selection(
        appCount: Int = 2,
        categories: Int = 0,
        webDomains: Int = 0,
        bundleIDs: [String] = [],
        includesEntireCategories: Bool = false
    ) -> AppSelection {
        AppSelection(
            applicationTokens: (0..<appCount).map { token("app-\($0)") },
            categoryTokens: (0..<categories).map { token("cat-\($0)") },
            webDomainTokens: (0..<webDomains).map { token("web-\($0)") },
            resolvedBundleIDs: Set(bundleIDs.map { BundleIdentifier(unsafeTrusted: $0) }),
            includesEntireCategories: includesEntireCategories || categories > 0
        )
    }

    static func shieldingRule(
        id: RuleID = RuleID(),
        duration: LockoutDuration = LockoutDuration(minutes: 15),
        selection: AppSelection? = nil,
        whenUnavailable: DegradedBehavior = .notifyAndReflect
    ) -> Rule {
        rule(
            id: id,
            shield: ShieldConfig(
                apps: selection ?? Fixture.selection(),
                duration: duration,
                shieldMessage: UserAuthoredText(literal: "Come back to this later."),
                whenUnavailable: whenUnavailable
            )
        )
    }

    // MARK: Reflections

    static func entry(
        at: Date = Fixture.now,
        ruleID: RuleID = RuleID(),
        ruleName: String = "Heated messages",
        outcome: InterventionOutcome = .nudgeOnly(reason: .noAppsSelected),
        misfire: Bool = false,
        score: Double = 0.9
    ) -> ReflectionEntry {
        ReflectionEntry(
            createdAt: at,
            ruleID: ruleID,
            ruleNameSnapshot: UserAuthoredText(literal: ruleName),
            triggerDescriptionSnapshot: UserAuthoredText(literal: "Long angry messages"),
            digest: SignalDigest(
                peakLevel: SignalLevel(quantising: score),
                sampleCount: 2,
                lengthBucketAtPeak: LengthBucket(containing: 240),
                source: SignalSourceTag(unsafeTrusted: "nb-v0"),
                hourOfDay: Fixture.calendar.component(.hour, from: at)
            ),
            outcome: outcome,
            markedAsMisfire: misfire
        )
    }

    // MARK: Context

    static func context(
        now: Date = Fixture.now,
        recent: [AuraSignal] = [],
        lastFired: [RuleID: Date] = [:],
        active: Set<RuleID> = [],
        snoozed: [RuleID: Date] = [:],
        pauseUntil: Date? = nil
    ) -> RuleEvaluationContext {
        RuleEvaluationContext(
            now: now,
            calendar: Fixture.calendar,
            recentSignals: recent,
            lastFired: lastFired,
            activeRuleIDs: active,
            snoozedUntil: snoozed,
            globalPauseUntil: pauseUntil
        )
    }
}
