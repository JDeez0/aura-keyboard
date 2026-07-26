//
//  ReflectionEntry.swift
//  AuraHost — Core/Models
//
//  "Reflection history — derived signals + the user's own text only. Never raw typed text."
//
//  Every field below is either a number, a date, an opaque identifier, or a
//  `UserAuthoredText` (which by construction can only come from Aura's own UI or Aura's
//  own copy). There is no field that could hold a message the user typed in another app,
//  and `PrivacyInvariantTests` fails the build if one is added.
//

import Foundation
import AuraSignalKit

/// One turn of the reflection conversation.
struct ReflectionMessage: Codable, Sendable, Hashable, Identifiable {

    enum Speaker: String, Codable, Sendable {
        case aura
        case user
    }

    var id: UUID
    var speaker: Speaker
    var text: UserAuthoredText
    var at: Date

    init(id: UUID = UUID(), speaker: Speaker, text: UserAuthoredText, at: Date) {
        self.id = id
        self.speaker = speaker
        self.text = text
        self.at = at
    }
}

/// The derived context that led to an intervention. Closed enums and small counts only.
///
/// This is the **persisted** half of the privacy audit's B1/B2. `AuraSignal` is a rolling
/// 64-entry buffer that the keyboard overwrites within a minute; a `SignalDigest` is
/// written into the reflection journal and kept until the user deletes it. So the audit's
/// note — *"peakScore persists the full real-valued score permanently"* — makes this the
/// longer-lived of the two leaks, and quantising the wire without quantising the digest
/// would have fixed the smaller half. `peakScore: Double` and `messageLengthAtPeak: Int`
/// are therefore gone in the same change, replaced by exactly the types the signal now
/// carries.
struct SignalDigest: Codable, Sendable, Hashable {
    /// Highest band reached in the burst that fired the rule.
    var peakLevel: SignalLevel
    /// How many elevated samples were in the burst.
    var sampleCount: Int
    /// How long the keyboard's buffer was at the peak sample, bucketed.
    var lengthBucketAtPeak: LengthBucket
    /// Which classifier produced it.
    var source: SignalSourceTag
    /// Local hour 0–23, for the insights histogram. The audit calls this out as the right
    /// instinct and the pattern to follow everywhere; the rest of this type now does.
    var hourOfDay: Int

    init(peakLevel: SignalLevel,
         sampleCount: Int,
         lengthBucketAtPeak: LengthBucket,
         source: SignalSourceTag,
         hourOfDay: Int) {
        self.peakLevel = peakLevel
        self.sampleCount = max(0, sampleCount)
        self.lengthBucketAtPeak = lengthBucketAtPeak
        self.source = source
        self.hourOfDay = min(max(hourOfDay, 0), 23)
    }
}

// MARK: - How the bands are said out loud

/// User-facing wording for the coarse signal vocabulary.
///
/// These live here, on the host side, rather than in `AuraSignalKit`: that module declares
/// the App Group wire format and nothing else, and product copy is not part of a wire
/// format. Both reflection engines and the reflection detail screen read them, so there is
/// one wording rather than three.
///
/// The wording is deliberately about the *rule*, not about the user. "Above the bar you
/// set" is a statement about a setting they chose; "you were very angry" would be a
/// statement about their mental state, which `MLXReflectionEngine`'s system prompt
/// explicitly forbids.
extension SignalLevel {
    var reflectionDescription: String {
        switch self {
        case .calm:     return "below every bar"
        case .watchful: return "above the earliest bar (Watchful)"
        case .elevated: return "above the middle bar (Balanced)"
        case .high:     return "above the highest bar (Gentle)"
        }
    }
}

extension LengthBucket {
    var reflectionDescription: String {
        switch self {
        case .short:  return "short (under 60 characters)"
        case .medium: return "medium (60–200 characters)"
        case .long:   return "long (over 200 characters)"
        }
    }
}

struct ReflectionEntry: Codable, Sendable, Hashable, Identifiable {

    var id: UUID
    var createdAt: Date

    /// Which rule fired. The name is snapshotted so history stays truthful after the
    /// user renames or deletes the rule.
    var ruleID: RuleID
    var ruleNameSnapshot: UserAuthoredText
    var triggerDescriptionSnapshot: UserAuthoredText

    var digest: SignalDigest
    var outcome: InterventionOutcome

    /// The conversation. Opens with Aura's message; the user's replies are appended.
    var transcript: [ReflectionMessage]

    /// A free-form note the user chose to write, in Aura's own UI.
    var userNote: UserAuthoredText?

    /// Set when the user tells Aura it got this one wrong. Feeds nothing automatic in
    /// v1 — it is a count on the Insights screen and a signal for beta triage.
    var markedAsMisfire: Bool

    init(
        id: UUID = UUID(),
        createdAt: Date,
        ruleID: RuleID,
        ruleNameSnapshot: UserAuthoredText,
        triggerDescriptionSnapshot: UserAuthoredText,
        digest: SignalDigest,
        outcome: InterventionOutcome,
        transcript: [ReflectionMessage] = [],
        userNote: UserAuthoredText? = nil,
        markedAsMisfire: Bool = false
    ) {
        self.id = id
        self.createdAt = createdAt
        self.ruleID = ruleID
        self.ruleNameSnapshot = ruleNameSnapshot
        self.triggerDescriptionSnapshot = triggerDescriptionSnapshot
        self.digest = digest
        self.outcome = outcome
        self.transcript = transcript
        self.userNote = userNote
        self.markedAsMisfire = markedAsMisfire
    }
}
