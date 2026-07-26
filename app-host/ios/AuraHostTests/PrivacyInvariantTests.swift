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
    ///
    /// `Double` is *also* deliberately absent now. It used to be here for
    /// `AuraSignal.escalationScore`, on the reasoning that a number cannot hold prose —
    /// which the privacy audit's finding B1 showed to be the exact reasoning error the
    /// whole posture rested on. A 64-bit real derived from the typed words, sampled over
    /// nested prefixes against a model shipped in plaintext, is not "text-free" in any
    /// sense that matters. Do not put it back.
    private static let textFreeTypeNames: Set<String> = [
        "Date",
        "Int",
        "Bool",
        "UUID",
        "SignalLevel",
        "LengthBucket",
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
        for signal in [Fixture.signal(), Fixture.signal(score: 0.2, length: 10)] {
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
            Fixture.signal(),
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
    ///
    /// Five keys, not six. `escalationScore` and `messageLengthSnapshot` became `level`
    /// and `lengthBucket`, `ruleID` was renamed to what it always was, and `appBundleID`
    /// is gone entirely — privacy audit B1, B2, B3.
    func testWireKeyAllowlistIsExactlyTheKnownFields() {
        XCTAssertEqual(
            AuraSignal.WireKey.all,
            ["schemaVersion", "timestamp", "level", "lengthBucket", "source"]
        )
        XCTAssertEqual(AuraSignal.WireKey.required, AuraSignal.WireKey.all,
                       "v2 requires every key; an absent one is evidence of an older writer")
    }

    /// B3, asserted as a property of the repository rather than of one type: no Swift
    /// source may declare a field that records which app the user was typing in.
    ///
    /// The reflection-based check above cannot see a field that does not exist, so it
    /// would keep passing if someone re-added `appBundleID` under a different name on a
    /// type these tests do not construct. This is the "FAIL if `appBundleID` appears
    /// anywhere in the repository's Swift sources" half of CI-1c, expressed against the
    /// two types that would carry it.
    func testNoBoundaryTypeNamesTheHostApplication() {
        let values: [Any] = [
            Fixture.signal(),
            KeyboardHeartbeat(lastActiveAt: Fixture.now, hasFullAccess: true,
                              keyboardBuild: SignalSourceTag(unsafeTrusted: "kbd-1"))
        ]
        for value in values {
            for property in storedPropertyTypeNames(of: value) {
                let label = property.label.lowercased()
                for banned in ["bundle", "package", "hostapp", "foreground"] {
                    XCTAssertFalse(label.contains(banned),
                                   "\(type(of: value)).\(property.label) records which app the user is in")
                }
            }
        }
        XCTAssertFalse(AuraSignal.WireKey.all.contains { $0.lowercased().contains("bundle") })
    }

    func testEncodedSignalContainsNoKeyOutsideTheAllowlist() throws {
        let data = try SignalDecoding.encodeBatch([Fixture.signal()])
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

    /// **The longer-lived half of B1/B2.**
    ///
    /// `AuraSignal` lives in a 64-entry rolling buffer the keyboard overwrites within a
    /// minute. A `SignalDigest` is written into the reflection journal and kept until the
    /// user deletes it — the audit's own note is that "`peakScore` persists the full
    /// real-valued score permanently". Coarsening the wire without coarsening the digest
    /// would have fixed the smaller leak and left the larger one, so this asserts the
    /// digest directly rather than trusting that it followed.
    func testSignalDigestCarriesNoContentDerivedRealNumber() {
        let digest = Fixture.entry().digest
        for property in storedPropertyTypeNames(of: digest) {
            XCTAssertFalse(["Double", "Float", "CGFloat"].contains(property.type),
                           "SignalDigest.\(property.label) is a \(property.type) derived from typed text")
        }
        XCTAssertEqual(Set(storedPropertyTypeNames(of: digest).map(\.type)),
                       ["SignalLevel", "Int", "LengthBucket", "SignalSourceTag", "Int"])
    }

    /// And on disk: the persisted document must not contain a real-valued score under any
    /// name. A reflection entry is the one thing in this app that outlives the buffer.
    func testThePersistedJournalContainsNoScore() throws {
        var document = AuraDocument.empty
        document.reflections = [Fixture.entry(score: 0.9137)]
        let text = String(decoding: try AuraCoders.documentEncoder.encode(document), as: UTF8.self)
        XCTAssertFalse(text.contains("0.9137"))
        XCTAssertFalse(text.lowercased().contains("peakscore"))
        XCTAssertTrue(text.contains("\"peakLevel\""))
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
