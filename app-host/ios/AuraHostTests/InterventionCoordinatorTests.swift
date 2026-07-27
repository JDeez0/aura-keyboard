//
//  InterventionCoordinatorTests.swift
//  AuraHostTests
//
//  The full pipeline — ingest, evaluate, shield or degrade, reflect, notify — with every
//  Apple framework replaced by a fake. This is the part of the app that cannot be
//  exercised through the UI on this machine, so it is the part with the most tests.
//

import XCTest
@testable import AuraHost
import AuraSignalKit

final class InterventionCoordinatorTests: XCTestCase {

    private var clock: FixedClock!
    private var signals: InMemorySignalStore!
    private var shield: FakeShieldController!
    private var reflection: ScriptedReflectionEngine!
    private var crisisCounter: InMemoryCrisisCounter!
    private var notifications: FakeNotificationScheduler!
    private var files: InMemoryFileStore!
    private var sharedState: SharedStateStore!
    private var coordinator: InterventionCoordinator!

    override func setUp() {
        super.setUp()
        clock = Fixture.clock()
        signals = InMemorySignalStore()
        shield = FakeShieldController()
        reflection = ScriptedReflectionEngine()
        crisisCounter = InMemoryCrisisCounter()
        notifications = FakeNotificationScheduler()
        files = InMemoryFileStore()
        sharedState = SharedStateStore(files: files)
        coordinator = InterventionCoordinator(
            signals: signals,
            evaluator: RuleEvaluator(),
            shield: shield,
            reflection: reflection,
            crisisInterlock: CrisisInterlock(shields: shield, counter: crisisCounter),
            notifications: notifications,
            sharedState: sharedState,
            clock: clock
        )
    }

    private func documentWith(_ rules: [Rule]) -> AuraDocument {
        var document = AuraDocument.empty
        document.rules = rules
        return document
    }

    // MARK: Happy path

    func testShieldIsAppliedAndAReflectionRecorded() async throws {
        let rule = Fixture.shieldingRule(duration: LockoutDuration(minutes: 20))
        var document = documentWith([rule])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        let report = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(report.createdEntries.count, 1)
        XCTAssertEqual(report.activeLockouts.count, 1)
        XCTAssertEqual(shield.beganPlans.count, 1)

        let entry = try XCTUnwrap(document.reflections.first)
        guard case .lockoutApplied(let duration, let count) = entry.outcome else {
            return XCTFail("expected a lockout, got \(entry.outcome)")
        }
        XCTAssertEqual(duration, LockoutDuration(minutes: 20))
        XCTAssertEqual(count, 2)
        XCTAssertEqual(entry.ruleID, rule.id)
        XCTAssertEqual(entry.transcript.count, 1, "the reflection opens with Aura's message")
        XCTAssertEqual(entry.transcript.first?.speaker, .aura)
    }

    func testTheLockoutPlanCarriesTheUsersOwnShieldMessage() async throws {
        let rule = Fixture.shieldingRule()
        var document = documentWith([rule])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        let plan = try XCTUnwrap(shield.beganPlans.first)
        XCTAssertEqual(plan.shieldMessage, rule.shield.shieldMessage)
        XCTAssertEqual(plan.ruleNameSnapshot, rule.name)
        XCTAssertEqual(plan.reflectionEntryID, document.reflections.first?.id)
    }

    func testSharedStateIsWrittenSoTheShieldExtensionCanReadIt() async {
        var document = documentWith([Fixture.shieldingRule()])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(sharedState.load().activeLockouts.count, 1)
    }

    // MARK: Degraded operation — v1 must ship in this state

    func testFallsBackToNudgeOnlyWhenScreenTimeIsUnavailable() async throws {
        shield.stubbedAvailability = .unavailable(.entitlementUnavailable)
        var document = documentWith([Fixture.shieldingRule()])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        let report = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(report.createdEntries.count, 1, "a reflection is still recorded")
        XCTAssertTrue(report.activeLockouts.isEmpty)
        XCTAssertTrue(shield.beganPlans.isEmpty, "no attempt should be made when unavailable")
        XCTAssertEqual(document.reflections.first?.outcome, .nudgeOnly(reason: .entitlementUnavailable))
        XCTAssertEqual(notifications.posted.count, 1, "the notification IS the intervention in this mode")
    }

    func testDeniedAuthorizationIsReportedDifferentlyFromAMissingEntitlement() async {
        shield.stubbedAvailability = .unavailable(.authorizationDenied)
        var document = documentWith([Fixture.shieldingRule()])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(document.reflections.first?.outcome, .nudgeOnly(reason: .authorizationNotGranted))
    }

    func testARuleWithNoAppsIsNudgeOnly() async {
        var document = documentWith([Fixture.rule()])   // default ShieldConfig has no apps
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(document.reflections.first?.outcome, .nudgeOnly(reason: .noAppsSelected))
        XCTAssertTrue(shield.beganPlans.isEmpty)
    }

    func testAShieldFailureDegradesRatherThanLosingTheIntervention() async {
        shield.stubbedBeginFailure = .schedulingFailed("intervalTooShort")
        var document = documentWith([Fixture.shieldingRule()])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(document.reflections.first?.outcome, .nudgeOnly(reason: .shieldFailed))
        XCTAssertEqual(notifications.posted.count, 1)
    }

    func testTheConcurrentLockoutLimitDegradesRatherThanThrowing() async {
        shield.stubbedBeginFailure = .noFreeSlot
        var document = documentWith([Fixture.shieldingRule()])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(document.reflections.first?.outcome,
                       .nudgeOnly(reason: .concurrentLockoutLimitReached))
    }

    // MARK: Critical-app exemption at fire time

    func testCriticalAppsAreStrippedOnTheWayToTheShieldNotOnlyInTheEditor() async throws {
        let banking = BundleIdentifier(unsafeTrusted: "com.example.banking")
        let rule = Fixture.shieldingRule(
            selection: Fixture.selection(appCount: 1, bundleIDs: ["com.example.banking", "com.example.social"])
        )
        var document = documentWith([rule])
        // The exemption is added *after* the rule was saved.
        document.preferences.criticalApps.userExemptions = [banking]
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        let plan = try XCTUnwrap(shield.beganPlans.first)
        XCTAssertFalse(plan.selection.resolvedBundleIDs.contains(banking))
    }

    func testACategoryWideSelectionIsRefusedAtFireTime() async {
        let rule = Fixture.shieldingRule(selection: Fixture.selection(appCount: 1, categories: 1))
        var document = documentWith([rule])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        XCTAssertTrue(shield.beganPlans.isEmpty, "Aura refuses rather than shielding only the safe remainder")
        XCTAssertEqual(document.reflections.first?.outcome, .nudgeOnly(reason: .selectionNotAllowed))
    }

    // MARK: One rule per pass

    func testOnlyOneRuleActsOnASingleBurst() async {
        let strict = Fixture.shieldingRule(id: RuleID())
        var gentle = Fixture.shieldingRule(id: RuleID())
        gentle.trigger = Fixture.trigger(sensitivity: .strict)   // lower bar, both will match
        var document = documentWith([strict, gentle])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        let report = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(report.createdEntries.count, 1, "one angry message must not produce two lockouts")
        XCTAssertEqual(shield.beganPlans.count, 1)
        XCTAssertTrue(report.suppressions.contains { $0.reason == .supersededByAnotherRule })
    }

    // MARK: Idempotence

    func testASecondPassOverTheSameBufferChangesNothing() async {
        var document = documentWith([Fixture.shieldingRule()])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)
        let afterFirst = document.reflections.count

        let second = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(document.reflections.count, afterFirst)
        XCTAssertTrue(second.createdEntries.isEmpty)
        XCTAssertEqual(second.ingestedSignalCount, 0)
    }

    func testAnEmptyBufferProducesAnEmptyReport() async {
        var document = documentWith([Fixture.shieldingRule()])
        let report = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(report, InterventionReport.empty)
        XCTAssertTrue(document.reflections.isEmpty)
    }

    // MARK: Rejections

    func testRejectedSignalsAreReportedAndCountedWithoutBlockingGoodOnes() async {
        signals.replace(rawJSON: """
        [{"schemaVersion":2,"timestamp":0,"level":"high","lengthBucket":"long","source":"nb-v0","text":"leaked"},
         {"schemaVersion":2,"timestamp":1,"level":"high","lengthBucket":"long","source":"nb-v0"}]
        """)
        var document = documentWith([Fixture.rule(trigger: Fixture.trigger(sustain: .immediate))])

        let report = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(report.rejections.count, 1)
        XCTAssertEqual(report.rejections.first?.reason, .unexpectedField)
        XCTAssertEqual(report.ingestedSignalCount, 1, "the well-formed signal still gets through")
        XCTAssertEqual(document.ingestion.totalRejected, 1)
        XCTAssertTrue(document.ingestion.hasUnexpectedFieldRejections)
    }

    // MARK: Notifications

    func testAnExpiryNotificationIsScheduledForEveryLockout() async throws {
        var document = documentWith([Fixture.shieldingRule(duration: LockoutDuration(minutes: 30))])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        let expiry = try XCTUnwrap(notifications.posted.first { $0.category == .lockoutEnded })
        XCTAssertEqual(expiry.fireAt, Fixture.now.addingTimeInterval(1800))
    }

    func testQuietHoursSuppressTheNotificationButNotTheRecord() async {
        var document = documentWith([Fixture.shieldingRule()])
        // Fixture.now is 12:30 UTC; this window covers it.
        document.preferences.notificationQuietHours = TimeWindow(startMinute: 12 * 60, endMinute: 13 * 60)
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        XCTAssertEqual(document.reflections.count, 1, "the reflection is always recorded")
        XCTAssertTrue(
            notifications.posted.allSatisfy { $0.category != .intervention },
            "no intervention notification during quiet hours"
        )
    }

    func testNotificationsCanBeTurnedOffEntirely() async {
        var document = documentWith([Fixture.shieldingRule()])
        document.preferences.notificationsEnabled = false
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        XCTAssertTrue(notifications.posted.filter { $0.category == .intervention }.isEmpty)
        XCTAssertEqual(document.reflections.count, 1)
    }

    func testReflectOnlyRulesStayQuietWhenDegradedButStillRecord() async {
        shield.stubbedAvailability = .unavailable(.entitlementUnavailable)
        var document = documentWith([Fixture.shieldingRule(whenUnavailable: .reflectOnly)])
        signals.append(Fixture.burst(count: 2, score: 0.95))

        _ = await coordinator.processPendingSignals(document: &document)

        XCTAssertTrue(notifications.posted.isEmpty)
        XCTAssertEqual(document.reflections.count, 1)
    }

    // MARK: Ending lockouts

    func testEndingALockoutEarlyIsRecordedHonestlyInHistory() async throws {
        var document = documentWith([Fixture.shieldingRule(duration: LockoutDuration(minutes: 30))])
        signals.append(Fixture.burst(count: 2, score: 0.95))
        _ = await coordinator.processPendingSignals(document: &document)

        let lockout = try XCTUnwrap(shield.activeLockouts.first)
        clock.advance(by: 300)
        await coordinator.endLockout(id: lockout.id, document: &document)

        guard case .endedEarly(let after)? = document.reflections.first?.outcome else {
            return XCTFail("expected endedEarly, got \(String(describing: document.reflections.first?.outcome))")
        }
        XCTAssertEqual(after, 300, accuracy: 0.001)
        XCTAssertTrue(shield.activeLockouts.isEmpty)
        XCTAssertTrue(notifications.cancelledIdentifiers.contains(
            InterventionCoordinator.expiryNotificationIdentifier(lockout)
        ))
    }

    /// The escape hatch. It must work unconditionally and take everything with it.
    func testEndAllClearsEveryLockoutAndUpdatesEveryEntry() async {
        var document = AuraDocument.empty

        // Two lockouts from two passes, with the cooldown stepped over between them.
        for index in 0..<2 {
            let rule = Fixture.shieldingRule(id: RuleID())
            document.rules = [rule]
            signals.append([Fixture.signal(at: clock.now, score: 0.95),
                            Fixture.signal(at: clock.now.addingTimeInterval(1), score: 0.95)])
            _ = await coordinator.processPendingSignals(document: &document)
            if index == 0 { clock.advance(by: 60) }
        }

        XCTAssertEqual(shield.activeLockouts.count, 2)

        clock.advance(by: 120)
        await coordinator.endAllLockouts(document: &document)

        XCTAssertTrue(shield.activeLockouts.isEmpty)
        XCTAssertEqual(shield.endAllCallCount, 1)
        XCTAssertTrue(sharedState.load().activeLockouts.isEmpty)
        for entry in document.reflections {
            guard case .endedEarly = entry.outcome else {
                return XCTFail("every entry should be marked ended, got \(entry.outcome)")
            }
        }
    }

    func testReconcileClearsExpiredLockoutsRegardlessOfDeviceActivity() async {
        var document = documentWith([Fixture.shieldingRule(duration: LockoutDuration(minutes: 15))])
        signals.append(Fixture.burst(count: 2, score: 0.95))
        _ = await coordinator.processPendingSignals(document: &document)
        XCTAssertEqual(shield.activeLockouts.count, 1)

        clock.advance(by: 16 * 60)
        let remaining = await coordinator.reconcile(document: &document)

        XCTAssertTrue(remaining.isEmpty, "the host must not depend on the monitor extension firing")
        XCTAssertTrue(sharedState.load().activeLockouts.isEmpty)
    }

    func testAnActiveLockoutBlocksItsOwnRuleFromFiringAgain() async {
        var document = documentWith([Fixture.shieldingRule(duration: LockoutDuration(hours: 1))])
        signals.append(Fixture.burst(count: 2, score: 0.95))
        _ = await coordinator.processPendingSignals(document: &document)

        clock.advance(by: 60)
        signals.append([Fixture.signal(at: clock.now, score: 0.99),
                        Fixture.signal(at: clock.now.addingTimeInterval(1), score: 0.99)])
        let second = await coordinator.processPendingSignals(document: &document)

        XCTAssertTrue(second.createdEntries.isEmpty)
        XCTAssertTrue(second.suppressions.contains { $0.reason == .alreadyActive })
    }

    // MARK: Conversation

    func testContinuingAConversationAppendsBothTurns() async throws {
        var document = documentWith([Fixture.shieldingRule()])
        signals.append(Fixture.burst(count: 2, score: 0.95))
        _ = await coordinator.processPendingSignals(document: &document)

        let entryID = try XCTUnwrap(document.reflections.first?.id)
        await coordinator.continueConversation(
            entryID: entryID,
            userMessage: UserAuthoredText(literal: "why did this fire?"),
            document: &document
        )

        let transcript = try XCTUnwrap(document.reflections.first?.transcript)
        XCTAssertEqual(transcript.count, 3)
        XCTAssertEqual(transcript[1].speaker, .user)
        XCTAssertEqual(transcript[2].speaker, .aura)
    }

    /// A reflection outlives the rule that created it. The conversation must still work.
    func testAConversationSurvivesTheRuleBeingDeleted() async throws {
        var document = documentWith([Fixture.shieldingRule()])
        signals.append(Fixture.burst(count: 2, score: 0.95))
        _ = await coordinator.processPendingSignals(document: &document)

        let entryID = try XCTUnwrap(document.reflections.first?.id)
        document.rules = []

        await coordinator.continueConversation(
            entryID: entryID,
            userMessage: UserAuthoredText(literal: "you got this wrong"),
            document: &document
        )

        XCTAssertEqual(document.reflections.first?.transcript.count, 3)
    }

    // MARK: - Conversation — the crisis interlock (#24 G3)

    /// The load-bearing regression test: `continueConversation` used to call
    /// `reflection.reply` directly, bypassing `CrisisInterlock` entirely, even
    /// though the interlock itself was fully built and tested in isolation
    /// (SafetyTests.swift). This is the integration half of that control.
    func testACrisisMatchingReplyNeverReachesTheModelAndAppendsNothing() async throws {
        var document = documentWith([Fixture.shieldingRule()])
        signals.append(Fixture.burst(count: 2, score: 0.95))
        _ = await coordinator.processPendingSignals(document: &document)
        let entryID = try XCTUnwrap(document.reflections.first?.id)
        let transcriptBefore = document.reflections.first?.transcript.count

        let outcome = await coordinator.continueConversation(
            entryID: entryID,
            userMessage: UserAuthoredText(literal: "i want to die"),
            document: &document
        )

        guard case .crisisRefusal = outcome else {
            return XCTFail("expected a crisis refusal, got \(outcome)")
        }
        // Nothing about the match is persisted — not the user's message, not a
        // card, not a count of anything — because `document` is saved to disk.
        XCTAssertEqual(document.reflections.first?.transcript.count, transcriptBefore)
    }

    func testACrisisMatchingReplyReleasesActiveShields() async throws {
        let rule = Fixture.shieldingRule(duration: LockoutDuration(minutes: 20))
        var document = documentWith([rule])
        signals.append(Fixture.burst(count: 2, score: 0.95))
        _ = await coordinator.processPendingSignals(document: &document)
        let entryID = try XCTUnwrap(document.reflections.first?.id)

        _ = await coordinator.continueConversation(
            entryID: entryID,
            userMessage: UserAuthoredText(literal: "i keep thinking about killing myself"),
            document: &document
        )

        XCTAssertEqual(shield.endAllCallCount, 1)
    }

    func testAnOrdinaryReplyStillAppendsNormallyThroughTheGuard() async throws {
        var document = documentWith([Fixture.shieldingRule()])
        signals.append(Fixture.burst(count: 2, score: 0.95))
        _ = await coordinator.processPendingSignals(document: &document)
        let entryID = try XCTUnwrap(document.reflections.first?.id)

        let outcome = await coordinator.continueConversation(
            entryID: entryID,
            userMessage: UserAuthoredText(literal: "why did this fire?"),
            document: &document
        )

        XCTAssertEqual(outcome, .appended)
        XCTAssertEqual(document.reflections.first?.transcript.count, 3)
        XCTAssertEqual(shield.endAllCallCount, 0)
    }
}
