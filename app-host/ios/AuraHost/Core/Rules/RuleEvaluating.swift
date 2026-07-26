//
//  RuleEvaluating.swift
//  AuraHost — Core/Rules
//
//  Rule evaluation is a pure function of (rules, new signals, context). No clock reads,
//  no I/O, no singletons — so every branch is reachable from a unit test on a Linux box
//  with no device, no entitlement, and no keyboard.
//

import Foundation
import AuraSignalKit

/// Everything evaluation needs to know that is not a rule or a signal.
struct RuleEvaluationContext: Equatable {

    var now: Date
    var calendar: Calendar

    /// Previously-ingested signals still inside the longest sustain window. Combined
    /// with the new batch to decide whether elevation is *sustained*, which is what
    /// separates a real escalation from a single noisy sample.
    var recentSignals: [AuraSignal]

    /// When each rule last fired, for cooldown.
    var lastFired: [RuleID: Date]

    /// Rules whose lockout is still running. A rule cannot fire on top of itself.
    var activeRuleIDs: Set<RuleID>

    /// Per-rule snooze, set from the notification or the reflection screen.
    var snoozedUntil: [RuleID: Date]

    /// App-wide pause ("give me an hour off"), from Settings.
    var globalPauseUntil: Date?

    init(
        now: Date,
        calendar: Calendar = Calendar(identifier: .gregorian),
        recentSignals: [AuraSignal] = [],
        lastFired: [RuleID: Date] = [:],
        activeRuleIDs: Set<RuleID> = [],
        snoozedUntil: [RuleID: Date] = [:],
        globalPauseUntil: Date? = nil
    ) {
        self.now = now
        self.calendar = calendar
        self.recentSignals = recentSignals
        self.lastFired = lastFired
        self.activeRuleIDs = activeRuleIDs
        self.snoozedUntil = snoozedUntil
        self.globalPauseUntil = globalPauseUntil
    }
}

/// Why a rule did not fire. Ordered by the precedence the evaluator applies, which is
/// deliberate: the user-facing explanation should name the *outermost* reason
/// ("Aura is paused") rather than an inner detail ("score too low").
enum SuppressionReason: String, Equatable, Sendable {
    case ruleDisabled
    case globallyPaused
    case snoozed
    case alreadyActive
    case withinCooldown
    case outsideActiveHours
    case messageTooShort
    case belowThreshold
    case notSustained
    /// Every qualifying sample had already been evaluated on a previous pass.
    case noFreshEvidence
    /// Another rule fired on the same burst. Aura acts on at most one rule per pass —
    /// three simultaneous lockouts and three notifications for one angry message is a
    /// worse product than one.
    case supersededByAnotherRule

    var userFacingText: String {
        switch self {
        case .ruleDisabled:       return "This rule is turned off."
        case .globallyPaused:     return "Aura is paused right now."
        case .snoozed:            return "You snoozed this one."
        case .alreadyActive:      return "This rule is already running."
        case .withinCooldown:     return "This rule fired recently and is cooling down."
        case .outsideActiveHours: return "Outside the hours you set for this rule."
        case .messageTooShort:    return "The message was shorter than this rule's minimum."
        case .belowThreshold:     return "Nothing crossed this rule's threshold."
        case .notSustained:       return "It spiked, but didn't stay elevated."
        case .noFreshEvidence:    return "Nothing new since the last check."
        case .supersededByAnotherRule: return "Another rule handled this one."
        }
    }
}

struct RuleFiring: Equatable {
    let rule: Rule
    let digest: SignalDigest
    let firedAt: Date
}

enum RuleDecision: Equatable {
    case fires(RuleFiring)
    case suppressed(ruleID: RuleID, reason: SuppressionReason)

    var firing: RuleFiring? {
        if case .fires(let f) = self { return f }
        return nil
    }
}

protocol RuleEvaluating {
    func evaluate(
        rules: [Rule],
        newSignals: [AuraSignal],
        context: RuleEvaluationContext
    ) -> [RuleDecision]
}
