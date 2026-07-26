//
//  KeyboardBridge.swift
//  AuraHost — Core/Bridge
//
//  The outbound half of the App Group boundary, plus the keyboard liveness probe.
//
//  Direction is the whole point of the privacy design, so state it plainly:
//
//     keyboard → host   `AuraSignal`, `KeyboardHeartbeat`   text-free by construction
//     host → keyboard   `KeyboardConfig`                    may carry `UserAuthoredText`
//
//  `KeyboardConfig` is allowed to carry text because that text is the *user's own*,
//  typed into Aura's settings — their nudge prompt, their trigger cues. It travels
//  outward so the reflect card can show the user their own words. Nothing observed by
//  the keyboard ever travels back.
//

import Foundation

// MARK: - Host → keyboard

struct KeyboardConfig: Codable, Sendable, Equatable {

    static let currentVersion = 1

    var version: Int

    /// Master switch. Off means the keyboard runs its offline mode only — which it must
    /// do anyway when Full Access is off (`planning/00-v1-scope.md` §A-0).
    var isContentAnalysisEnabled: Bool

    /// The lowest `effectiveThreshold` across all enabled rules. The keyboard can use it
    /// as a cheap pre-filter: below this, no rule could possibly fire, so there is no
    /// point emitting a signal. Purely an optimisation — the host re-evaluates every
    /// rule properly.
    var lowestThreshold: Double

    /// Smallest `minimumMessageLength` across enabled rules, same reasoning.
    var minimumMessageLength: Int

    /// Seconds between classifier samples.
    var sampleInterval: TimeInterval

    /// What the reflect card says — the user's own prompt (§A-2: "a prompt the user
    /// wrote or customized").
    var nudgePrompt: UserAuthoredText

    /// Words the user flagged, for on-device matching in the keyboard.
    /// NOT YET CONSUMED by the keyboard build in `app-host/keyboards/ios/`.
    var keywordCues: [UserAuthoredText]

    init(
        version: Int = KeyboardConfig.currentVersion,
        isContentAnalysisEnabled: Bool,
        lowestThreshold: Double,
        minimumMessageLength: Int,
        sampleInterval: TimeInterval = 3.0,
        nudgePrompt: UserAuthoredText,
        keywordCues: [UserAuthoredText] = []
    ) {
        self.version = version
        self.isContentAnalysisEnabled = isContentAnalysisEnabled
        self.lowestThreshold = min(max(lowestThreshold, 0), 1)
        self.minimumMessageLength = max(0, minimumMessageLength)
        self.sampleInterval = max(0.5, sampleInterval)
        self.nudgePrompt = nudgePrompt
        self.keywordCues = keywordCues
    }

    static let defaultPrompt = UserAuthoredText(
        literal: "Take a breath. You can always send it in five minutes."
    )

    /// Derive the keyboard's config from the current rule set. When nothing is enabled,
    /// content analysis is switched off entirely rather than left running pointlessly —
    /// which also means the keyboard stops reading text at all.
    static func derive(from rules: [Rule], prompt: UserAuthoredText = KeyboardConfig.defaultPrompt) -> KeyboardConfig {
        let enabled = rules.filter(\.isEnabled)
        guard !enabled.isEmpty else {
            return KeyboardConfig(
                isContentAnalysisEnabled: false,
                lowestThreshold: 1.0,
                minimumMessageLength: Int.max / 2,
                nudgePrompt: prompt
            )
        }
        return KeyboardConfig(
            isContentAnalysisEnabled: true,
            lowestThreshold: enabled.map(\.trigger.effectiveThreshold).min() ?? 1.0,
            minimumMessageLength: enabled.map(\.trigger.minimumMessageLength).min() ?? 0,
            nudgePrompt: prompt,
            keywordCues: enabled.flatMap(\.trigger.keywordCues)
        )
    }
}

// MARK: - Keyboard → host

/// Written by the keyboard on appearance so the host knows it exists and whether Full
/// Access is on. Text-free by construction, like every inbound type.
///
/// NOT YET WRITTEN by the keyboard build in `app-host/keyboards/ios/` — see the issues
/// list. `KeyboardStatusProbe` degrades to weaker evidence when it is absent, and the
/// onboarding UI says "we can't tell" rather than guessing wrong.
struct KeyboardHeartbeat: TextFreePayload, Hashable {
    let lastActiveAt: Date
    let hasFullAccess: Bool
    let keyboardBuild: SignalSourceTag
}

/// What the host can honestly say about the keyboard's install state.
enum KeyboardStatus: Equatable {
    /// A heartbeat, or a signal, proves the keyboard has run.
    case activeWithFullAccess(lastSeen: Date)
    case activeWithoutFullAccess(lastSeen: Date)
    /// The keyboard appears in the user's enabled-keyboards list, but has not run yet.
    case installedNotYetUsed
    /// No evidence either way. Not the same as "not installed".
    case unknown

    var isConfirmedActive: Bool {
        switch self {
        case .activeWithFullAccess, .activeWithoutFullAccess: return true
        case .installedNotYetUsed, .unknown: return false
        }
    }
}

protocol KeyboardStatusProbing {
    func status(now: Date) -> KeyboardStatus
    func writeConfig(_ config: KeyboardConfig) throws
}

final class KeyboardBridge: KeyboardStatusProbing {

    /// A heartbeat older than this is treated as stale rather than current.
    static let heartbeatFreshness: TimeInterval = 30 * 24 * 60 * 60

    private let defaults: UserDefaults?
    private let files: FileStoring
    private let signals: SignalStore

    init(
        defaults: UserDefaults? = AppGroup.sharedDefaults(),
        files: FileStoring,
        signals: SignalStore
    ) {
        self.defaults = defaults
        self.files = files
        self.signals = signals
    }

    func status(now: Date) -> KeyboardStatus {
        // Strongest evidence: an explicit heartbeat.
        if let data = defaults?.data(forKey: AppGroup.Key.keyboardHeartbeat),
           let beat = try? AuraCoders.wireDecoder.decode(KeyboardHeartbeat.self, from: data),
           now.timeIntervalSince(beat.lastActiveAt) < Self.heartbeatFreshness {
            return beat.hasFullAccess
                ? .activeWithFullAccess(lastSeen: beat.lastActiveAt)
                : .activeWithoutFullAccess(lastSeen: beat.lastActiveAt)
        }

        // Next best: a signal exists, which the keyboard can only write with Full Access
        // (the shared container requires `RequestsOpenAccess`).
        let read = signals.readAll(now: now)
        if let newest = read.signals.map(\.timestamp).max() {
            return .activeWithFullAccess(lastSeen: newest)
        }

        // Weakest: the user's own enabled-keyboards list. This is `UserDefaults.standard`
        // in Aura's own container, not a private API, but it is undocumented and has
        // changed shape before — so it is only ever used to say "installed", never to
        // say "not installed".
        if let enabled = UserDefaults.standard.object(forKey: "AppleKeyboards") as? [String],
           enabled.contains(where: { $0.contains(AppGroup.keyboardBundleID) }) {
            return .installedNotYetUsed
        }

        return .unknown
    }

    func writeConfig(_ config: KeyboardConfig) throws {
        let data = try AuraCoders.documentEncoder.encode(config)
        try files.write(data, to: .keyboardConfig)
    }
}

/// Test double.
final class FakeKeyboardStatusProbe: KeyboardStatusProbing {
    var stubbedStatus: KeyboardStatus = .unknown
    private(set) var writtenConfigs: [KeyboardConfig] = []
    var writeError: Error?

    init(stubbedStatus: KeyboardStatus = .unknown) { self.stubbedStatus = stubbedStatus }

    func status(now: Date) -> KeyboardStatus { stubbedStatus }

    func writeConfig(_ config: KeyboardConfig) throws {
        if let writeError { throw writeError }
        writtenConfigs.append(config)
    }
}
