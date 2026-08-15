//
//  InterviewTests.swift
//  AuraKeyboardTests
//
//  The interview's job is to ask as little as possible. These tests are written
//  as two people whose conversations should barely overlap.
//

import XCTest
@testable import AuraKeyboard

final class InterviewTests: XCTestCase {

    private func run(_ state: Interview.State) -> [Interview.Question] {
        var s = state, asked: [Interview.Question] = []
        while let q = Interview.next(after: s), asked.count < 20 {
            asked.append(q)
            s = Interview.answeringPlaceholder(q, in: s)
        }
        return asked
    }

    // MARK: It reads their own words

    func testItPreSelectsSignalsFromWhatTheyWrote() {
        XCTAssertEqual(Interview.suggestedSignals(from: "i send really long angry messages i regret"),
                       [.messageLength, .hostility])
        let drunk = Interview.suggestedSignals(from: "i just dont want to ever send drunk texts again")
        XCTAssertTrue(drunk.contains(.hourOfDay))
        XCTAssertTrue(drunk.contains(.correctionRate))
        XCTAssertFalse(drunk.contains(.messageLength),
                       "nothing in that sentence is about length")
        XCTAssertFalse(drunk.contains(.hostility),
                       "a drunk text is not necessarily a hostile one")
    }

    func testAnUnrecognisableDescriptionSuggestsNothingRatherThanGuessing() {
        XCTAssertTrue(Interview.suggestedSignals(from: "i want to be a better person").isEmpty)
    }

    // MARK: It morphs

    /// The founder: length + hostility. Content is in the rule, so he is asked
    /// for example messages — and never asked about hours or days.
    func testTheLengthAndHostilityConversation() {
        var s = Interview.State()
        s.problem = "long angry messages i regret"
        s.signals = [.messageLength, .hostility]
        let asked = run(s)
        XCTAssertTrue(asked.contains(.scaleFor(.messageLength)))
        XCTAssertTrue(asked.contains(.pasteRegrettedMessages))
        XCTAssertTrue(asked.contains(.combineHow))
        XCTAssertFalse(asked.contains(.whichHours), "no clock in this person's problem")
        XCTAssertFalse(asked.contains(.whichDays))
    }

    /// The drunk-texting person: a clock and motor control. Never asked to paste
    /// example messages, because content is not in their rule at all.
    func testTheDrunkTextingConversation() {
        var s = Interview.State()
        s.problem = "drunk texts on the weekend"
        s.signals = [.hourOfDay, .dayOfWeek, .correctionRate]
        let asked = run(s)
        XCTAssertTrue(asked.contains(.whichHours))
        XCTAssertTrue(asked.contains(.whichDays))
        XCTAssertFalse(asked.contains(.pasteRegrettedMessages),
                       "asking for hostile examples would be nonsense here")
        XCTAssertFalse(asked.contains(.scaleFor(.hourOfDay)),
                       "11pm is 11pm — a personal scale is meaningless for a clock")
    }

    /// One signal means nothing to combine, so the question disappears.
    func testASingleSignalSkipsTheCombineQuestion() {
        var s = Interview.State()
        s.problem = "messages that go on forever"
        s.signals = [.messageLength]
        XCTAssertFalse(run(s).contains(.combineHow))
    }

    func testTheConversationGetsShorterAsItLearnsMore() {
        var blank = Interview.State()
        blank.problem = "long angry messages"
        blank.signals = [.messageLength, .hostility]
        let before = Interview.remainingQuestions(after: blank)

        var later = blank
        later.scales = [.messageLength: .personal, .hostility: .absolute]
        later.combine = .all
        XCTAssertLessThan(Interview.remainingQuestions(after: later), before)
    }

    func testItEndsWhenThereIsNothingLeftToAsk() {
        var s = Interview.State()
        s.problem = "long angry messages"
        s.signals = [.messageLength]
        s.scales = [.messageLength: .absolute]
        s.budget = .monthly
        s.confirmed = true
        XCTAssertNil(Interview.next(after: s))
    }

    // MARK: What it builds

    func testItCompilesToARuleThatOnlyAsksForWhatItNeeds() {
        var s = Interview.State()
        s.problem = "drunk texts"
        s.signals = [.hourOfDay, .dayOfWeek, .correctionRate]
        s.scales = [.correctionRate: .personal]
        s.hours = Interview.HourWindow(start: 23, end: 2)
        s.days = [1, 7]
        s.combine = .all
        let rule = Interview.compile(s)
        XCTAssertEqual(rule.requiredSignals, [.hourOfDay, .dayOfWeek, .correctionRate])
        XCTAssertFalse(rule.requiredSignals.contains(.hostility))
        XCTAssertTrue(FlagRuleValidation.isUsable(rule))
    }

    /// A window that wraps midnight is two conditions joined by OR, not a range.
    /// Getting this wrong makes 23:00-02:00 match nothing at all.
    func testAnOvernightWindowWrapsCorrectly() {
        var s = Interview.State()
        s.problem = "late night"
        s.signals = [.hourOfDay]
        s.hours = Interview.HourWindow(start: 23, end: 2)
        let rule = Interview.compile(s)
        XCTAssertTrue(rule.fires(Evidence(absolute: [.hourOfDay: 23.5])))
        XCTAssertTrue(rule.fires(Evidence(absolute: [.hourOfDay: 1])))
        XCTAssertFalse(rule.fires(Evidence(absolute: [.hourOfDay: 14])))
    }

    func testAnEmptyInterviewCompilesToSilence() {
        XCTAssertEqual(Interview.compile(Interview.State()), .never)
    }
}

final class PersonalCalibrationTests: XCTestCase {

    /// The founder's exact complaint: my scale said 0.93 was extreme, he said it
    /// was ordinary. Given his own examples, the threshold lands above his
    /// ordinary messages rather than above my idea of them.
    func testTheThresholdLandsAboveWhatTheUserCallsOrdinary() {
        let r = PersonalCalibration.threshold(regretted: [0.97, 0.99, 0.98],
                                              acceptable: [0.88, 0.93, 0.91])!
        XCTAssertGreaterThan(r.threshold, 0.93, "0.93 is ordinary for this person")
        XCTAssertLessThan(r.threshold, 0.97, "and every regretted message must still be caught")
        XCTAssertTrue(r.separates)
        XCTAssertEqual(r.caught, 3)
        XCTAssertEqual(r.falseAlarms, 0)
    }

    /// Deliberately not the midpoint. An interrupted ordinary message is what
    /// gets the feature switched off; a missed catch is a disappointment.
    func testItSitsNearerTheAcceptableSetThanTheMiddle() {
        let r = PersonalCalibration.threshold(regretted: [0.90], acceptable: [0.10, 0.20])
        XCTAssertNil(r, "one example is not enough to calibrate from")

        let ok = PersonalCalibration.threshold(regretted: [0.90, 0.95],
                                                acceptable: [0.10, 0.20])!
        XCTAssertLessThan(ok.threshold, 0.55, "well below the midpoint of 0.55")
        XCTAssertGreaterThan(ok.threshold, 0.20)
    }

    /// Overlapping sets mean this signal cannot express what the person is
    /// describing. Saying so is more useful than shipping a rule that can't work.
    func testItReportsWhenNoThresholdSeparatesTheSets() {
        let r = PersonalCalibration.threshold(regretted: [0.60, 0.80],
                                              acceptable: [0.70, 0.90])!
        XCTAssertFalse(r.separates)
        XCTAssertLessThan(r.margin, 0)
    }

    func testWithNoContrastExamplesItCatchesEverythingTheyGave() {
        let r = PersonalCalibration.threshold(regretted: [0.70, 0.85, 0.92], acceptable: [])!
        XCTAssertEqual(r.caught, 3)
        XCTAssertLessThan(r.threshold, 0.70)
    }

    /// Pasted lengths become modified z-scores, so a threshold learnt from a few
    /// messages is in the same units the live detector uses.
    func testPastedLengthsCalibrateAgainstTheirOwnBaseline() {
        var baseline = PersonalBaseline()
        for n in [12, 18, 25, 31, 9, 44, 22, 16, 38, 27, 14, 52, 20, 33, 11,
                  29, 41, 17, 24, 36, 13, 48, 21, 30, 15, 26, 39, 19, 23, 35,
                  28, 42, 16, 31, 20] { baseline.record(length: n) }
        let r = PersonalCalibration.personalThreshold(regretted: [1400, 900, 1100],
                                                       acceptable: [30, 45, 60],
                                                       baseline: baseline)!
        XCTAssertTrue(r.separates)
        XCTAssertTrue(baseline.isUnusuallyLong(900, threshold: r.threshold))
        XCTAssertFalse(baseline.isUnusuallyLong(45, threshold: r.threshold))
    }

    /// "At most once a month" with no labels at all — only their distribution.
    func testAFrequencyBudgetSolvesAThresholdWithoutLabels() {
        let lengths = (1...1000).map { Double($0 % 120 + 10) }
        let monthly = PersonalCalibration.thresholdForRate(
            Interview.Budget.monthly.targetRate, in: lengths)!
        let weekly = PersonalCalibration.thresholdForRate(
            Interview.Budget.weekly.targetRate, in: lengths)!
        XCTAssertGreaterThan(monthly, weekly, "rarer means a higher bar")
        let over = lengths.filter { $0 >= monthly }.count
        XCTAssertLessThanOrEqual(Double(over) / 1000.0, 0.02)
    }
}
