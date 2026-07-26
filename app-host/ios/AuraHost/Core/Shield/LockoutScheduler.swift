//
//  LockoutScheduler.swift
//  AuraHost — Core/Shield
//
//  Turning "lock these apps for 5 minutes" into something `DeviceActivity` will accept.
//
//  THE PROBLEM
//  -----------
//  `DeviceActivitySchedule` rejects short intervals with
//  `DeviceActivityCenter.MonitoringError.intervalTooShort`. The threshold is widely
//  reported as 15 minutes and is **not documented by Apple** — the error case exists in
//  the API, the number does not appear on any Apple page. Evidence: Apple Developer
//  Forums thread 729841 and the community write-ups it links.
//
//  That collides directly with the product. `planning/02-architecture.md` §Addendum
//  endorses the competitor pattern of 1–3 minute delayed interventions, and
//  `00-v1-scope.md` §A-4 promises durations "from minutes". A 15-minute floor would make
//  the shortest, most-used lockout impossible.
//
//  THE WORKAROUND
//  --------------
//  Schedule a 15-minute interval and use `warningTime` to get an earlier callback:
//
//      intervalStart  = now
//      intervalEnd    = now + 15 min          (satisfies the minimum)
//      warningTime    = 15 min − desired      (so intervalWillEndWarning fires at
//                                              now + desired)
//
//  `DeviceActivityMonitor.intervalWillEndWarning(for:)` then lands at the real expiry,
//  where the extension clears the store and stops monitoring. The scheduled interval is
//  torn down early; nothing waits for the nominal end.
//
//  RELIABILITY — READ BEFORE TRUSTING THIS
//  ---------------------------------------
//  DeviceActivity callbacks are known-unreliable. They only fire while the device is in
//  use; non-repeating schedules frequently miss `intervalDidEnd`; mismatched
//  `DateComponents` granularity between start and end can silently prevent
//  `intervalDidStart` altogether (forum threads 820956, 757722, 689460). So the
//  extension callback is the *fast* path, not the *only* path. `ShieldReconciler` runs
//  three more:
//
//    • every host-app foreground,
//    • a local notification fired at the expiry instant, whose tap opens the app,
//    • a `BGProcessingTask` opportunistically.
//
//  A shield that outlives its window is the worst failure this app can have — it is the
//  user locked out of their own phone by a heuristic. Four independent clearers is
//  proportionate. All of them converge on `ShieldControlling.reconcile(now:)`, which is
//  idempotent.
//
//  None of the above is verified on hardware. It cannot be, from this machine.
//

import Foundation

struct LockoutSchedule: Equatable, Sendable {

    /// What is handed to `DeviceActivitySchedule.intervalStart`.
    let start: Date
    /// What is handed to `DeviceActivitySchedule.intervalEnd`.
    let scheduledEnd: Date
    /// `DeviceActivitySchedule.warningTime`, as an interval before `scheduledEnd`.
    /// `nil` when the desired duration is long enough not to need the trick.
    let warningBefore: TimeInterval?
    /// When the shield must actually lift. This is the value the app, the notification
    /// and the reconciler all use — never `scheduledEnd`.
    let effectiveEnd: Date
    /// True when `effectiveEnd < scheduledEnd`, i.e. the warning trick is load-bearing.
    let reliesOnWarningCallback: Bool
}

enum LockoutScheduler {

    /// Undocumented by Apple; sourced from `MonitoringError.intervalTooShort` reports.
    /// Kept as a named constant so the day Apple documents a different number, one line
    /// changes and the tests say what broke.
    static let minimumSchedulableInterval: TimeInterval = 15 * 60

    static func schedule(start: Date, duration: LockoutDuration) -> LockoutSchedule {
        let desired = duration.seconds
        let effectiveEnd = start.addingTimeInterval(desired)

        if desired >= minimumSchedulableInterval {
            return LockoutSchedule(
                start: start,
                scheduledEnd: effectiveEnd,
                warningBefore: nil,
                effectiveEnd: effectiveEnd,
                reliesOnWarningCallback: false
            )
        }

        let scheduledEnd = start.addingTimeInterval(minimumSchedulableInterval)
        return LockoutSchedule(
            start: start,
            scheduledEnd: scheduledEnd,
            warningBefore: minimumSchedulableInterval - desired,
            effectiveEnd: effectiveEnd,
            reliesOnWarningCallback: true
        )
    }

    /// `DeviceActivitySchedule` takes `DateComponents`, and a granularity mismatch
    /// between start and end is a documented cause of callbacks never arriving. Both
    /// ends are therefore always produced with the *same* component set, from one place.
    static func components(for date: Date, calendar: Calendar) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    }

    /// `warningTime` is a `DateComponents` duration, not a date.
    static func warningComponents(_ interval: TimeInterval) -> DateComponents {
        let total = Int(interval.rounded())
        return DateComponents(minute: total / 60, second: total % 60)
    }
}
