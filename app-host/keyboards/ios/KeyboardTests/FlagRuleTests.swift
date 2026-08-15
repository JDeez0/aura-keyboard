//
//  FlagRuleTests.swift
//  AuraKeyboardTests
//
//  The point of the rule language is that two people who want opposite things
//  are both expressible, and neither leaks into the other. These tests are
//  written as those people.
//

import XCTest
@testable import AuraKeyboard
@testable import AuraSignalKit

final class FlagRuleTests: XCTestCase {

    // The founder: "long angry messages I'll regret". Unusually long FOR HIM,
    // AND hostile. Both, or nothing.
    private let longAndHostile = FlagRule.all([
        .when(Condition(.messageLength, .personal, .atLeast, 3.5)),
        .when(Condition(.hostility, .absolute, .atLeast, 0.8)),
    ])

    // Someone else: "no more drunk texts". Late, at the weekend, typing badly.
    // Length and hostility are irrelevant and must not appear.
    private let drunkTexts = FlagRule.all([
        .when(Condition(.hourOfDay, .absolute, .atLeast, 23)),
        .any([
            .when(Condition(.dayOfWeek, .absolute, .atLeast, 6)),
            .when(Condition(.dayOfWeek, .absolute, .atMost, 1)),
        ]),
        .when(Condition(.correctionRate, .personal, .atLeast, 2.5)),
    ])

    private func evidence(length: Double? = nil, personalLength: Double? = nil,
                          hostility: Double? = nil, hour: Double? = nil,
                          day: Double? = nil, personalCorrections: Double? = nil) -> Evidence {
        var a: [SignalKind: Double] = [:], p: [SignalKind: Double] = [:]
        if let length { a[.messageLength] = length }
        if let hostility { a[.hostility] = hostility }
        if let hour { a[.hourOfDay] = hour }
        if let day { a[.dayOfWeek] = day }
        if let personalLength { p[.messageLength] = personalLength }
        if let personalCorrections { p[.correctionRate] = personalCorrections }
        return Evidence(absolute: a, personal: p)
    }

    // MARK: Two people, opposite rules, no leakage

    func testTheFoundersRuleNeedsBothHalves() {
        XCTAssertTrue(longAndHostile.fires(evidence(personalLength: 4.2, hostility: 0.9)))
        // Enormous but civil — a long loving message is not a regret.
        XCTAssertFalse(longAndHostile.fires(evidence(personalLength: 9.0, hostility: 0.1)))
        // Hostile but ordinary length — an angry one-liner is normal and stays.
        XCTAssertFalse(longAndHostile.fires(evidence(personalLength: 0.4, hostility: 0.97)))
    }

    func testTheDrunkTextRuleIgnoresLengthAndHostility() {
        // Saturday, 1am… wait: hour 23 on a Saturday, sloppy typing.
        XCTAssertTrue(drunkTexts.fires(evidence(hour: 23.5, day: 7, personalCorrections: 3.1)))
        // Same sloppiness on a Tuesday afternoon — not this person's problem.
        XCTAssertFalse(drunkTexts.fires(evidence(hour: 14, day: 3, personalCorrections: 3.1)))
        // Late weekend but typing normally.
        XCTAssertFalse(drunkTexts.fires(evidence(hour: 23.5, day: 7, personalCorrections: 0.2)))
    }

    func testEachRuleAsksOnlyForWhatItNeeds() {
        XCTAssertEqual(longAndHostile.requiredSignals, [.messageLength, .hostility])
        XCTAssertEqual(drunkTexts.requiredSignals, [.hourOfDay, .dayOfWeek, .correctionRate])
        XCTAssertFalse(drunkTexts.requiredSignals.contains(.hostility),
                       "a rule about time must not pay for hostility scoring")
    }

    // MARK: Unknown is not false — the decision that keeps it quiet while learning

    func testAStillCalibratingBaselineHoldsTheRuleRatherThanFiringIt() {
        // Hostility is screaming, but we do not yet know if this is long FOR HIM.
        let e = evidence(hostility: 0.99)
        XCTAssertEqual(longAndHostile.evaluate(e), .unknown)
        XCTAssertFalse(longAndHostile.fires(e),
                       "unknown must never fire — this is a new user's first week")
    }

    /// The failure this design exists to prevent: if unknown collapsed to false,
    /// an AND-rule would quietly become "fire on whatever we can measure".
    func testASettledFailureStillDecidesAConjunction() {
        // Length unknown, but hostility has settled BELOW the bar. That is
        // enough to rule it out, so the rule does not sit in limbo.
        XCTAssertEqual(longAndHostile.evaluate(evidence(hostility: 0.05)), .no)
    }

    func testASettledSuccessDecidesADisjunction() {
        let either = FlagRule.any([
            .when(Condition(.hostility, .absolute, .atLeast, 0.9)),
            .when(Condition(.messageLength, .personal, .atLeast, 3.5)),
        ])
        // Personal length unknown, hostility already over — that settles it.
        XCTAssertEqual(either.evaluate(evidence(hostility: 0.95)), .yes)
        // Neither known.
        XCTAssertEqual(either.evaluate(Evidence()), .unknown)
    }

    func testNegationPreservesUnknown() {
        XCTAssertEqual(FlagRule.not(.when(Condition(.hostility, .absolute, .atLeast, 0.5)))
                        .evaluate(Evidence()), .unknown)
    }

    // MARK: Rules that must never fire

    func testAnEmptyRuleIsSilentNotUniversal() {
        // The logical identity for AND is "true"; here that would mean flagging
        // every message. Refused.
        XCTAssertFalse(FlagRule.all([]).fires(Evidence()))
        XCTAssertFalse(FlagRule.any([]).fires(Evidence()))
        XCTAssertFalse(FlagRule.never.fires(evidence(personalLength: 99, hostility: 1.0)))
    }

    func testValidationRejectsARuleThatFiresOnAnOrdinaryMessage() {
        let tooLoose = FlagRule.when(Condition(.messageLength, .absolute, .atLeast, 1))
        XCTAssertTrue(FlagRuleValidation.problems(with: tooLoose).contains(.firesOnEverything))
        XCTAssertFalse(FlagRuleValidation.isUsable(tooLoose))

        XCTAssertTrue(FlagRuleValidation.isUsable(longAndHostile))
        XCTAssertTrue(FlagRuleValidation.isUsable(drunkTexts))
    }

    func testValidationRejectsEmptyAndOversizedRules() {
        XCTAssertTrue(FlagRuleValidation.problems(with: .all([])).contains(.empty))
        var deep = FlagRule.when(Condition(.hostility, .absolute, .atLeast, 0.9))
        for _ in 0..<8 { deep = .not(deep) }
        XCTAssertTrue(FlagRuleValidation.problems(with: deep).contains(.tooDeep(deep.depth)))
    }

    // MARK: Explaining itself

    func testTheTraceNamesWhichHalfFired() {
        let t = longAndHostile.trace(evidence(personalLength: 4.2, hostility: 0.2))
        XCTAssertEqual(t.count, 2)
        XCTAssertEqual(t[0].truth, .yes)
        XCTAssertEqual(t[0].condition.signal, .messageLength)
        XCTAssertEqual(t[1].truth, .no)
        XCTAssertEqual(t[1].condition.signal, .hostility)
    }

    // MARK: Surviving the App Group

    func testRulesRoundTripThroughJSON() throws {
        for rule in [longAndHostile, drunkTexts, .not(longAndHostile), .never] {
            let data = try JSONEncoder().encode(rule)
            XCTAssertEqual(try JSONDecoder().decode(FlagRule.self, from: data), rule)
        }
    }

    /// An older build must not choke on a rule mentioning a signal it has never
    /// heard of — it disables that rule instead of corrupting the document.
    func testAnUnknownNodeDecodesToSilenceNotAThrow() throws {
        let alien = Data(#"{"kind":"telepathy","rules":[]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(FlagRule.self, from: alien), .never)

        let nested = Data(#"{"kind":"all","rules":[{"kind":"telepathy"}]}"#.utf8)
        let decoded = try JSONDecoder().decode(FlagRule.self, from: nested)
        XCTAssertFalse(decoded.fires(evidence(personalLength: 99, hostility: 1.0)))
    }

    // MARK: Evidence assembly — the contract the whole language rests on

    /// EVERY SIGNAL A RULE CAN ASK ABOUT MUST BE SUPPLIABLE.
    ///
    /// A signal the keyboard never puts into the evidence is not a degraded
    /// condition, it is a permanently `.unknown` one — and `.all` turns one
    /// unknown into a rule that can never fire. `hostility` was missing for
    /// exactly this reason and nothing caught it, because assembly lived in the
    /// UIKit controller that the Linux build excludes.
    ///
    /// Exhaustive on purpose: a new `SignalKind` fails this until it is wired.
    func testEverySignalCanBeSupplied() {
        let full = keyboardEvidence(hostility: 0.9, length: 400, lengthDeviation: 2.5)
        for signal in SignalKind.allCases {
            XCTAssertNotNil(full.value(signal, .absolute),
                            "\(signal) has no absolute value — any rule using it can never fire")
        }
        // Message length is the ONLY signal with a baseline behind it, so it is
        // the only one that can be compared against the person themselves.
        XCTAssertNotNil(full.value(.messageLength, .personal))
        for signal in SignalKind.allCases where !signal.hasPersonalBaseline {
            XCTAssertNil(full.value(signal, .personal),
                         "\(signal) has no baseline, so nothing can supply a personal value "
                         + "for it — a watch must never be left on that scale")
        }
    }

    /// EXACTLY WHAT THE KEYBOARD PASSES, including what it leaves out.
    ///
    /// The previous version of the test above built its evidence by hand and
    /// filled in every parameter, including `hostilityDeviation`. That proved
    /// `forSample` was CAPABLE of supplying a personal hostility value; the
    /// keyboard never did, and the difference between those two statements is
    /// the reason no nudge ever fired while the suite stayed green. Mirror the
    /// call site, not the function.
    private func keyboardEvidence(hostility: Double?, length: Int,
                                  lengthDeviation: Double?) -> Evidence {
        Evidence.forSample(hostility: hostility,
                           messageLength: length,
                           lengthDeviation: lengthDeviation,
                           now: Date(),
                           correctionRate: 5,
                           composeDuration: 30)
    }

    /// NO WATCH MAY ASK A QUESTION THE KEYBOARD CANNOT ANSWER.
    ///
    /// This is the invariant the whole failure came down to, and nothing in the
    /// repo stated it. A `Watch` normalises itself onto an answerable scale, so
    /// building one every possible way and checking the evidence has a number
    /// for whatever it settled on covers the entire space.
    func testNoWatchCanAskAnUnanswerableQuestion() {
        let e = keyboardEvidence(hostility: 0.9, length: 300, lengthDeviation: 2.0)
        for signal in SignalKind.allCases {
            for requested in [Scale.absolute, Scale.personal] {
                let w = Watch(signal: signal, scale: requested, threshold: 1.0)
                XCTAssertNotNil(
                    e.value(w.signal, w.scale),
                    "asked for \(signal) on the \(requested.rawValue) scale, watch settled on "
                    + "\(w.scale.rawValue), and the keyboard supplies no value for that")
            }
        }
    }

    /// A rule already saved on someone's phone is repaired when it is read.
    ///
    /// Every rule written before this fix holds a personal harshness watch whose
    /// threshold was clamped into the personal range — 1.5, where the scale
    /// stops at 1.0. Fixing only newly-built watches would have left existing
    /// users exactly as broken, which is most of the point of doing it here.
    func testAStoredPersonalHarshnessWatchIsRepairedWhenRead() throws {
        let stored = Data(#"{"signal":"hostility","isEnabled":true,"scale":"personal","comparison":"atLeast","threshold":1.5}"#.utf8)
        let w = try JSONDecoder().decode(Watch.self, from: stored)
        XCTAssertEqual(w.scale, .absolute, "an unanswerable scale must not survive a read")
        XCTAssertEqual(w.threshold, 0.85, accuracy: 0.0001,
                       "1.5 means nothing on a 0...1 scale — the default replaces it")
        XCTAssertTrue(FlagRule.when(w.condition).fires(
            keyboardEvidence(hostility: 0.95, length: 200, lengthDeviation: nil)))
    }

    /// The specific regression: a rule about harshness must fire on a harsh
    /// message, and must stay quiet — not fire — when nothing scored it.
    func testAHostilityRuleFiresOnlyWhenSomethingActuallyScoredTheMessage() {
        let harsh = FlagRule.all([
            .when(Condition(.hostility, .absolute, .atLeast, 0.8)),
            .when(Condition(.messageLength, .absolute, .atLeast, 60)),
        ])

        let scored = Evidence.forSample(
            hostility: 0.95, messageLength: 200, lengthDeviation: nil,
            now: Date(), correctionRate: nil, composeDuration: nil)
        XCTAssertTrue(harsh.fires(scored), "a harsh, long message is exactly what this rule is for")

        let unscored = Evidence.forSample(
            hostility: nil, messageLength: 200, lengthDeviation: nil,
            now: Date(), correctionRate: nil, composeDuration: nil)
        XCTAssertEqual(harsh.evaluate(unscored), .unknown,
                       "unknown, not no — and `fires` is false either way, which is why "
                       + "omitting hostility disabled the rule silently instead of loudly")
        XCTAssertFalse(harsh.fires(unscored))
    }
}
