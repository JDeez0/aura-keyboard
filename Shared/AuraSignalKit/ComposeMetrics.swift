//
//  ComposeMetrics.swift
//  AuraSignalKit
//
//  How this message is being written, as opposed to what it says.
//
//  The rule language can ask how much someone is deleting and retyping, and how
//  long they have been at it — the signals a drunk-texting rule is built from,
//  where content and length are both irrelevant. Nothing was measuring them.
//
//  NOT typing speed, and not any other rate with time in the denominator. See
//  the note on `typingSpeed`'s removal below.
//
//  `AuthorshipLedger` looked like the place, and is not: it decrements on delete
//  precisely so that typing and then deleting nets to zero (its own comment
//  explains why — otherwise pasting someone else's message inherits a perfect
//  authorship score). A counter that cancels out is exactly wrong for measuring
//  corrections, where the deleting IS the signal.
//
//  So this counts separately, per message, and resets when the message is sent.
//
//  PRIVACY
//  -------
//  Counts and durations. No characters, no content, nothing about WHICH keys —
//  "23 characters, 6 deletions, 41 seconds" describes a person's motor control
//  and says nothing about what they wrote.
//

import Foundation

public struct ComposeMetrics: Equatable, Sendable {

    /// When the first character of the current message was typed.
    public private(set) var startedAt: Date?
    /// Characters inserted, including ones later deleted. Not a length — the
    /// EFFORT, which is what a per-character rate needs as its denominator.
    public private(set) var insertions: Int = 0
    /// Individual delete-backward events, never decremented.
    public private(set) var deletions: Int = 0
    /// Last keystroke, so a paused message does not accumulate duration forever.
    public private(set) var lastKeystrokeAt: Date?

    public init() {}

    public mutating func recordInsertion(count: Int = 1, at now: Date) {
        guard count > 0 else { return }
        if startedAt == nil { startedAt = now }
        insertions += count
        lastKeystrokeAt = now
    }

    public mutating func recordDeletion(at now: Date) {
        if startedAt == nil { startedAt = now }
        deletions += 1
        lastKeystrokeAt = now
    }

    /// A new message. Called when the field empties or focus moves.
    public mutating func reset() {
        self = ComposeMetrics()
    }

    /// Seconds from the first keystroke to the last.
    ///
    /// Measured to the LAST keystroke rather than to now, so a message left open
    /// on a locked phone does not grow a duration of hours and trip a rule about
    /// labouring over something. The signal is time spent writing, not elapsed.
    public func composeDuration(now: Date) -> TimeInterval? {
        guard let startedAt, let lastKeystrokeAt else { return nil }
        return max(0, lastKeystrokeAt.timeIntervalSince(startedAt))
    }

    /// A floor of activity, below which a rate is noise: two characters in a
    /// burst is an arbitrarily large ratio, and a rule should not trigger on
    /// "hi". Nil is the honest answer, and the rule language treats it as
    /// unknown rather than as false.
    public static let minimumInsertionsForRate = 12

    // There is deliberately no `typingSpeed` here.
    //
    // It existed, briefly, as `insertions / composeDuration`. Characters per
    // second is keystroke timing, and both regimes that matter treat how a
    // person types — as distinct from what they write — as biometric data:
    // the EU AI Act's Prohibited Practices Guidelines ¶251 ("inferring emotions
    // from key stroke … IS based on biometric data"), and Washington RCW
    // 19.373.010(4)(b). Shipping it would have reclassified Aura as an
    // emotion-recognition system under Art. 3(39). planning/04-risk-register.md
    // rates that R30, existential, and pre-flight/03-privacy-posture.md states
    // it flatly: no keystroke dynamics, ever.
    //
    // An AGGREGATE rate looks milder than per-key flight times, and it is, but
    // it is the same category and the register's line is drawn at the category.
    // `composeDuration` above answers the product question this was reaching
    // for — "was this fired off in a heat" — using elapsed time alone, which
    // characterises the MOMENT rather than the person's motor control.
    //
    // scripts/privacy_guard.py PG010 fails the build if it comes back.

    /// Deletions per 100 characters typed.
    public func correctionRate() -> Double? {
        guard insertions >= Self.minimumInsertionsForRate else { return nil }
        return Double(deletions) / Double(insertions) * 100
    }
}
