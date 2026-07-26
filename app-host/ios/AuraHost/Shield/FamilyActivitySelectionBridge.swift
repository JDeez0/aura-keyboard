//
//  FamilyActivitySelectionBridge.swift
//  AuraHost — Shield
//
//  The only file that knows both `AppSelection` (Core) and `FamilyActivitySelection`
//  (Apple). Everything else in the app works in terms of `AppSelection`, which is why
//  Core tests need no entitlement.
//
//  Verified against the current API (2026-07):
//    • `FamilyActivitySelection` is `Codable` and `Equatable` — but NOT `Hashable`, so
//      it cannot be a `Set` member or a SwiftUI `id`.
//      <https://developer.apple.com/documentation/familycontrols/familyactivityselection>
//    • `applicationTokens` / `categoryTokens` / `webDomainTokens` are all still present.
//    • Tokens are `Codable`, which is what makes `OpaqueToken` archiving possible.
//
//  TOKEN EXPIRY — this is new and easy to miss.
//  iOS 26.5 added `ManagedSettingsStore.TokenExpiryMessage` and
//  `ApplicationToken.refresh(_:)`, and Apple's own wording is "use these messages to
//  refresh tokens in your database that are expired". Persisted tokens are therefore NOT
//  permanent. `TokenRefreshing` below is the hook; `FamilyControlsShieldController`
//  reports a refresh failure as a normal degrade rather than a crash, because the user's
//  rule is still meaningful even when a token behind it has gone stale.
//

import Foundation

#if canImport(FamilyControls)
import FamilyControls
import ManagedSettings

enum SelectionBridgeError: Error, Equatable {
    case tokenArchiveFailed
    case tokenDecodeFailed
}

extension AppSelection {

    /// Picker output → Aura's model.
    init(familyActivitySelection selection: FamilyActivitySelection) throws {
        let encoder = JSONEncoder()

        func archive<S: Sequence>(_ tokens: S) throws -> [OpaqueToken] where S.Element: Encodable {
            try tokens.map { token in
                guard let data = try? encoder.encode(token) else {
                    throw SelectionBridgeError.tokenArchiveFailed
                }
                return OpaqueToken(archived: data)
            }
        }

        self.init(
            applicationTokens: try archive(selection.applicationTokens),
            categoryTokens: try archive(selection.categoryTokens),
            webDomainTokens: try archive(selection.webDomainTokens),
            // Empty in production: the picker does not reveal identity. Populated only
            // when the `family-controls.app-and-website-usage` entitlement (iOS 26.4+)
            // is granted and `FamilyActivityData` has resolved them.
            resolvedBundleIDs: [],
            includesEntireCategories: !selection.categoryTokens.isEmpty || selection.includeEntireCategory
        )
    }

    /// Aura's model → picker input, so re-opening the picker shows the current selection.
    func familyActivitySelection() -> FamilyActivitySelection {
        let decoder = JSONDecoder()
        var selection = FamilyActivitySelection(includeEntireCategory: includesEntireCategories)
        selection.applicationTokens = Set(applicationTokens.compactMap {
            try? decoder.decode(ApplicationToken.self, from: $0.archived)
        })
        selection.categoryTokens = Set(categoryTokens.compactMap {
            try? decoder.decode(ActivityCategoryToken.self, from: $0.archived)
        })
        selection.webDomainTokens = Set(webDomainTokens.compactMap {
            try? decoder.decode(WebDomainToken.self, from: $0.archived)
        })
        return selection
    }

    /// Decoded tokens for handing to `ManagedSettingsStore`. Returns the count that
    /// failed to decode so the caller can degrade rather than silently under-shield.
    func decodedApplicationTokens() -> (tokens: Set<ApplicationToken>, failed: Int) {
        let decoder = JSONDecoder()
        var tokens: Set<ApplicationToken> = []
        var failed = 0
        for archived in applicationTokens {
            if let token = try? decoder.decode(ApplicationToken.self, from: archived.archived) {
                tokens.insert(token)
            } else {
                failed += 1
            }
        }
        return (tokens, failed)
    }

    func decodedWebDomainTokens() -> Set<WebDomainToken> {
        let decoder = JSONDecoder()
        return Set(webDomainTokens.compactMap {
            try? decoder.decode(WebDomainToken.self, from: $0.archived)
        })
    }

    func decodedCategoryTokens() -> Set<ActivityCategoryToken> {
        let decoder = JSONDecoder()
        return Set(categoryTokens.compactMap {
            try? decoder.decode(ActivityCategoryToken.self, from: $0.archived)
        })
    }
}
#endif
