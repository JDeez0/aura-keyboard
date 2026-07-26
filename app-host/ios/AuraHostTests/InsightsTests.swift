//
//  InsightsTests.swift
//  AuraHostTests
//
//  Counts only. These tests also pin the *absence* of anything richer, because scope
//  creep here is what turns a tally into a claim about the user.
//

import XCTest
@testable import AuraHost
import AuraSignalKit

final class InsightsTests: XCTestCase {

    private let calendar = FixedClock.utcCalendar

    private func compute(_ reflections: [ReflectionEntry], rules: [Rule] = []) -> Insights {
        InsightsCalculator.compute(
            reflections: reflections,
            rules: rules,
            now: Fixture.now,
            calendar: calendar
        )
    }

    func testEmptyHistoryProducesTheEmptyInsights() {
        XCTAssertEqual(compute([]), .empty)
        XCTAssertFalse(Insights.empty.hasAnything)
    }

    /// `Fixture.now` is Saturday 12:30 UTC; the containing week (Monday-first) started
    /// 5½ days earlier and ends 1½ days later.
    func testWeekBoundariesAreCorrect() {
        let insights = compute([
            Fixture.entry(at: Fixture.now),                                    // this week
            Fixture.entry(at: Fixture.now.addingTimeInterval(-4 * 86_400)),    // this week (Tue)
            Fixture.entry(at: Fixture.now.addingTimeInterval(-8 * 86_400)),    // last week
            Fixture.entry(at: Fixture.now.addingTimeInterval(-30 * 86_400))    // neither
        ])

        XCTAssertEqual(insights.totalReflections, 4)
        XCTAssertEqual(insights.thisWeek, 2)
        XCTAssertEqual(insights.lastWeek, 1)
    }

    func testOutcomesAreTalliedSeparately() {
        let insights = compute([
            Fixture.entry(outcome: .lockoutApplied(duration: LockoutDuration(minutes: 15), itemCount: 1)),
            Fixture.entry(outcome: .lockoutApplied(duration: LockoutDuration(minutes: 30), itemCount: 2)),
            Fixture.entry(outcome: .nudgeOnly(reason: .entitlementUnavailable)),
            Fixture.entry(outcome: .endedEarly(after: 60))
        ])

        XCTAssertEqual(insights.lockoutsApplied, 2)
        XCTAssertEqual(insights.nudgeOnly, 1)
        XCTAssertEqual(insights.endedEarly, 1)
    }

    func testMisfiresAreCounted() {
        let insights = compute([
            Fixture.entry(misfire: true),
            Fixture.entry(misfire: true),
            Fixture.entry(misfire: false)
        ])
        XCTAssertEqual(insights.markedMisfire, 2)
    }

    func testPerRuleCountsAreSortedByFrequency() {
        let noisy = RuleID()
        let quiet = RuleID()
        let insights = compute(
            [
                Fixture.entry(ruleID: noisy), Fixture.entry(ruleID: noisy),
                Fixture.entry(ruleID: noisy), Fixture.entry(ruleID: quiet)
            ],
            rules: [
                Fixture.rule(id: noisy, name: "Noisy"),
                Fixture.rule(id: quiet, name: "Quiet")
            ]
        )

        XCTAssertEqual(insights.perRule.map(\.count), [3, 1])
        XCTAssertEqual(insights.perRule.first?.name.value, "Noisy")
    }

    /// History outlives rules. A deleted rule's entries must still be attributable, using
    /// the name snapshotted at the time.
    func testDeletedRulesFallBackToTheSnapshottedName() {
        let ghost = RuleID()
        let insights = compute(
            [Fixture.entry(ruleID: ghost, ruleName: "Deleted late-night rule")],
            rules: []
        )
        XCTAssertEqual(insights.perRule.first?.name.value, "Deleted late-night rule")
    }

    func testHourHistogramHasTwentyFourBucketsAndCountsTheRightOne() {
        let insights = compute([
            Fixture.entry(at: Fixture.now),                                 // 12:00 UTC bucket
            Fixture.entry(at: Fixture.now.addingTimeInterval(-11 * 3600))   // 01:00 UTC bucket
        ])

        XCTAssertEqual(insights.byHour.count, 24)
        XCTAssertEqual(insights.byHour[12], 1)
        XCTAssertEqual(insights.byHour[1], 1)
        XCTAssertEqual(insights.byHour.reduce(0, +), 2)
    }

    // MARK: Honesty about the error rate

    func testMisfireNoteAppearsOnlyWithEnoughData() {
        let few = compute((0..<4).map { _ in Fixture.entry(misfire: true) })
        XCTAssertNil(few.misfireNote, "no conclusions from four data points")

        let enough = compute(
            (0..<3).map { _ in Fixture.entry(misfire: true) }
                + (0..<7).map { _ in Fixture.entry(misfire: false) }
        )
        let note = enough.misfireNote
        XCTAssertNotNil(note)
        XCTAssertTrue(note?.contains("30%") ?? false)
        XCTAssertTrue(note?.contains("sensitivity") ?? false, "the note must point at the fix")
    }

    func testNoMisfireNoteWhenNothingWasMarked() {
        XCTAssertNil(compute((0..<10).map { _ in Fixture.entry() }).misfireNote)
    }

    // MARK: The engine's view of history

    func testHistorySummaryIsCountsAndOneTimestamp() {
        let ruleID = RuleID()
        let reflections = [
            Fixture.entry(at: Fixture.now.addingTimeInterval(-3600), ruleID: ruleID),
            Fixture.entry(at: Fixture.now, ruleID: ruleID, misfire: true),
            Fixture.entry(at: Fixture.now.addingTimeInterval(-30 * 86_400), ruleID: RuleID())
        ]

        let summary = InsightsCalculator.historySummary(
            reflections: reflections,
            ruleID: ruleID,
            now: Fixture.now,
            calendar: calendar
        )

        XCTAssertEqual(summary.totalEntries, 3)
        XCTAssertEqual(summary.entriesThisWeek, 2)
        XCTAssertEqual(summary.entriesForThisRule, 2)
        XCTAssertEqual(summary.lastEntryForThisRuleAt, Fixture.now)
        XCTAssertEqual(summary.misfireCount, 1)
    }

    /// Scope guard. `Insights` is a tally; if a field appears here that infers something
    /// about the person, `00-v1-scope.md` §B-6 has been violated and this test says so.
    func testInsightsExposesNothingBeyondCounts() {
        let allowed: Set<String> = [
            "Int", "Array<RuleCount>", "Array<Int>"
        ]
        for child in Mirror(reflecting: Insights.empty).children {
            let typeName = String(describing: type(of: child.value))
            XCTAssertTrue(
                allowed.contains(typeName),
                "Insights.\(child.label ?? "?") is a \(typeName) — v1 insights are count-level only"
            )
        }
    }
}
