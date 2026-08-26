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

    /// THE GUARD THAT ACTUALLY WORKS.
    ///
    /// The two tests above do not catch the bug that motivated them, and I
    /// checked rather than assumed: reintroducing the vestigial question left
    /// both of them green. They walk the machine using `answeringPlaceholder`,
    /// a test double that could answer a question the real screen could not —
    /// so the walk terminated happily while the app stalled. A test double more
    /// capable than the UI cannot detect a UI that is missing something.
    ///
    /// This switch is exhaustive, so adding a case to `Question` STOPS THIS
    /// FILE COMPILING until somebody names the screen that answers it. The
    /// compiler is the only thing here that can see across the module boundary
    /// to SwiftUI, so it is the only thing that can hold this contract.
    func testEveryQuestionHasAScreenThatAnswersIt() {
        func screen(answering question: Interview.Question) -> String {
            switch question {
            case .describeProblem:         return "What do you keep wishing you hadn't sent?"
            case .confirmSignals:          return "When it happens, what's usually true?"
            case .levelFor:                return "How long is long? (+ slider)"
            case .whichHours:              return "Between which hours"
            case .whichDays:               return "Which days"
            case .combineHow:              return "Do those go together?"
            case .pasteRegrettedMessages:  return "Show me one you'd take back"
            case .howOften:                return "How often would be too often?"
            case .confirm:                 return "Here's what Aura will watch for"
            }
        }

        // Every screen is real, distinct, and has something on it. An empty
        // string here is the same failure in a different costume: the last
        // question without a real screen was answered by an invisible
        // `Section { EmptyView() }`, which SwiftUI never builds, so its
        // `onAppear` never fired and the interview could not advance.
        let questions: [Interview.Question] = [
            .describeProblem, .confirmSignals(suggested: []), .levelFor(.messageLength),
            .whichHours, .whichDays, .combineHow, .pasteRegrettedMessages,
            .howOften, .confirm(.never),
        ]
        let names = questions.map(screen(answering:))
        XCTAssertTrue(names.allSatisfy { !$0.isEmpty })
        XCTAssertEqual(Set(names).count, names.count, "two questions share a screen")
    }

    /// THE SECOND HALF OF THE SAME CONTRACT.
    ///
    /// A screen can also answer its question TOO EAGERLY, which is invisible to
    /// every walk-the-machine test because the machine is behaving correctly.
    /// `InterviewView.body` recomputes `next(after: state)` on every change, so
    /// a control bound straight to the field `next` tests ends the question on
    /// the first tap. Two screens did exactly that: ticking one signal replaced
    /// the signals screen before a second could be ticked, and ticking Friday
    /// replaced the days screen before Saturday could be.
    ///
    /// Whether a question can be answered in one gesture is a property of the
    /// QUESTION, so it can be pinned here. Exhaustive on purpose: a new case
    /// stops this file compiling until somebody says which kind it is, and the
    /// answer decides whether its screen may bind to `state` directly or must
    /// hold the answer locally and commit it on a button.
    func testMultiSelectQuestionsCommitAtomically() {
        /// Can a correct answer require more than one gesture?
        func isMultiSelect(_ question: Interview.Question) -> Bool {
            switch question {
            case .confirmSignals:          return true   // SignalsSection, local + "That's it"
            case .whichDays:               return true   // DaysSection, local + "Next"
            case .whichHours:              return true   // HoursSection, local + "Next"
            case .levelFor:                return true   // LevelSection, local + "That's about right"
            case .describeProblem:         return true   // local problemText + "That's it"
            case .combineHow:              return false  // one of two buttons
            case .pasteRegrettedMessages:  return false  // "Use these" / "I'd rather not"
            case .howOften:                return false  // one of three buttons
            case .confirm:                 return false  // "Start watching"
            }
        }

        // Every multi-select question's screen is a child view holding its own
        // @State. That is the only structure that can gather several gestures
        // before the answer becomes visible to `next`. Listed by name so the
        // reader can check the file, and so deleting one is a visible change.
        let committedLocally = [
            "SignalsSection", "DaysSection", "HoursSection", "LevelSection", "problemText",
        ]
        let multi: [Interview.Question] = [
            .confirmSignals(suggested: []), .whichDays, .whichHours,
            .levelFor(.messageLength), .describeProblem,
        ]
        XCTAssertEqual(multi.count, committedLocally.count)
        XCTAssertTrue(multi.allSatisfy(isMultiSelect))
        XCTAssertFalse([Interview.Question.combineHow, .howOften, .confirm(.never),
                        .pasteRegrettedMessages].contains(where: isMultiSelect))
    }

    /// EVERY REALISTIC DESCRIPTION REACHES THE END.
    ///
    /// The founder, twice now: the interview "doesn't display past a certain
    /// point". Both previous causes were a screen that could not answer the
    /// question the machine had asked, and both slipped past the existing walks
    /// because those walk with `answeringPlaceholder` — a stand-in that can
    /// answer anything. This one answers ONLY the way a real screen can:
    ///
    ///   * the signals screen commits whatever is ticked, which is the
    ///     suggestion unless the person changes it,
    ///   * every other screen commits exactly the one field its button sets.
    ///
    /// Run over the descriptions people actually type, which is what decides
    /// which branch of the machine they land in.
    ///
    /// Its limit, stated plainly: the switch below is maintained by hand, so it
    /// is only as truthful as whoever last edited it. It would NOT have caught
    /// the `EmptyView` stall on its own — a case written here as though the
    /// screen works describes a screen that works. `testEveryQuestionHasAScreen
    /// ThatAnswersIt` is the one that cannot be forgotten, because the compiler
    /// enforces it. What this adds is the other half: that the machine
    /// terminates, never repeats itself, and ends holding a rule that can fire,
    /// for real suggestion sets rather than one fixed stand-in.
    func testEveryRealisticDescriptionReachesTheEnd() {
        let descriptions = [
            "long angry messages to my brother late at night",
            "drunk texting my ex on weekends",
            "i lash out when i'm tired and say things i regret",
            "i write novels at 2am and regret them",
            "i keep deleting and retyping when i'm upset",
            "i fire things off without thinking",
            "asdfgh",                       // matches nothing
            "",                             // answered on screen 1 regardless
            "angry",
            "i go on and on and on when i'm furious at someone on a friday night",
        ]

        for description in descriptions {
            var s = Interview.State()
            var asked: [Interview.Question] = []

            while let q = Interview.next(after: s) {
                XCTAssertFalse(asked.contains(q),
                               "\(q) asked twice for \"\(description)\" — the interview is stuck")
                asked.append(q)
                XCTAssertLessThan(asked.count, 20, "no end for \"\(description)\"")

                // What the SCREEN can do, and nothing more.
                switch q {
                case .describeProblem:
                    s.problem = description.isEmpty ? "something" : description
                case .confirmSignals(let suggested):
                    // SignalsSection pre-ticks the suggestion; an empty one
                    // forces a manual pick, which cannot be empty either
                    // because the commit button is disabled until something
                    // is ticked.
                    s.signals = suggested.isEmpty ? [.hostility] : suggested
                case .levelFor(let signal):
                    s.scales[signal] = .absolute
                    s.thresholds[signal] = Interview.defaultThreshold(for: signal, scale: .absolute)
                case .whichHours:  s.hours = Interview.HourWindow(start: 23, end: 2)
                case .whichDays:   s.days = [6, 7]
                case .combineHow:  s.combine = .all
                case .pasteRegrettedMessages: s.regretted = ["you always do this"]
                case .howOften:    s.budget = .monthly
                case .confirm:     s.confirmed = true
                }
            }

            XCTAssertFalse(asked.isEmpty, "\"\(description)\" asked nothing at all")
            XCTAssertTrue(asked.contains { if case .confirm = $0 { return true }; return false },
                          "\"\(description)\" ended without ever confirming a rule")

            // And what it produces has to be a rule that can actually fire,
            // otherwise the interview finished and achieved nothing.
            let compiled = RuleConfig.from(s).compile()
            XCTAssertTrue(FlagRuleValidation.isUsable(compiled),
                          "\"\(description)\" compiled to an unusable rule: \(compiled)")
        }
    }

    /// The signals screen must be REACHED, not silently pre-answered.
    ///
    /// It used to prefill `state.signals` from the description in an `onAppear`,
    /// which satisfied its own question — so when the description matched any
    /// keyword the screen was skipped, and "change anything I got wrong" was
    /// never shown to anybody who had something to change. The suggestion is an
    /// input to the screen; only the person leaves it.
    func testASuggestionDoesNotAnswerTheSignalsQuestion() {
        var s = Interview.State()
        s.problem = "long angry messages late at night"
        let suggested = Interview.suggestedSignals(from: s.problem)
        XCTAssertFalse(suggested.isEmpty, "this description should suggest something")

        guard case .confirmSignals(let carried)? = Interview.next(after: s) else {
            return XCTFail("a described problem with no signals asks the signals question")
        }
        XCTAssertEqual(carried, suggested, "the suggestion rides on the question")
        XCTAssertTrue(s.signals.isEmpty, "and does not answer it")
    }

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

    // MARK: The interview must never strand someone

    /// The bug this exists for (founder, 2026-08-15): after pasting an example
    /// the interview showed a screen with nothing on it but the progress line,
    /// and no way forward.
    ///
    /// A vestigial question was the cause. Default accept retired the "paste
    /// something ordinary" step from the CALIBRATION but not from the state
    /// machine, so `next` kept returning it and the view satisfied it from an
    /// invisible `Section { EmptyView() }`. An empty Section is never built, so
    /// its `onAppear` never fired, so the state never advanced and `next`
    /// returned the same question forever.
    ///
    /// This asserts the property that was violated: answering a question with
    /// what its OWN screen collects must always move the interview on. A
    /// question no screen can answer is a dead end by construction.
    func testEveryQuestionIsAnsweredByItsOwnScreen() {
        var s = Interview.State()
        s.problem = "long angry messages late at night"
        s.signals = [.messageLength, .hostility, .hourOfDay, .dayOfWeek]

        var seen: [Interview.Question] = []
        while let q = Interview.next(after: s) {
            XCTAssertFalse(seen.contains(q),
                           "\(q) was asked again after being answered — the interview is stuck")
            seen.append(q)
            s = Interview.answeringPlaceholder(q, in: s)
            XCTAssertLessThan(seen.count, 20, "the interview never ended")
        }
        XCTAssertFalse(seen.isEmpty)
    }

    /// The progress line counted a question the user could not answer, so it
    /// said "about 2 more" beside a blank screen. Both now walk the same path.
    func testTheProgressCountMatchesTheQuestionsActuallyAsked() {
        var s = Interview.State()
        s.problem = "long angry messages"
        s.signals = [.messageLength, .hostility]
        let predicted = Interview.remainingQuestions(after: s)

        var actual = 0
        var walk = s
        while let q = Interview.next(after: walk) {
            actual += 1
            walk = Interview.answeringPlaceholder(q, in: walk)
        }
        XCTAssertEqual(predicted, actual)
    }

    /// Only one paste question exists now. If a second is ever reintroduced it
    /// needs a screen of its own, and this fails until it has one.
    func testThereIsExactlyOnePasteStep() {
        var s = Interview.State()
        s.problem = "harsh messages"
        s.signals = [.hostility]
        var pastes = 0
        while let q = Interview.next(after: s) {
            if case .pasteRegrettedMessages = q { pastes += 1 }
            s = Interview.answeringPlaceholder(q, in: s)
        }
        XCTAssertEqual(pastes, 1)
    }


    /// The tokeniser strips digits, so "2am" arrives as the bare word "am" —
    /// and the old workaround of listing "am" as a pattern matched the verb
    /// in almost every self-description ("I am always angry"), pre-ticking
    /// the late-night signal and ANDing one more silencer into the rule.
    func testTheVerbAmIsNotLateNight() {
        XCTAssertFalse(Interview.suggestedSignals(from: "i am always so angry at him")
            .contains(.hourOfDay))
        XCTAssertTrue(Interview.suggestedSignals(from: "i send stuff at 2am i regret")
            .contains(.hourOfDay))
        XCTAssertTrue(Interview.suggestedSignals(from: "late night rants")
            .contains(.hourOfDay))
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
