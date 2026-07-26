//
//  NotificationScheduling.swift
//  AuraHost — Core/Services
//
//  Local notifications only. Two jobs:
//
//  1. Tell the user something happened, since the host app is not running when the
//     keyboard fires. This is the *entire* intervention when Screen Time is unavailable.
//  2. Fire at each lockout's expiry. That notification is one of the four independent
//     paths that lift a shield (see `LockoutScheduler`): even if
//     `DeviceActivityMonitor.intervalWillEndWarning` never arrives, the notification
//     brings the user back into the app, and foregrounding runs `reconcile`.
//
//  `.timeSensitive` interruption level, never `.critical`. `00-v1-scope.md` §C: "No
//  Critical Alert notifications. Apple won't grant them for wellness; don't apply."
//

import Foundation
import AuraSignalKit
#if canImport(UserNotifications)
import UserNotifications
#endif

struct AuraNotification: Equatable, Sendable {
    enum Category: String, Sendable {
        case intervention = "aura.intervention"
        case lockoutEnded = "aura.lockout-ended"
    }

    let identifier: String
    let title: String
    let body: String
    let category: Category
    /// `nil` means deliver immediately.
    let fireAt: Date?
    /// Carried through to the tap handler so the app can open the right reflection.
    let reflectionEntryID: UUID?
    let lockoutID: UUID?
}

protocol NotificationScheduling: AnyObject {
    func requestAuthorization() async -> Bool
    func post(_ notification: AuraNotification) async
    func cancel(identifiers: [String]) async
    func cancelAll() async
}

// MARK: - Real implementation

// Apple-only: UNUserNotificationCenter has no Linux equivalent. The protocol, the
// `AuraNotification` model, `FakeNotificationScheduler` and `NotificationCopy` above and
// below are pure Foundation and DO build and test on Linux — this class is the only part
// that cannot.
#if canImport(UserNotifications)
final class UserNotificationScheduler: NotificationScheduling, @unchecked Sendable {

    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) { self.center = center }

    func requestAuthorization() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    func post(_ notification: AuraNotification) async {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.categoryIdentifier = notification.category.rawValue
        content.interruptionLevel = .timeSensitive
        content.sound = .default

        var info: [String: Any] = [:]
        if let id = notification.reflectionEntryID { info["reflectionEntryID"] = id.uuidString }
        if let id = notification.lockoutID { info["lockoutID"] = id.uuidString }
        content.userInfo = info

        var trigger: UNTimeIntervalNotificationTrigger?
        if let fireAt = notification.fireAt {
            let interval = fireAt.timeIntervalSinceNow
            // `UNTimeIntervalNotificationTrigger` rejects intervals <= 0.
            trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, interval),
                repeats: false
            )
        }

        let request = UNNotificationRequest(
            identifier: notification.identifier,
            content: content,
            trigger: trigger
        )
        try? await center.add(request)
    }

    func cancel(identifiers: [String]) async {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    func cancelAll() async {
        center.removeAllPendingNotificationRequests()
    }
}
#endif

// MARK: - Test double

final class FakeNotificationScheduler: NotificationScheduling, @unchecked Sendable {
    var authorizationGranted = true
    private(set) var posted: [AuraNotification] = []
    private(set) var cancelledIdentifiers: [String] = []
    private(set) var cancelAllCount = 0

    init() {}

    func requestAuthorization() async -> Bool { authorizationGranted }
    func post(_ notification: AuraNotification) async { posted.append(notification) }
    func cancel(identifiers: [String]) async { cancelledIdentifiers.append(contentsOf: identifiers) }
    func cancelAll() async { cancelAllCount += 1 }
}

// MARK: - Copy

/// Notification copy, in one place so it can be reviewed against
/// `docs/claims-language.md` without reading the pipeline.
enum NotificationCopy {

    static func intervention(rule: Rule, outcome: InterventionOutcome) -> (title: String, body: String) {
        switch outcome {
        case .lockoutApplied(let duration, let count):
            return (
                title: rule.name.value,
                body: "\(count) app\(count == 1 ? "" : "s") on hold for \(duration.description). Tap to talk it through."
            )
        case .nudgeOnly:
            return (
                title: rule.name.value,
                body: "Aura noticed. Nothing's locked — tap if you want to take a minute."
            )
        case .endedEarly:
            return (title: rule.name.value, body: "Lockout ended.")
        }
    }

    static func lockoutEnded(rule: UserAuthoredText) -> (title: String, body: String) {
        (title: "You're clear", body: "“\(rule.value)” is done. Your apps are back.")
    }
}
