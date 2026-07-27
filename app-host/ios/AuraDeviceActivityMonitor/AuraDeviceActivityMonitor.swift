//
//  AuraDeviceActivityMonitor.swift
//  AuraDeviceActivityMonitor (extension target: com.jasperdeen.aura.deviceactivity)
//
//  This has to be a separate app extension target. Apple: "You should subclass
//  DeviceActivityMonitor and designate your subclass as the principal class of your app
//  extension." The containing app cannot receive interval callbacks.
//  <https://developer.apple.com/documentation/deviceactivity/deviceactivitymonitor>
//
//  It lifts shields. That is all it does, and it is written to do it in as many
//  circumstances as possible, because the failure it guards against — a person locked
//  out of their apps by a heuristic, with the timer that should free them not firing —
//  is the worst thing this product can do to someone.
//
//  Both end callbacks are handled:
//
//    intervalWillEndWarning  the real expiry for any lockout under 15 minutes.
//                            `LockoutScheduler` pads the scheduled interval out to
//                            DeviceActivity's undocumented 15-minute minimum and sets
//                            `warningTime` so this fires at the time the user asked for.
//    intervalDidEnd          the real expiry for anything 15 minutes or longer.
//
//  Neither is trusted on its own. `intervalDidEnd` is widely reported as unreliable for
//  non-repeating schedules, and callbacks only arrive while the device is in use. The
//  host app re-runs the same reconciliation on every foreground.
//
//  TARGET MEMBERSHIP (also add these files to this target — see app-host/ios/README.md):
//    Shared/AuraSignalKit/Identifiers.swift
//    Core/Models/ShieldConfig.swift
//    Core/Bridge/AppGroup.swift
//    Core/Persistence/FileStore.swift
//    Core/Persistence/AuraCoders.swift
//    Core/Shield/Lockout.swift
//    Core/Shield/SharedState.swift
//
//  ENTITLEMENT: this target needs its own `com.apple.developer.family-controls` and its
//  own App Store distribution approval. Approval granted to the container app's App ID
//  does not cover it — that is the most common cause of "works in Xcode, fails to
//  provision for TestFlight".
//

import Foundation
import DeviceActivity
import ManagedSettings
import OSLog

final class AuraDeviceActivityMonitor: DeviceActivityMonitor {

    private let log = Logger(subsystem: AppGroup.deviceActivityBundleID, category: "monitor")
    private lazy var files = AppGroupFileStore()
    private lazy var sharedState = SharedStateStore(files: files)

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        // Nothing to do: the shield was applied by the host app at the instant the rule
        // fired. Waiting for this callback to apply it would add an unbounded delay,
        // since intervals only start when the device is next used.
        log.info("interval started \(activity.rawValue, privacy: .public)")
    }

    /// Real expiry for sub-15-minute lockouts.
    override func intervalWillEndWarning(for activity: DeviceActivityName) {
        super.intervalWillEndWarning(for: activity)
        log.info("warning → lifting \(activity.rawValue, privacy: .public)")
        lift(activity)
    }

    /// Real expiry for lockouts of 15 minutes or more, and the backstop for the rest.
    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        log.info("interval ended → lifting \(activity.rawValue, privacy: .public)")
        lift(activity)
    }

    // MARK: - Lifting

    private func lift(_ activity: DeviceActivityName) {
        guard let slot = AppGroup.ActivityName.slot(from: activity.rawValue) else {
            log.error("unrecognised activity name")
            return
        }

        ManagedSettingsStore(named: ManagedSettingsStore.Name(AppGroup.StoreName.name(forSlot: slot)))
            .clearAllSettings()
        DeviceActivityCenter().stopMonitoring([activity])

        // Record it, so the host app does not come back believing the lockout is still
        // running and re-render a countdown for something already lifted.
        var state = sharedState.load()
        state.activeLockouts.removeAll { $0.slot == slot }
        do { try sharedState.save(state) }
        catch { log.error("shared state write failed in monitor extension") }
    }
}
