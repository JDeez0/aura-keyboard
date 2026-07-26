//
//  FamilyControlsShieldController.swift
//  AuraHost — Shield
//
//  The real Screen Time implementation of `ShieldControlling`.
//
//  NOT VERIFIED ON HARDWARE. It cannot be, from this machine — there is no macOS, no
//  Xcode, no Swift toolchain and no device here, and the
//  `com.apple.developer.family-controls` entitlement has not been granted yet
//  (`pre-flight/01-family-controls-entitlement-request.md`). Everything below is written
//  against the API surface verified in Apple's documentation in July 2026; the specific
//  points where a Mac is required to confirm behaviour are called out inline and
//  collected in `app-host/ios/README.md`.
//
//  API notes that matter, all verified 2026-07:
//
//  • `requestAuthorization(for:)` is `async throws` and current. The completion-handler
//    variant is deprecated.
//    <https://developer.apple.com/documentation/familycontrols/authorizationcenter/requestauthorization(for:)>
//  • `AuthorizationStatus` gained a FOURTH case, `.approvedWithDataAccess`, in iOS 26.4.
//    An exhaustive switch over the old three cases does not compile against a current
//    SDK. The switch below lists the *negative* cases and treats everything else as
//    approved, which is correct for both `.approved` and `.approvedWithDataAccess` and
//    compiles against any SDK.
//    <https://developer.apple.com/documentation/familycontrols/authorizationstatus>
//  • `ManagedSettingsStore` settings persist in the system, not the process — they
//    survive force-quit, reboot, and (per forum reports) even app deletion. The risk is
//    a *stuck* shield, not a lost one, which is why `reconcile` is aggressive and
//    `endAll` is unconditional.
//  • `DeviceActivityMonitor` callbacks require a separate app extension target; the app
//    itself cannot receive `intervalDidEnd`. See `AuraDeviceActivityMonitor/`.
//  • Shield token sets above ~50 are ignored *silently*. `CriticalAppPolicy.validate`
//    rejects those before they get here.
//

import Foundation
import OSLog

#if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !AURA_NO_SCREENTIME

import FamilyControls
import ManagedSettings
import DeviceActivity

final class FamilyControlsShieldController: ShieldControlling, @unchecked Sendable {

    private let lock = NSLock()
    private let sharedState: SharedStateStore
    private let calendar: Calendar
    private let log = Logger(subsystem: AppGroup.hostBundleID, category: "shield")

    private var cachedAvailability: ShieldAvailability = .unavailable(.authorizationNotDetermined)
    private var lockouts: [ActiveLockout] = []

    init(sharedState: SharedStateStore, calendar: Calendar = Calendar(identifier: .gregorian)) {
        self.sharedState = sharedState
        self.calendar = calendar
        // Rehydrate from shared state: shields outlive the process, so the app must not
        // come back believing nothing is locked.
        self.lockouts = sharedState.load().activeLockouts
        self.cachedAvailability = Self.availability(for: AuthorizationCenter.shared.authorizationStatus)
    }

    // MARK: Availability

    var availability: ShieldAvailability {
        lock.lock(); defer { lock.unlock() }
        return cachedAvailability
    }

    @discardableResult
    func refreshAvailability() async -> ShieldAvailability {
        let status = AuthorizationCenter.shared.authorizationStatus
        let resolved = Self.availability(for: status)
        lock.lock(); cachedAvailability = resolved; lock.unlock()
        return resolved
    }

    /// Negative cases are listed explicitly; anything else counts as approved. That
    /// covers `.approved` and iOS 26.4's `.approvedWithDataAccess` without naming a
    /// symbol that may not exist in an older SDK, and without an exhaustive switch that
    /// breaks on the next case Apple adds.
    private static func availability(for status: AuthorizationStatus) -> ShieldAvailability {
        switch status {
        case .notDetermined: return .unavailable(.authorizationNotDetermined)
        case .denied:        return .unavailable(.authorizationDenied)
        default:             return .available
        }
    }

    func requestAuthorization() async -> ShieldAuthorizationOutcome {
        #if targetEnvironment(simulator)
        // Family Controls authorization does not succeed in the Simulator. Failing fast
        // with the honest reason beats a confusing system error during development.
        lock.lock(); cachedAvailability = .unavailable(.simulatorUnsupported); lock.unlock()
        return .denied(.simulatorUnsupported)
        #else
        do {
            // `.individual` — the device owner regulating themselves. `.child` is the
            // guardian flow and is explicitly out of scope (`00-v1-scope.md` §B-13).
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            let resolved = await refreshAvailability()
            return resolved.isAvailable ? .granted : .denied(resolved.reason ?? .authorizationDenied)
        } catch {
            let reason = Self.reason(for: error)
            lock.lock(); cachedAvailability = .unavailable(reason); lock.unlock()
            if let familyError = error as? FamilyControlsError,
               case .authorizationCanceled = familyError {
                return .cancelled
            }
            return .denied(reason)
        }
        #endif
    }

    private static func reason(for error: Error) -> ShieldUnavailableReason {
        guard let error = error as? FamilyControlsError else { return .authorizationDenied }
        switch error {
        case .restricted, .invalidAccountType, .authenticationMethodUnavailable:
            // `invalidAccountType`: not signed into a valid iCloud account.
            // `authenticationMethodUnavailable`: the device has no passcode set, which
            // Family Controls requires for individual enrolment.
            return .restricted
        case .unavailable:
            return .entitlementUnavailable
        default:
            return .authorizationDenied
        }
    }

    // MARK: Begin

    func begin(_ plan: LockoutPlan) async -> Result<ActiveLockout, ShieldFailure> {

        guard availability.isAvailable else {
            return .failure(.unavailable(availability.reason ?? .authorizationNotDetermined))
        }

        lock.lock()
        let used = Set(lockouts.map(\.slot))
        guard let slot = (0..<AppGroup.StoreName.poolSize).first(where: { !used.contains($0) }) else {
            lock.unlock()
            return .failure(.noFreeSlot)
        }
        lock.unlock()

        let (appTokens, failedCount) = plan.selection.decodedApplicationTokens()
        let webTokens = plan.selection.decodedWebDomainTokens()

        if failedCount > 0 {
            // Stale or expired tokens (iOS 26.5 made expiry explicit). Under-shielding
            // silently would be worse than saying so, so a total failure degrades.
            log.notice("\(failedCount, privacy: .public) token(s) failed to decode — possibly expired")
        }
        guard !appTokens.isEmpty || !webTokens.isEmpty else {
            return .failure(.rejectedSelection(.emptySelection))
        }

        let schedule = LockoutScheduler.schedule(start: plan.startedAt, duration: plan.duration)

        let store = ManagedSettingsStore(named: ManagedSettingsStore.Name(AppGroup.StoreName.name(forSlot: slot)))
        if !appTokens.isEmpty { store.shield.applications = appTokens }
        if !webTokens.isEmpty { store.shield.webDomains = webTokens }

        let activityName = DeviceActivityName(AppGroup.ActivityName.name(forSlot: slot))
        let deviceActivitySchedule = DeviceActivitySchedule(
            // Both ends built from the same component set — a granularity mismatch
            // between start and end is a documented cause of callbacks never arriving.
            intervalStart: LockoutScheduler.components(for: schedule.start, calendar: calendar),
            intervalEnd: LockoutScheduler.components(for: schedule.scheduledEnd, calendar: calendar),
            repeats: false,
            warningTime: schedule.warningBefore.map(LockoutScheduler.warningComponents)
        )

        do {
            try DeviceActivityCenter().startMonitoring(activityName, during: deviceActivitySchedule)
        } catch {
            // Roll the shield back. Telling the user "locked until 4pm" when nothing will
            // ever lift it is the single worst outcome this app can produce.
            store.clearAllSettings()
            log.error("startMonitoring failed: \(String(describing: error), privacy: .public)")
            return .failure(.schedulingFailed(String(describing: error)))
        }

        let lockout = ActiveLockout(
            ruleID: plan.ruleID,
            ruleNameSnapshot: plan.ruleNameSnapshot,
            slot: slot,
            startedAt: plan.startedAt,
            expiresAt: schedule.effectiveEnd,
            duration: plan.duration,
            shieldMessage: plan.shieldMessage,
            reflectionEntryID: plan.reflectionEntryID,
            itemCount: appTokens.count + webTokens.count
        )

        lock.lock(); lockouts.append(lockout); lock.unlock()
        persist()
        return .success(lockout)
    }

    // MARK: End

    func end(lockoutID: UUID, at now: Date) async {
        lock.lock()
        guard let index = lockouts.firstIndex(where: { $0.id == lockoutID }) else {
            lock.unlock(); return
        }
        let lockout = lockouts.remove(at: index)
        lock.unlock()

        clear(slot: lockout.slot)
        persist()
    }

    func endAll(at now: Date) async {
        lock.lock()
        let all = lockouts
        lockouts = []
        lock.unlock()

        for lockout in all { clear(slot: lockout.slot) }

        // Belt and braces: clear every slot in the pool, not just the ones this process
        // knows about. Shields survive app deletion and reinstall, so a slot can be
        // shielded with no corresponding `ActiveLockout` anywhere. This is the escape
        // hatch; it must not depend on our own bookkeeping being correct.
        for slot in 0..<AppGroup.StoreName.poolSize { clear(slot: slot) }

        persist()
    }

    private func clear(slot: Int) {
        ManagedSettingsStore(named: ManagedSettingsStore.Name(AppGroup.StoreName.name(forSlot: slot)))
            .clearAllSettings()
        DeviceActivityCenter().stopMonitoring([DeviceActivityName(AppGroup.ActivityName.name(forSlot: slot))])
    }

    // MARK: Reconcile

    func reconcile(now: Date) async -> [ActiveLockout] {
        // Re-read shared state first: the DeviceActivityMonitor extension is a separate
        // process and may have ended a lockout while the app was not running.
        let persisted = sharedState.load().activeLockouts

        lock.lock()
        let known = lockouts.isEmpty ? persisted : lockouts
        let expired = known.filter { $0.isExpired(at: now) }
        lockouts = known.filter { !$0.isExpired(at: now) }
        let remaining = lockouts
        lock.unlock()

        for lockout in expired { clear(slot: lockout.slot) }
        if !expired.isEmpty { persist() }
        return remaining
    }

    var activeLockouts: [ActiveLockout] {
        lock.lock(); defer { lock.unlock() }
        return lockouts
    }

    private func persist() {
        lock.lock(); let snapshot = lockouts; lock.unlock()
        do { try sharedState.save(SharedState(activeLockouts: snapshot)) }
        catch { log.error("shared state write failed") }
    }
}

#endif

// MARK: - Factory

enum ShieldControllerFactory {

    /// Chooses the implementation once, at launch. When Screen Time is not compiled in,
    /// not entitled, or not authorized, `NudgeOnlyShieldController` takes over and v1
    /// still works — which is the shipping requirement in
    /// `planning/03-build-plan-v2-realistic.md`, Decision 4.
    static func make(sharedState: SharedStateStore, calendar: Calendar) -> ShieldControlling {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !AURA_NO_SCREENTIME
        #if targetEnvironment(simulator)
        return NudgeOnlyShieldController(reason: .simulatorUnsupported)
        #else
        return FamilyControlsShieldController(sharedState: sharedState, calendar: calendar)
        #endif
        #else
        return NudgeOnlyShieldController(reason: .frameworkUnavailable)
        #endif
    }
}
