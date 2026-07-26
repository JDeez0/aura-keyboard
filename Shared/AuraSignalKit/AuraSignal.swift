//
//  AuraSignal.swift
//  AuraSignalKit — the one module both the host app and the keyboard extension link.
//
//  PROVENANCE AND WHY THIS FILE MOVED
//  ----------------------------------
//  `struct AuraSignal` used to be declared twice: once in
//  `app-host/keyboards/ios/SignalEmitter.swift` (loose: `ruleID: String`, no validation,
//  no unknown-key rejection) and once in `app-host/ios/AuraHost/Core/Models/AuraSignal.swift`
//  (strict). Two declarations of the *definition of what crosses a process boundary* drift
//  apart silently and then encode/decode mismatched formats — `scripts/privacy_guard.py`
//  PG009 exists to stop exactly that.
//
//  The host app's version was strictly stronger, so it is the one that survived: it
//  validates `ruleID` as a charset-capped slug, validates `appBundleID` as reverse-DNS,
//  rejects scores outside 0…1 and negative lengths, rejects unknown keys, and refuses
//  unknown schema versions. It is reproduced here with `public` added and ONE behavioural
//  change, called out below.
//
//  WIRE COMPATIBILITY — verified field by field against the emitter this replaces
//  -----------------------------------------------------------------------------
//    App Group id   group.com.jasper.aura        unchanged  (AuraWire.sharedContainerIdentifier)
//    defaults key   aura.recentSignals           unchanged  (AuraWire.recentSignalsKey)
//    container      JSON array, rewritten whole  unchanged
//    encoder        plain JSONEncoder()          unchanged  ⇒ Date is a Double of
//                                                timeIntervalSinceReferenceDate
//    wire keys      schemaVersion, timestamp, escalationScore, ruleID,
//                   messageLengthSnapshot, appBundleID          all six, unchanged
//
//  THE ONE CHANGE vs. the host app's file: `encode(to:)` now writes `schemaVersion`.
//  The host's comment claimed it omitted the key so that "a host-written fixture is
//  indistinguishable from a keyboard-written one" — but the keyboard has always written
//  `schemaVersion: 1`, so omitting it made host fixtures *distinguishable*, not identical.
//  Emitting it keeps this build byte-identical to what the previous keyboard emitted and
//  makes the host's stated goal actually true. Decoding is unchanged and still treats an
//  absent `schemaVersion` as 1, so payloads written by either older build still decode.
//
//  Decoding is *strict and fail-closed per signal*: a signal carrying a field this file
//  does not know about is rejected and counted, not silently ignored. That is the privacy
//  tripwire — if a future keyboard build ever starts emitting a text field, the host
//  refuses it and the rejection surfaces in Settings → Diagnostics rather than quietly
//  landing in the reflection journal.
//

import Foundation

// MARK: - Coding key that can name anything (needed to enumerate unknown keys)

public struct AnyCodingKey: CodingKey {
    public let stringValue: String
    public let intValue: Int?

    public init(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    public init?(intValue: Int) {
        self.intValue = intValue
        self.stringValue = String(intValue)
    }

    public static func key(_ name: String) -> AnyCodingKey { AnyCodingKey(stringValue: name) }
}

// MARK: - The signal

public struct AuraSignal: TextFreePayload, Hashable {

    /// Wire schema this build writes. Absent on the wire == 1 (payloads written by the
    /// host's own fixture helper predate versioning).
    public static let currentSchemaVersion = 1

    /// When the keyboard sampled. Not when the host ingested.
    public let timestamp: Date

    /// Content-based escalation score, finite, 0.0...1.0.
    ///
    /// This is the classifier's Platt-calibrated probability, unmodified. Contextual
    /// modulators (message length, the user's keyword cues) shift the *threshold* the
    /// keyboard compares against; they are deliberately NOT folded into this number,
    /// because adding a constant to a calibrated probability destroys the calibration
    /// and makes the host's own thresholds mean something different from the model's.
    public let escalationScore: Double

    /// What produced the score — classifier/model identity, e.g. `nb-v0`.
    /// (The keyboard calls this field `ruleID`; it has never held a *user* rule id.)
    public let source: SignalSourceTag

    /// Where the user was typing, when iOS makes that visible to a keyboard extension
    /// (it usually does not — expect `nil` in production).
    public let appBundleID: BundleIdentifier?

    /// Characters in the keyboard's in-RAM ring buffer at sample time. A count, not content.
    public let messageLength: Int

    public init(
        timestamp: Date,
        escalationScore: Double,
        source: SignalSourceTag,
        appBundleID: BundleIdentifier? = nil,
        messageLength: Int
    ) throws {
        guard escalationScore.isFinite, (0.0...1.0).contains(escalationScore) else {
            throw ValidationError.outOfRange(field: "escalationScore")
        }
        guard messageLength >= 0 else {
            throw ValidationError.outOfRange(field: "messageLength")
        }
        self.timestamp = timestamp
        self.escalationScore = escalationScore
        self.source = source
        self.appBundleID = appBundleID
        self.messageLength = messageLength
    }

    // MARK: Wire keys

    public enum WireKey {
        public static let timestamp = "timestamp"
        public static let escalationScore = "escalationScore"
        public static let ruleID = "ruleID"                     // keyboard's name for `source`
        public static let appBundleID = "appBundleID"
        public static let messageLengthSnapshot = "messageLengthSnapshot"
        public static let schemaVersion = "schemaVersion"

        /// The complete allowlist. Anything outside it is a rejection.
        public static let all: Set<String> = [
            timestamp, escalationScore, ruleID, appBundleID, messageLengthSnapshot, schemaVersion
        ]
        public static let required: Set<String> = [
            timestamp, escalationScore, ruleID, messageLengthSnapshot
        ]
    }

    // MARK: Strict decoding

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: AnyCodingKey.self)
        let present = Set(container.allKeys.map(\.stringValue))

        if let unexpected = present.subtracting(WireKey.all).sorted().first {
            throw SignalDecodingError.unexpectedField(SignalRejection.sanitize(unexpected))
        }
        if let missing = WireKey.required.subtracting(present).sorted().first {
            throw SignalDecodingError.missingField(SignalRejection.sanitize(missing))
        }

        let version = try container.decodeIfPresent(Int.self, forKey: .key(WireKey.schemaVersion))
            ?? AuraSignal.currentSchemaVersion
        guard version == 1 else {
            throw SignalDecodingError.unsupportedSchemaVersion(version)
        }

        let timestamp = try container.decode(Date.self, forKey: .key(WireKey.timestamp))
        let score = try container.decode(Double.self, forKey: .key(WireKey.escalationScore))
        let sourceRaw = try container.decode(String.self, forKey: .key(WireKey.ruleID))
        let bundleRaw = try container.decodeIfPresent(String.self, forKey: .key(WireKey.appBundleID))
        let length = try container.decode(Int.self, forKey: .key(WireKey.messageLengthSnapshot))

        let source: SignalSourceTag
        do { source = try SignalSourceTag(validating: sourceRaw) }
        catch { throw SignalDecodingError.malformedValue(WireKey.ruleID) }

        var bundle: BundleIdentifier?
        if let bundleRaw {
            do { bundle = try BundleIdentifier(validating: bundleRaw) }
            catch { throw SignalDecodingError.malformedValue(WireKey.appBundleID) }
        }

        // Validate inline rather than delegating, so definite-initialization is trivial.
        guard score.isFinite, (0.0...1.0).contains(score) else {
            throw SignalDecodingError.malformedValue(WireKey.escalationScore)
        }
        guard length >= 0 else {
            throw SignalDecodingError.malformedValue(WireKey.messageLengthSnapshot)
        }

        self.timestamp = timestamp
        self.escalationScore = score
        self.source = source
        self.appBundleID = bundle
        self.messageLength = length
    }

    /// Encodes exactly what the keyboard's `SignalEmitter` has always written, so a
    /// host-written fixture really is indistinguishable from a keyboard-written one.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: AnyCodingKey.self)
        try container.encode(AuraSignal.currentSchemaVersion, forKey: .key(WireKey.schemaVersion))
        try container.encode(timestamp, forKey: .key(WireKey.timestamp))
        try container.encode(escalationScore, forKey: .key(WireKey.escalationScore))
        try container.encode(source.rawValue, forKey: .key(WireKey.ruleID))
        try container.encodeIfPresent(appBundleID?.rawValue, forKey: .key(WireKey.appBundleID))
        try container.encode(messageLength, forKey: .key(WireKey.messageLengthSnapshot))
    }

    /// Stable content fingerprint, used to de-duplicate across overlapping reads of the
    /// keyboard's rolling buffer. Built from numeric/constrained fields only.
    public var fingerprint: String {
        let t = timestamp.timeIntervalSinceReferenceDate
        return "\(t)|\(escalationScore)|\(source.rawValue)|\(appBundleID?.rawValue ?? "-")|\(messageLength)"
    }
}

// MARK: - Rejection reporting (payload-free by design)

public enum SignalDecodingError: Error, Equatable {
    case unexpectedField(String)
    case missingField(String)
    case malformedValue(String)
    case unsupportedSchemaVersion(Int)
    case notAnObject
}

/// Why a signal was refused. Deliberately carries no value from the offending payload —
/// echoing a rejected field's *contents* into diagnostics would reintroduce exactly the
/// leak this machinery exists to prevent. Only a sanitized field *name* is kept.
public struct SignalRejection: Codable, Sendable, Hashable {

    public enum Reason: String, Codable, Sendable {
        /// The privacy tripwire. A field outside the allowlist appeared on the wire.
        case unexpectedField
        case missingField
        case malformedValue
        case unsupportedSchemaVersion
        case notAnObject
        case undecodable
    }

    public let reason: Reason
    /// Sanitized to the `SignalSourceTag` charset and 32 characters. A field *name*
    /// cannot smuggle prose through this filter.
    public let field: String?
    public let at: Date

    public init(reason: Reason, field: String? = nil, at: Date) {
        self.reason = reason
        self.field = field.map(SignalRejection.sanitize)
        self.at = at
    }

    public static func sanitize(_ raw: String) -> String {
        let allowed = SignalSourceTag.allowed
        let filtered = String(String.UnicodeScalarView(
            raw.lowercased().unicodeScalars.filter { allowed.contains($0) }
        ))
        return String(filtered.prefix(32))
    }

    public init(from error: Error, at: Date) {
        switch error as? SignalDecodingError {
        case .unexpectedField(let f):          self.init(reason: .unexpectedField, field: f, at: at)
        case .missingField(let f):             self.init(reason: .missingField, field: f, at: at)
        case .malformedValue(let f):           self.init(reason: .malformedValue, field: f, at: at)
        case .unsupportedSchemaVersion:        self.init(reason: .unsupportedSchemaVersion, field: nil, at: at)
        case .notAnObject:                     self.init(reason: .notAnObject, field: nil, at: at)
        case nil:                              self.init(reason: .undecodable, field: nil, at: at)
        }
    }
}
