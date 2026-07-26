//
//  RuleEvaluator.swift
//  AuraHost — Core/Rules
//

import Foundation
import AuraSignalKit

struct RuleEvaluator: RuleEvaluating {

    init() {}

    /// Precedence, outermost first. Each gate returns immediately, so the reported
    /// reason is always the one a user would name themselves.
    ///
    ///   1. rule disabled
    ///   2. app-wide pause
    ///   3. per-rule snooze
    ///   4. lockout already running for this rule
    ///   5. cooldown
    ///   6. outside the rule's active hours
    ///   7. evidence gates: length → threshold → sustain → freshness
    ///
    /// The evidence gates run last because they are the only ones that depend on the
    /// signals, and reporting "below threshold" when the rule is simply switched off
    /// would be misleading in the reflection history.
    func evaluate(
        rules: [Rule],
        newSignals: [AuraSignal],
        context: RuleEvaluationContext
    ) -> [RuleDecision] {

        guard !newSignals.isEmpty else { return [] }

        let freshFingerprints = Set(newSignals.map(\.fingerprint))
        let pool = (context.recentSignals + newSignals)
            .reduce(into: [String: AuraSignal]()) { $0[$1.fingerprint] = $1 }
            .values
            .sorted { $0.timestamp < $1.timestamp }

        // Anchor the sustain window on the newest *new* signal rather than on `now`, so
        // a delayed ingestion pass (app foregrounded ten minutes later) evaluates the
        // burst as it actually happened.
        guard let anchor = newSignals.map(\.timestamp).max() else { return [] }

        return rules.map { rule in
            decision(for: rule, pool: pool, anchor: anchor, fresh: freshFingerprints, context: context)
        }
    }

    private func decision(
        for rule: Rule,
        pool: [AuraSignal],
        anchor: Date,
        fresh: Set<String>,
        context: RuleEvaluationContext
    ) -> RuleDecision {

        func suppress(_ reason: SuppressionReason) -> RuleDecision {
            .suppressed(ruleID: rule.id, reason: reason)
        }

        guard rule.isEnabled else { return suppress(.ruleDisabled) }

        if let pauseUntil = context.globalPauseUntil, context.now < pauseUntil {
            return suppress(.globallyPaused)
        }

        if let snoozeUntil = context.snoozedUntil[rule.id], context.now < snoozeUntil {
            return suppress(.snoozed)
        }

        if context.activeRuleIDs.contains(rule.id) {
            return suppress(.alreadyActive)
        }

        if let last = context.lastFired[rule.id],
           context.now.timeIntervalSince(last) < rule.trigger.cooldown {
            return suppress(.withinCooldown)
        }

        if let hours = rule.trigger.activeHours,
           !hours.contains(anchor, calendar: context.calendar) {
            return suppress(.outsideActiveHours)
        }

        // --- Evidence ---

        let windowStart = anchor.addingTimeInterval(-rule.trigger.sustain.window)
        let candidates = pool.filter { $0.timestamp > windowStart && $0.timestamp <= anchor }
        guard !candidates.isEmpty else { return suppress(.belowThreshold) }

        let longEnough = candidates.filter { $0.messageLength >= rule.trigger.minimumMessageLength }
        guard !longEnough.isEmpty else { return suppress(.messageTooShort) }

        let qualifying = longEnough.filter { $0.escalationScore >= rule.trigger.effectiveThreshold }
        guard !qualifying.isEmpty else { return suppress(.belowThreshold) }

        guard qualifying.count >= rule.trigger.sustain.requiredSamples else {
            return suppress(.notSustained)
        }

        // At least one qualifying sample must come from this ingestion pass, otherwise a
        // re-read of the keyboard's rolling buffer would re-fire an already-handled burst.
        guard qualifying.contains(where: { fresh.contains($0.fingerprint) }) else {
            return suppress(.noFreshEvidence)
        }

        let peak = qualifying.max { lhs, rhs in
            lhs.escalationScore == rhs.escalationScore
                ? lhs.timestamp < rhs.timestamp
                : lhs.escalationScore < rhs.escalationScore
        }!

        let hour = context.calendar.component(.hour, from: peak.timestamp)

        return .fires(RuleFiring(
            rule: rule,
            digest: SignalDigest(
                peakScore: peak.escalationScore,
                sampleCount: qualifying.count,
                messageLengthAtPeak: peak.messageLength,
                source: peak.source,
                hourOfDay: hour
            ),
            firedAt: context.now
        ))
    }
}

/// Deterministic test double: returns whatever it was told to return, and records what
/// it was asked. Used by `InterventionCoordinatorTests` so coordinator behaviour can be
/// tested independently of evaluation logic.
final class StubRuleEvaluator: RuleEvaluating {

    var stubbedDecisions: [RuleDecision] = []
    private(set) var receivedSignals: [[AuraSignal]] = []
    private(set) var receivedContexts: [RuleEvaluationContext] = []

    init(stubbedDecisions: [RuleDecision] = []) { self.stubbedDecisions = stubbedDecisions }

    func evaluate(
        rules: [Rule],
        newSignals: [AuraSignal],
        context: RuleEvaluationContext
    ) -> [RuleDecision] {
        receivedSignals.append(newSignals)
        receivedContexts.append(context)
        return stubbedDecisions
    }
}
