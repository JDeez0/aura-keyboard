//
//  RuleConfigTests.swift
//  AuraKeyboardTests
//
//  The editable middle layer. What the interview produces has to be something a
//  person can open in Settings six weeks later and change with a toggle.
//

import XCTest
@testable import AuraKeyboard
@testable import AuraSignalKit

final class RuleConfigTests: XCTestCase {

    private func foundersInterview() -> Interview.State {
        var s = Interview.State()
        s.problem = "long angry messages i regret"
        s.signals = [.messageLength, .hostility]
        s.scales = [.messageLength: .personal, .hostility: .absolute]
        s.combine = .all
        s.budget = .monthly
        return s
    }

    // MARK: The interview's answers survive as editable settings

    func testEveryChosenSignalBecomesAnEditableWatch() {
        let config = RuleConfig.from(foundersInterview())
        XCTAssertEqual(Set(config.watches.map(\.signal)), [.messageLength, .hostility])
        XCTAssertTrue(config.watches.allSatisfy(\.isEnabled))
        XCTAssertEqual(config.describedAs, "long angry messages i regret",
                       "their own words are carried through verbatim")
        XCTAssertEqual(config.combine, .all)
    }

    func testTheSameAnswersCompileToTheSameRuleAsBefore() {
        let config = RuleConfig.from(foundersInterview())
        let rule = config.compile()
        XCTAssertEqual(rule.requiredSignals, [.messageLength, .hostility])
        XCTAssertTrue(FlagRuleValidation.isUsable(rule))
        XCTAssertTrue(rule.fires(Evidence(absolute: [.hostility: 0.99],
                                          personal: [.messageLength: 5.0])))
        XCTAssertFalse(rule.fires(Evidence(absolute: [.hostility: 0.2],
                                           personal: [.messageLength: 5.0])))
    }

    // MARK: Editing it later, without redoing the conversation

    func testTurningAWatchOffIsAToggleNotAReInterview() {
        var config = RuleConfig.from(foundersInterview())
        config.watches[config.watches.firstIndex { $0.signal == .hostility }!].isEnabled = false
        let rule = config.compile()
        XCTAssertEqual(rule.requiredSignals, [.messageLength],
                       "a switched-off watch must not be computed at all")
        XCTAssertTrue(rule.fires(Evidence(personal: [.messageLength: 5.0])))
    }

    /// Emptying the settings screen switches the rule off. The logical identity
    /// for AND would make it fire on everything instead.
    func testSwitchingEverythingOffIsSilenceNotUniversality() {
        var config = RuleConfig.from(foundersInterview())
        for i in config.watches.indices { config.watches[i].isEnabled = false }
        XCTAssertEqual(config.compile(), .never)
        XCTAssertFalse(config.compile().fires(Evidence(absolute: [.hostility: 1.0],
                                                       personal: [.messageLength: 9])))
    }

    // MARK: Sliders that mean something

    func testEveryWatchHasSaneSliderBoundsAroundItsOwnValue() {
        var config = RuleConfig.from(foundersInterview())
        config.watches.append(Watch(signal: .correctionRate, scale: .absolute, threshold: 12))
        config.watches.append(Watch(signal: .composeDuration, scale: .absolute, threshold: 300))
        for watch in config.watches {
            let r = watch.range
            XCTAssertLessThan(r.lower, r.upper, "\(watch.signal) has an inverted slider")
            XCTAssertGreaterThan(r.step, 0)
            XCTAssertGreaterThanOrEqual(watch.threshold, r.lower,
                                        "\(watch.signal) starts below its own slider")
            XCTAssertLessThanOrEqual(watch.threshold, r.upper,
                                     "\(watch.signal) starts above its own slider")
        }
    }

    /// The same watch on a different scale needs a different slider — "over 500
    /// characters" and "3.5 deviations" cannot share one.
    func testScaleChangesTheSlider() {
        let personal = Watch(signal: .messageLength, scale: .personal, threshold: 3.5)
        let absolute = Watch(signal: .messageLength, scale: .absolute, threshold: 500)
        XCTAssertNotEqual(personal.range.upper, absolute.range.upper)
    }

    /// Nobody has an opinion about 3.5 deviations. They do have one about 340
    /// characters, so a personal threshold is shown as a real number.
    func testAPersonalThresholdIsExplainedInCharacters() {
        var baseline = PersonalBaseline()
        for n in [12, 18, 25, 31, 9, 44, 22, 16, 38, 27, 14, 52, 20, 33, 11,
                  29, 41, 17, 24, 36, 13, 48, 21, 30, 15, 26, 39, 19, 23, 35,
                  28, 42, 16, 31, 20] { baseline.record(length: n) }
        let watch = Watch(signal: .messageLength, scale: .personal, threshold: 3.5)
        let text = watch.explanation(baseline: baseline)
        XCTAssertTrue(text.contains("characters"), text)
        XCTAssertFalse(text.contains("3.5"), "deviations are not a unit anyone thinks in")
    }

    func testItStillExplainsItselfBeforeThereIsABaseline() {
        let watch = Watch(signal: .messageLength, scale: .personal, threshold: 3.5)
        XCTAssertFalse(watch.explanation(baseline: nil).isEmpty)
    }

    func testEverySignalAndScaleHasAnExplanation() {
        for signal in SignalKind.allCases {
            for scale in [Scale.absolute, .personal] {
                let w = Watch(signal: signal, scale: scale, threshold: 1)
                XCTAssertFalse(w.explanation().isEmpty, "\(signal)/\(scale) has no words")
            }
        }
    }

    // MARK: Calibration lands somewhere the slider can show

    func testCalibrationIsClampedIntoTheSlidersRange() {
        var config = RuleConfig.from(foundersInterview())
        let absurd = PersonalCalibration.Result(threshold: 999, margin: 1,
                                                caught: 1, falseAlarms: 0)
        config.applyCalibration(absurd, to: .hostility)
        let watch = config.watches.first { $0.signal == .hostility }!
        XCTAssertLessThanOrEqual(watch.threshold, watch.range.upper,
                                 "a calibrated value the slider cannot show is unusable")
    }

    // MARK: It survives storage

    func testConfigRoundTripsThroughJSON() throws {
        var config = RuleConfig.from(foundersInterview())
        config.hours = Interview.HourWindow(start: 23, end: 2)
        config.days = [1, 7]
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(RuleConfig.self, from: data), config)
    }

    /// An overnight window has to survive the round trip as a disjunction, or a
    /// reopened settings screen quietly stops firing.
    func testAnOvernightWindowSurvivesEditingAndReloading() throws {
        var config = RuleConfig(describedAs: "drunk texts",
                                watches: [Watch(signal: .hourOfDay, scale: .absolute, threshold: 0)],
                                hours: Interview.HourWindow(start: 23, end: 2))
        config.days = []
        let reloaded = try JSONDecoder().decode(
            RuleConfig.self, from: try JSONEncoder().encode(config))
        XCTAssertTrue(reloaded.compile().fires(Evidence(absolute: [.hourOfDay: 1])))
        XCTAssertFalse(reloaded.compile().fires(Evidence(absolute: [.hourOfDay: 14])))
    }
}
