//
//  AuraSignal.swift
//  AuraHost — Core/Models
//
//  The shared keyboard↔host contract. The wire format here is byte-compatible with
//  what `app-host/keyboards/ios/AuraKeyboardController.swift` (`struct AuraSignal`,
//  `SignalEmitter`) writes today: a JSON array under the App Group `UserDefaults`
//  key `aura.recentSignals`, encoded by a default `JSONEncoder` (so `Date` is a
//  `Double` of `timeIntervalSinceReferenceDate` and `nil` optionals are omitted).
//
//  Differences from the keyboard's struct are all *tightenings*, never additions:
//    keyboard `ruleID: String`        → host `source: SignalSourceTag`      (charset-capped)
//    keyboard `appBundleID: String?`  → host `appBundleID: BundleIdentifier?` (charset-capped)
//    keyboard `escalationScore: Double` → validated finite, 0...1
//    keyboard `messageLengthSnapshot: Int` → validated >= 0
//
//  Decoding is *strict and fail-closed per signal*: a signal carrying a field this
//  file does not know about is rejected and counted, not silently ignored. That is the
//  privacy tripwire — if a future keyboard build ever starts emitting a text field,
//  the host refuses it and the rejection surfaces in Settings → Diagnostics rather
//  than quietly landing in the reflection journal.
//

import Foundation

// MARK: - Coding key that can name anything (needed to enumerate unknown keys)

struct AnyCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?

    init(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.intValue = intValue
        self.stringValue = String(intValue)
    }

    static func key(_ name: String) -> AnyCodingKey { AnyCodingKey(stringValue: name) }
}

// MARK: - The signal

struct AuraSignal: TextFreePayload, Hashable {

    /// Wire schema this build writes. Absent on the wire == 1 (the keyboard's current
    /// emitter predates versioning).
    static let currentSchemaVersion = 1

    /// When the keyboard sampled. Not when the host ingested.
    let timestamp: Date

    /// Content-based escalation score, finite, 0.0...1.0.
    let escalationScore: Double

    /// What produced the score — classifier/model identity, e.g. `nb-v0`.
    /// (The keyboard calls this field `ruleID`; it has never held a *user* rule id.)
    let source: SignalSourceTag

    /// Where the user was typing, when iOS makes that visible to a keyboard extension
    /// (it usually does not — expect `nil` in production).
    let appBundleID: BundleIdentifier?

    /// Characters in the keyboard's in-RAM ring buffer at sample time. A count, not content.
    let messageLength: Int

    init(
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

    enum WireKey {
        static let timestamp = "timestamp"
        static let escalationScore = "escalationScore"
        static let ruleID = "ruleID"                     // keyboard's name for `source`
        static let appBundleID = "appBundleID"
        static let messageLengthSnapshot = "messageLengthSnapshot"
        static let schemaVersion = "schemaVersion"

        /// The complete allowlist. Anything outside it is a rejection.
        static let all: Set<String> = [
            timestamp, escalationScore, ruleID, appBundleID, messageLengthSnapshot, schemaVersion
        ]
        static let required: Set<String> = [
            timestamp, escalationScore, ruleID, messageLengthSnapshot
        ]
    }

    // MARK: Strict decoding

    init(from decoder: Decoder) throws {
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

    /// Encodes exactly what the keyboard writes (no `schemaVersion` at v1), so a
    /// host-written fixture is indistinguishable from a keyboard-written one.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: AnyCodingKey.self)
        try container.encode(timestamp, forKey: .key(WireKey.timestamp))
        try container.encode(escalationScore, forKey: .key(WireKey.escalationScore))
        try container.encode(source.rawValue, forKey: .key(WireKey.ruleID))
        try container.encodeIfPresent(appBundleID?.rawValue, forKey: .key(WireKey.appBundleID))
        try container.encode(messageLength, forKey: .key(WireKey.messageLengthSnapshot))
    }

    /// Stable content fingerprint, used to de-duplicate across overlapping reads of the
    /// keyboard's rolling buffer. Built from numeric/constrained fields only.
    var fingerprint: String {
        let t = timestamp.timeIntervalSinceReferenceDate
        return "\(t)|\(escalationScore)|\(source.rawValue)|\(appBundleID?.rawValue ?? "-")|\(messageLength)"
    }
}

// MARK: - Rejection reporting (payload-free by design)

enum SignalDecodingError: Error, Equatable {
    case unexpectedField(String)
    case missingField(String)
    case malformedValue(String)
    case unsupportedSchemaVersion(Int)
    case notAnObject
}

/// Why a signal was refused. Deliberately carries no value from the offending payload —
/// echoing a rejected field's *contents* into diagnostics would reintroduce exactly the
/// leak this machinery exists to prevent. Only a sanitized field *name* is kept.
struct SignalRejection: Codable, Sendable, Hashable {

    enum Reason: String, Codable, Sendable {
        /// The privacy tripwire. A field outside the allowlist appeared on the wire.
        case unexpectedField
        case missingField
        case malformedValue
        case unsupportedSchemaVersion
        case notAnObject
        case undecodable
    }

    let reason: Reason
    /// Sanitized to the `SignalSourceTag` charset and 32 characters. A field *name*
    /// cannot smuggle prose through this filter.
    let field: String?
    let at: Date

    init(reason: Reason, field: String? = nil, at: Date) {
        self.reason = reason
        self.field = field.map(SignalRejection.sanitize)
        self.at = at
    }

    static func sanitize(_ raw: String) -> String {
        let allowed = SignalSourceTag.allowed
        let filtered = String(String.UnicodeScalarView(
            raw.lowercased().unicodeScalars.filter { allowed.contains($0) }
        ))
        return String(filtered.prefix(32))
    }

    init(from error: Error, at: Date) {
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
