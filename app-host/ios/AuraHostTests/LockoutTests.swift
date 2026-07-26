//
//  LockoutTests.swift
//  AuraHostTests
//
//  Duration capping and DeviceActivity schedule arithmetic.
//

import XCTest
@testable import AuraHost
import AuraSignalKit

final class LockoutDurationTests: XCTestCase {

    func testClampsAboveTheCap() {
        let duration = LockoutDuration(clamping: 30 * 24 * 3600)
        XCTAssertEqual(duration.seconds, LockoutPolicy.default.effectiveMaximum)
    }

    func testClampsBelowTheFloor() {
        XCTAssertEqual(LockoutDuration(clamping: 1).seconds, LockoutPolicy.default.minimum)
        XCTAssertEqual(LockoutDuration(clamping: -5000).seconds, LockoutPolicy.default.minimum)
    }

    /// NaN and infinity are treated as broken input and fall to the *floor*, not the
    /// cap. A corrupt value should produce the shortest lockout, never the longest.
    func testNonFiniteInputFallsToTheFloorRatherThanTheCap() {
        XCTAssertEqual(LockoutDuration(clamping: .nan).seconds, LockoutPolicy.default.minimum)
        XCTAssertEqual(LockoutDuration(clamping: .infinity).seconds, LockoutPolicy.default.minimum)
        XCTAssertEqual(LockoutDuration(clamping: -Double.infinity).seconds, LockoutPolicy.default.minimum)
    }

    /// The absolute ceiling is not overridable by configuration. A policy that tries to
    /// allow a 30-day lockout still yields at most the hard ceiling.
    func testAbsoluteCeilingWinsOverAConfiguredMaximum() {
        let reckless = LockoutPolicy(minimum: 60, maximum: 30 * 24 * 3600, absoluteCeiling: 24 * 3600)
        XCTAssertEqual(LockoutDuration(clamping: 30 * 24 * 3600, policy: reckless).seconds, 24 * 3600)
    }

    /// Capping must survive the file, not only the constructor. A hand-edited or
    /// maliciously-crafted document cannot smuggle in a week-long lockout.
    func testDecodingClampsToo() throws {
        // Wrapped in an array so the test never depends on top-level JSON fragment support.
        let json = Data("[864000]".utf8)   // 10 days
        let decoded = try JSONDecoder().decode([LockoutDuration].self, from: json)
        XCTAssertEqual(decoded.first?.seconds, LockoutPolicy.default.effectiveMaximum)
    }

    func testRoundTripsThroughCodable() throws {
        let original = [LockoutDuration(minutes: 45)]
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode([LockoutDuration].self, from: data), original)
    }

    func testPresetsAreAllWithinPolicyAndUnique() {
        let policy = LockoutPolicy.default
        let presets = LockoutDuration.presets(policy: policy)
        XCTAssertFalse(presets.isEmpty)
        XCTAssertEqual(Set(presets).count, presets.count, "presets must not contain duplicates after clamping")
        for preset in presets {
            XCTAssertGreaterThanOrEqual(preset.seconds, policy.minimum)
            XCTAssertLessThanOrEqual(preset.seconds, policy.effectiveMaximum)
        }
    }

    func testDescriptionSwitchesUnitsAtAnHour() {
        XCTAssertEqual(LockoutDuration(minutes: 15).description, "15 min")
        XCTAssertEqual(LockoutDuration(minutes: 120).description, "2 hr")
    }
}

final class LockoutSchedulerTests: XCTestCase {

    func testLongLockoutsScheduleTheRealInterval() {
        let schedule = LockoutScheduler.schedule(start: Fixture.now, duration: LockoutDuration(minutes: 30))

        XCTAssertEqual(schedule.effectiveEnd, Fixture.now.addingTimeInterval(1800))
        XCTAssertEqual(schedule.scheduledEnd, schedule.effectiveEnd)
        XCTAssertNil(schedule.warningBefore)
        XCTAssertFalse(schedule.reliesOnWarningCallback)
    }

    /// The core workaround: DeviceActivity rejects intervals shorter than ~15 minutes,
    /// so a 5-minute lockout is scheduled as 15 with a 10-minute warning, which lands
    /// `intervalWillEndWarning` at the 5-minute mark.
    func testShortLockoutsUseTheWarningTrick() {
        let schedule = LockoutScheduler.schedule(start: Fixture.now, duration: LockoutDuration(minutes: 5))

        XCTAssertEqual(schedule.effectiveEnd, Fixture.now.addingTimeInterval(300))
        XCTAssertEqual(schedule.scheduledEnd, Fixture.now.addingTimeInterval(900))
        XCTAssertEqual(schedule.warningBefore, 600)
        XCTAssertTrue(schedule.reliesOnWarningCallback)

        // The whole point: scheduledEnd − warningBefore == the duration the user asked for.
        XCTAssertEqual(
            schedule.scheduledEnd.addingTimeInterval(-schedule.warningBefore!),
            schedule.effectiveEnd
        )
    }

    func testExactlyFifteenMinutesDoesNotNeedTheTrick() {
        let schedule = LockoutScheduler.schedule(start: Fixture.now, duration: LockoutDuration(minutes: 15))
        XCTAssertFalse(schedule.reliesOnWarningCallback)
        XCTAssertNil(schedule.warningBefore)
    }

    func testTheShortestPossibleLockoutStillProducesAValidWarning() throws {
        let shortest = LockoutDuration(clamping: LockoutPolicy.default.minimum)
        let schedule = LockoutScheduler.schedule(start: Fixture.now, duration: shortest)

        let warning = try XCTUnwrap(schedule.warningBefore)
        XCTAssertGreaterThan(warning, 0)
        XCTAssertLessThan(warning, LockoutScheduler.minimumSchedulableInterval,
                          "warningTime must be shorter than the interval it is measured back from")
    }

    /// A `DateComponents` granularity mismatch between `intervalStart` and `intervalEnd`
    /// is a documented cause of DeviceActivity callbacks never arriving, so both ends
    /// must come from the same component set.
    func testStartAndEndComponentsUseTheSameFields() {
        let start = LockoutScheduler.components(for: Fixture.now, calendar: Fixture.calendar)
        let end = LockoutScheduler.components(for: Fixture.now.addingTimeInterval(900), calendar: Fixture.calendar)

        XCTAssertNotNil(start.second)
        XCTAssertNotNil(end.second)
        XCTAssertNotNil(start.year)
        XCTAssertNotNil(end.year)
        XCTAssertEqual(start.isValidDate(in: Fixture.calendar), end.isValidDate(in: Fixture.calendar))
    }

    func testWarningComponentsSplitMinutesAndSeconds() {
        XCTAssertEqual(LockoutScheduler.warningComponents(600).minute, 10)
        XCTAssertEqual(LockoutScheduler.warningComponents(600).second, 0)
        XCTAssertEqual(LockoutScheduler.warningComponents(125).minute, 2)
        XCTAssertEqual(LockoutScheduler.warningComponents(125).second, 5)
    }
}

final class ActiveLockoutTests: XCTestCase {

    private func lockout(expiresIn: TimeInterval) -> ActiveLockout {
        ActiveLockout(
            ruleID: RuleID(),
            ruleNameSnapshot: UserAuthoredText(literal: "rule"),
            slot: 0,
            startedAt: Fixture.now,
            expiresAt: Fixture.now.addingTimeInterval(expiresIn),
            duration: LockoutDuration(clamping: expiresIn),
            shieldMessage: UserAuthoredText(literal: "later"),
            reflectionEntryID: UUID(),
            itemCount: 2
        )
    }

    func testExpiryIsInclusive() {
        let subject = lockout(expiresIn: 300)
        XCTAssertFalse(subject.isExpired(at: Fixture.now.addingTimeInterval(299)))
        XCTAssertTrue(subject.isExpired(at: Fixture.now.addingTimeInterval(300)))
    }

    func testRemainingNeverGoesNegative() {
        XCTAssertEqual(lockout(expiresIn: 300).remaining(at: Fixture.now.addingTimeInterval(9999)), 0)
    }

    func testStoreAndActivityNamesAreDerivedFromTheSlot() {
        let subject = lockout(expiresIn: 300)
        XCTAssertEqual(subject.storeName, "aura.lockout.0")
        XCTAssertEqual(subject.activityName, "aura.window.0")
    }

    /// The monitor extension parses the slot back out of the activity name. If that
    /// round-trip breaks, shields never lift.
    func testSlotRoundTripsThroughTheActivityName() {
        for slot in 0..<AppGroup.StoreName.poolSize {
            let name = AppGroup.ActivityName.name(forSlot: slot)
            XCTAssertEqual(AppGroup.ActivityName.slot(from: name), slot)
        }
        XCTAssertNil(AppGroup.ActivityName.slot(from: "something.else.0"))
        XCTAssertNil(AppGroup.ActivityName.slot(from: "aura.window.999"))
    }
}
