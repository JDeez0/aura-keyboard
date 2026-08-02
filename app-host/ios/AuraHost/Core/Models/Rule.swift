//
//  Rule.swift
//  AuraHost — Core/Models
//
//  The core differentiator (planning/00-v1-scope.md §D): the user defines the trigger,
//  the apps, the duration, and what the bot says. A `Rule` is that whole sentence in
//  one value type.
//

import Foundation
import AuraSignalKit

struct Rule: Codable, Sendable, Hashable, Identifiable {

    var id: RuleID
    /// Short user-facing name — "Late-night replies to Sam".
    var name: UserAuthoredText
    var isEnabled: Bool
    var trigger: Trigger
    var shield: ShieldConfig
    /// What the user wants Aura to say when this rule fires. Verbatim; Aura does not
    /// rewrite it. This is the "shapes what the bot says" half of §G.
    var botMessage: UserAuthoredText
    var createdAt: Date
    var updatedAt: Date

    init(
        id: RuleID = RuleID(),
        name: UserAuthoredText,
        isEnabled: Bool = true,
        trigger: Trigger,
        shield: ShieldConfig = ShieldConfig(),
        botMessage: UserAuthoredText = Rule.defaultBotMessage,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.trigger = trigger
        self.shield = shield
        self.botMessage = botMessage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    static let defaultBotMessage = UserAuthoredText(
        literal: "You set this one up for moments like this. Nothing has to be sent right now."
    )

    /// Whether this rule can actually apply a shield, as opposed to nudge-only.
    var canShield: Bool { shield.isActionable }

    /// The rule the first-run flow creates, so a new user leaves onboarding with
    /// something real rather than an empty list.
    ///
    /// `minimumMessageLength` matches `Trigger`'s own default (60, "a couple of sentences")
    /// rather than 120 (which rounds up to `LengthBucket.long`, 200+ characters — see
    /// `SignalLevel.swift`'s `LengthBucket(containing:)`). It used to be 120, which silently
    /// required a longer message than the rule editor calls out as recommended, so the one rule
    /// a new user has out of the box looked like it "didn't react" to an ordinary heated text.
    /// Kept in parity with Android's `Rule.starter` — see that file's comment.
    static func starter(now: Date) -> Rule {
        Rule(
            name: UserAuthoredText(literal: "Heated messages"),
            trigger: Trigger(
                userDescription: UserAuthoredText(
                    literal: "When I'm writing an angry message I'll probably regret"
                ),
                sensitivity: .balanced,
                minimumMessageLength: 60,
                sustain: .default,
                cooldown: 15 * 60
            ),
            shield: ShieldConfig(
                apps: .empty,
                duration: LockoutDuration(minutes: 15),
                shieldMessage: ShieldConfig.defaultShieldMessage,
                whenUnavailable: .notifyAndReflect
            ),
            botMessage: Rule.defaultBotMessage,
            createdAt: now,
            updatedAt: now
        )
    }
}

// MARK: - What happened when a rule fired

/// Recorded outcome of one intervention. This is what the reflection journal and the
/// insights counts are built from.
enum InterventionOutcome: Codable, Sendable, Hashable {
    /// Shield applied for the given length over the given number of items.
    case lockoutApplied(duration: LockoutDuration, itemCount: Int)
    /// Screen Time unavailable or the rule had no apps picked. Notification + reflection.
    case nudgeOnly(reason: DegradeReason)
    /// The user ended the lockout early. `after` is how long it actually lasted.
    case endedEarly(after: TimeInterval)

    enum DegradeReason: String, Codable, Sendable {
        case entitlementUnavailable
        case authorizationNotGranted
        case noAppsSelected
        case selectionNotAllowed
        case shieldLimitReached
        case concurrentLockoutLimitReached
        case shieldFailed
        case userPreference

        var userFacingText: String {
            switch self {
            case .entitlementUnavailable:
                return "App locking isn't available on this build yet — Aura reminded you instead."
            case .authorizationNotGranted:
                return "Screen Time access isn't granted, so Aura reminded you instead of locking."
            case .noAppsSelected:
                return "This rule has no apps picked yet, so Aura just reminded you."
            case .selectionNotAllowed:
                return "This rule covers a whole category of apps, which Aura won't lock — "
                     + "a category can contain something you'd need. Edit it to pick specific apps."
            case .shieldLimitReached:
                return "iOS caps how many apps can be locked at once. Aura reminded you instead."
            case .concurrentLockoutLimitReached:
                return "Too many lockouts are already running. Aura reminded you instead."
            case .shieldFailed:
                return "Locking didn't take effect, so Aura reminded you instead."
            case .userPreference:
                return "You've set this rule to remind you without locking anything."
            }
        }
    }

    var didShield: Bool {
        if case .lockoutApplied = self { return true }
        return false
    }
}
