//
//  PrivacyInvariantTests.swift
//  AuraHostTests
//
//  This file is the enforcement mechanism for `planning/00-v1-scope.md` §C — "No
//  persistence of raw typed text. Anywhere." — and the four pillars in
//  `pre-flight/03-privacy-posture.md`.
//
//  The type system does most of the work: no free-form `String` exists on the inbound
//  App Group boundary. But the type system cannot stop a future contributor adding one.
//  These tests can, and they fail the build when someone does.
//
//  If you are here because a test in this file is failing: you have added a field to a
//  type that crosses the keyboard→host boundary, and it can hold text. That is the exact
//  thing this project promised users it made structurally impossible. Do not add the
//  type to the allowlist. Find another way.
//

import XCTest
@testable import AuraHost
import AuraSignalKit

final class PrivacyInvariantTests: XCTestCase {

    /// Types that provably cannot carry prose.
    ///
    /// `SignalSourceTag` and `BundleIdentifier` are here because their initializers
    /// reject whitespace and cap length — a sentence is not a representable value.
    /// A bare `String` is deliberately absent and must stay absent.
    private static let textFreeTypeNames: Set<String> = [
        "Date",
        "Double",
        "Int",
        "Bool",
        "UUID",
        "SignalSourceTag",
        "BundleIdentifier",
        "Optional<BundleIdentifier>",
        "Optional<Date>"
    ]

    private func storedPropertyTypeNames(of value: Any) -> [(label: String, type: String)] {
        Mirror(reflecting: value).children.map { child in
            (child.label ?? "<unlabelled>", String(describing: type(of: child.value)))
        }
    }

    // MARK: The inbound boundary

    func testAuraSignalCarriesOnlyTextFreeTypes() {
        for signal in [Fixture.signal(), Fixture.signal(bundle: "com.example.app")] {
            for property in storedPropertyTypeNames(of: signal) {
                XCTAssertTrue(
                    Self.textFreeTypeNames.contains(property.type),
                    """
                    AuraSignal.\(property.label) is a \(property.type), which is not on the \
                    text-free allowlist. A field on the keyboard→host boundary must be \
                    incapable of holding what the user typed. See the header of this file.
                    """
                )
            }
        }
    }

    func testKeyboardHeartbeatCarriesOnlyTextFreeTypes() {
        let heartbeat = KeyboardHeartbeat(
            lastActiveAt: Fixture.now,
            hasFullAccess: true,
            keyboardBuild: SignalSourceTag(unsafeTrusted: "kbd-1")
        )
        for property in storedPropertyTypeNames(of: heartbeat) {
            XCTAssertTrue(
                Self.textFreeTypeNames.contains(property.type),
                "KeyboardHeartbeat.\(property.label) is a \(property.type)"
            )
        }
    }

    /// No inbound type may hold a `UserAuthoredText` either. That type is the one text
    /// channel in the app and it only ever travels host → keyboard / host → disk; a
    /// field of that type on an inbound type would invert the direction.
    func testNoInboundTypeHoldsUserAuthoredText() {
        let inbound: [Any] = [
            Fixture.signal(bundle: "com.example.app"),
            KeyboardHeartbeat(lastActiveAt: Fixture.now, hasFullAccess: false,
                              keyboardBuild: SignalSourceTag(unsafeTrusted: "kbd-1"))
        ]
        for value in inbound {
            for property in storedPropertyTypeNames(of: value) {
                XCTAssertFalse(
                    property.type.contains("UserAuthoredText"),
                    "\(type(of: value)).\(property.label) carries text in the inbound direction"
                )
            }
        }
    }

    /// The wire format's key allowlist is the runtime half of the same guarantee.
    func testWireKeyAllowlistIsExactlyTheKnownFields() {
        XCTAssertEqual(
            AuraSignal.WireKey.all,
            ["timestamp", "escalationScore", "ruleID", "appBundleID", "messageLengthSnapshot", "schemaVersion"]
        )
        XCTAssertTrue(AuraSignal.WireKey.required.isSubset(of: AuraSignal.WireKey.all))
    }

    func testEncodedSignalContainsNoKeyOutsideTheAllowlist() throws {
        let data = try SignalDecoding.encodeBatch([Fixture.signal(bundle: "com.example.app")])
        let array = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        for object in array {
            XCTAssertTrue(Set(object.keys).isSubset(of: AuraSignal.WireKey.all))
        }
    }

    // MARK: Constrained strings

    func testSourceTagRejectsAnythingSentenceShaped() {
        XCTAssertThrowsError(try SignalSourceTag(validating: "i hate you"))
        XCTAssertThrowsError(try SignalSourceTag(validating: "Hello."))          // uppercase
        XCTAssertThrowsError(try SignalSourceTag(validating: ""))
        XCTAssertThrowsError(try SignalSourceTag(validating: String(repeating: "a", count: 65)))
        XCTAssertNoThrow(try SignalSourceTag(validating: "nb-v0"))
        XCTAssertNoThrow(try SignalSourceTag(validating: "stub-v0"))
    }

    func testBundleIdentifierRejectsAnythingSentenceShaped() {
        XCTAssertThrowsError(try BundleIdentifier(validating: "why would you say that"))
        XCTAssertThrowsError(try BundleIdentifier(validating: "com.example.app!"))
        XCTAssertThrowsError(try BundleIdentifier(validating: String(repeating: "a", count: 200)))
        XCTAssertNoThrow(try BundleIdentifier(validating: "com.apple.mobilephone"))
    }

    /// Every constrained string caps its length. Without a cap, a long enough
    /// space-free string could still encode a message.
    func testConstrainedStringsAreLengthCapped() {
        XCTAssertLessThanOrEqual(SignalSourceTag.maxLength, 64)
        XCTAssertLessThanOrEqual(BundleIdentifier.maxLength, 160)
    }

    // MARK: What actually reaches disk

    func testPersistedDocumentContainsNoFieldNamedLikeCapturedText() throws {
        var document = AuraDocument.empty
        document.rules = [Fixture.shieldingRule()]
        document.reflections = [Fixture.entry()]

        let data = try AuraCoders.documentEncoder.encode(document)
        let text = String(decoding: data, as: UTF8.self)

        // Names that would indicate captured content had crept into the document shape.
        let forbiddenKeys = ["\"typedText\"", "\"capturedText\"", "\"buffer\"", "\"keystrokes\"", "\"messageBody\""]
        for forbidden in forbiddenKeys {
            XCTAssertFalse(text.contains(forbidden), "persisted document contains \(forbidden)")
        }
    }

    /// The reflection journal holds the user's own words and derived numbers. It must
    /// not hold a signal's raw payload or anything resembling one.
    func testReflectionEntryHoldsOnlyDigestsAndUserText() {
        let entry = Fixture.entry()
        let allowed: Set<String> = [
            "UUID", "Date", "RuleID", "UserAuthoredText", "Optional<UserAuthoredText>",
            "SignalDigest", "InterventionOutcome", "Array<ReflectionMessage>", "Bool"
        ]
        for property in storedPropertyTypeNames(of: entry) {
            XCTAssertTrue(
                allowed.contains(property.type),
                "ReflectionEntry.\(property.label) is an unexpected \(property.type)"
            )
        }
    }

    // MARK: Deletion

    func testDeletingEverythingLeavesNothingBehind() throws {
        let files = InMemoryFileStore()
        let store = AuraDocumentStore(files: files)

        var document = AuraDocument.empty
        document.rules = [Fixture.rule()]
        document.reflections = [Fixture.entry()]
        document.onboarding.adultConfirmedAt = Fixture.now
        try store.save(document)

        XCTAssertTrue(files.exists(.document))
        try store.erase()

        XCTAssertFalse(files.exists(.document))
        XCTAssertFalse(files.exists(.sharedState))
        XCTAssertFalse(files.exists(.keyboardConfig))
        XCTAssertFalse(files.exists(.quarantinedDocument))

        // And a fresh load really is fresh — including onboarding, so a user who deletes
        // their data is not left half-onboarded with their age confirmation intact.
        let (reloaded, outcome) = store.load()
        XCTAssertEqual(outcome, .freshInstall)
        XCTAssertNil(reloaded.onboarding.adultConfirmedAt)
        XCTAssertTrue(reloaded.rules.isEmpty)
        XCTAssertTrue(reloaded.reflections.isEmpty)
    }

    // MARK: Age gate

    /// The age gate must not become a reason to store a birthday.
    func testOnboardingStateHasNoDateOfBirthField() {
        let state = OnboardingState(adultConfirmedAt: Fixture.now)
        for property in storedPropertyTypeNames(of: state) {
            let label = property.label.lowercased()
            XCTAssertFalse(label.contains("birth"), "OnboardingState.\(property.label) stores a birthday")
            XCTAssertFalse(label.contains("dob"), "OnboardingState.\(property.label) stores a birthday")
            XCTAssertFalse(label.contains("age"), "OnboardingState.\(property.label) stores an age")
        }
    }
}
