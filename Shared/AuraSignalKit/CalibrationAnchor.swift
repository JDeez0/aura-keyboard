//
//  CalibrationAnchor.swift
//  AuraKeyboard
//
//  Remember what a message MEASURED, and forget what it said.
//
//  THE QUESTION AND THE BETTER ANSWER
//  ----------------------------------
//  I asked the founder whether Aura should keep the messages a user pastes
//  during setup, so a slider moved months later could re-derive its threshold —
//  and framed it as a privacy trade. He answered, 2026-08-15:
//
//      "wouldnt it be possible to just quantify the thresholds so you can
//       remember the intensity and lets the slider work indefinitely while
//       still not saving the messages that the user provided?"
//
//  Yes, and it dissolves the trade rather than balancing it. The text is only
//  ever needed once, at the instant it is pasted, to produce numbers. After that
//  it is dead weight that happens to be the most sensitive data in the app.
//
//  OPTIONS CONSIDERED
//  ------------------
//  1. Keep the text. Re-derivable forever, and stores a user's worst messages
//     indefinitely to enable a slider. Rejected — the capability is not worth
//     the liability, and it is the one kind of data this product promises not
//     to hold.
//  2. Keep only the final threshold (what shipped before this file). Nothing can
//     be re-derived: change the frequency budget and the threshold is stale with
//     no way to recompute it, so the user is asked to paste their examples again.
//  3. Keep the scores per signal. The founder's suggestion. Sufficient, small.
//  4. Keep the whole `Evidence` per example — every signal measured at paste
//     time, not just the one being calibrated. CHOSEN, because it costs a few
//     more doubles and buys two things option 3 cannot:
//       * a signal ADDED to the rule later can still be calibrated against the
//         examples already given, instead of asking for them again;
//       * the settings screen can answer "what does moving this slider do to
//         the messages I told you about" — see `catches(_:)`. A slider whose
//         consequences are invisible is a slider people are right not to touch.
//
//  WHAT CANNOT BE SOLVED BY STORING NUMBERS
//  ----------------------------------------
//  Model-derived signals drift. A hostility score of 0.94 under one model is not
//  0.94 under the next, so an anchor recorded before a model update is not
//  comparable after one, and silently reusing it would move everybody's
//  threshold without telling them. `modelVersion` records which model produced
//  the score, and `isStale(against:)` says so; the honest response is to ask the
//  user to re-check, not to pretend.
//
//  Signals with no model do not have this problem at all. Message length is an
//  integer measured the same way forever, which is why `Evidence` stores the raw
//  length alongside the derived unusualness — the raw value can be re-expressed
//  against a NEW baseline as the user's writing changes, and stays meaningful
//  when the derived one no longer is.
//

import Foundation

/// One message the user called out, reduced to what it measured.
///
/// There is deliberately no field on this type that can hold message text, and
/// a test asserts it — the guarantee is structural rather than a promise in a
/// comment.
public struct CalibrationAnchor: Codable, Equatable, Sendable {
    /// Every signal measured at the moment it was pasted.
    public var evidence: Evidence
    /// Which model produced the model-derived entries.
    public var modelVersion: String
    /// When it was captured, for showing the user how old their setup is.
    public var capturedAt: Date

    public init(evidence: Evidence, modelVersion: String, capturedAt: Date) {
        self.evidence = evidence
        self.modelVersion = modelVersion
        self.capturedAt = capturedAt
    }

    /// True when this anchor's model-derived numbers can no longer be trusted.
    ///
    /// Only matters for signals a model produced. An anchor holding nothing but
    /// length and time is never stale, because nothing about how those are
    /// measured has changed.
    public func isStale(against currentModel: String) -> Bool {
        guard modelVersion != currentModel else { return false }
        return !evidence.absolute.keys.filter(\.isModelDerived).isEmpty
    }
}

extension SignalKind {
    /// Whether Aura can ever say "unusual FOR YOU" about this signal.
    ///
    /// Only message length can. It is the one signal with a baseline anywhere in
    /// the product (`PersonalBaseline`, filled from completed messages in the
    /// keyboard), and a personal threshold without a baseline behind it is not a
    /// stricter rule or a looser one — it is a condition that can never be
    /// evaluated, because the keyboard has no number to compare against. The
    /// rule language reads that as `unknown`, `all` turns one unknown into an
    /// unknown, and the rule silently never fires.
    ///
    /// That is not hypothetical: harshness defaulted to the personal scale and
    /// this is why no nudge ever appeared. Anything that builds a `Watch`
    /// consults this, so an unanswerable condition cannot be constructed.
    public var hasPersonalBaseline: Bool {
        switch self {
        case .messageLength: return true
        case .hostility, .hourOfDay, .dayOfWeek, .correctionRate, .composeDuration: return false
        }
    }

    /// Whether a model produces this signal, and therefore whether its stored
    /// values expire when the model changes.
    public var isModelDerived: Bool {
        switch self {
        case .hostility: return true
        case .messageLength, .hourOfDay, .dayOfWeek,
             .correctionRate, .composeDuration: return false
        }
    }
}

/// The set of examples a user gave, and the questions it can answer later.
public struct CalibrationAnchors: Codable, Equatable, Sendable {

    public private(set) var anchors: [CalibrationAnchor]

    /// Enough to place a threshold, few enough not to be a chore. Beyond this
    /// the oldest are dropped: someone re-doing their setup means the new
    /// examples describe them better than the old ones.
    public static let capacity = 12

    public init(anchors: [CalibrationAnchor] = []) {
        self.anchors = Array(anchors.suffix(Self.capacity))
    }

    public var isEmpty: Bool { anchors.isEmpty }
    public var count: Int { anchors.count }

    public mutating func add(_ anchor: CalibrationAnchor) {
        anchors.append(anchor)
        if anchors.count > Self.capacity { anchors.removeFirst(anchors.count - Self.capacity) }
    }

    /// The stored values of one signal, for re-deriving a threshold.
    public func values(of signal: SignalKind, _ scale: Scale = .absolute) -> [Double] {
        anchors.compactMap { $0.evidence.value(signal, scale) }
    }

    /// Re-derive a threshold. This is the whole point: the frequency budget can
    /// change, the user's ordinary writing can change, and the threshold follows
    /// — with no text kept and nothing to ask the user again.
    public func threshold(for signal: SignalKind,
                          scale: Scale = .absolute,
                          ordinary: [Double] = [],
                          budget: Interview.Budget) -> PersonalCalibration.Result? {
        let called = values(of: signal, scale)
        guard !called.isEmpty else { return nil }
        return PersonalCalibration.threshold(regretted: called, ordinary: ordinary, budget: budget)
    }

    /// How many of the user's own called-out messages a rule would still catch.
    ///
    /// What makes a slider safe to touch. Settings can say "moving this would
    /// stop catching 2 of the 5 messages you told me about" instead of moving a
    /// number whose consequences are invisible.
    public func catches(_ rule: FlagRule) -> Int {
        anchors.filter { rule.fires($0.evidence) }.count
    }

    /// The anchors a rule would MISS, for showing which ones and when.
    public func missed(by rule: FlagRule) -> [CalibrationAnchor] {
        anchors.filter { !rule.fires($0.evidence) }
    }

    /// Anchors whose model-derived numbers have expired.
    public func stale(against currentModel: String) -> [CalibrationAnchor] {
        anchors.filter { $0.isStale(against: currentModel) }
    }

    /// Re-express every stored raw length against a fresh baseline.
    ///
    /// The reason raw values are kept beside derived ones. As someone's writing
    /// changes, "long for me" changes with it, and an anchor recorded a year ago
    /// still lands in the right place — without the text, and without asking.
    public func reindexed(against baseline: PersonalBaseline) -> CalibrationAnchors {
        CalibrationAnchors(anchors: anchors.map { anchor in
            var updated = anchor
            if let raw = anchor.evidence.absolute[.messageLength],
               let z = baseline.unusualness(of: Int(raw)) {
                updated.evidence.personal[.messageLength] = z
            }
            return updated
        })
    }
}

// MARK: - Evidence storage

/// Encoded as `{"absolute": {"hostility": 0.94}, ...}` rather than through the
/// default dictionary conformance, which emits an array of alternating keys and
/// values for a non-String key type — unreadable in a file a person may inspect,
/// and brittle. Unknown signal names are ignored on read so an anchor written by
/// a newer build loads in an older one minus the signals it does not have.
extension Evidence: Codable {
    private enum CodingKeys: String, CodingKey { case absolute, personal }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ key: CodingKeys) -> [SignalKind: Double] {
            guard let raw = try? box.decode([String: Double].self, forKey: key) else { return [:] }
            return raw.reduce(into: [:]) { out, pair in
                if let signal = SignalKind(rawValue: pair.key) { out[signal] = pair.value }
            }
        }
        self.init(absolute: read(.absolute), personal: read(.personal))
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(Dictionary(uniqueKeysWithValues: absolute.map { ($0.rawValue, $1) }),
                       forKey: .absolute)
        try box.encode(Dictionary(uniqueKeysWithValues: personal.map { ($0.rawValue, $1) }),
                       forKey: .personal)
    }
}
