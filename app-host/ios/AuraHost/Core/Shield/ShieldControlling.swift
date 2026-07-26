//
//  ShieldControlling.swift
//  AuraHost — Core/Shield
//
//  The Screen Time seam. Core knows about *lockouts*; it does not know about
//  `FamilyControls`, `ManagedSettings` or `DeviceActivity`. Three things follow:
//
//  1. Everything above this protocol unit-tests without an entitlement, without a
//     device, and without Apple's approval — which matters because the entitlement is
//     not granted yet (`pre-flight/01-family-controls-entitlement-request.md`).
//  2. `NudgeOnlyShieldController` is a *product mode*, not a mock. v1 must be shippable
//     with no Screen Time at all (`planning/03-build-plan-v2-realistic.md`, Decision 4),
//     so the degraded path is a first-class implementation that the app selects at
//     launch and the UI describes honestly.
//  3. Swapping in `MDMShieldController` or whatever comes next touches one file.
//

import Foundation

// MARK: - Availability

enum ShieldUnavailableReason: String, Codable, Sendable, Equatable {
    /// Built without the Screen Time frameworks (`AURA_NO_SCREENTIME`), or running on a
    /// platform that lacks them.
    case frameworkUnavailable
    /// The `com.apple.developer.family-controls` entitlement is absent from this build.
    case entitlementUnavailable
    /// The user has not been asked yet.
    case authorizationNotDetermined
    /// The user said no, or revoked it in iOS Settings.
    case authorizationDenied
    /// MDM/parental restriction, or an account type Family Controls rejects.
    case restricted
    /// Family Controls authorization does not succeed in the iOS Simulator.
    case simulatorUnsupported

    var userFacingText: String {
        switch self {
        case .frameworkUnavailable, .entitlementUnavailable:
            return "App locking isn't available in this build of Aura yet. " +
                   "Everything else works — Aura will nudge and remind you instead."
        case .authorizationNotDetermined:
            return "Aura hasn't asked for Screen Time access yet."
        case .authorizationDenied:
            return "Screen Time access is off. Aura will nudge and remind you, " +
                   "but it can't lock apps until you turn it back on."
        case .restricted:
            return "Screen Time access is restricted on this device — often a work " +
                   "profile or an account setting. Aura will nudge and remind you instead."
        case .simulatorUnsupported:
            return "Screen Time access doesn't work in the Simulator. Run on a device."
        }
    }

    /// Whether asking the user again could plausibly change the answer.
    var isRecoverableByUser: Bool {
        switch self {
        case .authorizationNotDetermined, .authorizationDenied: return true
        case .frameworkUnavailable, .entitlementUnavailable, .restricted, .simulatorUnsupported: return false
        }
    }
}

enum ShieldAvailability: Equatable, Sendable {
    case available
    case unavailable(ShieldUnavailableReason)

    var isAvailable: Bool { self == .available }

    var reason: ShieldUnavailableReason? {
        if case .unavailable(let r) = self { return r }
        return nil
    }
}

enum ShieldAuthorizationOutcome: Equatable, Sendable {
    case granted
    case denied(ShieldUnavailableReason)
    /// The user dismissed the system sheet without answering.
    case cancelled
}

// MARK: - Failure

enum ShieldFailure: Error, Equatable {
    case unavailable(ShieldUnavailableReason)
    case rejectedSelection(CriticalAppPolicy.RejectionReason)
    /// All slots in the pool are in use.
    case noFreeSlot
    /// `DeviceActivityCenter.startMonitoring` threw. The shield is rolled back so the
    /// user is never told "locked until 4pm" when nothing will lift it.
    case schedulingFailed(String)
    case underlying(String)

    var degradeReason: InterventionOutcome.DegradeReason {
        switch self {
        case .unavailable(let r):
            switch r {
            case .authorizationNotDetermined, .authorizationDenied: return .authorizationNotGranted
            default:                                                return .entitlementUnavailable
            }
        case .rejectedSelection(let r):
            switch r {
            case .emptySelection:                    return .noAppsSelected
            case .exceedsShieldTokenLimit:           return .shieldLimitReached
            case .entireCategorySelectionNotAllowed: return .selectionNotAllowed
            }
        case .noFreeSlot:        return .concurrentLockoutLimitReached
        case .schedulingFailed:  return .shieldFailed
        case .underlying:        return .shieldFailed
        }
    }
}

// MARK: - The protocol

protocol ShieldControlling: AnyObject {

    /// Last known availability. Cheap; does not hit the system.
    var availability: ShieldAvailability { get }

    /// Re-read authorization state from the system. Must be called on foreground —
    /// the user can revoke Screen Time access in iOS Settings at any time and Aura is
    /// not notified.
    @discardableResult
    func refreshAvailability() async -> ShieldAvailability

    func requestAuthorization() async -> ShieldAuthorizationOutcome

    func begin(_ plan: LockoutPlan) async -> Result<ActiveLockout, ShieldFailure>

    func end(lockoutID: UUID, at now: Date) async

    /// The unconditional escape hatch. No confirmation, no failure mode, no policy check
    /// — this is the mechanism that makes critical-app exemption survivable in the face
    /// of opaque `ApplicationToken`s (see `CriticalAppPolicy`).
    func endAll(at now: Date) async

    /// Clear anything past its expiry and return what is still running. Called on every
    /// foreground because `DeviceActivityMonitor.intervalDidEnd` is not reliable enough
    /// to be the only thing that lifts a shield.
    func reconcile(now: Date) async -> [ActiveLockout]

    var activeLockouts: [ActiveLockout] { get }
}

// MARK: - Degraded production implementation

/// v1 without Screen Time. Not a stub: this ships.
///
/// It records nothing and blocks nothing; it exists so the intervention pipeline has a
/// uniform shape whether or not Apple has granted the entitlement. The coordinator sees
/// a `ShieldFailure.unavailable`, converts it to `InterventionOutcome.nudgeOnly`, and the
/// user gets a notification and a reflection instead of a locked app.
final class NudgeOnlyShieldController: ShieldControlling, @unchecked Sendable {

    private let reason: ShieldUnavailableReason

    init(reason: ShieldUnavailableReason) { self.reason = reason }

    var availability: ShieldAvailability { .unavailable(reason) }

    func refreshAvailability() async -> ShieldAvailability { availability }

    func requestAuthorization() async -> ShieldAuthorizationOutcome { .denied(reason) }

    func begin(_ plan: LockoutPlan) async -> Result<ActiveLockout, ShieldFailure> {
        .failure(.unavailable(reason))
    }

    func end(lockoutID: UUID, at now: Date) async {}

    func endAll(at now: Date) async {}

    func reconcile(now: Date) async -> [ActiveLockout] { [] }

    var activeLockouts: [ActiveLockout] { [] }
}

// MARK: - Test double

/// Records every call and lets a test dictate outcomes. Behaves like a working shield by
/// default so coordinator tests exercise the happy path without ceremony.
final class FakeShieldController: ShieldControlling, @unchecked Sendable {

    private let lock = NSLock()

    var stubbedAvailability: ShieldAvailability = .available
    var stubbedAuthorizationOutcome: ShieldAuthorizationOutcome = .granted
    /// When set, `begin` fails with this instead of succeeding.
    var stubbedBeginFailure: ShieldFailure?
    var policy: LockoutPolicy = .default

    private(set) var beganPlans: [LockoutPlan] = []
    private(set) var endedLockoutIDs: [UUID] = []
    private(set) var endAllCallCount = 0
    private(set) var refreshCount = 0
    private(set) var authorizationRequestCount = 0
    private var storage: [ActiveLockout] = []

    init() {}

    var availability: ShieldAvailability {
        lock.lock(); defer { lock.unlock() }
        return stubbedAvailability
    }

    func refreshAvailability() async -> ShieldAvailability {
        lock.lock(); defer { lock.unlock() }
        refreshCount += 1
        return stubbedAvailability
    }

    func requestAuthorization() async -> ShieldAuthorizationOutcome {
        lock.lock(); defer { lock.unlock() }
        authorizationRequestCount += 1
        if case .granted = stubbedAuthorizationOutcome { stubbedAvailability = .available }
        return stubbedAuthorizationOutcome
    }

    func begin(_ plan: LockoutPlan) async -> Result<ActiveLockout, ShieldFailure> {
        lock.lock(); defer { lock.unlock() }
        beganPlans.append(plan)
        if let stubbedBeginFailure { return .failure(stubbedBeginFailure) }
        if case .unavailable(let reason) = stubbedAvailability {
            return .failure(.unavailable(reason))
        }
        guard let slot = (0..<AppGroup.StoreName.poolSize).first(where: { candidate in
            !storage.contains { $0.slot == candidate }
        }) else {
            return .failure(.noFreeSlot)
        }
        let lockout = ActiveLockout(
            ruleID: plan.ruleID,
            ruleNameSnapshot: plan.ruleNameSnapshot,
            slot: slot,
            startedAt: plan.startedAt,
            expiresAt: plan.startedAt.addingTimeInterval(plan.duration.seconds),
            duration: plan.duration,
            shieldMessage: plan.shieldMessage,
            reflectionEntryID: plan.reflectionEntryID,
            itemCount: plan.selection.shieldedItemCount
        )
        storage.append(lockout)
        return .success(lockout)
    }

    func end(lockoutID: UUID, at now: Date) async {
        lock.lock(); defer { lock.unlock() }
        endedLockoutIDs.append(lockoutID)
        storage.removeAll { $0.id == lockoutID }
    }

    func endAll(at now: Date) async {
        lock.lock(); defer { lock.unlock() }
        endAllCallCount += 1
        storage.removeAll()
    }

    func reconcile(now: Date) async -> [ActiveLockout] {
        lock.lock(); defer { lock.unlock() }
        storage.removeAll { $0.isExpired(at: now) }
        return storage
    }

    var activeLockouts: [ActiveLockout] {
        lock.lock(); defer { lock.unlock() }
        return storage
    }
}
