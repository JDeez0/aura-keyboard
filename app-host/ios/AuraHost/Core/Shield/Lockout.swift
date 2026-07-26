//
//  Lockout.swift
//  AuraHost — Core/Shield
//
//  `LockoutPlan` and `ActiveLockout` live in their own file because `ActiveLockout` is
//  one of the very few types that must be compiled into the Screen Time *extension*
//  targets as well as the app. Keeping it away from `ShieldControlling.swift` means an
//  extension does not have to drag in the protocol, the fakes, or anything else.
//
//  Extension target membership for this file: AuraHost, AuraDeviceActivityMonitor,
//  AuraShieldConfiguration, AuraShieldAction.
//

import Foundation
import AuraSignalKit

/// Everything needed to start one lockout. A value, so the whole decision is inspectable
/// in a test before any Apple framework is touched.
struct LockoutPlan: Equatable, Sendable {
    let ruleID: RuleID
    let ruleNameSnapshot: UserAuthoredText
    let selection: AppSelection
    let duration: LockoutDuration
    let shieldMessage: UserAuthoredText
    let startedAt: Date
    /// Links the lockout to the journal entry the reflection UI opens.
    let reflectionEntryID: UUID

    init(
        ruleID: RuleID,
        ruleNameSnapshot: UserAuthoredText,
        selection: AppSelection,
        duration: LockoutDuration,
        shieldMessage: UserAuthoredText,
        startedAt: Date,
        reflectionEntryID: UUID
    ) {
        self.ruleID = ruleID
        self.ruleNameSnapshot = ruleNameSnapshot
        self.selection = selection
        self.duration = duration
        self.shieldMessage = shieldMessage
        self.startedAt = startedAt
        self.reflectionEntryID = reflectionEntryID
    }
}

struct ActiveLockout: Codable, Sendable, Hashable, Identifiable {

    var id: UUID
    var ruleID: RuleID
    var ruleNameSnapshot: UserAuthoredText
    /// Index into the fixed `ManagedSettingsStore` / `DeviceActivityName` pool.
    var slot: Int
    var startedAt: Date
    /// When the shield must lift. Always the *effective* end — never
    /// `LockoutSchedule.scheduledEnd`, which may be padded out to satisfy
    /// DeviceActivity's undocumented 15-minute minimum.
    var expiresAt: Date
    var duration: LockoutDuration
    var shieldMessage: UserAuthoredText
    var reflectionEntryID: UUID
    /// How many apps/domains were handed to the shield. A count, for the UI copy.
    var itemCount: Int

    init(
        id: UUID = UUID(),
        ruleID: RuleID,
        ruleNameSnapshot: UserAuthoredText,
        slot: Int,
        startedAt: Date,
        expiresAt: Date,
        duration: LockoutDuration,
        shieldMessage: UserAuthoredText,
        reflectionEntryID: UUID,
        itemCount: Int
    ) {
        self.id = id
        self.ruleID = ruleID
        self.ruleNameSnapshot = ruleNameSnapshot
        self.slot = slot
        self.startedAt = startedAt
        self.expiresAt = expiresAt
        self.duration = duration
        self.shieldMessage = shieldMessage
        self.reflectionEntryID = reflectionEntryID
        self.itemCount = itemCount
    }

    var storeName: String { AppGroup.StoreName.name(forSlot: slot) }
    var activityName: String { AppGroup.ActivityName.name(forSlot: slot) }

    func isExpired(at now: Date) -> Bool { now >= expiresAt }
    func remaining(at now: Date) -> TimeInterval { max(0, expiresAt.timeIntervalSince(now)) }
}
