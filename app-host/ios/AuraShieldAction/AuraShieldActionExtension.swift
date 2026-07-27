//
//  AuraShieldActionExtension.swift
//  AuraShieldAction (extension target: com.jasperdeen.aura.shieldaction)
//
//  Handles the two buttons on the shield.
//
//  Primary ("Not now")   → `.close`. The app closes; the shield stays.
//  Secondary ("Open Aura") → the user wants to talk, or wants out.
//
//  GETTING BACK TO THE HOST APP HAS BEEN THE HARD PART.
//  Extensions cannot call `UIApplication.shared.open`, so historically there was no
//  supported way to launch the containing app from a shield; the usual workaround was to
//  post a local notification and make the user tap it. iOS 26.5 added
//  `ShieldActionResponse.openParentalControlsApp`, documented as instructing the system
//  to open the app responsible for the shield — which is exactly this case.
//
//  That newer response is behind the `AURA_SHIELD_OPEN_APP` compilation condition rather
//  than an `#available` check, deliberately: this file has never been compiled (there is
//  no Swift toolchain on the machine it was written on), and referencing a symbol that a
//  given SDK does not vend is a build error that `#available` does not prevent. Turn the
//  flag on in Xcode once the symbol is confirmed present, and delete the flag. The
//  notification fallback below is a working implementation, not a placeholder.
//
//  IT DOES NOT UNLOCK. A shield button that ends the lockout would make every lockout
//  one tap deep, in the exact moment the user asked to be slowed down. Ending a lockout
//  is deliberately a trip back into Aura — where it is then unconditional, immediate and
//  unconfirmed.
//
//  TARGET MEMBERSHIP: same Core files as the other two extensions. Needs its own Family
//  Controls entitlement and its own distribution approval.
//

import Foundation
import ManagedSettings
import UserNotifications
import OSLog

final class AuraShieldActionExtension: ShieldActionDelegate {

    private let log = Logger(subsystem: AppGroup.shieldActionBundleID, category: "shield-action")

    override func handle(
        action: ShieldAction,
        for application: ApplicationToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        respond(to: action, completionHandler: completionHandler)
    }

    override func handle(
        action: ShieldAction,
        for webDomain: WebDomainToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        respond(to: action, completionHandler: completionHandler)
    }

    override func handle(
        action: ShieldAction,
        for category: ActivityCategoryToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        respond(to: action, completionHandler: completionHandler)
    }

    // MARK: - Response

    private func respond(
        to action: ShieldAction,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        switch action {
        case .primaryButtonPressed:
            completionHandler(.close)

        case .secondaryButtonPressed:
            #if AURA_SHIELD_OPEN_APP
            completionHandler(.openParentalControlsApp)
            #else
            postReturnNotification()
            completionHandler(.close)
            #endif

        @unknown default:
            completionHandler(.close)
        }
    }

    /// Fallback route back to the app: a notification the user taps. One extra tap, but
    /// it works on every OS version.
    private func postReturnNotification() {
        let content = UNMutableNotificationContent()
        content.title = "Aura"
        content.body = "Tap to talk it through, or to end the lockout."
        content.categoryIdentifier = "aura.intervention"
        content.interruptionLevel = .timeSensitive
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "aura.return.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { [log] error in
            if error != nil { log.error("return notification failed") }
        }
    }
}
