//
//  InsightsCalculator.swift
//  AuraHost — Core/Services
//
//  "Minimal insights — count-level only" (`planning/00-v1-scope.md` §B-6 keeps the rich
//  dashboard out of v1).
//
//  Counts, and nothing else. No trends, no narratives, no inferred states, no "you seem
//  stressed on Tuesdays". Two reasons that restraint is a design rule rather than a
//  scheduling accident:
//
//  • A sentence like "you escalated 3× this week" is a claim about the person.
//    `docs/claims-language.md` rule 2 — behaviour, not state — makes "3 reflections this
//    week" the only defensible framing. The number is a fact; the interpretation is the
//    user's.
//  • The classifier's neutral false-positive rate is 28.6% (`classifier/README.md`).
//    Building a narrative on top of a signal that wrong would be dishonest.
//

import Foundation
import AuraSignalKit

struct RuleCount: Equatable, Identifiable, Sendable {
    let ruleID: RuleID
    let name: UserAuthoredText
    let count: Int

    var id: RuleID { ruleID }
}

struct Insights: Equatable, Sendable {

    var totalReflections: Int
    var thisWeek: Int
    var lastWeek: Int
    var lockoutsApplied: Int
    var nudgeOnly: Int
    var endedEarly: Int
    var markedMisfire: Int
    /// Highest first.
    var perRule: [RuleCount]
    /// 24 counts, index == local hour. Still count-level; it is a histogram of *events*,
    /// not a claim about the person.
    var byHour: [Int]

    static let empty = Insights(
        totalReflections: 0, thisWeek: 0, lastWeek: 0,
        lockoutsApplied: 0, nudgeOnly: 0, endedEarly: 0, markedMisfire: 0,
        perRule: [], byHour: Array(repeating: 0, count: 24)
    )

    var hasAnything: Bool { totalReflections > 0 }

    /// Deliberately blunt. The Insights screen shows this verbatim when misfires are a
    /// meaningful share, because an app that hides its own error rate is not the
    /// trust-first product this one claims to be.
    var misfireNote: String? {
        guard totalReflections >= 5, markedMisfire > 0 else { return nil }
        let percent = Int((Double(markedMisfire) / Double(totalReflections) * 100).rounded())
        return "You've marked \(markedMisfire) of \(totalReflections) as wrong (\(percent)%). "
             + "If that feels high, lower a rule's sensitivity in Rules."
    }
}

enum InsightsCalculator {

    static func compute(
        reflections: [ReflectionEntry],
        rules: [Rule],
        now: Date,
        calendar: Calendar
    ) -> Insights {

        guard !reflections.isEmpty else { return .empty }

        let thisWeekInterval = calendar.dateInterval(of: .weekOfYear, for: now)
        let lastWeekInterval = thisWeekInterval.flatMap { interval -> DateInterval? in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -1, to: interval.start) else {
                return nil
            }
            return DateInterval(start: start, end: interval.start)
        }

        var thisWeek = 0
        var lastWeek = 0
        var lockouts = 0
        var nudges = 0
        var early = 0
        var misfires = 0
        var byHour = Array(repeating: 0, count: 24)
        var perRuleCounts: [RuleID: Int] = [:]

        for entry in reflections {
            if let interval = thisWeekInterval, interval.contains(entry.createdAt) { thisWeek += 1 }
            if let interval = lastWeekInterval, interval.contains(entry.createdAt) { lastWeek += 1 }

            switch entry.outcome {
            case .lockoutApplied: lockouts += 1
            case .nudgeOnly:      nudges += 1
            case .endedEarly:     early += 1
            }

            if entry.markedAsMisfire { misfires += 1 }

            let hour = calendar.component(.hour, from: entry.createdAt)
            if (0..<24).contains(hour) { byHour[hour] += 1 }

            perRuleCounts[entry.ruleID, default: 0] += 1
        }

        // Names come from the live rule where it still exists, and from the snapshot on
        // the entry where the rule has been deleted — history stays readable either way.
        let names: [RuleID: UserAuthoredText] = rules.reduce(into: [:]) { $0[$1.id] = $1.name }
        let snapshots: [RuleID: UserAuthoredText] = reflections.reduce(into: [:]) {
            $0[$1.ruleID] = $1.ruleNameSnapshot
        }

        // Explicitly typed and de-ternary'd: the inferred-tuple `.map` feeding a
        // ternary-comparator `.sorted` was too much for the type-checker in one go
        // ("unable to type-check this expression in reasonable time") — first caught
        // 2026-08-01, building this project in real Xcode for the first time.
        let unsortedPerRule: [RuleCount] = perRuleCounts.map { ruleID, count in
            RuleCount(
                ruleID: ruleID,
                name: names[ruleID] ?? snapshots[ruleID] ?? UserAuthoredText(literal: "Deleted rule"),
                count: count
            )
        }
        let perRule = unsortedPerRule.sorted { a, b in
            if a.count != b.count { return a.count > b.count }
            return a.name.value < b.name.value
        }

        return Insights(
            totalReflections: reflections.count,
            thisWeek: thisWeek,
            lastWeek: lastWeek,
            lockoutsApplied: lockouts,
            nudgeOnly: nudges,
            endedEarly: early,
            markedMisfire: misfires,
            perRule: perRule,
            byHour: byHour
        )
    }

    /// The count-only summary the reflection engine is allowed to see.
    static func historySummary(
        reflections: [ReflectionEntry],
        ruleID: RuleID,
        now: Date,
        calendar: Calendar
    ) -> ReflectionHistorySummary {
        let thisWeekInterval = calendar.dateInterval(of: .weekOfYear, for: now)
        let forRule = reflections.filter { $0.ruleID == ruleID }
        return ReflectionHistorySummary(
            totalEntries: reflections.count,
            entriesThisWeek: reflections.filter {
                thisWeekInterval?.contains($0.createdAt) ?? false
            }.count,
            entriesForThisRule: forRule.count,
            lastEntryForThisRuleAt: forRule.map(\.createdAt).max(),
            misfireCount: reflections.filter(\.markedAsMisfire).count
        )
    }
}
