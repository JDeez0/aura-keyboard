//
//  CriticalAppExemptionTests.swift
//  AuraHostTests
//
//  The safety-critical logic. §A-4 of the scope promises Phone, Maps and emergency apps
//  stay available; these tests pin exactly how much of that promise is enforceable and
//  where it stops, so nobody later mistakes "warned about" for "prevented".
//

import XCTest
@testable import AuraHost
import AuraSignalKit

final class CriticalAppExemptionTests: XCTestCase {

    private let policy = CriticalAppPolicy.default

    // MARK: Identifiable apps — the hard filter

    func testBuiltInCriticalAppsAreStrippedFromASelection() {
        let selection = Fixture.selection(
            appCount: 0,
            bundleIDs: ["com.apple.mobilephone", "com.burbn.instagram", "com.apple.Maps"]
        )

        let result = policy.filter(selection)

        XCTAssertEqual(
            result.selection.resolvedBundleIDs,
            [BundleIdentifier(unsafeTrusted: "com.burbn.instagram")]
        )
        XCTAssertTrue(result.warnings.contains { warning in
            if case .removedCriticalApps(let ids) = warning { return ids.count == 2 }
            return false
        })
    }

    func testPhoneIsExempt() {
        XCTAssertTrue(policy.isExempt(BundleIdentifier(unsafeTrusted: "com.apple.mobilephone")))
    }

    func testAuraCannotShieldItself() {
        // If Aura could be shielded, the escape hatch would be unreachable — which is the
        // one mechanism that makes opaque tokens survivable.
        XCTAssertTrue(policy.isExempt(BundleIdentifier(unsafeTrusted: AppGroup.hostBundleID)))
    }

    func testUserAdditionsAreEnforcedLikeBuiltIns() {
        let banking = BundleIdentifier(unsafeTrusted: "com.example.banking")
        let extended = CriticalAppPolicy(userExemptions: [banking])
        let selection = Fixture.selection(appCount: 0, bundleIDs: ["com.example.banking", "com.example.social"])

        let result = extended.filter(selection)

        XCTAssertFalse(result.selection.resolvedBundleIDs.contains(banking))
        XCTAssertTrue(result.selection.resolvedBundleIDs.contains(BundleIdentifier(unsafeTrusted: "com.example.social")))
    }

    /// The exemption runs on the way to the shield, not only in the editor — so a rule
    /// saved before an exemption existed still respects it.
    func testExemptionAppliesToARuleSavedBeforeTheExemptionWasAdded() throws {
        let saved = Fixture.selection(appCount: 0, bundleIDs: ["com.example.banking"])
        let laterPolicy = CriticalAppPolicy(userExemptions: [BundleIdentifier(unsafeTrusted: "com.example.banking")])

        XCTAssertThrowsError(try laterPolicy.sanitized(saved)) { error in
            XCTAssertEqual(error as? CriticalAppPolicy.RejectionReason, .emptySelection)
        }
    }

    // MARK: Opaque tokens — the honest limit

    /// This is the test that documents the product's real constraint: iOS does not tell
    /// the app what was picked, so tokens pass through the filter untouched and the user
    /// is told so.
    func testOpaqueTokensCannotBeFilteredAndTheUserIsWarned() {
        let selection = Fixture.selection(appCount: 3)

        let result = policy.filter(selection)

        XCTAssertEqual(result.selection.applicationTokens.count, 3, "opaque tokens are not removable")
        XCTAssertTrue(result.warnings.contains { warning in
            if case .opaqueTokensNotInspectable(let count) = warning { return count == 3 }
            return false
        })
        XCTAssertFalse(result.isBlocked, "an un-inspectable selection is a warning, not a block")
    }

    // MARK: Categories — the compensating hard rule

    func testEntireCategorySelectionsAreRejected() {
        let selection = Fixture.selection(appCount: 1, categories: 2)

        let result = policy.filter(selection)

        XCTAssertTrue(result.selection.categoryTokens.isEmpty)
        XCTAssertFalse(result.selection.includesEntireCategories)
        XCTAssertTrue(result.isBlocked)
        XCTAssertThrowsError(try policy.validate(selection)) { error in
            XCTAssertEqual(error as? CriticalAppPolicy.RejectionReason, .entireCategorySelectionNotAllowed)
        }
    }

    func testCategoriesCanBeAllowedExplicitly() throws {
        let permissive = CriticalAppPolicy(allowEntireCategoryShielding: true)
        let selection = Fixture.selection(appCount: 1, categories: 1)

        XCTAssertNoThrow(try permissive.validate(selection))
        XCTAssertFalse(permissive.filter(selection).isBlocked)
    }

    // MARK: The silent iOS limit

    /// `ManagedSettingsStore` ignores a shield set larger than ~50 without raising an
    /// error. Aura refuses loudly instead, so a user is never told "your apps are locked"
    /// when in fact nothing happened.
    func testSelectionsAboveTheSilentTokenLimitAreRejected() {
        let tooMany = Fixture.selection(appCount: CriticalAppPolicy.shieldTokenLimit + 1)

        XCTAssertThrowsError(try policy.validate(tooMany)) { error in
            guard case .exceedsShieldTokenLimit(let count, let limit)? = error as? CriticalAppPolicy.RejectionReason else {
                return XCTFail("wrong error: \(error)")
            }
            XCTAssertEqual(count, CriticalAppPolicy.shieldTokenLimit + 1)
            XCTAssertEqual(limit, CriticalAppPolicy.shieldTokenLimit)
        }
    }

    func testExactlyTheLimitIsAllowed() {
        XCTAssertNoThrow(try policy.validate(Fixture.selection(appCount: CriticalAppPolicy.shieldTokenLimit)))
    }

    func testCrowdedSelectionsWarnBeforeTheHardLimit() {
        let crowded = Fixture.selection(appCount: CriticalAppPolicy.crowdedSelectionWarningThreshold)
        let result = policy.filter(crowded)

        XCTAssertTrue(result.warnings.contains { warning in
            if case .crowdedSelection = warning { return true }
            return false
        })
        XCTAssertFalse(result.isBlocked, "crowded is a nudge, not a refusal")
    }

    // MARK: Empty

    func testEmptySelectionIsRejectedByValidateNotByFilter() {
        XCTAssertThrowsError(try policy.validate(.empty)) { error in
            XCTAssertEqual(error as? CriticalAppPolicy.RejectionReason, .emptySelection)
        }
        XCTAssertFalse(policy.filter(.empty).isBlocked)
    }

    // MARK: Warning copy

    /// The warnings are shown to a person mid-configuration, so they have to say
    /// something true and useful, and must never claim a guarantee Aura cannot make.
    func testOpaqueTokenWarningDoesNotClaimAGuarantee() {
        let text = CriticalAppPolicy.Warning.opaqueTokensNotInspectable(count: 3).userFacingText
        XCTAssertTrue(text.contains("iOS doesn't tell Aura"))
        XCTAssertTrue(text.contains("end any lockout"))
    }

    func testRemovedAppsWarningNamesTheAppsInPlainEnglish() {
        let text = CriticalAppPolicy.Warning
            .removedCriticalApps([BundleIdentifier(unsafeTrusted: "com.apple.mobilephone")])
            .userFacingText
        XCTAssertTrue(text.contains("Phone"), "should use the friendly name, not the bundle id")
    }
}
