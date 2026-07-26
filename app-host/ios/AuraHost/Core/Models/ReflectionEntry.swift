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

/// The derived context that led to an intervention. Numbers only.
struct SignalDigest: Codable, Sendable, Hashable {
    /// Highest score in the burst that fired the rule.
    var peakScore: Double
    /// How many elevated samples were in the burst.
    var sampleCount: Int
    /// Length of the keyboard's buffer at the peak sample. A count, not content.
    var messageLengthAtPeak: Int
    /// Which classifier produced it.
    var source: SignalSourceTag
    /// Local hour 0–23, for the insights histogram.
    var hourOfDay: Int

    init(peakScore: Double, sampleCount: Int, messageLengthAtPeak: Int, source: SignalSourceTag, hourOfDay: Int) {
        self.peakScore = min(max(peakScore.isFinite ? peakScore : 0, 0), 1)
        self.sampleCount = max(0, sampleCount)
        self.messageLengthAtPeak = max(0, messageLengthAtPeak)
        self.source = source
        self.hourOfDay = min(max(hourOfDay, 0), 23)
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
