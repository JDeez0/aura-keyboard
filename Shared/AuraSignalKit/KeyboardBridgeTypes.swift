//
//  KeyboardBridgeTypes.swift
//  AuraSignalKit — the one module both the host app and the keyboard extension link.
//
//  The two remaining shapes that cross the process boundary, plus the identifiers that
//  name where they cross it.
//
//  PROVENANCE
//  `KeyboardConfig` and `KeyboardHeartbeat` were declared in
//  `app-host/ios/AuraHost/Core/Bridge/KeyboardBridge.swift`, and the App Group
//  identifiers in `app-host/ios/AuraHost/Core/Bridge/AppGroup.swift` +
//  `app-host/keyboards/ios/SignalEmitter.swift`. They are moved here for the same
//  reason `AuraSignal` was: a wire type declared in two places drifts, and the failure
//  mode is silence, not a compile error. The host app's copies must be DELETED —
//  see the migration note at the bottom of this file.
//
//  DIRECTION
//      keyboard → host   AuraSignal, KeyboardHeartbeat    text-free by construction
//      host → keyboard   KeyboardConfig                   may carry UserAuthoredText
//
//  `KeyboardConfig` is allowed to carry text because that text is the *user's own*,
//  typed into Aura's settings — their nudge prompt, their keyword cues. It travels
//  outward so the reflect card can show the user their own words and the keyboard can
//  match the user's own cues on device. Nothing observed by the keyboard travels back.
//

import Foundation

// MARK: - Where the bytes live

/// Every identifier that crosses a process boundary, in one place. These strings must
/// match the Xcode capability configuration exactly; a typo produces silence, not an error.
public enum AuraWire {

    /// Must be added, identically, to: the host app, the keyboard extension, the
    /// DeviceActivityMonitor extension, the ShieldConfiguration extension, and the
    /// ShieldAction extension.
    public static let sharedContainerIdentifier = "group.com.jasper.aura"

    public static let hostBundleID = "com.jasperdeen.aura"
    public static let keyboardBundleID = "com.jasperdeen.aura.keyboard"

    // MARK: Shared-defaults keys

    /// Written by `SignalEmitter` in the keyboard: a JSON array of `AuraSignal`,
    /// rewritten in full on every flush.
    public static let recentSignalsKey = "aura.recentSignals"

    /// Written by the keyboard on each appearance so the host can tell whether the
    /// keyboard is installed and whether Full Access is on.
    public static let heartbeatKey = "aura.keyboardHeartbeat"

    // MARK: Shared-container files

    /// Config pushed host → keyboard. Matches `StoreFile.keyboardConfig` in the host app.
    public static let configFilename = "aura-keyboard-config.json"

    /// Host → keyboard: "wipe the learned-vocabulary file". A monotonically
    /// increasing UInt64 token; the keyboard remembers the last token it
    /// honoured and wipes when it sees a larger one. The words themselves
    /// live in the KEYBOARD'S OWN sandbox — never the shared container — so
    /// this token is the only part of the feature the host can touch: the
    /// host never sees typed text, including learned words (pre-flight/03).
    public static let learnedWordsWipeRequestKey = "aura.learnedWordsWipeRequest"

    /// The build tag the keyboard stamps on its heartbeat. Bump when the keyboard's
    /// half of any of these contracts changes shape.
    public static let keyboardBuildTag = SignalSourceTag(unsafeTrusted: "kbd-v1")
}

// MARK: - Host → keyboard

public struct KeyboardConfig: Codable, Sendable, Equatable {

    public static let currentVersion = 1

    public var version: Int

    /// Master switch. Off means the keyboard runs its offline mode only — which it must
    /// do anyway when Full Access is off (`planning/00-v1-scope.md` §A-0).
    public var isContentAnalysisEnabled: Bool

    /// The lowest `effectiveThreshold` across all enabled rules. The keyboard uses it as
    /// the operating point for its own reflect card, and as a pre-filter on emission:
    /// below this, no host rule could possibly fire.
    public var lowestThreshold: Double

    /// What the user's own interview compiled to, or nil when they have not
    /// answered it. This is the personalised half of the decision — the
    /// thresholds above are the generic one, and they coexist deliberately:
    /// see `AuraKeyboardController.sampleOnce`.
    public var flagRule: FlagRule?

    /// Smallest `minimumMessageLength` across enabled rules, same reasoning.
    public var minimumMessageLength: Int

    /// Seconds between classifier samples.
    public var sampleInterval: TimeInterval

    /// The share of this person's messages that may interrupt them — their
    /// "how often would be too often?" answer, as a number.
    ///
    /// The keyboard turns it into a personal bar by comparing it against what
    /// their OWN writing scores (`ScoreBaseline`). This is the personalisation
    /// that asks for nothing: no examples, no labels, no second model. A blunt
    /// writer and a gentle one stop sharing a threshold neither of them chose.
    public var nudgeTargetRate: Double

    /// How many consecutive elevated readings before a nudge — the user's
    /// "how quickly should Aura speak up" preference.
    ///
    /// It was a constant in the keyboard, set by nobody and visible to nobody.
    /// The same shape of thing as the 60-character minimum that stopped short
    /// messages from ever flagging, which is why it now crosses the boundary
    /// with everything else the user actually chose.
    public var sustainedSamplesRequired: Int

    /// What the reflect card says — the user's own prompt (§A-2: "a prompt the user
    /// wrote or customized").
    public var nudgePrompt: UserAuthoredText

    /// Words the user flagged, for on-device matching in the keyboard. Matching happens
    /// keyboard-side and only keyboard-side: the host never sees typed text, so it
    /// cannot do this itself.
    public var keywordCues: [UserAuthoredText]

    public init(
        version: Int = KeyboardConfig.currentVersion,
        isContentAnalysisEnabled: Bool,
        lowestThreshold: Double,
        flagRule: FlagRule? = nil,
        minimumMessageLength: Int,
        sampleInterval: TimeInterval = 3.0,
        sustainedSamplesRequired: Int = 2,
        nudgeTargetRate: Double = Interview.Budget.monthly.targetRate,
        nudgePrompt: UserAuthoredText,
        keywordCues: [UserAuthoredText] = []
    ) {
        self.version = version
        self.isContentAnalysisEnabled = isContentAnalysisEnabled
        self.lowestThreshold = min(max(lowestThreshold, 0), 1)
        self.flagRule = flagRule
        self.minimumMessageLength = max(0, minimumMessageLength)
        self.sampleInterval = max(0.5, sampleInterval)
        // One is the floor: zero would mean "nudge before anything was read".
        // Five is a ceiling against a decoded value that would keep the user
        // waiting half a minute for a nudge that never comes.
        self.sustainedSamplesRequired = min(max(1, sustainedSamplesRequired), 5)
        // Clamped away from 0 and 1: a rate of zero asks for a bar nothing can
        // clear, and a rate of one asks to be interrupted constantly.
        self.nudgeTargetRate = min(max(0.0001, nudgeTargetRate), 0.5)
        self.nudgePrompt = nudgePrompt
        self.keywordCues = keywordCues
    }

    public static let defaultPrompt = UserAuthoredText(
        literal: "Take a breath. You can always send it in five minutes."
    )

    /// A key added later must not break a config already written to the App
    /// Group — the keyboard would fall back to its default and quietly stop
    /// honouring every setting the user had chosen.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            version: try c.decodeIfPresent(Int.self, forKey: .version) ?? KeyboardConfig.currentVersion,
            isContentAnalysisEnabled: try c.decode(Bool.self, forKey: .isContentAnalysisEnabled),
            lowestThreshold: try c.decode(Double.self, forKey: .lowestThreshold),
            flagRule: try c.decodeIfPresent(FlagRule.self, forKey: .flagRule),
            minimumMessageLength: try c.decode(Int.self, forKey: .minimumMessageLength),
            sampleInterval: try c.decodeIfPresent(TimeInterval.self, forKey: .sampleInterval) ?? 3.0,
            sustainedSamplesRequired: try c.decodeIfPresent(Int.self, forKey: .sustainedSamplesRequired) ?? 2,
            nudgeTargetRate: try c.decodeIfPresent(Double.self, forKey: .nudgeTargetRate)
                ?? Interview.Budget.monthly.targetRate,
            nudgePrompt: try c.decode(UserAuthoredText.self, forKey: .nudgePrompt),
            keywordCues: try c.decodeIfPresent([UserAuthoredText].self, forKey: .keywordCues) ?? []
        )
    }

    /// Codable synthesis bypasses `init(...)`, so a config decoded from disk has not been
    /// clamped. Anything reading a config off the wire should run it through this first.
    /// (`nudgePrompt` and `keywordCues` need no clamping — `UserAuthoredText`'s own
    /// decoder rejects empty and over-long values.)
    public func sanitized() -> KeyboardConfig {
        KeyboardConfig(
            version: version,
            isContentAnalysisEnabled: isContentAnalysisEnabled,
            lowestThreshold: lowestThreshold.isFinite ? lowestThreshold : 1.0,
            flagRule: flagRule.flatMap { FlagRuleValidation.isUsable($0) ? $0 : nil },
            minimumMessageLength: minimumMessageLength,
            sampleInterval: sampleInterval.isFinite ? sampleInterval : 3.0,
            sustainedSamplesRequired: sustainedSamplesRequired,
            nudgeTargetRate: nudgeTargetRate.isFinite ? nudgeTargetRate : Interview.Budget.monthly.targetRate,
            nudgePrompt: nudgePrompt,
            keywordCues: keywordCues
        )
    }

    // NOTE for the host app: `static func derive(from rules: [Rule], prompt:)` stays in
    // `KeyboardBridge.swift` as an `extension KeyboardConfig`. It depends on `Rule`,
    // which is host-private and must not leak into a module the keyboard links.
}

// MARK: - Keyboard → host

/// Written by the keyboard on appearance so the host knows it exists and whether Full
/// Access is on. Text-free by construction, like every inbound type.
///
/// Onboarding cannot confirm the Full Access step without this: a keyboard with Full
/// Access off cannot write to the shared container at all, so the *absence* of a
/// heartbeat is itself information, and its presence with `hasFullAccess == true` is
/// the only positive proof the host can get.
public struct KeyboardHeartbeat: TextFreePayload, Hashable {
    public let lastActiveAt: Date
    public let hasFullAccess: Bool
    public let keyboardBuild: SignalSourceTag

    public init(lastActiveAt: Date, hasFullAccess: Bool, keyboardBuild: SignalSourceTag) {
        self.lastActiveAt = lastActiveAt
        self.hasFullAccess = hasFullAccess
        self.keyboardBuild = keyboardBuild
    }
}
