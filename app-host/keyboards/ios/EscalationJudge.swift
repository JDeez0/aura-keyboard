//
//  EscalationJudge.swift
//  AuraKeyboard
//
//  ONE decision, one place: should Aura say something about what is being
//  typed right now?
//
//  WHY THIS REPLACES THE OLD CHAIN. Flagging was a queue of nine gates over a
//  single content score, and the founder's verdict after living with it was
//  that the parameters "don't end up being very meaningful in practicality"
//  and that Aura should "interject based on context, regardless of the other
//  parameters". The audit (2026-08-26) found he was describing a real
//  mechanism, not a mood:
//
//    * The interview compiles its answers with `.all` — harsh AND long AND
//      late. A furious 40-word text at 2pm satisfied one condition of three
//      and was silently discarded before the content score was ever compared
//      to anything.
//    * The harshness bar was applied TWICE: once as the rule's own condition
//      (default 0.85) and again as the nudge threshold. Two bars, one signal,
//      and the higher one always won.
//    * Everything was ANDed, so circumstance could VETO content but content
//      could never override circumstance — exactly backwards for a product
//      whose whole subject is what the message says.
//
//  THE NEW SHAPE. Content is the detector. Everything else moves the bar:
//
//      bar = base − relief(context) + feedbackBias,  floored
//      interject  ⇔  score ≥ bar   OR   score ≥ overrideThreshold
//
//  Context can make Aura MORE willing to speak (a long message typed at 2am
//  while the user keeps deleting) and can never make it refuse. That single
//  sign change is the founder's sentence, implemented. The user's own rule is
//  still read — it is how we know WHICH context matters to THIS person — but
//  as relief, not as a veto.
//
//  WHAT STILL STOPS EVERYTHING. The safety suppressions (crisis, non-English,
//  you-did-not-type-this, password/URL/card fields) remain absolute gates
//  ABOVE this file, in SuppressionGates, where they belong: they are about
//  whether Aura may look at all, not about how sure it is.
//
//  THE BACKEND SEAM. `JudgeBackend` is the whole point of the file's shape.
//  Today the backend is the shipped classifier (`ClassifierJudgeBackend`).
//  The gh#256 spike proved a keyboard extension can reach Apple's on-device
//  model, so `FoundationModelsJudgeBackend` can drop in behind the same
//  protocol on eligible hardware — with the user's own interview words as its
//  rubric — without moving a single line of policy. The policy below is what
//  Aura believes; the backend is only who it asks.
//
//  PURE SWIFT — no UIKit, Linux-tested.
//

import Foundation
#if canImport(AuraSignalKit)
import AuraSignalKit
#endif

// MARK: - When

/// The two moments Aura is allowed to speak, and they are not the same
/// decision.
public enum JudgeMoment: Equatable, Sendable {
    /// Mid-draft, at a word or sentence boundary. Cheap, repeatable, and
    /// early enough to matter — but it must not chatter, so it wants
    /// corroboration before it speaks.
    case drafting
    /// The send gesture. The last moment that exists, so a miss here is
    /// final: no streak is required and the bar comes down.
    case sending
}

// MARK: - In

public struct JudgeInput: Equatable, Sendable {
    /// The classifier's calibrated probability for the draft.
    public var contentScore: Double
    /// False when the model saw too little to have an opinion (its own
    /// declared evidence floor). A judge with no evidence stays quiet.
    public var hasEnoughEvidence: Bool
    /// Length, hour, day, correction rate, compose duration — the same
    /// `Evidence` the rule language reads.
    public var evidence: Evidence
    /// The user's own words, matched in-process.
    public var matchedKeywordCue: Bool
    public var moment: JudgeMoment
    /// What this person's ordinary writing scores at their chosen
    /// interruption budget (`ScoreBaseline`). Only ever raises the bar.
    public var personalFloor: Double?
    /// What they told the interview. Read for WHICH context matters to them,
    /// never as a veto. Nil when they have not answered it.
    public var rule: FlagRule?
    /// The running "not this time" / "helpful" adjustment.
    public var feedbackBias: Double

    public init(contentScore: Double,
                hasEnoughEvidence: Bool = true,
                evidence: Evidence = Evidence(),
                matchedKeywordCue: Bool = false,
                moment: JudgeMoment = .drafting,
                personalFloor: Double? = nil,
                rule: FlagRule? = nil,
                feedbackBias: Double = 0) {
        self.contentScore = contentScore
        self.hasEnoughEvidence = hasEnoughEvidence
        self.evidence = evidence
        self.matchedKeywordCue = matchedKeywordCue
        self.moment = moment
        self.personalFloor = personalFloor
        self.rule = rule
        self.feedbackBias = feedbackBias
    }
}

// MARK: - Out

public struct JudgeVerdict: Equatable, Sendable {

    /// Why the judge said what it said. Kept for the on-device stage tracer
    /// and for tests; never logged with any text attached.
    public enum Reason: String, Equatable, Sendable {
        /// The score cleared the bar the context produced.
        case clearedBar
        /// The score was so high that no amount of quiet context mattered —
        /// the founder's "regardless of the other parameters" clause.
        case contentOverride
        /// Below the bar.
        case belowBar
        /// The model had too little to judge.
        case noEvidence
    }

    public var interject: Bool
    public var reason: Reason
    /// The comparison point actually used, for the tracer.
    public var bar: Double
    /// How far over (or under) the bar the score landed. The card can use
    /// this later to choose between a gentle and a firmer prompt; nothing
    /// reads it today, and it is a number, not text.
    public var margin: Double
    /// Whether this verdict still wants corroboration before it is shown.
    /// False at the send moment: there is no next sample.
    public var requiresStreak: Bool

    public init(interject: Bool, reason: Reason, bar: Double,
                margin: Double, requiresStreak: Bool) {
        self.interject = interject
        self.reason = reason
        self.bar = bar
        self.margin = margin
        self.requiresStreak = requiresStreak
    }
}

// MARK: - Who gets asked

/// The seam between "how sure are we" and "what do we do about it".
///
/// Implementations must be cheap enough to run at a word boundary and must
/// never retain the text they are given.
public protocol JudgeBackend {
    /// A score in 0...1, and whether the backend had enough to say anything.
    func score(draft: String) -> (score: Double, hasEnoughEvidence: Bool)
}

// MARK: - The policy

public enum EscalationJudge {

    // MARK: Tunables
    //
    // All of these sit in the band of the two modulators that already
    // shipped (`NudgePolicy.longMessageDelta` 0.05, `keywordCueDelta` 0.10)
    // and are deliberately small: the bar moves by fractions of the distance
    // between "quiet" and "certain", never by the whole of it. The eval
    // harness and device testing set the final values; these are starting
    // points chosen to under-fire.

    /// The bar can never fall below this, whatever the context says. Same
    /// value and same reasoning as `NudgePolicy.thresholdFloor`: a keyboard
    /// that can be talked down to nagging is worse than one that misses.
    public static var absoluteFloor = 0.60

    /// A score at or above this interjects no matter what — no rule, no
    /// budget, no quiet context. This IS "regardless of the other
    /// parameters", bounded: the model has to be nearly certain, and the
    /// safety gates above still apply.
    public static var overrideThreshold = 0.95

    /// Relief for each contextual condition the user named that is TRUE
    /// right now. Sized by how much the signal actually predicts, and by how
    /// deliberate the user's choice of it was.
    public static var reliefMessageLength = 0.05
    public static var reliefHourOfDay = 0.06
    public static var reliefDayOfWeek = 0.03
    public static var reliefCorrectionRate = 0.05
    public static var reliefComposeDuration = 0.05
    public static var reliefKeywordCue = 0.10

    /// Total relief from context, capped. Without a cap, someone who named
    /// four signals would have a bar 0.19 lower on a Friday night, which is
    /// how a modulator quietly becomes a detector.
    public static var maximumContextRelief = 0.12

    /// Extra willingness at the send gesture. This is the last moment that
    /// exists; a miss here is not "we will catch it on the next sample", it
    /// is a message that is gone.
    public static var sendMomentRelief = 0.05

    /// How high the feedback bias may push the bar. The user saying "not
    /// this time" repeatedly must be able to quiet Aura substantially —
    /// without ever being able to silence it past the override band, which
    /// is the one thing they cannot switch off by accident.
    public static var maximumFeedbackBias = 0.15

    // MARK: The call

    /// The whole decision.
    ///
    /// - Parameters:
    ///   - input: the draft's score plus everything known about the moment.
    ///   - baseThreshold: the user's chosen sensitivity — ONE bar, from the
    ///     host config, already floored by `NudgePolicy`. The old design
    ///     compared the same score against this AND against the rule's own
    ///     hostility condition; there is now exactly one.
    public static func judge(_ input: JudgeInput, baseThreshold: Double) -> JudgeVerdict {
        guard input.hasEnoughEvidence, input.contentScore.isFinite else {
            return JudgeVerdict(interject: false, reason: .noEvidence,
                                bar: baseThreshold, margin: 0, requiresStreak: false)
        }

        // The override band is checked FIRST and against the raw score, so no
        // amount of bias, budget or quiet context can suppress it.
        if input.contentScore >= overrideThreshold {
            return JudgeVerdict(interject: true, reason: .contentOverride,
                                bar: overrideThreshold,
                                margin: input.contentScore - overrideThreshold,
                                requiresStreak: false)
        }

        let relief = contextRelief(for: input)
        var bar = baseThreshold - relief + min(max(0, input.feedbackBias), maximumFeedbackBias)
        if input.moment == .sending { bar -= sendMomentRelief }
        // The personal floor and the absolute floor both only ever RAISE the
        // bar, and are applied last so nothing below can undercut them.
        bar = max(bar, absoluteFloor)
        if let personal = input.personalFloor, personal.isFinite {
            bar = max(bar, personal)
        }

        let interject = input.contentScore >= bar
        return JudgeVerdict(interject: interject,
                            reason: interject ? .clearedBar : .belowBar,
                            bar: bar,
                            margin: input.contentScore - bar,
                            // At the send gesture there is no next sample to
                            // corroborate with, so the verdict stands alone.
                            requiresStreak: input.moment == .drafting)
    }

    /// How much the moment's context lowers the bar.
    ///
    /// Reads the user's rule for WHICH signals they said matter, then checks
    /// those against the evidence. A condition that is false contributes
    /// NOTHING — it does not subtract, and it certainly does not veto. That
    /// asymmetry is the entire redesign.
    ///
    /// With no rule (interview unanswered) the generic modulators still
    /// apply, so the keyboard is useful before anyone has configured it.
    static func contextRelief(for input: JudgeInput) -> Double {
        var relief = 0.0

        // The user's own cue words are the strongest contextual signal there
        // is — they wrote them — and are independent of the rule tree.
        if input.matchedKeywordCue { relief += reliefKeywordCue }

        var counted: Set<SignalKind> = []
        if let rule = input.rule {
            for condition in conditions(in: rule) {
                // Hostility is the DETECTOR, not context. Its threshold used
                // to be a second gate on the same number the judge is
                // already comparing; reading it here would restore exactly
                // the double bar this design removes.
                guard condition.signal != .hostility else { continue }
                guard !counted.contains(condition.signal) else { continue }
                guard condition.evaluate(input.evidence) == .yes else { continue }
                counted.insert(condition.signal)
                relief += reliefFor(condition.signal)
            }
        } else {
            // No rule: the two modulators that shipped before any of this,
            // kept so an unconfigured keyboard behaves as it always did.
            if let length = input.evidence.value(.messageLength, .absolute),
               length > Double(NudgePolicy.longMessageCharacters) {
                relief += reliefMessageLength
            }
        }

        return min(relief, maximumContextRelief + reliefKeywordCue)
    }

    static func reliefFor(_ signal: SignalKind) -> Double {
        switch signal {
        case .messageLength:   return reliefMessageLength
        case .hourOfDay:       return reliefHourOfDay
        case .dayOfWeek:       return reliefDayOfWeek
        case .correctionRate:  return reliefCorrectionRate
        case .composeDuration: return reliefComposeDuration
        case .hostility:       return 0
        }
    }

    /// Every condition in the tree, ignoring its boolean structure.
    ///
    /// Deliberate: the structure is what made circumstance able to veto
    /// content, and it is the part being retired. What survives is the LIST
    /// of things this person said are true when it happens — which is the
    /// useful half of what they told us, and the half that generalises.
    ///
    /// `.not` is unwrapped rather than inverted: a negated condition still
    /// names a signal the person cares about, and treating "not late" as
    /// evidence FOR interjecting would be worse than treating it as noise.
    /// Nothing the interview compiles produces `.not` today.
    static func conditions(in rule: FlagRule) -> [Condition] {
        switch rule {
        case .when(let condition):     return [condition]
        case .all(let rules), .any(let rules):
            return rules.flatMap { conditions(in: $0) }
        case .not(let inner):          return conditions(in: inner)
        }
    }
}

// MARK: - Feedback

/// The two taps on the reflect card, as one bounded number.
///
/// WHY A SINGLE OFFSET AND NOT A MODEL. What the user is telling us is "that
/// one was wrong", and the only honest thing to do with a handful of those is
/// move the bar. A per-message record of what they dismissed would be a log
/// of the messages Aura interrupted — which is a record of the user's worst
/// moments, and exactly what this product refuses to keep. One number carries
/// no content and cannot be inverted into one.
///
/// ASYMMETRIC ON PURPOSE. "Not this time" moves the bar twice as far as
/// "helpful" moves it back, and the offset is clamped at zero from below: the
/// user can always make Aura quieter, and can never accidentally make it
/// louder than the bar they chose. Same principle as `ScoreBaseline`.
public struct NudgeFeedbackBias: Codable, Equatable, Sendable {

    public static let maximum = EscalationJudge.maximumFeedbackBias
    public static let notThisTimeStep = 0.03
    public static let helpfulStep = 0.015

    public private(set) var offset: Double

    public init(offset: Double = 0) {
        self.offset = min(max(0, offset), NudgeFeedbackBias.maximum)
    }

    /// "Not this time" — raise the bar a little.
    public mutating func recordNotThisTime() {
        offset = min(NudgeFeedbackBias.maximum, offset + NudgeFeedbackBias.notThisTimeStep)
    }

    /// "Helpful" — give a little of it back, never below the chosen bar.
    public mutating func recordHelpful() {
        offset = max(0, offset - NudgeFeedbackBias.helpfulStep)
    }
}
