//
//  AppGroup.swift
//  AuraHost — Core/Bridge
//
//  Every identifier that crosses a process boundary, in one place. These strings must
//  match `app-host/keyboards/ios/AuraKeyboardController.swift` and the Xcode capability
//  configuration exactly; a typo produces silence, not an error.
//

import Foundation

enum AppGroup {

    /// Must be added, identically, to: the host app, the keyboard extension, the
    /// DeviceActivityMonitor extension, the ShieldConfiguration extension, and the
    /// ShieldAction extension.
    static let identifier = "group.com.jasper.aura"

    static let hostBundleID = "com.jasperdeen.aura"
    static let keyboardBundleID = "com.jasperdeen.aura.keyboard"
    static let deviceActivityBundleID = "com.jasperdeen.aura.deviceactivity"
    static let shieldConfigBundleID = "com.jasperdeen.aura.shieldconfig"
    static let shieldActionBundleID = "com.jasperdeen.aura.shieldaction"

    /// `UserDefaults` keys in the shared suite.
    enum Key {
        /// Written by `SignalEmitter` in the keyboard: a JSON array of signals, capped
        /// at 200, rewritten in full on every emit.
        static let recentSignals = "aura.recentSignals"

        /// Written by the keyboard on each appearance so the host can tell whether the
        /// keyboard is installed and whether Full Access is on.
        ///
        /// NOT YET WRITTEN — the current keyboard build has no heartbeat. The host reads
        /// it defensively and falls back to `KeyboardInstallProbe`'s weaker signals. The
        /// keyboard-side change is filed as an issue rather than assumed.
        static let keyboardHeartbeat = "aura.keyboardHeartbeat"

        /// Set by the host, read by the shield extensions, to name the currently active
        /// `ManagedSettingsStore`. Belt-and-braces alongside the shared state file.
        static let activeLockoutSummary = "aura.activeLockoutSummary"
    }

    /// Names for `ManagedSettingsStore(named:)`. iOS allows up to 50 named stores per
    /// process (WWDC22 session 110336). Aura uses a small fixed pool rather than one
    /// store per lockout, so a leaked store can never accumulate unboundedly.
    enum StoreName {
        static let prefix = "aura.lockout."
        /// Concurrent lockouts are capped well below both the 50-store limit and the
        /// (undocumented, ~20) DeviceActivity activity limit — and each lockout consumes
        /// one activity, so this leaves headroom.
        static let poolSize = 8

        static func name(forSlot slot: Int) -> String { "\(prefix)\(slot)" }
        static var all: [String] { (0..<poolSize).map(name(forSlot:)) }
    }

    /// `DeviceActivityName`s, one per lockout slot.
    enum ActivityName {
        static let prefix = "aura.window."
        static func name(forSlot slot: Int) -> String { "\(prefix)\(slot)" }
        static var all: [String] { (0..<StoreName.poolSize).map(name(forSlot:)) }

        /// Inverse of `name(forSlot:)`. Lives here rather than in the
        /// `DeviceActivityMonitor` extension so it is reachable from the app's unit
        /// tests — if this round-trip breaks, shields stop lifting, which is the worst
        /// failure this product has.
        static func slot(from rawName: String) -> Int? {
            guard rawName.hasPrefix(prefix) else { return nil }
            let suffix = rawName.dropFirst(prefix.count)
            guard let slot = Int(suffix), (0..<StoreName.poolSize).contains(slot) else { return nil }
            return slot
        }
    }

    static func sharedDefaults() -> UserDefaults? {
        UserDefaults(suiteName: identifier)
    }
}
