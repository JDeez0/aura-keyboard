//
//  SharedState.swift
//  AuraHost — Core/Shield
//
//  The slice of state the Screen Time extensions need. Written by the host app, read by
//  `AuraDeviceActivityMonitor`, `AuraShieldConfiguration` and `AuraShieldAction`.
//
//  Kept separate from `AuraDocument` on purpose:
//    • it has a different data-protection class (extensions run while the device is
//      locked, so this file must be `.completeUntilFirstUserAuthentication`);
//    • it must not contain the reflection journal — an extension has no business being
//      able to read the user's written notes;
//    • it is small, so an extension parses it in microseconds under a tight memory cap.
//
//  It contains no signal data and no reflection text. Least privilege, applied to Aura's
//  own extensions.
//

import Foundation

struct SharedState: Codable, Sendable, Equatable {

    static let currentVersion = 1

    var version: Int
    var activeLockouts: [ActiveLockout]
    /// Copy for the shield's buttons. Shipped strings, not user text.
    var shieldPrimaryButtonLabel: String
    var shieldSecondaryButtonLabel: String

    init(
        version: Int = SharedState.currentVersion,
        activeLockouts: [ActiveLockout] = [],
        shieldPrimaryButtonLabel: String = "Not now",
        shieldSecondaryButtonLabel: String = "Open Aura"
    ) {
        self.version = version
        self.activeLockouts = activeLockouts
        self.shieldPrimaryButtonLabel = shieldPrimaryButtonLabel
        self.shieldSecondaryButtonLabel = shieldSecondaryButtonLabel
    }

    static let empty = SharedState()

    /// Which lockout's copy the shield should show.
    ///
    /// `ShieldConfigurationDataSource` is handed an opaque `ApplicationToken` and cannot
    /// be told which of Aura's stores caused the shield, so exact attribution is
    /// impossible. The most recently started, unexpired lockout is the best available
    /// guess and is right in the overwhelmingly common single-lockout case.
    func lockoutForShield(now: Date) -> ActiveLockout? {
        activeLockouts
            .filter { !$0.isExpired(at: now) }
            .max { $0.startedAt < $1.startedAt }
    }

    func freeSlots() -> [Int] {
        let used = Set(activeLockouts.map(\.slot))
        return (0..<AppGroup.StoreName.poolSize).filter { !used.contains($0) }
    }
}

/// Read/write access to `SharedState`, usable from the host app *and* from the
/// extensions (which cannot see the rest of the app's code and so get their own tiny
/// copy of this file in their target — see `app-host/ios/README.md`, target membership).
struct SharedStateStore {

    private let files: FileStoring

    init(files: FileStoring) { self.files = files }

    func load() -> SharedState {
        // `try?` flattens the nested optional, so this covers both "throw" and "absent".
        guard let data = try? files.read(.sharedState) else { return .empty }
        guard let state = try? AuraCoders.documentDecoder.decode(SharedState.self, from: data) else {
            return .empty
        }
        guard state.version == SharedState.currentVersion else { return .empty }
        return state
    }

    func save(_ state: SharedState) throws {
        var state = state
        state.version = SharedState.currentVersion
        let data = try AuraCoders.documentEncoder.encode(state)
        try files.write(data, to: .sharedState)
    }

    func clear() throws { try files.delete(.sharedState) }
}
