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

import SwiftUI
import AuraSignalKit

struct InterviewView: View {

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var state = Interview.State()
    @State private var problemText = ""
    @State private var regrettedText = ""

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
            if let question = Interview.next(after: state) {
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
                TextField("The thing you'd rather not send", text: $problemText, axis: .vertical)
                    .lineLimit(3...6)
                Button("Next") {
                    state.problem = problemText
                }
                .disabled(problemText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("In your words")
            } footer: {
                Text("However you'd say it to a friend. Aura keeps this exactly as you write it, and says it back to you when it speaks up.")
            }

        case .confirmSignals(let suggested):
            Section {
                ForEach(SignalKind.allCases, id: \.self) { signal in
                    Toggle(Self.label(for: signal), isOn: Binding(
                        get: { state.signals.contains(signal) },
                        set: { on in
                            if on { state.signals.insert(signal) } else { state.signals.remove(signal) }
                        }))
                }
            } header: {
                Text("What a stranger would notice")
            } footer: {
                Text(suggested.isEmpty
                     ? "These are the only things Aura can actually see. Pick the ones that are true when it happens."
                     : "Ticked the ones your description suggested. Change anything that's wrong.")
            }
            .onAppear { if state.signals.isEmpty { state.signals = suggested } }

        case .scaleFor(let signal):
            Section {
                Button("Compared to how I usually write") { state.scales[signal] = .personal }
                Button("Over a set amount") { state.scales[signal] = .absolute }
            } header: {
                Text(Self.label(for: signal))
            } footer: {
                Text("Aura can learn what's normal for you, or you can name a number. Most people find the first one fits better.")
            }

        case .whichHours:
            HoursSection(hours: $state.hours)

        case .whichDays:
            Section {
                ForEach(1...7, id: \.self) { day in
                    Toggle(Self.dayName(day), isOn: Binding(
                        get: { state.days.contains(day) },
                        set: { on in if on { state.days.insert(day) } else { state.days.remove(day) } }))
                }
            } header: {
                Text("Which days")
            }

        case .combineHow:
            Section {
                Button("Only when all of them are true") { state.combine = .all }
                Button("Whenever any of them happens") { state.combine = .any }
            } header: {
                Text("Together, or separately?")
            } footer: {
                Text("All of them is much rarer, and much less likely to interrupt an ordinary message.")
            }

        case .pasteRegrettedMessages:
            Section {
                TextEditor(text: $regrettedText)
                    .frame(minHeight: 140)
                Button("Use these") {
                    state.regretted = Self.splitMessages(regrettedText)
                }
                .disabled(Self.splitMessages(regrettedText).isEmpty)
                Button("Skip this") { state.regretted = [" "] }
                    .foregroundStyle(.secondary)
            } header: {
                Text("Show Aura what you mean")
            } footer: {
                Text("Paste two or three messages you wish you hadn't sent, one per line. Aura measures them, sets its bar just under the mildest one, and then throws the text away — only the measurements are kept.")
            }

        case .pasteAcceptableMessages:
            // Default-accept: everything not called out is fine, so this is
            // never actually asked. Satisfied immediately if it ever is.
            Section { Text("") }.onAppear { state.acceptable = [" "] }

        case .howOften:
            Section {
                ForEach(Interview.Budget.allCases, id: \.self) { budget in
                    Button(Self.budgetLabel(budget)) { state.budget = budget }
                }
            } header: {
                Text("At most, how often should Aura say something?")
            } footer: {
                Text("Aura works backwards from this. Ask for rarely and only your most extreme messages can possibly qualify.")
            }

        case .confirm(let rule):
            Section {
                Text(state.problem).italic()
                ForEach(RuleConfig.from(state).enabledWatches) { watch in
                    Label(watch.explanation(), systemImage: "checkmark.circle")
                        .font(.callout)
                }
            } header: {
                Text("Here's what Aura will watch for")
            } footer: {
                Text(FlagRuleValidation.isUsable(rule)
                     ? "You can change any of this later in Settings."
                     : "This would interrupt ordinary messages. Go back and add something more specific.")
            }
            Section {
                Button("Start watching") {
                    state.confirmed = true
                    onFinish(RuleConfig.from(state))
                    dismiss()
                }
                .disabled(!FlagRuleValidation.isUsable(rule))
            }
        }
    }

    // MARK: Words

    static func label(for signal: SignalKind) -> String {
        switch signal {
        case .messageLength:   return "It's long"
        case .hostility:       return "It's harsh, aimed at a person"
        case .hourOfDay:       return "It's late"
        case .dayOfWeek:       return "It's a particular day"
        case .typingSpeed:     return "I'm firing it off fast"
        case .correctionRate:  return "I'm deleting and retyping a lot"
        case .composeDuration: return "I've been writing for ages"
        }
    }

    static func dayName(_ day: Int) -> String {
        ["", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][day]
    }

    static func budgetLabel(_ budget: Interview.Budget) -> String {
        switch budget {
        case .weekly:  return "About once a week"
        case .monthly: return "About once a month"
        case .rarely:  return "Only the really bad ones"
        }
    }

    /// One message per line, blanks dropped.
    static func splitMessages(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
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
