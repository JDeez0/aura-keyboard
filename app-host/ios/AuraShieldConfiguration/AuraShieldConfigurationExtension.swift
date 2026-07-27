//
//  AuraShieldConfigurationExtension.swift
//  AuraShieldConfiguration (extension target: com.jasperdeen.aura.shieldconfig)
//
//  The screen a person sees when they open an app Aura is holding. It is the most
//  emotionally loaded surface in the product — someone reaches for an app in a bad
//  moment and gets stopped — so the copy matters more than the code.
//
//  `ShieldConfiguration` is a fixed template, not a view. The only things Aura controls
//  are: background blur style, background colour, an icon, a title, a subtitle, a primary
//  button label + its background colour, and a secondary button label. There is no way
//  to supply arbitrary SwiftUI.
//  <https://developer.apple.com/documentation/managedsettingsui/shieldconfiguration>
//
//  Copy rules applied here:
//    • The user's own sentence is the subtitle. They wrote it for this moment.
//    • Nothing scolds, nothing gamifies, nothing congratulates.
//    • The way out is a visible button, not a hidden gesture.
//    • Claims language stays green: no state, no diagnosis, no clinical framing.
//
//  TARGET MEMBERSHIP: same Core files as AuraDeviceActivityMonitor (see that file's
//  header and app-host/ios/README.md). Needs its own Family Controls entitlement and its
//  own distribution approval.
//

import Foundation
import ManagedSettings
import ManagedSettingsUI
import UIKit

final class AuraShieldConfigurationExtension: ShieldConfigurationDataSource {

    private lazy var files = AppGroupFileStore()
    private lazy var sharedState = SharedStateStore(files: files)

    override func configuration(shielding application: Application) -> ShieldConfiguration {
        auraConfiguration()
    }

    override func configuration(
        shielding application: Application,
        in category: ActivityCategory
    ) -> ShieldConfiguration {
        auraConfiguration()
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        auraConfiguration()
    }

    override func configuration(
        shielding webDomain: WebDomain,
        in category: ActivityCategory
    ) -> ShieldConfiguration {
        auraConfiguration()
    }

    // MARK: - Shared configuration

    /// The shield extension is handed an opaque token and is not told which of Aura's
    /// stores caused the block, so exact attribution is impossible. The most recent
    /// unexpired lockout is the best available answer and is correct in the ordinary
    /// single-lockout case.
    private func auraConfiguration() -> ShieldConfiguration {
        let state = sharedState.load()
        let lockout = state.lockoutForShield(now: Date())

        let subtitle = lockout?.shieldMessage.value
            ?? "You asked Aura to hold this one for a bit."

        let title = lockout.map { "“\($0.ruleNameSnapshot.value)”" } ?? "Aura"

        return ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: UIColor(white: 0.06, alpha: 0.92),
            icon: nil,
            title: ShieldConfiguration.Label(
                text: title,
                color: .white
            ),
            subtitle: ShieldConfiguration.Label(
                text: subtitleWithTime(subtitle, lockout: lockout),
                color: UIColor(white: 0.82, alpha: 1.0)
            ),
            primaryButtonLabel: ShieldConfiguration.Label(
                text: state.shieldPrimaryButtonLabel,
                color: .black
            ),
            primaryButtonBackgroundColor: UIColor(white: 0.95, alpha: 1.0),
            secondaryButtonLabel: ShieldConfiguration.Label(
                text: state.shieldSecondaryButtonLabel,
                color: UIColor(white: 0.82, alpha: 1.0)
            )
        )
    }

    private func subtitleWithTime(_ message: String, lockout: ActiveLockout?) -> String {
        guard let lockout else { return message }
        let remaining = lockout.remaining(at: Date())
        guard remaining > 0 else { return message }
        let minutes = max(1, Int((remaining / 60).rounded(.up)))
        return "\(message)\n\n\(minutes) minute\(minutes == 1 ? "" : "s") left. You can end it from Aura whenever you want."
    }
}
