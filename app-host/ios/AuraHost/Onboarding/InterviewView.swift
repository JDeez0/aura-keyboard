//
//  InterviewView.swift
//  AuraHost — Onboarding
//
//  The conversation that decides what Aura watches for.
//
//  One question per screen, and which question comes next is a function of every
//  answer so far — `Interview.next(after:)` owns that entirely, so this file
//  contains no branching logic of its own. Someone whose problem is drunk
//  texting is never shown the length question, because the state machine never
//  offers it, not because a view remembered to hide it.
//
//  Native `Form` and `Section` throughout, matching `SettingsView` and
//  `RuleEditorView` — the founder asked for the app's existing look, and the
//  existing look is stock iOS.
//
//  Reachable from two places, deliberately: first run, and Settings for as long
//  as the app is installed. Rules change as people do.
//
//  ON THE WRITING
//  --------------
//  Every question is written for the specific thing it asks, not filled into a
//  template. `content-and-voice.md` §6 puts onboarding in the warmer register —
//  second person, questions allowed, "I" allowed — which the rest of the product
//  does not get, and this is the one surface where sounding like a person asking
//  is worth more than sounding neutral.
//
//  Two rules held throughout:
//
//    * NEVER ASK AN ABSTRACT QUESTION WHERE A CONCRETE ONE FITS. "Compared to
//      how you usually write, or over a set amount?" asks someone to compare two
//      abstractions before they have seen a number. "How long is long?" with a
//      live slider reading "about 600 characters, five or six lines" asks the
//      same thing in a form they can actually answer.
//    * THE SLIDER BELONGS TO THE QUESTION. Setting a level in Settings later
//      means the interview produced something whose strength the user never saw.
//      Every level is set on the screen that asks about it.
//

import SwiftUI
import AuraSignalKit

struct InterviewView: View {

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var state = Interview.State()
    @State private var problemText = ""
    @State private var regrettedText = ""
    /// One rule is finished; ask whether there is another before leaving.
    ///
    /// Asking twice is deliberate. People arrive with the one thing that made
    /// them download the app and remember the second only once the first is
    /// written down — and someone who never gets asked again simply lives
    /// without it. The second ask has to be genuinely easy to decline, or it is
    /// nagging rather than an invitation.
    ///
    /// The "about a minute" on the button is not decoration: research on
    /// optional onboarding steps (2026-08-15) finds that attaching a duration
    /// estimate measurably lowers resistance, because the reason people decline
    /// an open-ended invitation is usually that they cannot see its end.
    @State private var finishedOne = false
    @State private var ruleCount = 0
    /// What the pasted messages measured, so the confirmation screen can say
    /// what they did. A calibration whose result the user never sees is
    /// indistinguishable from one that did not run.
    @State private var calibration: PersonalCalibration.Result?

    /// Thresholds the pasted examples produced, folded in when the rule is
    /// built. Kept separate from `state` so the interview's own answers and what
    /// was measured from examples never overwrite each other silently.
    @State private var calibratedThresholds: [SignalKind: Double] = [:]

    /// The rule being adjusted on the confirmation screen. Nil until the user
    /// touches something, so the screen keeps tracking their earlier answers up
    /// to that moment; non-nil after, so a redraw cannot undo an adjustment.
    @State private var draft: RuleConfig?

    /// Called with the finished configuration. The caller decides what to do
    /// with it — first run saves a new rule, Settings replaces an existing one.
    private let onFinish: (RuleConfig) -> Void

    init(existing: RuleConfig? = nil, onFinish: @escaping (RuleConfig) -> Void) {
        self.onFinish = onFinish
        if let existing {
            var restored = Interview.State()
            restored.problem = existing.describedAs
            restored.signals = Set(existing.watches.map(\.signal))
            restored.scales = Dictionary(uniqueKeysWithValues:
                existing.watches.map { ($0.signal, $0.scale) })
            restored.hours = existing.hours
            restored.days = existing.days
            restored.combine = existing.combine
            restored.budget = existing.budget
            _state = State(initialValue: restored)
            _problemText = State(initialValue: existing.describedAs)
        }
    }

    var body: some View {
        Form {
            if finishedOne {
                anythingElseSection
            } else if let question = Interview.next(after: state) {
                content(for: question)
                Section {
                    Text(remainingLabel)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("What should Aura watch for?")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var anythingElseSection: some View {
        Section {
            Button("There's something else \u{2014} about a minute") {
                state = Interview.State()
                problemText = ""
                regrettedText = ""
                // Everything the last rule produced, or the second rule opens
                // holding the first one's sliders and the first one's
                // calibration result.
                draft = nil
                calibration = nil
                calibratedThresholds = [:]
                finishedOne = false
            }
            Button("That's everything") { dismiss() }
                .foregroundStyle(.secondary)
        } header: {
            Text(ruleCount > 1 ? "Anything else?" : "Is there anything else?")
        } footer: {
            Text(ruleCount > 1
                 ? "You can keep going, or stop here and add more whenever."
                 : "Plenty of people have a second one they only think of once the first is written down. If not, that's fine — Settings has this same conversation whenever you want it.")
        }
    }

    private func calibrationText(_ r: PersonalCalibration.Result) -> String {
        if !r.separates {
            return "Those read as close to how you usually write, so Aura can't reliably tell them apart. The other checks will be doing the work."
        }
        return r.caught == 1
            ? "Aura's bar is set just under the one you gave it."
            : "Aura's bar is set just under the mildest of the \(r.caught) you gave it."
    }

    private var remainingLabel: String {
        let left = Interview.remainingQuestions(after: state)
        switch left {
        case 0, 1: return "Last one."
        case 2:    return "One more after this."
        default:   return "About \(left - 1) more after this."
        }
    }

    // MARK: One screen per question

    @ViewBuilder
    private func content(for question: Interview.Question) -> some View {
        switch question {
        case .describeProblem:
            Section {
                TextField("Long angry messages to my brother, usually late at night",
                          text: $problemText, axis: .vertical)
                    .lineLimit(3...6)
                Button("That's it") { state.problem = problemText }
                    .disabled(problemText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("What do you keep wishing you hadn't sent?")
            } footer: {
                Text("However you'd put it to a friend. I'll ask about the specifics next — this part is just so Aura can say it back to you in your own words.")
            }

        case .confirmSignals(let suggested):
            SignalsSection(suggested: suggested, signals: $state.signals)

        case .levelFor(let signal):
            // `.id(signal)` IS LOad-BEARING. Someone who picks two things to
            // watch gets two level questions, and both take this same branch of
            // the switch — so without a distinct identity SwiftUI reuses one
            // `LevelSection`, and its `@State value` survives from the first
            // question into the second. The second slider then opens holding the
            // first answer: 600 characters carried into "how much rewriting is a
            // lot?", whose range is 1...40, showing a pinned slider under the
            // sentence "more than 600 corrections every hundred characters" —
            // and committing 600 as the threshold if it is accepted. `onAppear`
            // does not save it, because a view that never went away does not
            // appear again. Changing the id tears the old one down and builds a
            // fresh one, which is the only thing that resets the local state.
            LevelSection(signal: signal,
                         scale: Binding(get: { state.scales[signal] ?? .absolute },
                                        set: { state.scales[signal] = $0 }),
                         threshold: Binding(get: { state.thresholds[signal] },
                                            set: { state.thresholds[signal] = $0 }))
                .id(signal)

        case .whichHours:
            HoursSection(hours: $state.hours)

        case .whichDays:
            DaysSection(days: $state.days)

        case .combineHow:
            Section {
                Button {
                    state.combine = .all
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Only when \(Interview.sentence(for: state, joining: .all))")
                        Text("Rarely. Any one of them on its own goes through.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Button {
                    state.combine = .any
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Any time \(Interview.sentence(for: state, joining: .any))")
                        Text("Much more often. Each one can speak up by itself.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Do those go together, or separately?")
            } footer: {
                Text("Most people mean together — it's the combination they regret, not either half.")
            }

        case .pasteRegrettedMessages:
            Section {
                TextEditor(text: $regrettedText)
                    .frame(minHeight: 150)
                    .font(.body)
                Button("Use these") {
                    let messages = Self.splitMessages(regrettedText)
                    state.regretted = messages
                    // Measure them NOW, while the text is in memory, then let it
                    // go — CalibrationAnchor's whole design is that the numbers
                    // survive and the messages do not.
                    var draft = RuleConfig.from(state)
                    calibration = ExampleScorer.calibrate(&draft, from: messages)
                    calibratedThresholds = Dictionary(uniqueKeysWithValues:
                        draft.watches.map { ($0.signal, $0.threshold) })
                    regrettedText = ""
                }
                    .disabled(Self.splitMessages(regrettedText).isEmpty)
                Button("I'd rather not") { state.regretted = [" "] }
                    .foregroundStyle(.secondary)
            } header: {
                Text("Show me one you'd take back")
            } footer: {
                Text("Two or three is plenty, one per line — old ones, or something you'd type now to make the point. Aura measures how harsh they are, puts its line just under the mildest, and deletes what you pasted. It's the difference between Aura guessing at your limit and knowing it.")
            }

        case .howOften:
            Section {
                ForEach(Interview.Budget.allCases, id: \.self) { budget in
                    Button {
                        state.budget = budget
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Self.budgetLabel(budget))
                            Text(Self.budgetDetail(budget))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("How often would be too often?")
            } footer: {
                Text("Aura works backwards from this against how you actually write. Ask for rarely and only your genuinely extreme messages can reach the bar, whatever else is switched on.")
            }

        // The last screen is the whole rule, laid out and ADJUSTABLE.
        //
        // Founder: "it should stop with a summary showing all of the rules,
        // sliders, etc laid out to confirm or adjust". It used to be a read-only
        // list of checkmarks, so the only way to change a threshold you had just
        // been shown was to accept it, leave, and go find it in Settings.
        //
        // These are literally the Settings sections (`WatchEditorSections`), not
        // a copy of them, so what you confirm here and what you edit later can
        // never drift apart — and the footer's promise that "it's all in
        // Settings" is verifiable rather than aspirational.
        case .confirm:
            if let calibration {
                Section {
                    Label(calibrationText(calibration), systemImage:
                            calibration.separates ? "checkmark" : "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(calibration.separates ? Color.secondary : Color.orange)
                } header: {
                    Text("From the messages you showed me")
                }
            }

            WatchEditorSections(config: draftBinding, baseline: nil, anchors: CalibrationAnchors())

            Section {
                Button("Start watching") {
                    state.confirmed = true
                    onFinish(draftBinding.wrappedValue)
                    ruleCount += 1
                    finishedOne = true
                }
                .disabled(!FlagRuleValidation.isUsable(draftBinding.wrappedValue.compile()))
            } header: {
                Text("So Aura speaks up when \(Interview.sentence(for: state))")
            } footer: {
                Text(FlagRuleValidation.isUsable(draftBinding.wrappedValue.compile())
                     ? "Nothing here is permanent — these same controls are in Settings under \u{201C}What Aura watches for\u{201D}."
                     : "As written, this would interrupt ordinary messages. Make one of the checks above stricter.")
            }
        }
    }

    /// The rule as it stands on the confirmation screen, editable.
    ///
    /// Seeded once from the interview's answers with the pasted-example
    /// calibration already folded in — so the sliders open where the examples
    /// put them, which is the number the previous screen just claimed. After
    /// that the draft is what the user is editing, and `RuleConfig.from(state)`
    /// must not be allowed to overwrite it on the next redraw.
    private var draftBinding: Binding<RuleConfig> {
        Binding(
            get: {
                if let draft { return draft }
                var seeded = RuleConfig.from(state)
                for index in seeded.watches.indices {
                    if let measured = calibratedThresholds[seeded.watches[index].signal] {
                        seeded.watches[index].threshold = measured
                    }
                }
                return seeded
            },
            set: { draft = $0 }
        )
    }

    // MARK: Words

    static func label(for signal: SignalKind) -> String {
        switch signal {
        case .messageLength:   return "It's long"
        case .hostility:       return "It's harsh, aimed at a person"
        case .hourOfDay:       return "It's late"
        case .dayOfWeek:       return "It's a particular day"
        case .correctionRate:  return "I'm deleting and retyping a lot"
        case .composeDuration: return "I've been writing for ages"
        }
    }

    static func dayName(_ day: Int) -> String {
        ["", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][day]
    }

    static func budgetLabel(_ budget: Interview.Budget) -> String {
        switch budget {
        case .weekly:  return "Once a week is fine"
        case .monthly: return "About once a month"
        case .rarely:  return "Only when it's really bad"
        }
    }

    static func budgetDetail(_ budget: Interview.Budget) -> String {
        switch budget {
        case .weekly:  return "You'll see it fairly often, and catch more."
        case .monthly: return "A reasonable middle. Most people start here."
        case .rarely:  return "Aura stays almost entirely out of your way."
        }
    }

    /// One message per line, blanks dropped.
    static func splitMessages(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

/// Which things are usually true when it happens.
///
/// THE RULE THIS SCREEN EXISTS TO OBEY, and it applies to every multi-select
/// question here: a screen must not write into the field `Interview.next` tests
/// until the person is finished answering.
///
/// `body` recomputes `Interview.next(after: state)` on every state change, so a
/// toggle bound straight to `state.signals` ends the question on the FIRST tick.
/// That is what this screen used to do, and it had two consequences: nobody
/// could pick a second signal, because the screen was replaced the instant they
/// picked a first; and when the description matched some keywords, an `onAppear`
/// prefilled `state.signals` and the screen was never seen at all — so the
/// question written as "I've ticked what your description sounded like, change
/// anything I got wrong" gave no opportunity to change anything.
///
/// The fix is the pattern `LevelSection` and `HoursSection` already use: hold
/// the answer locally, commit it on a button. Same family as the stall fixed in
/// df11b3a — the state machine is fine, and the screen has to be able to answer
/// the question the state machine asked.
private struct SignalsSection: View {
    let suggested: Set<SignalKind>
    @Binding var signals: Set<SignalKind>

    @State private var chosen: Set<SignalKind> = []
    /// Seed once. Re-seeding on a later `onAppear` would undo a deliberate
    /// untick of a suggested signal.
    @State private var seeded = false

    var body: some View {
        Section {
            ForEach(SignalKind.allCases, id: \.self) { signal in
                Toggle(InterviewView.label(for: signal), isOn: Binding(
                    get: { chosen.contains(signal) },
                    set: { on in if on { chosen.insert(signal) } else { chosen.remove(signal) } }))
            }
            Button("That's it") { signals = chosen }
                .disabled(chosen.isEmpty)
        } header: {
            Text("When it happens, what's usually true?")
        } footer: {
            Text(suggested.isEmpty
                 ? "This is everything Aura can notice from the keyboard — it can't read the room, only the typing. Pick whatever fits."
                 : "I've ticked what your description sounded like. Change anything I got wrong.")
        }
        .onAppear { if !seeded { chosen = suggested; seeded = true } }
    }
}

/// Which days it tends to be.
///
/// Local selection committed on a button, for the reason spelled out on
/// `SignalsSection`: bound straight to `state.days`, ticking Friday ended the
/// question before Saturday could be ticked, so the only reachable answers were
/// the two shortcuts and a single day.
private struct DaysSection: View {
    @Binding var days: Set<Int>

    @State private var chosen: Set<Int> = []

    var body: some View {
        Section {
            Button("Every day") { chosen = Set(1...7) }
            Button("Just weekends") { chosen = [1, 7] }
            Divider()
            ForEach(1...7, id: \.self) { day in
                Toggle(InterviewView.dayName(day), isOn: Binding(
                    get: { chosen.contains(day) },
                    set: { on in if on { chosen.insert(day) } else { chosen.remove(day) } }))
            }
            Button("Next") { days = chosen }
                .disabled(chosen.isEmpty)
        } header: {
            Text("Which days does it tend to be?")
        } footer: {
            Text("If it's not really a day thing, pick every day and let the other checks do the work.")
        }
    }
}

/// "How much?" and the slider that answers it, on one screen.
///
/// The alternative — asking whether to judge against yourself or against a
/// number, and setting the number later — asks people to choose between two
/// abstractions before either has been made concrete. Here the slider is the
/// question: drag it and the sentence under it changes, so the level is chosen
/// by looking at what it means rather than at where a knob sits.
///
/// Judging against your own writing is offered second and honestly, because it
/// cannot work on day one — Aura has to watch for a couple of weeks first, and a
/// setting that silently does nothing for a fortnight is worse than one that is
/// slightly cruder and works tonight.
private struct LevelSection: View {
    let signal: SignalKind
    @Binding var scale: Scale
    @Binding var threshold: Double?

    @State private var value: Double = 0

    private var bounds: (lower: Double, upper: Double, step: Double) {
        Watch(signal: signal, scale: .absolute, threshold: 0).range
    }

    var body: some View {
        Section {
            Slider(value: $value, in: bounds.lower...bounds.upper, step: bounds.step)
                .accessibilityLabel(Self.question(for: signal))
                .accessibilityValue(Self.meaning(of: value, for: signal))
            Text(Self.meaning(of: value, for: signal))
                .font(.callout)
            Button("That's about right") {
                scale = .absolute
                threshold = value
            }
            // Offered only where a baseline exists to make it true, which today
            // is message length alone. It was offered for corrections and for
            // how long you have been writing as well, and picking it there
            // produced a condition the keyboard has no number for — so the rule
            // went quiet permanently, with the screen having just promised the
            // opposite. An option that cannot work is worse than no option.
            if signal.hasPersonalBaseline {
                Button("Actually, just learn what's normal for me") {
                    scale = .personal
                    threshold = PersonalBaseline.defaultThreshold
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        } header: {
            Text(Self.question(for: signal))
        } footer: {
            Text(Self.footnote(for: signal))
        }
        .onAppear { if value == 0 { value = Self.startingPoint(for: signal) } }
    }

    static func question(for signal: SignalKind) -> String {
        switch signal {
        case .messageLength:   return "How long is long?"
        case .correctionRate:  return "How much rewriting is a lot?"
        case .composeDuration: return "How long is a while?"
        default:               return "How much?"
        }
    }

    static func footnote(for signal: SignalKind) -> String {
        switch signal {
        case .messageLength:
            return "Drag until it sounds like the messages you mean. If you'd rather Aura worked it out from how you actually write, it can — it just needs a couple of weeks of watching first."
        case .correctionRate:
            return "Counted per hundred characters. Everyone corrects constantly; this is about noticeably more than your usual."
        case .composeDuration:
            return "Time actually spent typing, not time the message sat open."
        default:
            return ""
        }
    }

    static func startingPoint(for signal: SignalKind) -> Double {
        Interview.defaultThreshold(for: signal, scale: .absolute)
    }

    /// The sentence under the slider. This is the part being answered.
    static func meaning(of value: Double, for signal: SignalKind) -> String {
        switch signal {
        case .messageLength:
            let lines = max(1, Int((value / 110).rounded()))
            return "Longer than about \(Int(value)) characters \u{2014} roughly \(lines) line\(lines == 1 ? "" : "s")"
        case .correctionRate:
            return "More than \(Int(value)) corrections every hundred characters"
        case .composeDuration:
            let minutes = Int((value / 60).rounded())
            return minutes <= 1 ? "Still writing after a minute"
                                : "Still writing after about \(minutes) minutes"
        default:
            return ""
        }
    }
}

/// Pulled out because an overnight window is the common answer and needs both
/// ends, which is more state than the switch above should carry.
private struct HoursSection: View {
    @Binding var hours: Interview.HourWindow?
    @State private var start = 23
    @State private var end = 2

    var body: some View {
        Section {
            Picker("From", selection: $start) {
                ForEach(0..<24, id: \.self) { Text(Self.hour($0)).tag($0) }
            }
            Picker("Until", selection: $end) {
                ForEach(0..<24, id: \.self) { Text(Self.hour($0)).tag($0) }
            }
            Button("Next") { hours = Interview.HourWindow(start: start, end: end) }
        } header: {
            Text("Between which hours")
        } footer: {
            Text("Crossing midnight is fine — 11pm until 2am works as you'd expect.")
        }
    }

    static func hour(_ h: Int) -> String {
        switch h {
        case 0:      return "midnight"
        case 12:     return "noon"
        case 1...11: return "\(h)am"
        default:     return "\(h - 12)pm"
        }
    }
}
