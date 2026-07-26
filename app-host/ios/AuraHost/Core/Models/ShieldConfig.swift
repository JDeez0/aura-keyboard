//
//  ShieldConfig.swift
//  AuraHost — Core/Models
//
//  Aura's own representation of "which apps, for how long". Deliberately free of any
//  `FamilyControls` / `ManagedSettings` import so that Core compiles and unit-tests
//  anywhere — including the simulator, where Family Controls authorization always
//  fails, and on a CI machine without the entitlement. The conversion to and from
//  `FamilyActivitySelection` lives in `Shield/FamilyActivitySelectionBridge.swift`.
//

import Foundation
import AuraSignalKit

// MARK: - Opaque app tokens

/// An archived `ApplicationToken` / `ActivityCategoryToken` / `WebDomainToken`.
///
/// Apple makes these opaque on purpose: an app that can enumerate the user's installed
/// apps is a fingerprinting vector. Aura cannot read a bundle identifier out of one.
/// Every consequence of that — above all the limits on critical-app exemption — is
/// documented in `CriticalAppPolicy`.
struct OpaqueToken: Codable, Sendable, Hashable {
    let archived: Data

    init(archived: Data) { self.archived = archived }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        archived = try container.decode(Data.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(archived)
    }
}

/// What the user picked in `FamilyActivityPicker`, in a form Core can reason about.
struct AppSelection: Codable, Sendable, Hashable {

    var applicationTokens: [OpaqueToken]
    var categoryTokens: [OpaqueToken]
    var webDomainTokens: [OpaqueToken]

    /// Bundle identifiers Aura can actually see. In production this is empty — the
    /// picker never reveals them. It exists so that (a) tests can exercise the
    /// exemption logic against real identifiers, (b) built-in defaults and any future
    /// API that does expose identity flow through the same code path.
    var resolvedBundleIDs: Set<BundleIdentifier>

    /// True when the user selected a whole category (e.g. "Social") rather than
    /// individual apps. Category selections are the dangerous case: Aura cannot know
    /// what is inside, so a critical app may be swept in.
    var includesEntireCategories: Bool

    init(
        applicationTokens: [OpaqueToken] = [],
        categoryTokens: [OpaqueToken] = [],
        webDomainTokens: [OpaqueToken] = [],
        resolvedBundleIDs: Set<BundleIdentifier> = [],
        includesEntireCategories: Bool = false
    ) {
        self.applicationTokens = applicationTokens
        self.categoryTokens = categoryTokens
        self.webDomainTokens = webDomainTokens
        self.resolvedBundleIDs = resolvedBundleIDs
        self.includesEntireCategories = includesEntireCategories
    }

    static let empty = AppSelection()

    var isEmpty: Bool {
        applicationTokens.isEmpty
            && categoryTokens.isEmpty
            && webDomainTokens.isEmpty
            && resolvedBundleIDs.isEmpty
    }

    /// How many distinct things would be shielded. Used for UI copy and for the
    /// "this looks like you're locking your whole phone" warning.
    var shieldedItemCount: Int {
        applicationTokens.count + categoryTokens.count + webDomainTokens.count + resolvedBundleIDs.count
    }
}

// MARK: - Duration

/// The policy that bounds every lockout in the app. Held as data (not constants) so a
/// test can construct an absurd policy and prove the clamp still holds, and so the
/// ceiling is visible in one place during a privacy/safety review.
struct LockoutPolicy: Codable, Sendable, Hashable {

    /// Below this, a lockout is pointless and DeviceActivity cannot schedule it anyway.
    var minimum: TimeInterval
    /// The shipped "sane cap" from `planning/00-v1-scope.md` §A-4.
    var maximum: TimeInterval
    /// A hard ceiling no configuration, migration, or corrupt file can exceed.
    var absoluteCeiling: TimeInterval

    init(minimum: TimeInterval, maximum: TimeInterval, absoluteCeiling: TimeInterval) {
        self.minimum = minimum
        self.maximum = maximum
        self.absoluteCeiling = absoluteCeiling
    }

    /// Shipped default. 1 minute floor, 8 hour cap, 24 hour absolute ceiling.
    ///
    /// The scope doc says "minutes to days". 8 hours is the shipped cap and 24 hours the
    /// ceiling because a self-imposed multi-day lockout of a user's own apps, applied by
    /// an automated emotional-state heuristic with a measured 28.6% neutral false-positive
    /// rate (`classifier/README.md`), is a safety problem, not a feature. Raising this is
    /// a founder decision, not an engineering one — see the ISSUES section of the build
    /// report. Nothing else in the codebase encodes a duration bound.
    static let `default` = LockoutPolicy(
        minimum: 60,
        maximum: 8 * 60 * 60,
        absoluteCeiling: 24 * 60 * 60
    )

    /// The cap actually applied: the smaller of the configured cap and the hard ceiling.
    var effectiveMaximum: TimeInterval { Swift.min(maximum, absoluteCeiling) }
}

/// A lockout length that is *always* within policy. There is no way to construct an
/// out-of-range value: every initializer clamps, and the stored property is `let`.
/// Duration capping is therefore not a check someone can forget to call.
struct LockoutDuration: Codable, Sendable, Hashable, Comparable, CustomStringConvertible {

    let seconds: TimeInterval

    init(clamping seconds: TimeInterval, policy: LockoutPolicy = .default) {
        let sanitized = seconds.isFinite ? seconds : policy.minimum
        self.seconds = Swift.min(Swift.max(sanitized, policy.minimum), policy.effectiveMaximum)
    }

    init(minutes: Int, policy: LockoutPolicy = .default) {
        self.init(clamping: TimeInterval(minutes) * 60, policy: policy)
    }

    init(hours: Double, policy: LockoutPolicy = .default) {
        self.init(clamping: hours * 3600, policy: policy)
    }

    /// Decoding clamps too — a hand-edited or migrated file cannot smuggle in a
    /// three-week lockout.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(clamping: try container.decode(TimeInterval.self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(seconds)
    }

    static func < (lhs: LockoutDuration, rhs: LockoutDuration) -> Bool { lhs.seconds < rhs.seconds }

    var minutes: Int { Int((seconds / 60).rounded()) }

    var description: String {
        if seconds < 3600 { return "\(minutes) min" }
        let h = seconds / 3600
        return h == h.rounded() ? "\(Int(h)) hr" : String(format: "%.1f hr", h)
    }

    /// The choices the rule editor offers. All already clamped by construction.
    static func presets(policy: LockoutPolicy = .default) -> [LockoutDuration] {
        [1, 3, 5, 15, 30, 60, 120, 240, 480, 720, 1440]
            .map { LockoutDuration(minutes: $0, policy: policy) }
            .reduce(into: [LockoutDuration]()) { acc, d in if !acc.contains(d) { acc.append(d) } }
    }
}

// MARK: - Shield configuration

/// What Aura does when Screen Time is not available — the entitlement has not been
/// granted, the user declined authorization, or the OS revoked it. v1 must ship in this
/// state (`planning/03-build-plan-v2-realistic.md`, Decision 4), so this is a supported
/// product mode, not an error path.
enum DegradedBehavior: String, Codable, Sendable, CaseIterable {
    /// Post a Time Sensitive notification and open a reflection. The v1 default.
    case notifyAndReflect
    /// Record the reflection entry silently; no notification.
    case reflectOnly

    var title: String {
        switch self {
        case .notifyAndReflect: return "Notify me and open a reflection"
        case .reflectOnly:      return "Just log it quietly"
        }
    }
}

struct ShieldConfig: Codable, Sendable, Hashable {

    var apps: AppSelection
    var duration: LockoutDuration
    /// Shown on the Screen Time shield itself, in the user's own words.
    var shieldMessage: UserAuthoredText
    /// What to do when shielding is unavailable.
    var whenUnavailable: DegradedBehavior

    init(
        apps: AppSelection = .empty,
        duration: LockoutDuration = LockoutDuration(minutes: 15),
        shieldMessage: UserAuthoredText = ShieldConfig.defaultShieldMessage,
        whenUnavailable: DegradedBehavior = .notifyAndReflect
    ) {
        self.apps = apps
        self.duration = duration
        self.shieldMessage = shieldMessage
        self.whenUnavailable = whenUnavailable
    }

    static let defaultShieldMessage = UserAuthoredText(
        literal: "You asked Aura to hold this app for a bit. Take the time — it'll be here after."
    )

    /// A rule can only shield if the user actually picked something.
    var isActionable: Bool { !apps.isEmpty }
}
