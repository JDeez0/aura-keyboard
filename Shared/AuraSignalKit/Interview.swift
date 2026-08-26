//
//  Interview.swift
//  AuraKeyboard
//
//  The onboarding conversation, as a state machine that asks as little as it can.
//
//  WHY IT MORPHS
//  -------------
//  Founder, 2026-08-15: "make sure that its built in a way that can/should morph
//  depending on the answers of the user to fit and fine tune in a concise way".
//
//  A fixed six-question form is the wrong shape, because most of the questions
//  are irrelevant to any given person. Someone whose problem is drunk texting
//  should never be asked how long a message has to be; someone who names one
//  signal should never be asked whether to combine it with the others, because
//  there is nothing to combine it with. Every question that does not apply is a
//  question that makes the user trust the result less.
//
//  So `next(after:)` is a function of the answers so far, and returns nil the
//  moment the rule is complete. Four separate mechanisms keep it short:
//
//    1. The free-text answer PRE-SELECTS the likely signals, so step two is
//       "these look right?" rather than a blank menu of seven.
//    2. A signal's follow-ups are only asked if that signal was chosen — hours
//       and days only exist for someone whose problem has a clock in it.
//    3. One signal means no combine question.
//    4. Absolute thresholds everywhere means no calibration period, so that
//       whole branch of the conversation disappears.
//
//  CALIBRATING FROM THE USER'S OWN EXAMPLES
//  ----------------------------------------
//  Founder: "feel free to prompt the user to copy previously unacceptable texts".
//
//  This is the strongest calibration signal available and it removes the need to
//  guess. Ask for two or three messages they regret sending, and — importantly —
//  one or two they would be annoyed to be interrupted on. The threshold then
//  goes BETWEEN those two sets, measured on that person's own writing.
//
//  It is why the earlier approach was doomed: I authored 270 example messages
//  and calibrated to them, and the founder read the ones scoring 0.93 and called
//  them "extremely normal". No corpus I write can locate someone else's bar. Six
//  messages from the person themselves can.
//
//  PRIVACY
//  -------
//  These texts are volunteered, in the app, for this purpose — which the founder
//  confirmed is the line: "it just shouldnt store text that is typed throughout
//  the day when not setting up aura keyboard." They are used to derive numbers
//  and may be discarded afterwards; nothing here reaches the keyboard's typing
//  path, and the derived thresholds are what ship.
//

import Foundation

public enum Interview {

    // MARK: Answers so far

    public enum Combine: String, Codable, Hashable, Sendable { case all, any }

    /// How often the user is willing to be interrupted, at most. Replaces a
    /// sensitivity slider: thresholds are solved backwards from this against
    /// their own distribution, so "monthly" mechanically means only their most
    /// extreme messages can qualify.
    public enum Budget: String, Codable, Hashable, Sendable, CaseIterable {
        case weekly, monthly, rarely
        /// Share of a person's messages that may fire. Deliberately tiny — the
        /// requirement is that ordinary messages are never flagged.
        public var targetRate: Double {
            switch self {
            case .weekly:  return 0.010
            case .monthly: return 0.003
            case .rarely:  return 0.001
            }
        }
    }

    /// An hour-of-day window that may wrap past midnight.
    ///
    /// NOT `ClosedRange<Int>`: Swift traps at runtime when the upper bound is
    /// below the lower one, so `23...2` — the single most likely answer to
    /// "when does this happen to you?" — crashes on construction. Found by a
    /// test crashing rather than failing, which is the only way that bug ever
    /// announces itself before a device does.
    public struct HourWindow: Equatable, Hashable, Sendable, Codable {
        public var start: Int
        public var end: Int
        public init(start: Int, end: Int) {
            self.start = ((start % 24) + 24) % 24
            self.end = ((end % 24) + 24) % 24
        }
        public var wrapsMidnight: Bool { start > end }
        public func contains(_ hour: Double) -> Bool {
            wrapsMidnight ? (hour >= Double(start) || hour <= Double(end))
                          : (hour >= Double(start) && hour <= Double(end))
        }
    }

    public struct State: Equatable, Sendable {
        /// Their own words. Stored verbatim; every nudge quotes it.
        public var problem: String = ""
        public var signals: Set<SignalKind> = []
        public var scales: [SignalKind: Scale] = [:]
        /// Set on the same screen as the scale, not deferred to Settings.
        /// Asking someone to choose between "compared to me" and "a set amount"
        /// BEFORE showing them a number is asking them to compare two
        /// abstractions — they cannot answer it well, and the answer they give
        /// is not the one they would give looking at "about 600 characters,
        /// roughly five lines".
        public var thresholds: [SignalKind: Double] = [:]
        public var hours: HourWindow?
        public var days: Set<Int> = []
        public var combine: Combine?
        public var budget: Budget?
        /// Messages the user regrets sending. Volunteered.
        ///
        /// There is deliberately no `acceptable` counterpart. Default accept
        /// means everything not called out is fine, so the contrast set is the
        /// user's own ordinary writing and is never asked for. A field that
        /// nothing fills is a question waiting to be re-added by accident.
        public var regretted: [String] = []
        public var confirmed: Bool = false

        public init() {}

        /// Signals whose threshold is judged against this person rather than an
        /// absolute number. Non-empty means a calibration period is required.
        public var personalSignals: Set<SignalKind> {
            Set(signals.filter { scales[$0] == .personal })
        }
        public var needsCalibration: Bool { !personalSignals.isEmpty }
    }

    // MARK: Questions

    public enum Question: Equatable, Sendable {
        case describeProblem
        /// Pre-filled from their own words, for confirmation rather than recall.
        case confirmSignals(suggested: Set<SignalKind>)
        /// Scale AND threshold together, on one screen with a live slider.
        case levelFor(SignalKind)
        case whichHours
        case whichDays
        case combineHow
        /// Only asked when content actually matters to this person's rule.
        case pasteRegrettedMessages
        case howOften
        case confirm(FlagRule)
    }

    /// The next thing to ask, or nil when there is nothing left worth asking.
    public static func next(after state: State) -> Question? {
        if state.problem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .describeProblem
        }
        if state.signals.isEmpty {
            return .confirmSignals(suggested: suggestedSignals(from: state.problem))
        }
        // Only ask about a signal that was actually chosen, and only once.
        for signal in SignalKind.allCases where state.signals.contains(signal) {
            // `hostility` is deliberately absent: there is no unit a person
            // thinks in between 0.5 and 1.0, so a slider there is a number
            // pretending to be a question. Its level comes from the messages
            // they paste, which is what calibration is for.
            if needsLevelQuestion(signal), state.thresholds[signal] == nil {
                return .levelFor(signal)
            }
        }
        if state.signals.contains(.hourOfDay), state.hours == nil { return .whichHours }
        if state.signals.contains(.dayOfWeek), state.days.isEmpty { return .whichDays }
        // Nothing to combine when there is only one thing.
        if state.signals.count > 1, state.combine == nil { return .combineHow }
        // Content examples are only worth asking for if content is in the rule.
        //
        // ONE paste question, not two. There used to be a second, asking for
        // messages the user would NOT want interrupted, and default accept
        // retired it — but only from the calibration, not from here. It sat on
        // in the state machine with the UI silently satisfying it from an
        // invisible view, and when that view turned out never to appear (an
        // empty Section is not built, so its onAppear never fires) the whole
        // interview stalled on a screen with nothing on it. See
        // `testEveryQuestionIsAnsweredByItsOwnScreen`.
        if state.signals.contains(.hostility), state.regretted.isEmpty {
            return .pasteRegrettedMessages
        }
        if state.budget == nil { return .howOften }
        if !state.confirmed { return .confirm(compile(state)) }
        return nil
    }

    /// Whether this signal gets a "how much?" screen.
    ///
    /// No for time and day, which have their own pickers — 11pm is 11pm, and a
    /// personal scale for a clock is meaningless. No for hostility, which has no
    /// human unit and is set by example instead. Yes for everything measured in
    /// something a person can picture: characters, corrections, minutes.
    public static func needsLevelQuestion(_ signal: SignalKind) -> Bool {
        switch signal {
        case .hourOfDay, .dayOfWeek, .hostility: return false
        default: return true
        }
    }

    /// Kept for `RuleConfig.from`, which still needs to know which signals carry
    /// a scale at all.
    static func scaleIsMeaningful(for signal: SignalKind) -> Bool {
        switch signal {
        case .hourOfDay, .dayOfWeek: return false
        default: return true
        }
    }

    /// The rule as one plain sentence, built from what THEY picked.
    ///
    /// Generated rather than templated, so the all/any question can be asked
    /// about their actual choices — "only when it's long and it's harsh" reads
    /// as a decision about their life; "should all conditions apply?" reads as a
    /// database query.
    public static func sentence(for state: State, joining combine: Combine? = nil) -> String {
        let parts = SignalKind.allCases
            .filter { state.signals.contains($0) }
            .map(clause(for:))
        guard !parts.isEmpty else { return "nothing yet" }
        if parts.count == 1 { return parts[0] }
        let joiner = (combine ?? state.combine ?? .all) == .all ? " and " : " or "
        return parts.dropLast().joined(separator: ", ") + joiner + parts.last!
    }

    static func clause(for signal: SignalKind) -> String {
        switch signal {
        case .messageLength:   return "it's long"
        case .hostility:       return "it's harsh"
        case .hourOfDay:       return "it's late"
        case .dayOfWeek:       return "it's the weekend"
        case .correctionRate:  return "you keep rewriting it"
        case .composeDuration: return "you've been at it a while"
        }
    }

    /// How many questions remain, for a progress indicator that does not lie.
    public static func remainingQuestions(after state: State) -> Int {
        var probe = state, count = 0
        while let q = next(after: probe), count < 24 {
            count += 1
            probe = answeringPlaceholder(q, in: probe)
        }
        return count
    }

    // MARK: Reading their own words

    /// Signals a person's description hints at.
    ///
    /// A SUGGESTION, never a decision — it pre-ticks boxes the user then edits.
    /// Getting it wrong costs one uncheck; not offering it costs everyone a
    /// blank menu of seven abstractions.
    public static func suggestedSignals(from text: String) -> Set<SignalKind> {
        let t = text.lowercased()
        // WORD BOUNDARIES, not substrings. A plain `contains` matched "ages"
        // inside "mess-ages" and quietly concluded that someone writing "long
        // angry messages" had a problem with spending ages composing. Single
        // words are matched against the tokenised text; multi-word phrases fall
        // back to a substring test, where the space already anchors them.
        let words = Set(t.split(whereSeparator: { !$0.isLetter && $0 != "\'" }).map(String.init))
        var found: Set<SignalKind> = []
        func any(_ patterns: [String]) -> Bool {
            // Patterns with a space OR a digit fall back to the substring
            // test: the tokeniser splits on non-letters, so "2am" can never
            // appear as a token — its letters arrive as the bare word "am".
            // The old workaround listed "am" itself as a pattern, which
            // matched the verb in "I am angry" and pre-ticked the late-night
            // signal for nearly every description (founder's "parameters
            // aren't meaningful" report, 2026-08-26 audit) — one more AND
            // condition silencing the rule.
            patterns.contains {
                $0.contains(where: { !$0.isLetter }) ? t.contains($0) : words.contains($0)
            }
        }

        if any(["long", "lengthy", "essay", "paragraph", "rant", "wall of text",
                "novel", "too much", "go on and on", "ramble"]) { found.insert(.messageLength) }
        if any(["angry", "mean", "cruel", "abusive", "nasty", "harsh", "rage",
                "furious", "lash out", "say things i", "horrible", "vicious",
                "hurtful", "aggressive"]) { found.insert(.hostility) }
        if any(["night", "late", "2am", "3am", "4am", "bed", "midnight",
                "drunk", "drinking", "wasted", "tipsy"]) { found.insert(.hourOfDay) }
        if any(["weekend", "friday", "saturday", "sunday", "night out"]) { found.insert(.dayOfWeek) }
        if any(["drunk", "drinking", "wasted", "tipsy", "typos", "sloppy",
                "mistakes", "keep deleting", "retyping"]) { found.insert(.correctionRate) }
        // "fast", "fire off", "without thinking" deliberately map to NOTHING.
        // They used to reach a typing-speed signal, which was removed because
        // characters per second is keystroke timing and therefore biometric
        // (planning/04-risk-register.md R30). Someone describing themselves this
        // way is still served — the same sentence almost always trips the
        // hostility or length words above — and inventing a timing signal to
        // catch the rest is exactly the trade the register forbids.
        if any(["ages", "hours", "all night", "for so long", "keep writing"]) {
            found.insert(.composeDuration)
        }
        return found
    }

    // MARK: Compiling

    /// Turn the answers into a rule.
    ///
    /// Thresholds here are the STARTING points that the calibration period and
    /// the pasted examples then move. A rule is never shipped on these numbers
    /// alone — `PersonalCalibration` replaces them once there is evidence.
    public static func compile(_ state: State) -> FlagRule {
        var parts: [FlagRule] = []

        for signal in SignalKind.allCases where state.signals.contains(signal) {
            switch signal {
            case .hourOfDay:
                if let hours = state.hours {
                    let after = FlagRule.when(Condition(.hourOfDay, .absolute, .atLeast, Double(hours.start)))
                    let before = FlagRule.when(Condition(.hourOfDay, .absolute, .atMost, Double(hours.end)))
                    // Wrapping past midnight is a DISJUNCTION — "after 23:00 OR
                    // before 02:00". Expressed as a conjunction it matches
                    // nothing at all, which is a rule that silently never fires.
                    parts.append(hours.wrapsMidnight ? .any([after, before]) : .all([after, before]))
                }
            case .dayOfWeek:
                if !state.days.isEmpty {
                    parts.append(.any(state.days.sorted().map {
                        .all([.when(Condition(.dayOfWeek, .absolute, .atLeast, Double($0))),
                              .when(Condition(.dayOfWeek, .absolute, .atMost, Double($0)))])
                    }))
                }
            default:
                let scale = state.scales[signal] ?? .personal
                parts.append(.when(Condition(signal, scale, .atLeast,
                                             defaultThreshold(for: signal, scale: scale))))
            }
        }

        guard !parts.isEmpty else { return .never }
        if parts.count == 1 { return parts[0] }
        return (state.combine ?? .all) == .all ? .all(parts) : .any(parts)
    }

    /// Conservative starting points, chosen to under-fire rather than over-fire.
    ///
    /// Public because the interview's sliders start here — the host app is a
    /// different module, and a starting point the UI cannot read is a starting
    /// point the UI has to duplicate.
    public static func defaultThreshold(for signal: SignalKind, scale: Scale) -> Double {
        switch (signal, scale) {
        case (.hostility, .absolute):      return 0.85
        case (.messageLength, .absolute):  return 500
        case (.correctionRate, .absolute): return 12
        case (.composeDuration, .absolute): return 300
        default:                           return PersonalBaseline.defaultThreshold
        }
    }

    /// Used only by `remainingQuestions` to walk the machine forward.
    static func answeringPlaceholder(_ q: Question, in state: State) -> State {
        var s = state
        switch q {
        case .describeProblem:          s.problem = "-"
        // The suggestion, not a fixed stand-in. This walk is what the progress
        // line counts with, and answering the signals question with
        // `[.messageLength]` regardless of what was actually suggested made it
        // predict a different interview than the one the person then walks
        // through — under-counting whenever their description implied more than
        // one thing, which is most descriptions. The screen pre-ticks the
        // suggestion and most people accept it, so that is the honest guess.
        case .confirmSignals(let suggested):
            s.signals = suggested.isEmpty ? [.messageLength] : suggested
        case .levelFor(let signal):
            s.scales[signal] = .absolute
            s.thresholds[signal] = defaultThreshold(for: signal, scale: .absolute)
        case .whichHours:               s.hours = HourWindow(start: 23, end: 2)
        case .whichDays:                s.days = [1]
        case .combineHow:               s.combine = .all
        case .pasteRegrettedMessages:   s.regretted = ["-"]
        case .howOften:                 s.budget = .monthly
        case .confirm:                  s.confirmed = true
        }
        return s
    }
}
