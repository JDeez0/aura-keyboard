//
//  AuraSignal.swift
//  AuraSignalKit — the one module both the host app and the keyboard extension link.
//
//  THE ONE SHAPE THAT CROSSES THE APP GROUP BOUNDARY.
//
//  SCHEMA v2 — WHAT CHANGED AND WHY
//  ---------------------------------------------------------------------------------
//  v1 carried `escalationScore: Double`, `messageLengthSnapshot: Int`, a full-precision
//  `Date`, and an optional `appBundleID`. `docs/audits/privacy-security-audit.md` findings
//  B1, B2, B3 say all four are wrong, and CI-1c specifies the corrected schema as a build
//  rule. Android built the corrected schema first
//  (`android/app/core/src/main/kotlin/com/jasper/aura/core/signal/AuraSignal.kt`); this is
//  the Swift port of it, so the two platforms store the same thing.
//
//      v1 field                     v2 field           finding
//      ---------------------------  -----------------  -------
//      escalationScore: Double      level              B1
//      messageLengthSnapshot: Int   lengthBucket       B2
//      timestamp: Date (precise)    timestamp, 15 min  B3
//      appBundleID: BundleIdentifier?   — deleted —    B3
//      ruleID (a misnomer: never a rule id)  source    cosmetic, see below
//
//  See `SignalLevel.swift` for the band edges and the bucket boundaries, and for why
//  there are four escalation bands where the audit text says three.
//
//  NO BACKWARD COMPATIBILITY, DELIBERATELY
//  ---------------------------------------------------------------------------------
//  The decoder accepts schema version 2 and nothing else. There is no migration from v1
//  and none should be written, for three independent reasons:
//
//    1. Nothing has shipped. There is no App Store build, no TestFlight build and no
//       user; the only v1 payloads that can exist are in a developer's own App Group.
//       `DocumentMigration`'s comment ("migration code written after the first user has
//       data is migration code written under pressure") is about the *rules document*,
//       which is authored by the user and irreplaceable. Signals are not: they are a
//       64-entry rolling buffer that the keyboard refills within a minute of use.
//    2. A v1 payload is *the privacy defect*. Migrating it would mean reading the
//       full-precision scores and timestamps this change exists to stop storing, and
//       then writing derived values back. Dropping it is the correct migration.
//    3. v1 payloads are rejected by the field allowlist anyway — `escalationScore` is no
//       longer an allowed wire key — so a v1 signal is refused, counted as a rejection
//       and surfaced in Settings → Diagnostics rather than silently ignored. That is the
//       same fail-closed-per-signal behaviour v1 already had for unknown fields, and it
//       matches `DocumentMigration`'s house rule: refuse and report, never "oh well".
//
//  `schemaVersion` is therefore **required** on the wire in v2, where v1 tolerated its
//  absence. An absent version is now unambiguous evidence of a v1 (or hand-written)
//  payload, and is refused as such.
//
//  Decoding stays *strict and fail-closed per signal*: a signal carrying a field this file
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

/// A derived signal. Closed enums, a bucketed timestamp, and nothing else.
///
/// There is no field capable of holding message text, and no field capable of holding a
/// real number derived from message text. `SignalPrivacyTests` and `PrivacyInvariantTests`
/// walk the stored properties by reflection and fail the build if either appears.
///
/// ⚠️ Notably **absent**: the bundle identifier of the app being typed in. iOS almost never
/// exposes the host app to a keyboard extension, so `appBundleID` was `nil` in practice and
/// looked harmless; the field was still a standing invitation to populate it from some
/// future API, and "user wrote something angry in com.apple.MobileSMS at 22:00" is a
/// relationship-inference dataset. Finding B3. **Do not add it back.**
public struct AuraSignal: TextFreePayload, Hashable {

    /// Wire schema this build writes and the **only** version it reads. See the header for
    /// why there is no v1 compatibility path.
    public static let currentSchemaVersion = 2

    /// Granularity the timestamp is rounded to, at the write site. 15 minutes.
    ///
    /// B3: full-precision sample times join trivially against the on-device message
    /// databases (`sms.db`, and every messaging app's own store) — "Aura says you were
    /// escalating at 22:37:41" plus "you sent this at 22:37:44" is a labelled dataset that
    /// neither store contains on its own. A 15-minute bucket does not support that join,
    /// and still supports everything the product does with the timestamp: the sustain
    /// window, the cooldown, and the hour-of-day histogram on the Insights screen.
    public static let timestampGranularity: TimeInterval = 15 * 60

    /// When the keyboard sampled, **rounded down to a 15-minute bucket**. Not when the
    /// host ingested.
    ///
    /// `create(at:...)` is the only constructor callers outside tests should use, and it
    /// does the rounding, so a precise typing time cannot be stored by forgetting a call.
    /// `SignalEmitter.isValid` refuses to emit a signal whose timestamp is not on a bucket
    /// boundary, so the guarantee survives the memberwise initialiser too.
    public let timestamp: Date

    /// The escalation band. **Not a score.** The classifier's Platt-calibrated probability
    /// is computed in the keyboard, compared against the rule's threshold there, and then
    /// quantised — the `Double` itself never crosses this boundary and is never stored.
    public let level: SignalLevel

    /// How long the keyboard's in-RAM ring buffer was at sample time, bucketed. A coarse
    /// measurement of text, not text, and not fine enough to be a cadence series.
    public let lengthBucket: LengthBucket

    /// What produced the level — classifier/model identity, e.g. `nb-v0`.
    ///
    /// Wire key is now `source` too. In v1 it was `ruleID`, which had never held a *user*
    /// rule id and confused every reader of the format; a schema break is the free moment
    /// to stop carrying a misnomer forward.
    public let source: SignalSourceTag

    /// Memberwise initialiser. **Does not round the timestamp** — use `create(at:...)`.
    ///
    /// Kept public and non-throwing because, unlike v1, there is nothing left to validate:
    /// every field is a closed enum or a charset-constrained slug, so an unrepresentable
    /// value cannot be constructed. (v1 threw on scores outside 0…1 and on negative
    /// lengths. Both of those fields are gone; the checks went with them.) Decoding still
    /// validates, because decoding is where untrusted bytes arrive.
    public init(
        timestamp: Date,
        level: SignalLevel,
        lengthBucket: LengthBucket,
        source: SignalSourceTag
    ) {
        self.timestamp = timestamp
        self.level = level
        self.lengthBucket = lengthBucket
        self.source = source
    }

    /// **The constructor the keyboard uses.** Rounds `at` down to the 15-minute bucket
    /// containing it.
    ///
    /// Rounding here rather than in the emitter, the encoder, or the host is the point of
    /// CI-1d: the precise `Date` is destroyed in the same expression that creates the
    /// value, so there is no window in which a precise typing time exists inside a type
    /// that gets persisted.
    public static func create(
        at: Date,
        level: SignalLevel,
        lengthBucket: LengthBucket,
        source: SignalSourceTag
    ) -> AuraSignal {
        AuraSignal(
            timestamp: roundDown(at),
            level: level,
            lengthBucket: lengthBucket,
            source: source
        )
    }

    /// Round down to the start of the containing 15-minute bucket.
    ///
    /// `floor`, not truncation. `Date`'s zero is 2001-01-01 and `timeIntervalSince1970` is
    /// negative for anything before 1970, where C-style integer division truncates *toward
    /// zero* and would round a pre-epoch instant the wrong way. Android's
    /// `SignalSchemaTest.roundingIsCorrectAcrossTheHourAndTheEpoch` pins exactly this case
    /// (`java.lang.Math.floorDiv`, not `/`); `SignalSchemaTests` here pins the Swift half.
    public static func roundDown(_ at: Date) -> Date {
        let seconds = at.timeIntervalSince1970.rounded(.down)
        let granularity = AuraSignal.timestampGranularity
        return Date(timeIntervalSince1970: (seconds / granularity).rounded(.down) * granularity)
    }

    /// Whether a timestamp is already on a bucket boundary. The emitter's last gate.
    public static func isRounded(_ at: Date) -> Bool {
        roundDown(at) == at
    }

    // MARK: Wire keys

    public enum WireKey {
        public static let schemaVersion = "schemaVersion"
        public static let timestamp = "timestamp"
        public static let level = "level"
        public static let lengthBucket = "lengthBucket"
        public static let source = "source"

        /// The complete allowlist. Anything outside it is a rejection.
        public static let all: Set<String> = [
            schemaVersion, timestamp, level, lengthBucket, source
        ]

        /// v2 requires every key, including `schemaVersion`. See the header: an absent
        /// version is evidence of a v1 payload, not of an old fixture helper.
        public static let required: Set<String> = all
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

        let version = try container.decode(Int.self, forKey: .key(WireKey.schemaVersion))
        guard version == AuraSignal.currentSchemaVersion else {
            throw SignalDecodingError.unsupportedSchemaVersion(version)
        }

        let timestamp = try container.decode(Date.self, forKey: .key(WireKey.timestamp))
        let levelRaw = try container.decode(String.self, forKey: .key(WireKey.level))
        let bucketRaw = try container.decode(String.self, forKey: .key(WireKey.lengthBucket))
        let sourceRaw = try container.decode(String.self, forKey: .key(WireKey.source))

        guard let level = SignalLevel(rawValue: levelRaw) else {
            throw SignalDecodingError.malformedValue(WireKey.level)
        }
        guard let lengthBucket = LengthBucket(rawValue: bucketRaw) else {
            throw SignalDecodingError.malformedValue(WireKey.lengthBucket)
        }
        let source: SignalSourceTag
        do { source = try SignalSourceTag(validating: sourceRaw) }
        catch { throw SignalDecodingError.malformedValue(WireKey.source) }

        self.timestamp = timestamp
        self.level = level
        self.lengthBucket = lengthBucket
        self.source = source
    }

    /// Encodes exactly the five keys in the allowlist, so a host-written fixture is
    /// indistinguishable from a keyboard-written one.
    ///
    /// The timestamp is **not** rounded here. Rounding at the encoder would make the
    /// in-memory value and the persisted value disagree, and would let a precise `Date`
    /// live inside an `AuraSignal` for as long as the process does. It is rounded at
    /// construction (`create`) and enforced at emission (`SignalEmitter.isValid`).
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: AnyCodingKey.self)
        try container.encode(AuraSignal.currentSchemaVersion, forKey: .key(WireKey.schemaVersion))
        try container.encode(timestamp, forKey: .key(WireKey.timestamp))
        try container.encode(level.rawValue, forKey: .key(WireKey.level))
        try container.encode(lengthBucket.rawValue, forKey: .key(WireKey.lengthBucket))
        try container.encode(source.rawValue, forKey: .key(WireKey.source))
    }

    /// Stable content fingerprint, used to de-duplicate across overlapping reads of the
    /// keyboard's rolling buffer.
    ///
    /// Built from the coarse fields only, which is another reason coarse fields are right:
    /// with a `Double` score in it, a fingerprint would be a near-unique per-sample
    /// identifier. Now many real samples collide — deliberately. See the multiset note in
    /// `RuleEvaluator`, which is what stops that collision from eating the sustain count.
    public var fingerprint: String {
        let t = timestamp.timeIntervalSinceReferenceDate
        return "\(t)|\(level.rawValue)|\(lengthBucket.rawValue)|\(source.rawValue)"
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
