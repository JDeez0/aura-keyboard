//
//  CriticalAppPolicy.swift
//  AuraHost — Core/Models
//
//  "Critical-app exemptions (Phone, Maps, emergency) enforced by default and
//  user-extendable" — planning/00-v1-scope.md §A-4.
//
//  READ THIS BEFORE TRUSTING THE EXEMPTION LIST.
//
//  `FamilyActivityPicker` hands back opaque `ApplicationToken`s. Aura cannot read a
//  bundle identifier out of one; that opacity is deliberate on Apple's part (an app
//  that can enumerate installed apps is a fingerprinting vector). So a bundle-ID
//  denylist alone is *not* enforceable against a picker selection on iOS ≤ 26.3.
//
//  There is now a path out: iOS 26.4 added `FamilyActivityData` plus the
//  `com.apple.developer.family-controls.app-and-website-usage` entitlement, which —
//  with `AuthorizationStatus.approvedWithDataAccess` — exposes real bundle
//  identifiers and website domains.
//  <https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.developer.family-controls.app-and-website-usage>
//  When that entitlement is granted, resolved identifiers land in
//  `AppSelection.resolvedBundleIDs` and `filter(_:)` below becomes a real, hard filter.
//
//  Until then, exemption is enforced by four mechanisms that DO work without knowing
//  what the tokens are:
//
//    1. Filter every identifier Aura *can* see (defaults, tests, and — where granted —
//       resolved identifiers). Same code path either way.
//    2. Refuse category-wide selections by default. A category is an unbounded set;
//       shielding "all Social" can sweep in something the user needs. Individual app
//       picks are bounded and deliberate.
//    3. Refuse selections above the silent 50-token shield limit, and warn well before
//       it, so "I locked my entire phone" is not reachable by accident.
//    4. Guarantee an always-reachable, never-shielded escape hatch: Aura's own
//       `endAllLockouts()` is unconditional, has no confirmation gate, and is exposed in
//       Settings, on the Home tab, and (iOS 26.5+) from the shield's own secondary
//       button via `ShieldActionResponse.openParentalControlsApp`.
//
//  Mechanism 4 is the one that actually protects the user in the token-opaque case.
//  Mechanisms 1–3 are real but partial, and the app says so in plain language rather
//  than implying a guarantee it cannot make.
//

import Foundation
import AuraSignalKit

struct CriticalAppPolicy: Codable, Sendable, Hashable {

    /// Apps Aura will never knowingly shield. Reverse-DNS identifiers for the iOS
    /// system apps a person may urgently need. Additional identifiers are user-added.
    static let builtInExemptions: [BundleIdentifier] = [
        BundleIdentifier(unsafeTrusted: "com.apple.mobilephone"),      // Phone
        BundleIdentifier(unsafeTrusted: "com.apple.MobileSMS"),        // Messages
        BundleIdentifier(unsafeTrusted: "com.apple.facetime"),         // FaceTime
        BundleIdentifier(unsafeTrusted: "com.apple.Maps"),             // Maps
        BundleIdentifier(unsafeTrusted: "com.apple.Health"),           // Health / Medical ID
        BundleIdentifier(unsafeTrusted: "com.apple.Preferences"),      // Settings
        BundleIdentifier(unsafeTrusted: "com.apple.mobiletimer"),      // Clock / alarms
        BundleIdentifier(unsafeTrusted: "com.apple.findmy"),           // Find My
        BundleIdentifier(unsafeTrusted: "com.apple.Passbook"),         // Wallet
        BundleIdentifier(unsafeTrusted: "com.apple.mobilecal"),        // Calendar
        BundleIdentifier(unsafeTrusted: "com.jasperdeen.aura")             // Aura itself
    ]

    /// Human-readable names, for the Settings list. Parallel to `builtInExemptions`.
    static let builtInExemptionNames: [BundleIdentifier: String] = [
        BundleIdentifier(unsafeTrusted: "com.apple.mobilephone"): "Phone",
        BundleIdentifier(unsafeTrusted: "com.apple.MobileSMS"):   "Messages",
        BundleIdentifier(unsafeTrusted: "com.apple.facetime"):    "FaceTime",
        BundleIdentifier(unsafeTrusted: "com.apple.Maps"):        "Maps",
        BundleIdentifier(unsafeTrusted: "com.apple.Health"):      "Health & Medical ID",
        BundleIdentifier(unsafeTrusted: "com.apple.Preferences"): "Settings",
        BundleIdentifier(unsafeTrusted: "com.apple.mobiletimer"): "Clock",
        BundleIdentifier(unsafeTrusted: "com.apple.findmy"):      "Find My",
        BundleIdentifier(unsafeTrusted: "com.apple.Passbook"):    "Wallet",
        BundleIdentifier(unsafeTrusted: "com.apple.mobilecal"):   "Calendar",
        BundleIdentifier(unsafeTrusted: "com.jasperdeen.aura"):       "Aura"
    ]

    /// Apple's `ManagedSettingsStore` silently ignores a shield set larger than this.
    /// It does not throw; the shield simply does not apply. Verified via developer
    /// forum thread 733361 — absent from Apple's own documentation.
    static let shieldTokenLimit = 50

    /// Warn the user above this many apps: "this is starting to look like your whole phone".
    static let crowdedSelectionWarningThreshold = 20

    /// User-extendable exemptions (§A-4: "a user-editable list").
    var userExemptions: Set<BundleIdentifier>

    /// Off by default. A category is an unbounded set of apps Aura cannot inspect.
    var allowEntireCategoryShielding: Bool

    init(userExemptions: Set<BundleIdentifier> = [], allowEntireCategoryShielding: Bool = false) {
        self.userExemptions = userExemptions
        self.allowEntireCategoryShielding = allowEntireCategoryShielding
    }

    static let `default` = CriticalAppPolicy()

    var exemptBundleIDs: Set<BundleIdentifier> {
        Set(Self.builtInExemptions).union(userExemptions)
    }

    func isExempt(_ id: BundleIdentifier) -> Bool { exemptBundleIDs.contains(id) }

    // MARK: - Enforcement

    enum Warning: Codable, Sendable, Hashable {
        /// Mechanism 1 fired: an identifiable critical app was stripped from the selection.
        case removedCriticalApps([BundleIdentifier])
        /// Mechanism 1 could not run: these tokens are opaque and were passed through.
        case opaqueTokensNotInspectable(count: Int)
        /// Mechanism 2 fired.
        case entireCategorySelectionRejected
        /// Mechanism 3, soft.
        case crowdedSelection(count: Int)

        var userFacingText: String {
            switch self {
            case .removedCriticalApps(let ids):
                let names = ids.map { CriticalAppPolicy.builtInExemptionNames[$0] ?? $0.rawValue }
                return "Aura removed \(names.joined(separator: ", ")) — those stay available no matter what."
            case .opaqueTokensNotInspectable(let count):
                return "iOS doesn't tell Aura which \(count == 1 ? "app" : "\(count) apps") you picked, " +
                       "so Aura can't check them against your always-available list. " +
                       "You can end any lockout instantly from Aura at any time."
            case .entireCategorySelectionRejected:
                return "Aura doesn't lock whole categories — a category can contain apps you'd need. " +
                       "Pick the specific apps instead."
            case .crowdedSelection(let count):
                return "\(count) apps is a lot. Lockouts work better when they're narrow."
            }
        }

        /// Whether the selection can be saved as-is.
        var isBlocking: Bool {
            if case .entireCategorySelectionRejected = self { return true }
            return false
        }
    }

    enum RejectionReason: Error, Equatable {
        case entireCategorySelectionNotAllowed
        case exceedsShieldTokenLimit(count: Int, limit: Int)
        case emptySelection
    }

    struct FilterResult: Sendable, Equatable {
        var selection: AppSelection
        var warnings: [Warning]

        var isBlocked: Bool { warnings.contains { $0.isBlocking } }
    }

    /// Strip everything Aura can identify as critical, and report what it could not check.
    /// Total function — never throws; use `validate` for the go/no-go decision.
    func filter(_ selection: AppSelection) -> FilterResult {
        var result = selection
        var warnings: [Warning] = []

        let removed = selection.resolvedBundleIDs.filter { isExempt($0) }
        if !removed.isEmpty {
            result.resolvedBundleIDs.subtract(removed)
            warnings.append(.removedCriticalApps(removed.sorted { $0.rawValue < $1.rawValue }))
        }

        let opaqueCount = selection.applicationTokens.count + selection.webDomainTokens.count
        if opaqueCount > 0 {
            warnings.append(.opaqueTokensNotInspectable(count: opaqueCount))
        }

        if selection.includesEntireCategories && !allowEntireCategoryShielding {
            result.categoryTokens = []
            result.includesEntireCategories = false
            warnings.append(.entireCategorySelectionRejected)
        }

        if result.shieldedItemCount >= Self.crowdedSelectionWarningThreshold {
            warnings.append(.crowdedSelection(count: result.shieldedItemCount))
        }

        return FilterResult(selection: result, warnings: warnings)
    }

    /// The hard gate. A selection that fails this is never handed to `ManagedSettings`.
    func validate(_ selection: AppSelection) throws {
        if selection.isEmpty {
            throw RejectionReason.emptySelection
        }
        if selection.includesEntireCategories && !allowEntireCategoryShielding {
            throw RejectionReason.entireCategorySelectionNotAllowed
        }
        // Apple enforces the token cap by silently doing nothing. Aura refuses loudly
        // instead, so a user is never told "your apps are locked" when they are not.
        let appCount = selection.applicationTokens.count + selection.resolvedBundleIDs.count
        if appCount > Self.shieldTokenLimit {
            throw RejectionReason.exceedsShieldTokenLimit(count: appCount, limit: Self.shieldTokenLimit)
        }
        if selection.webDomainTokens.count > Self.shieldTokenLimit {
            throw RejectionReason.exceedsShieldTokenLimit(
                count: selection.webDomainTokens.count, limit: Self.shieldTokenLimit
            )
        }
    }

    /// Filter, then validate. The only path the rule editor and the shield controller use.
    ///
    /// A *blocking* warning is escalated to a throw rather than quietly proceeding with
    /// the survivable remainder. Shielding two of the three things a user picked, while
    /// telling them their apps are locked, is worse than refusing and saying why.
    func sanitized(_ selection: AppSelection) throws -> FilterResult {
        let result = filter(selection)
        if result.isBlocked {
            throw RejectionReason.entireCategorySelectionNotAllowed
        }
        try validate(result.selection)
        return result
    }
}
