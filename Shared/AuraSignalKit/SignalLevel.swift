//
//  SignalLevel.swift
//  AuraSignalKit — the one module both the host app and the keyboard extension link.
//
//  THE COARSE VOCABULARY THAT REPLACED `escalationScore: Double` AND
//  `messageLengthSnapshot: Int`.
//  ---------------------------------------------------------------------------------
//  `docs/audits/privacy-security-audit.md` findings B1 and B2. The short version:
//
//    B1 — the score is a deterministic function of the typed words against a model
//         shipped in the bundle in plaintext, sampled every few seconds over a *growing*
//         buffer. Consecutive scores over nested prefixes are a subset-selection problem
//         over a known dictionary, not an opaque number. `planning/02-architecture.md`
//         §3.2's "reconstructing the user's words from these is impossible" was false.
//    B2 — a per-sample character count, written on a timer, is a typing-cadence series.
//         The keystroke-dynamics literature treats that as a biometric.
//
//  A 64-bit real carries ~50 bits per sample. A four-case enum carries two. That is the
//  whole fix, and it costs the product nothing, because the product never *uses* the
//  score for anything except comparing it to a threshold.
//
//  PORTED FROM ANDROID, WHICH BUILT IT FIRST
//  ---------------------------------------------------------------------------------
//  `android/app/core/src/main/kotlin/com/jasper/aura/core/signal/AuraSignal.kt` is the
//  specification for this file. The band edges, the bucket boundaries, the 15-minute
//  timestamp granularity and the "quantise at the write site" rule are all copied from
//  it rather than re-derived, because the point of the exercise is that the two platforms
//  agree. Divergences are called out inline; there are two, both about `ruleID`/naming,
//  and neither changes a boundary.
//

import Foundation

// MARK: - Escalation bands

/// The escalation bands. **Four cases, where the audit text says three.**
///
/// The audit's B1 resolution prescribes a 3-case enum. Three bands cannot express the
/// product's three user-selectable sensitivities: `Sensitivity` (host app,
/// `Core/Models/Trigger.swift`) has thresholds 0.85 / 0.70 / 0.55, and telling "above the
/// strict bar" from "above the balanced bar" from "above the gentle bar" needs four bands
/// — below all three, and above each of the three.
///
/// So the quantisation is pinned to **exactly the product's own decision boundaries and no
/// finer**. That is the strongest form of the audit's own argument rather than a weakening
/// of it: the stored value reveals nothing that the user's own sensitivity setting does not
/// already determine. Two bits per event instead of the audit's ~1.6, against ~50 for a
/// `Double`.
///
/// **Changing `Sensitivity`'s thresholds means changing these band edges.**
/// `RuleEvaluationTests.testBandEdgesMatchSensitivityThresholds` fails if they drift apart.
/// (`Sensitivity` lives in the host app target and cannot be referenced from here, which is
/// why the constant is declared twice and pinned by a test rather than shared.)
public enum SignalLevel: String, Codable, Sendable, Hashable, CaseIterable, Comparable {

    /// Below every sensitivity threshold. No rule can fire on this.
    case calm

    /// At or above the "Watchful" (strict) threshold, below "Balanced".
    case watchful

    /// At or above the "Balanced" threshold, below "Gentle".
    case elevated

    /// At or above the "Gentle" threshold — clearly heated by every setting.
    case high

    /// Lowest calibrated probability that lands in this band. `nil` for `.calm`, which is
    /// the open-below band.
    ///
    /// These are `Sensitivity.strict/.balanced/.gentle.threshold`, in that order.
    public var lowerBound: Double? {
        switch self {
        case .calm:     return nil
        case .watchful: return 0.55
        case .elevated: return 0.78  // Must match Sensitivity.balanced.threshold
        case .high:     return 0.85
        }
    }

    /// Ordering, so `signal.level >= rule.minimumLevel` reads the way it means.
    /// Declared explicitly rather than derived from `allCases.firstIndex`, which would be
    /// O(n) inside every comparison in the evaluator's inner filter.
    public var rank: Int {
        switch self {
        case .calm:     return 0
        case .watchful: return 1
        case .elevated: return 2
        case .high:     return 3
        }
    }

    public static func < (lhs: SignalLevel, rhs: SignalLevel) -> Bool { lhs.rank < rhs.rank }

    /// Quantise a calibrated probability.
    ///
    /// **Call this in the keyboard extension, on the value that never leaves memory.** The
    /// `Double` argument must not be stored, logged, or written to the App Group by the
    /// caller — the whole point is that the precise probability dies in the process that
    /// computed it.
    ///
    /// A non-finite score is `.calm`, not a crash and not a default-fire: silence is always
    /// the safe direction for a classifier that has malfunctioned.
    public init(quantising probability: Double) {
        guard probability.isFinite else { self = .calm; return }
        if probability >= 0.85 { self = .high }
        else if probability >= 0.78 { self = .elevated }  // Must match Sensitivity.balanced.threshold
        else if probability >= 0.55 { self = .watchful }
        else { self = .calm }
    }

    /// The band a rule expressed as a `Double` threshold has to be compared against.
    ///
    /// Returns the **lowest band whose lower edge is at or above `threshold`** — i.e. it
    /// rounds the user's bar *up* to the next representable one. Rounding up rather than
    /// down is not arbitrary: `Core/Models/Trigger.swift` states the product's bias
    /// explicitly ("a missed nudge costs nothing, a false lockout costs trust"), so where
    /// the quantised signal cannot honour a threshold exactly, it must err strict.
    ///
    /// For the three thresholds that actually ship this is exact and lossless:
    ///
    ///     0.55 (Watchful) → .watchful      0.78 (Balanced) → .elevated
    ///     0.85 (Gentle)   → .high          0.00            → .calm  (everything fires)
    ///
    /// It is lossy only for `Trigger.thresholdOverride`, an advanced escape hatch with no
    /// UI in the app today (grep: the only non-test writer is `Fixture.trigger`). An
    /// override of 0.62 is honoured as 0.78; an override above 0.85 is honoured as 0.85,
    /// because the signal has no band above that. Android resolved this by making the
    /// override a `SignalLevel?` outright — see the ISSUES section of the port report.
    public static func atLeast(forThreshold threshold: Double) -> SignalLevel {
        guard threshold.isFinite, threshold > 0 else { return .calm }
        for level in [SignalLevel.watchful, .elevated, .high] where (level.lowerBound ?? 0) >= threshold {
            return level
        }
        return .high
    }
}

// MARK: - Message length, bucketed

/// Message length, bucketed.
///
/// B2: a per-sample character count is fine-grained enough to be a typing-cadence series.
/// Three buckets are all the product uses — `Trigger.minimumMessageLength` is a floor,
/// never an exact comparison, and nothing else reads the number.
///
/// Boundaries copied from Android's `LengthBucket`, and they are not arbitrary either:
/// 60 is `Trigger`'s default `minimumMessageLength`, and 200 is the length the starter
/// rule ("Long, heated messages") is about.
public enum LengthBucket: String, Codable, Sendable, Hashable, CaseIterable, Comparable {

    /// Under 60 characters. Below the default trigger floor.
    case short

    /// 60–199 characters.
    case medium

    /// 200 characters or more — the "long, heated message" the starter rule is about.
    case long

    /// Fewest characters that land in this bucket.
    public var lowerBound: Int {
        switch self {
        case .short:  return 0
        case .medium: return 60
        case .long:   return 200
        }
    }

    public var rank: Int {
        switch self {
        case .short:  return 0
        case .medium: return 1
        case .long:   return 2
        }
    }

    public static func < (lhs: LengthBucket, rhs: LengthBucket) -> Bool { lhs.rank < rhs.rank }

    /// Bucket a character count. Call this at the write site, on the count that never
    /// leaves the keyboard process.
    public init(containing characterCount: Int) {
        if characterCount >= 200 { self = .long }
        else if characterCount >= 60 { self = .medium }
        else { self = .short }
    }

    /// The bucket a rule expressed as an exact character floor has to be compared against.
    ///
    /// Same rounding rule and same justification as `SignalLevel.atLeast(forThreshold:)`:
    /// the **lowest bucket whose lower boundary is at or above the floor**, so a rule can
    /// never fire on less evidence than the user asked for.
    ///
    /// This reproduces Android's hand-picked values from iOS's existing numbers, which is
    /// the check that the rounding direction is the intended one:
    ///
    ///     Trigger default   60  → .medium    == Android `Trigger.minimumLength` default
    ///     starter rule     120  → .long      == Android `Rule.starter`'s `LengthBucket.LONG`
    /// A floor of 1–59 therefore rounds up to `.medium`: `.short` spans 0–59 and the bucket
    /// cannot distinguish 30 characters from 0, so admitting it would be admitting less
    /// evidence than the rule asked for. No shipping configuration uses a floor in that
    /// range (`Trigger`'s default is 60 and the starter rule's is 120).
    public static func atLeast(forMinimumCharacters floor: Int) -> LengthBucket {
        for bucket in LengthBucket.allCases where bucket.lowerBound >= floor {
            return bucket
        }
        return .long
    }
}
