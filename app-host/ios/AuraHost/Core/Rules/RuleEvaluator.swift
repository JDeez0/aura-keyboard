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
        let pool = RuleEvaluator.mergedPool(recent: context.recentSignals, new: newSignals)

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

        // Both evidence gates compare against the *signal's* resolution, not the rule's.
        //
        // A rule is authored in exact units — "at least 120 characters", "score 0.70" —
        // because that is the vocabulary the user's own settings are written in. A signal
        // no longer carries either number (privacy audit B1, B2), so the rule's bar is
        // quantised to the nearest representable one at comparison time. Both helpers
        // round *up*: where the signal cannot honour the user's bar exactly, the evaluator
        // errs strict, which is the bias this file's `Sensitivity` doc comment already
        // states ("a missed nudge costs nothing, a false lockout costs trust").
        //
        // For every configuration the product actually ships this is exact and lossless —
        // 0.85/0.70/0.55 are the band edges, and 60/120 are the bucket boundaries. See
        // `SignalLevel.atLeast(forThreshold:)` and
        // `LengthBucket.atLeast(forMinimumCharacters:)`.
        let minimumBucket = LengthBucket.atLeast(forMinimumCharacters: rule.trigger.minimumMessageLength)
        let longEnough = candidates.filter { $0.lengthBucket >= minimumBucket }
        guard !longEnough.isEmpty else { return suppress(.messageTooShort) }

        let minimumLevel = SignalLevel.atLeast(forThreshold: rule.trigger.effectiveThreshold)
        let qualifying = longEnough.filter { $0.level >= minimumLevel }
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
            lhs.level == rhs.level
                ? lhs.timestamp < rhs.timestamp
                : lhs.level < rhs.level
        }!

        let hour = context.calendar.component(.hour, from: peak.timestamp)

        return .fires(RuleFiring(
            rule: rule,
            digest: SignalDigest(
                peakLevel: peak.level,
                sampleCount: qualifying.count,
                lengthBucketAtPeak: peak.lengthBucket,
                source: peak.source,
                hourOfDay: hour
            ),
            firedAt: context.now
        ))
    }

    // MARK: - Pooling

    /// Merge the previously-read window with this pass's new signals, **preserving how
    /// many samples there were**.
    ///
    /// This used to be a `Dictionary(fingerprint → signal)`, i.e. a set union. Under
    /// schema v1 that was harmless: a fingerprint contained a full-precision `Double`
    /// score and a full-precision `Date`, so two distinct samples practically never
    /// collided and the set union only ever removed the genuine overlap between
    /// `recentSignals` and `newSignals` (the coordinator reads the whole shared buffer for
    /// the former and a subset of it for the latter).
    ///
    /// Under v2 that is no longer true, and the set union would have been a silent,
    /// product-breaking regression. A fingerprint is now a 15-minute timestamp plus two
    /// small enums, so five consecutive `high`/`long` samples inside one quarter-hour —
    /// which is exactly what a sustained escalation looks like — share one fingerprint and
    /// would collapse to a single element. `SustainCondition.default` requires two
    /// samples and the starter rule uses it, so **no rule would ever have fired again**.
    /// Fingerprint collisions are intended (see `AuraSignal.fingerprint`); losing the
    /// count is not.
    ///
    /// The fix is to make the union a *multiset* union: for each fingerprint, keep the
    /// larger of the two multiplicities. That removes the overlap exactly as before —
    /// `newSignals ⊆ recentSignals` contributes nothing extra — while a burst of N
    /// identical samples stays N.
    static func mergedPool(recent: [AuraSignal], new: [AuraSignal]) -> [AuraSignal] {
        func multiplicities(_ signals: [AuraSignal]) -> [String: (signal: AuraSignal, count: Int)] {
            signals.reduce(into: [:]) { tally, signal in
                tally[signal.fingerprint, default: (signal, 0)].count += 1
            }
        }

        var merged = multiplicities(recent)
        for (fingerprint, entry) in multiplicities(new) {
            let existing = merged[fingerprint]?.count ?? 0
            merged[fingerprint] = (entry.signal, max(existing, entry.count))
        }

        return merged.values
            .flatMap { Array(repeating: $0.signal, count: $0.count) }
            .sorted { $0.timestamp < $1.timestamp }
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
