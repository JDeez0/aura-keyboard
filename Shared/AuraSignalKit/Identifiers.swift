//
//  Identifiers.swift
//  AuraSignalKit — the one module both the host app and the keyboard extension link.
//
//  PROVENANCE
//  This file was moved here verbatim from
//  `app-host/ios/AuraHost/Core/Models/Identifiers.swift`, with `public` added so the
//  keyboard target can see it. Nothing else changed. The host app's copy must be
//  DELETED — two declarations of a wire type is exactly the failure PG009 exists to
//  stop, and it is the reason this module exists at all.
//
//  ------------------------------------------------------------------------------
//  The privacy invariant lives in this file.
//
//  Rule (pre-flight/03-privacy-posture.md §1, planning/00-v1-scope.md §C):
//  nothing the user types in another app may ever cross the App Group boundary
//  into the host app. The enforcement is not a code-review convention here — it is
//  the *type system*. Every field on the keyboard→host wire format is one of:
//
//     • a number          (Double / Int)            — cannot hold prose
//     • a Date                                      — cannot hold prose
//     • a `SignalSourceTag`                         — charset+length constrained slug
//     • a `BundleIdentifier`                        — charset+length constrained reverse-DNS
//
//  There is no free-form `String` on the inbound wire. A sentence cannot be encoded
//  as a UUID, a Double, or a slug that forbids spaces and caps at 64 characters.
//
//  `UserAuthoredText` is the ONLY text type in the app. It holds text the user typed
//  into Aura's own UI (a rule name, a nudge prompt they wrote, a keyword cue). It travels
//  host→keyboard (so the reflect card can show the user their own prompt, and so the
//  keyboard can match the user's own cues) and host→disk. It is never constructed from
//  an inbound signal; `AuraSignal` has no initializer, decoder path, or field that can
//  produce one.
//
//  DIRECTION IS PART OF THE CONTRACT, and it is now enforced by module topology as well
//  as by types:
//
//      keyboard → host   AuraSignal, KeyboardHeartbeat    text-free by construction
//      host → keyboard   KeyboardConfig                   may carry UserAuthoredText
//
//  See `AuraHostTests/PrivacyInvariantTests.swift` — a reflection-based test walks the
//  stored properties of every boundary type and fails CI if a non-allowlisted type
//  (notably a bare `String`) is ever added.
//

import Foundation

// MARK: - Validation

public enum ValidationError: Error, Equatable, CustomStringConvertible {
    case empty(field: String)
    case tooLong(field: String, limit: Int, actual: Int)
    case illegalCharacters(field: String)
    case outOfRange(field: String)

    public var description: String {
        switch self {
        case .empty(let f):                        return "\(f) is empty"
        case .tooLong(let f, let l, let a):        return "\(f) is \(a) characters, limit \(l)"
        case .illegalCharacters(let f):            return "\(f) contains characters outside its allowed set"
        case .outOfRange(let f):                   return "\(f) is out of range"
        }
    }
}

// MARK: - Host-side identifiers (never on the inbound wire)

/// Identity of a user-authored rule. A generated UUID — deliberately *not* user-writable,
/// so a rule identifier can never become a channel for prose.
public struct RuleID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: UUID

    public init(_ rawValue: UUID = UUID()) { self.rawValue = rawValue }

    public var description: String { rawValue.uuidString }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        rawValue = try container.decode(UUID.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Identity of a trigger definition inside a rule.
public struct TriggerID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: UUID

    public init(_ rawValue: UUID = UUID()) { self.rawValue = rawValue }

    public var description: String { rawValue.uuidString }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        rawValue = try container.decode(UUID.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

// MARK: - Wire-safe constrained strings

/// Identifies *what produced a signal* — the classifier model or rule engine version
/// (`"nb-v0"`, `"stub-v0"`). Constrained to a lowercase reverse-DNS-ish slug:
/// no whitespace, no punctuation beyond `. _ -`, 64 characters maximum.
///
/// This is the reason a `String` is tolerable on the inbound wire at all: the set of
/// representable values excludes every sentence a human would type.
public struct SignalSourceTag: Hashable, Codable, Sendable, CustomStringConvertible {

    public static let maxLength = 64
    /// Deliberately excludes whitespace, quotes, and every sentence-forming character.
    public static let allowed = CharacterSet(charactersIn:
        "abcdefghijklmnopqrstuvwxyz0123456789._-")

    public let rawValue: String

    public init(validating raw: String) throws {
        guard !raw.isEmpty else { throw ValidationError.empty(field: "SignalSourceTag") }
        guard raw.count <= Self.maxLength else {
            throw ValidationError.tooLong(field: "SignalSourceTag", limit: Self.maxLength, actual: raw.count)
        }
        guard raw.unicodeScalars.allSatisfy({ Self.allowed.contains($0) }) else {
            throw ValidationError.illegalCharacters(field: "SignalSourceTag")
        }
        rawValue = raw
    }

    /// Only for literals compiled into Aura itself.
    public init(unsafeTrusted raw: String) { rawValue = raw }

    public var description: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(validating: container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let unknown = SignalSourceTag(unsafeTrusted: "unknown")
    public static let hostRuleEngine = SignalSourceTag(unsafeTrusted: "host-rule-engine-v1")
}

/// A reverse-DNS application bundle identifier. Charset- and length-constrained for
/// exactly the same reason as `SignalSourceTag`: it must be incapable of carrying prose.
public struct BundleIdentifier: Hashable, Codable, Sendable, CustomStringConvertible {

    public static let maxLength = 155     // Apple's documented CFBundleIdentifier ceiling
    public static let allowed = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-")

    public let rawValue: String

    public init(validating raw: String) throws {
        guard !raw.isEmpty else { throw ValidationError.empty(field: "BundleIdentifier") }
        guard raw.count <= Self.maxLength else {
            throw ValidationError.tooLong(field: "BundleIdentifier", limit: Self.maxLength, actual: raw.count)
        }
        guard raw.unicodeScalars.allSatisfy({ Self.allowed.contains($0) }) else {
            throw ValidationError.illegalCharacters(field: "BundleIdentifier")
        }
        rawValue = raw
    }

    public init(unsafeTrusted raw: String) { rawValue = raw }

    public var description: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(validating: container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

// MARK: - The one text type

/// Text that **originated inside Aura** — either the user typed it into Aura's own UI
/// (a rule name, the message they want the bot to say, a reflection note) or Aura's own
/// code authored it (`init(literal:)`, used for shipped copy and reflection templates).
///
/// What it is *never*: text observed from another app. There is no code path from
/// `AuraSignal`, from the App Group inbound channel, or from the keyboard's ring buffer
/// to a value of this type — `AuraSignal` has no field of this type and no initializer
/// that produces one.
///
/// Direction of travel is part of the contract: `UserAuthoredText` may be written to
/// disk and pushed host→keyboard. It is never produced by decoding an `AuraSignal`,
/// because `AuraSignal` has no field of this type and no failable path that yields one.
public struct UserAuthoredText: Hashable, Codable, Sendable, CustomStringConvertible {

    /// Rule names, trigger descriptions.
    public static let shortLimit = 120
    /// Bot messages, reflection notes, conversation turns.
    public static let longLimit = 1_000

    public let value: String

    public init(validating raw: String, limit: Int = UserAuthoredText.longLimit) throws {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ValidationError.empty(field: "UserAuthoredText") }
        guard trimmed.count <= limit else {
            throw ValidationError.tooLong(field: "UserAuthoredText", limit: limit, actual: trimmed.count)
        }
        value = trimmed
    }

    /// Non-throwing constructor for UI paths that would rather clamp than reject.
    /// Returns `nil` only when the input is empty after trimming.
    public init?(truncating raw: String, limit: Int = UserAuthoredText.longLimit) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        value = trimmed.count <= limit ? trimmed : String(trimmed.prefix(limit))
    }

    /// For strings compiled into Aura (default copy, template fragments).
    public init(literal raw: String) { value = raw }

    public var description: String { value }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(validating: container.decode(String.self), limit: Self.longLimit)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

// MARK: - Boundary marker

/// Marker for a type that is permitted to cross the App Group boundary **inbound**
/// (keyboard → host). Conformance is a claim that every stored property is text-free
/// by construction. `PrivacyInvariantTests` verifies the claim by reflection.
public protocol TextFreePayload: Codable, Sendable {}
