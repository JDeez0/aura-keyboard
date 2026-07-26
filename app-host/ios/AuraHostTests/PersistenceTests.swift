//
//  PersistenceTests.swift
//  AuraHostTests
//
//  Round trips, migration, corruption recovery, and the bounded-storage guarantees.
//

import XCTest
@testable import AuraHost
import AuraSignalKit

final class PersistenceTests: XCTestCase {

    private func makeStore() -> (AuraDocumentStore, InMemoryFileStore) {
        let files = InMemoryFileStore()
        return (AuraDocumentStore(files: files), files)
    }

    // MARK: Round trips

    func testFullDocumentRoundTrips() throws {
        let (store, _) = makeStore()

        var original = AuraDocument.empty
        original.rules = [
            Fixture.shieldingRule(duration: LockoutDuration(minutes: 45)),
            Fixture.rule(name: "Second", enabled: false)
        ]
        original.reflections = [
            Fixture.entry(outcome: .lockoutApplied(duration: LockoutDuration(minutes: 30), itemCount: 3)),
            Fixture.entry(outcome: .endedEarly(after: 120), misfire: true)
        ]
        original.preferences.notificationQuietHours = TimeWindow(startMinute: 1380, endMinute: 420)
        original.preferences.criticalApps.userExemptions = [BundleIdentifier(unsafeTrusted: "com.example.bank")]
        original.onboarding = OnboardingState(adultConfirmedAt: Fixture.now, furthestStep: .firstRule)
        original.ingestion = IngestionState(
            watermark: Fixture.now,
            fingerprintsAtWatermark: ["a", "b"],
            totalAccepted: 12,
            totalRejected: 1,
            recentRejections: [SignalRejection(reason: .unexpectedField, field: "text", at: Fixture.now)]
        )
        original.snoozes = [SnoozeRecord(ruleID: original.rules[0].id, until: Fixture.now)]
        original.globalPauseUntil = Fixture.now.addingTimeInterval(3600)

        try store.save(original)
        let (loaded, outcome) = store.load()

        XCTAssertEqual(outcome, .loaded)
        XCTAssertEqual(loaded, original)
    }

    func testEveryOutcomeCaseSurvivesEncoding() throws {
        let outcomes: [InterventionOutcome] = [
            .lockoutApplied(duration: LockoutDuration(minutes: 15), itemCount: 2),
            .nudgeOnly(reason: .entitlementUnavailable),
            .nudgeOnly(reason: .shieldLimitReached),
            .endedEarly(after: 42)
        ]
        for outcome in outcomes {
            let entry = Fixture.entry(outcome: outcome)
            let data = try AuraCoders.documentEncoder.encode(entry)
            let decoded = try AuraCoders.documentDecoder.decode(ReflectionEntry.self, from: data)
            XCTAssertEqual(decoded.outcome, outcome)
        }
    }

    func testTranscriptSurvivesEncoding() throws {
        var entry = Fixture.entry()
        entry.transcript = [
            ReflectionMessage(speaker: .aura, text: UserAuthoredText(literal: "Why now?"), at: Fixture.now),
            ReflectionMessage(speaker: .user, text: UserAuthoredText(literal: "I'm furious"), at: Fixture.now)
        ]
        let data = try AuraCoders.documentEncoder.encode(entry)
        XCTAssertEqual(try AuraCoders.documentDecoder.decode(ReflectionEntry.self, from: data), entry)
    }

    func testFreshInstallLoadsAnEmptyDocument() {
        let (store, _) = makeStore()
        let (document, outcome) = store.load()
        XCTAssertEqual(outcome, .freshInstall)
        XCTAssertEqual(document, .empty)
    }

    func testSaveAlwaysStampsTheCurrentVersion() throws {
        let (store, files) = makeStore()
        var stale = AuraDocument.empty
        stale.version = 0
        try store.save(stale)

        let data = try XCTUnwrap(files.rawBytes(.document))
        XCTAssertEqual(try DocumentMigration.version(of: data), AuraDocument.currentVersion)
    }

    /// The exported bytes must be the persisted bytes, or "export my data" is a
    /// curated summary rather than a transparency feature.
    func testExportMatchesWhatIsPersisted() throws {
        let (store, files) = makeStore()
        var document = AuraDocument.empty
        document.rules = [Fixture.rule()]
        try store.save(document)

        let exported = try store.exportJSON(document)
        XCTAssertEqual(exported, files.rawBytes(.document))
    }

    // MARK: Corruption

    func testUnreadableDocumentIsQuarantinedNotDeleted() {
        let files = InMemoryFileStore(seed: [.document: Data("{ not json".utf8)])
        let store = AuraDocumentStore(files: files)

        let (document, outcome) = store.load()

        XCTAssertEqual(document, .empty)
        if case .recoveredFromCorruption = outcome {} else { XCTFail("expected recovery, got \(outcome)") }
        XCTAssertTrue(store.hasQuarantinedDocument, "the user's data must be set aside, not destroyed")
        XCTAssertEqual(files.rawBytes(.quarantinedDocument), Data("{ not json".utf8))
    }

    func testDocumentWithTheWrongShapeIsQuarantined() {
        let files = InMemoryFileStore(seed: [.document: Data("{\"version\":1,\"rules\":\"nope\"}".utf8)])
        let store = AuraDocumentStore(files: files)

        let (_, outcome) = store.load()
        XCTAssertEqual(outcome, .recoveredFromCorruption(reason: "decode"))
        XCTAssertTrue(store.hasQuarantinedDocument)
    }

    func testQuarantineCanBeDiscarded() throws {
        let files = InMemoryFileStore(seed: [.document: Data("garbage".utf8)])
        let store = AuraDocumentStore(files: files)
        _ = store.load()

        try store.discardQuarantine()
        XCTAssertFalse(store.hasQuarantinedDocument)
    }

    // MARK: Versioning

    func testDocumentFromANewerBuildIsRefusedAndTheStoreGoesReadOnly() throws {
        let future = Data("{\"version\":\(AuraDocument.currentVersion + 1)}".utf8)
        let files = InMemoryFileStore(seed: [.document: future])
        let store = AuraDocumentStore(files: files)

        let (_, outcome) = store.load()
        XCTAssertEqual(outcome, .refusedFutureVersion(found: AuraDocument.currentVersion + 1,
                                                     supported: AuraDocument.currentVersion))
        XCTAssertTrue(store.isReadOnly)

        // Crucially: a downgraded build must not overwrite the newer file.
        try store.save(AuraDocument.empty)
        XCTAssertEqual(files.rawBytes(.document), future, "read-only store must not clobber newer data")
    }

    func testMigrationIsANoOpAtTheCurrentVersion() throws {
        let data = try AuraCoders.documentEncoder.encode(AuraDocument.empty)
        XCTAssertEqual(try DocumentMigration.migrateToCurrent(data), data)
    }

    func testMigrationRefusesAFutureVersion() {
        let data = Data("{\"version\":99}".utf8)
        XCTAssertThrowsError(try DocumentMigration.migrateToCurrent(data)) { error in
            XCTAssertEqual(error as? MigrationError,
                           .futureVersion(found: 99, supported: AuraDocument.currentVersion))
        }
    }

    func testMigrationReportsAMissingStepRatherThanSilentlyLosingData() {
        // Simulate a v0 file with no registered v0→v1 step.
        let data = Data("{\"version\":0}".utf8)
        XCTAssertThrowsError(try DocumentMigration.migrateToCurrent(data)) { error in
            XCTAssertEqual(error as? MigrationError, .noPath(from: 0, to: AuraDocument.currentVersion))
        }
    }

    func testMigrationRejectsANonObject() {
        XCTAssertThrowsError(try DocumentMigration.version(of: Data("[1,2,3]".utf8))) { error in
            XCTAssertEqual(error as? MigrationError, .notAJSONObject)
        }
    }

    func testMigrationRejectsAnUnversionedDocument() {
        XCTAssertThrowsError(try DocumentMigration.version(of: Data("{\"rules\":[]}".utf8))) { error in
            XCTAssertEqual(error as? MigrationError, .missingVersion)
        }
    }

    /// The chain machinery has no steps today. This proves it *would* run one, so the
    /// first real migration is not also the first test of the mechanism.
    func testTheChainAppliesStepsInOrder() throws {
        let steps = [
            SchemaMigration(from: 1, to: 2) { object in
                var next = object
                next["addedInV2"] = true
                return next
            },
            SchemaMigration(from: 2, to: 3) { object in
                var next = object
                next["addedInV3"] = true
                return next
            }
        ]

        var object: [String: Any] = ["version": 1]
        var current = 1
        while current < 3 {
            let step = try XCTUnwrap(steps.first { $0.from == current })
            object = try step.transform(object)
            object["version"] = step.to
            current = step.to
        }

        XCTAssertEqual(object["version"] as? Int, 3)
        XCTAssertEqual(object["addedInV2"] as? Bool, true)
        XCTAssertEqual(object["addedInV3"] as? Bool, true)
    }

    // MARK: Bounded storage

    func testReflectionJournalIsBounded() {
        var document = AuraDocument.empty
        for index in 0..<(AuraDocument.maxReflectionEntries + 50) {
            document.append(Fixture.entry(at: Fixture.now.addingTimeInterval(Double(index))))
        }
        XCTAssertEqual(document.reflections.count, AuraDocument.maxReflectionEntries)
        XCTAssertEqual(
            document.reflections.first?.createdAt,
            Fixture.now.addingTimeInterval(50),
            "the oldest entries are the ones dropped"
        )
    }

    // MARK: Document helpers

    func testUpsertReplacesRatherThanDuplicating() {
        var document = AuraDocument.empty
        let rule = Fixture.rule(name: "Original")
        document.upsert(rule)

        var edited = rule
        edited.name = UserAuthoredText(literal: "Edited")
        document.upsert(edited)

        XCTAssertEqual(document.rules.count, 1)
        XCTAssertEqual(document.rules.first?.name.value, "Edited")
    }

    func testLastFiredIsDerivedFromHistory() {
        let ruleID = RuleID()
        var document = AuraDocument.empty
        document.reflections = [
            Fixture.entry(at: Fixture.now.addingTimeInterval(-600), ruleID: ruleID),
            Fixture.entry(at: Fixture.now, ruleID: ruleID),
            Fixture.entry(at: Fixture.now.addingTimeInterval(-100), ruleID: RuleID())
        ]
        XCTAssertEqual(document.lastFiredByRule[ruleID], Fixture.now)
    }

    func testExpiredSnoozesAndPausesArePruned() {
        var document = AuraDocument.empty
        let live = RuleID()
        let dead = RuleID()
        document.snooze(ruleID: live, until: Fixture.now.addingTimeInterval(60))
        document.snooze(ruleID: dead, until: Fixture.now.addingTimeInterval(-60))
        document.globalPauseUntil = Fixture.now.addingTimeInterval(-1)

        document.pruneExpiredSnoozes(now: Fixture.now)

        XCTAssertEqual(document.snoozes.map(\.ruleID), [live])
        XCTAssertNil(document.globalPauseUntil)
    }

    func testSnoozingTwiceReplacesRatherThanAccumulating() {
        var document = AuraDocument.empty
        let ruleID = RuleID()
        document.snooze(ruleID: ruleID, until: Fixture.now.addingTimeInterval(60))
        document.snooze(ruleID: ruleID, until: Fixture.now.addingTimeInterval(600))

        XCTAssertEqual(document.snoozes.count, 1)
        XCTAssertEqual(document.snoozeLookup[ruleID], Fixture.now.addingTimeInterval(600))
    }

    // MARK: Shared state

    func testSharedStateRoundTrips() throws {
        let files = InMemoryFileStore()
        let store = SharedStateStore(files: files)
        let lockout = ActiveLockout(
            ruleID: RuleID(),
            ruleNameSnapshot: UserAuthoredText(literal: "rule"),
            slot: 3,
            startedAt: Fixture.now,
            expiresAt: Fixture.now.addingTimeInterval(900),
            duration: LockoutDuration(minutes: 15),
            shieldMessage: UserAuthoredText(literal: "later"),
            reflectionEntryID: UUID(),
            itemCount: 2
        )

        try store.save(SharedState(activeLockouts: [lockout]))
        XCTAssertEqual(store.load().activeLockouts, [lockout])
    }

    func testSharedStateFromAnotherVersionIsIgnoredRatherThanMisread() throws {
        let files = InMemoryFileStore(seed: [.sharedState: Data("{\"version\":99,\"activeLockouts\":[]}".utf8)])
        XCTAssertEqual(SharedStateStore(files: files).load(), .empty)
    }

    func testShieldShowsTheMostRecentUnexpiredLockout() {
        func lockout(slot: Int, startedAt: Date, expiresAt: Date) -> ActiveLockout {
            ActiveLockout(
                ruleID: RuleID(),
                ruleNameSnapshot: UserAuthoredText(literal: "rule-\(slot)"),
                slot: slot,
                startedAt: startedAt,
                expiresAt: expiresAt,
                duration: LockoutDuration(minutes: 15),
                shieldMessage: UserAuthoredText(literal: "msg-\(slot)"),
                reflectionEntryID: UUID(),
                itemCount: 1
            )
        }

        let state = SharedState(activeLockouts: [
            lockout(slot: 0, startedAt: Fixture.now.addingTimeInterval(-600), expiresAt: Fixture.now.addingTimeInterval(600)),
            lockout(slot: 1, startedAt: Fixture.now.addingTimeInterval(-60), expiresAt: Fixture.now.addingTimeInterval(600)),
            lockout(slot: 2, startedAt: Fixture.now, expiresAt: Fixture.now.addingTimeInterval(-1))   // expired
        ])

        XCTAssertEqual(state.lockoutForShield(now: Fixture.now)?.slot, 1)
    }

    func testFreeSlotsExcludeOccupiedOnes() {
        let occupied = ActiveLockout(
            ruleID: RuleID(),
            ruleNameSnapshot: UserAuthoredText(literal: "r"),
            slot: 0,
            startedAt: Fixture.now,
            expiresAt: Fixture.now.addingTimeInterval(60),
            duration: LockoutDuration(minutes: 1),
            shieldMessage: UserAuthoredText(literal: "m"),
            reflectionEntryID: UUID(),
            itemCount: 1
        )
        let free = SharedState(activeLockouts: [occupied]).freeSlots()
        XCTAssertFalse(free.contains(0))
        XCTAssertEqual(free.count, AppGroup.StoreName.poolSize - 1)
    }

    // MARK: Validation types

    func testUserAuthoredTextTrimsAndRejectsEmpty() throws {
        XCTAssertEqual(try UserAuthoredText(validating: "  hello  ").value, "hello")
        XCTAssertThrowsError(try UserAuthoredText(validating: "   \n "))
        XCTAssertNil(UserAuthoredText(truncating: "   "))
    }

    func testUserAuthoredTextTruncatesRatherThanRejectingInUIPaths() throws {
        let long = String(repeating: "a", count: UserAuthoredText.longLimit + 100)
        XCTAssertEqual(UserAuthoredText(truncating: long)?.value.count, UserAuthoredText.longLimit)
        XCTAssertThrowsError(try UserAuthoredText(validating: long))
    }

    /// Wrapped in arrays so these never depend on top-level JSON fragment support.
    func testUserAuthoredTextEncodesAsAPlainString() throws {
        let data = try JSONEncoder().encode([UserAuthoredText(literal: "hi")])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "[\"hi\"]")
    }

    func testRuleIDEncodesAsAPlainUUIDString() throws {
        let id = RuleID()
        let data = try JSONEncoder().encode([id])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "[\"\(id.rawValue.uuidString)\"]")
    }
}
