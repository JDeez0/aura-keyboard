//
//  InterviewTests.swift
//  AuraKeyboardTests
//
//  The interview's job is to ask as little as possible. These tests are written
//  as two people whose conversations should barely overlap.
//

import XCTest
@testable import AuraKeyboard
@testable import AuraSignalKit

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
        XCTAssertTrue(asked.contains(.levelFor(.messageLength)))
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
        XCTAssertFalse(asked.contains(.levelFor(.hourOfDay)),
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
        later.thresholds = [.messageLength: 3.5]
        later.combine = .all
        XCTAssertLessThan(Interview.remainingQuestions(after: later), before)
    }

    func testItEndsWhenThereIsNothingLeftToAsk() {
        var s = Interview.State()
        s.problem = "long angry messages"
        s.signals = [.messageLength]
        s.scales = [.messageLength: .absolute]
        s.thresholds = [.messageLength: 500]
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
    // MARK: The level question is asked where a person can answer it

    /// Hostility gets no slider. There is no unit anyone thinks in between 0.50
    /// and 1.00, so a slider there is a number pretending to be a question —
    /// its level comes from the messages they paste instead.
    func testHostilityIsCalibratedByExampleNotBySlider() {
        XCTAssertFalse(Interview.needsLevelQuestion(.hostility))
        XCTAssertTrue(Interview.needsLevelQuestion(.messageLength))
        XCTAssertFalse(Interview.needsLevelQuestion(.hourOfDay),
                       "11pm is 11pm; a level slider for a clock is meaningless")
    }

    func testTheLevelQuestionCarriesTheThresholdNotJustTheScale() {
        var s = Interview.State()
        s.problem = "long messages"
        s.signals = [.messageLength]
        guard case .levelFor(.messageLength)? = Interview.next(after: s) else {
            return XCTFail("expected the level question")
        }
        s.scales[.messageLength] = .absolute
        s.thresholds[.messageLength] = 800
        XCTAssertEqual(RuleConfig.from(s).watches.first?.threshold, 800,
                       "what they set on the slider is what ships")
    }

    // MARK: The sentence the questions are asked in terms of

    /// The all/any question is asked about their ACTUAL choices. "Only when it's
    /// long and it's harsh" reads as a decision about someone's life; "should
    /// all conditions apply?" reads as a database query.
    func testTheRuleReadsAsASentenceBuiltFromTheirChoices() {
        var s = Interview.State()
        s.signals = [.messageLength, .hostility]
        XCTAssertEqual(Interview.sentence(for: s, joining: .all), "it's long and it's harsh")
        XCTAssertEqual(Interview.sentence(for: s, joining: .any), "it's long or it's harsh")

        var drunk = Interview.State()
        drunk.signals = [.hourOfDay, .dayOfWeek, .correctionRate]
        XCTAssertEqual(Interview.sentence(for: drunk, joining: .all),
                       "it's late, it's the weekend and you keep rewriting it")
    }

    func testAnEmptySelectionHasNoSentence() {
        XCTAssertEqual(Interview.sentence(for: Interview.State()), "nothing yet")
    }
}

final class PersonalCalibrationTests: XCTestCase {

    /// Someone's ordinary writing: mostly short, occasionally a paragraph.
    private let ordinary: [Double] = (0..<400).map { i in
        Double(i % 97) / 97.0 * 0.55        // 0.00 … 0.55, nothing extreme
    }

    /// The founder's complaint, restated as a test: my scale called 0.93
    /// extreme, he called it ordinary. Given HIS called-out messages and HIS
    /// distribution, the threshold lands where he'd put it.
    func testTheThresholdClearsOrdinaryWritingAndCatchesEverythingCalledOut() {
        let r = PersonalCalibration.threshold(regretted: [0.94, 0.97, 0.99],
                                              ordinary: ordinary,
                                              budget: .monthly)!
        XCTAssertEqual(r.caught, 3, "every message they named must be caught")
        XCTAssertEqual(r.falseAlarms, 0, "and nothing ordinary may be")
        XCTAssertTrue(r.separates)
        XCTAssertLessThan(r.threshold, 0.94)
        XCTAssertGreaterThan(r.threshold, 0.55, "above everything they write normally")
    }

    /// Nobody is asked to paste an ordinary message any more — default accept.
    /// Called-out examples alone are enough to place a starting threshold.
    func testCalledOutMessagesAloneAreEnough() {
        let r = PersonalCalibration.threshold(regretted: [0.80, 0.90])!
        XCTAssertEqual(r.caught, 2)
        XCTAssertLessThan(r.threshold, 0.80)
        XCTAssertFalse(r.conflicts)
    }

    /// The honest failure. If their ordinary writing already reaches the level
    /// they called out, no threshold is both rare and complete — and saying so
    /// is more useful than quietly picking one.
    func testItReportsWhenNoThresholdIsBothRareAndComplete() {
        let overlapping: [Double] = (0..<400).map { _ in 0.9 }
        let r = PersonalCalibration.threshold(regretted: [0.85, 0.88],
                                              ordinary: overlapping,
                                              budget: .monthly)!
        XCTAssertTrue(r.conflicts)
        XCTAssertFalse(r.separates)
    }

    /// A stricter budget cannot make the threshold looser.
    func testARarerBudgetNeverLowersTheBar() {
        let weekly = PersonalCalibration.threshold(regretted: [0.95], ordinary: ordinary,
                                                   budget: .weekly)!
        let rarely = PersonalCalibration.threshold(regretted: [0.95], ordinary: ordinary,
                                                   budget: .rarely)!
        XCTAssertGreaterThanOrEqual(rarely.threshold, weekly.threshold)
    }

    /// Pasted lengths become modified z-scores against the person's own
    /// baseline, and the baseline itself supplies the ordinary side.
    func testPastedLengthsCalibrateAgainstTheirOwnBaseline() {
        var baseline = PersonalBaseline()
        for n in [12, 18, 25, 31, 9, 44, 22, 16, 38, 27, 14, 52, 20, 33, 11,
                  29, 41, 17, 24, 36, 13, 48, 21, 30, 15, 26, 39, 19, 23, 35,
                  28, 42, 16, 31, 20] { baseline.record(length: n) }
        let r = PersonalCalibration.personalThreshold(regretted: [1400, 900, 1100],
                                                       baseline: baseline)!
        XCTAssertTrue(r.separates)
        XCTAssertTrue(baseline.isUnusuallyLong(900, threshold: r.threshold))
        XCTAssertFalse(baseline.isUnusuallyLong(45, threshold: r.threshold))
        XCTAssertFalse(baseline.isUnusuallyLong(52, threshold: r.threshold),
                       "their longest ordinary message must stay quiet")
    }

    func testAFrequencyBudgetSolvesAThresholdWithoutAnyExamples() {
        let lengths = (1...1000).map { Double($0 % 120 + 10) }
        let monthly = PersonalCalibration.thresholdForRate(
            Interview.Budget.monthly.targetRate, in: lengths)!
        let weekly = PersonalCalibration.thresholdForRate(
            Interview.Budget.weekly.targetRate, in: lengths)!
        XCTAssertGreaterThan(monthly, weekly, "rarer means a higher bar")
        XCTAssertLessThanOrEqual(Double(lengths.filter { $0 >= monthly }.count) / 1000.0, 0.02)
    }

}
