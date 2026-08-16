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
import AuraSignalKit

// MARK: - Host → keyboard
//
// `KeyboardConfig` and `KeyboardHeartbeat` themselves live in
// `Shared/AuraSignalKit/KeyboardBridgeTypes.swift` — they are wire types, and a wire type
// declared in two places drifts silently. What stays here is the one piece of that
// contract the keyboard must NOT see: deriving a config from `[Rule]`. `Rule` is
// host-private, and putting it in a module the keyboard links would hand the keyboard
// extension the user's whole rule set for no reason.

extension KeyboardConfig {

    /// Derive the keyboard's config from the current rule set. When nothing is enabled,
    /// content analysis is switched off entirely rather than left running pointlessly —
    /// which also means the keyboard stops reading text at all.
    static func derive(from rules: [Rule],
                       prompt: UserAuthoredText = KeyboardConfig.defaultPrompt,
                       nudgeSpeed: NudgeSpeed = .afterAMoment) -> KeyboardConfig {
        let enabled = rules.filter(\.isEnabled)
        guard !enabled.isEmpty else {
            return KeyboardConfig(
                isContentAnalysisEnabled: false,
                lowestThreshold: 1.0,
                minimumMessageLength: Int.max / 2,
                sustainedSamplesRequired: nudgeSpeed.samplesRequired,
                nudgePrompt: prompt
            )
        }
        // EVERY rule the interview produced, joined by OR. Each one is a
        // separate thing the user asked to be caught, so any of them firing is
        // a reason to speak up — and taking only the first, as this did
        // originally, silently ignored everything someone said after "there's
        // something else".
        let compiled = enabled.compactMap(\.watchConfig).map { $0.compile() }
        let watched: FlagRule? = compiled.isEmpty ? nil
            : (compiled.count == 1 ? compiled[0] : .any(compiled))
        // A rule the interview built keeps its length spec in `watchConfig`,
        // where the person put it, so its trigger contributes NO minimum. Only
        // rules hand-made in the editor — where the field is visible and
        // deliberately set — still bring one.
        //
        // Doing it here rather than only when the rule is saved repairs rules
        // already on the phone, which all carry `Rule.starter`'s inherited 60.
        // That 60 is why "kill yourself" never flagged: at 13 characters the
        // sample was thrown away before the classifier saw it, by a floor its
        // author never set. `NudgePolicy.minimumScoreableLength` still applies
        // underneath, and is the only floor left.
        // Contributes ZERO, rather than abstaining. This is one shared pre-filter
        // for every rule — the keyboard decides once whether a sample is worth
        // scoring at all — so the most permissive rule has always won it via
        // `.min()`. An interview rule that abstained would leave an editor
        // rule's 60 standing and silence the interview rule right along with it,
        // which a test caught immediately.
        let lengthFloors = enabled.map { $0.watchConfig == nil ? $0.trigger.minimumMessageLength : 0 }
        return KeyboardConfig(
            isContentAnalysisEnabled: true,
            lowestThreshold: enabled.map(\.trigger.effectiveThreshold).min() ?? 1.0,
            flagRule: watched,
            minimumMessageLength: lengthFloors.min() ?? 0,
            sustainedSamplesRequired: nudgeSpeed.samplesRequired,
            // The most permissive budget across enabled rules, matching how
            // `lowestThreshold` takes the minimum: any rule may fire, so the
            // person's tolerance is the loosest one they set.
            nudgeTargetRate: enabled.compactMap { $0.watchConfig?.budget.targetRate }.max()
                ?? Interview.Budget.monthly.targetRate,
            nudgePrompt: prompt,
            keywordCues: enabled.flatMap(\.trigger.keywordCues)
        )
    }
}

// MARK: - Keyboard → host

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
