//
//  WatchListView.swift
//  AuraHost — Settings
//
//  What the onboarding conversation produced, as toggles and sliders.
//
//  Founder: "all of these permutations within the onboarding should inform a set
//  of detailed user configs that can be edited with toggles and sliders in the
//  configs menu later." This is that screen.
//
//  Two things make the sliders safe to touch, and both come from the model
//  rather than from this view:
//
//    * every threshold is shown in a unit a person recognises — characters,
//      minutes, corrections — never in deviations. `Watch.explanation(baseline:)`
//      does that conversion, using the user's own baseline where there is one.
//    * moving a slider says what it costs, in the user's own examples:
//      "this would stop catching 2 of the 5 you gave me". Without that, a slider
//      is a number with invisible consequences, and people are right not to
//      touch it.
//

import SwiftUI
import AuraSignalKit

struct WatchListView: View {

    @Binding var config: RuleConfig
    /// The user's own typing history, for expressing personal thresholds in
    /// characters. Nil before calibration finishes.
    var baseline: PersonalBaseline?
    /// What they told Aura to catch, for the consequence line.
    var anchors: CalibrationAnchors

    var body: some View {
        Form {
            WatchEditorSections(config: $config, baseline: baseline, anchors: anchors)
        }
        .navigationTitle("What Aura watches for")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The editable summary, as sections rather than as a screen.
///
/// Founder, 2026-08-15, on what the end of the interview should be: "it should
/// stop with a summary showing all of the rules, sliders, etc laid out to
/// confirm or adjust". That is this, and it is the same thing Settings shows —
/// so it is defined once and used twice rather than built twice and allowed to
/// drift. Someone finishing the interview and someone opening Settings a month
/// later are looking at the same controls, which is also the only way the
/// interview's promise ("nothing here is permanent") is literally true.
///
/// Sections, not a Form, because the interview embeds these inside its own.
struct WatchEditorSections: View {

    @Binding var config: RuleConfig
    var baseline: PersonalBaseline?
    var anchors: CalibrationAnchors

    var body: some View {
        descriptionSection
        watchesSection
        combineSection
        budgetSection
        consequenceSection
    }

    // MARK: Sections

    private var descriptionSection: some View {
        Section {
            Text(config.describedAs).italic()
        } header: {
            Text("In your words")
        } footer: {
            Text("Aura says this back to you when it speaks up.")
        }
    }

    private var watchesSection: some View {
        Section {
            ForEach($config.watches) { $watch in
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(InterviewView.label(for: watch.signal), isOn: $watch.isEnabled)
                    if watch.isEnabled {
                        Text(watch.explanation(baseline: baseline))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if watch.signal != .hourOfDay && watch.signal != .dayOfWeek {
                            Slider(value: $watch.threshold,
                                   in: watch.range.lower...watch.range.upper,
                                   step: watch.range.step)
                            .accessibilityLabel(InterviewView.label(for: watch.signal))
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("What it notices")
        } footer: {
            Text("Turn one off and Aura stops measuring it entirely.")
        }
    }

    private var combineSection: some View {
        Section {
            Picker("Speak up when", selection: $config.combine) {
                Text("All of these are true").tag(Interview.Combine.all)
                Text("Any of these happens").tag(Interview.Combine.any)
            }
            .pickerStyle(.inline)
        } footer: {
            Text(config.combine == .all
                 ? "Much rarer, and much less likely to interrupt an ordinary message."
                 : "Broader. Each of these can speak up on its own.")
        }
    }

    private var budgetSection: some View {
        Section {
            Picker("At most", selection: $config.budget) {
                ForEach(Interview.Budget.allCases, id: \.self) { budget in
                    Text(InterviewView.budgetLabel(budget)).tag(budget)
                }
            }
        } header: {
            Text("How often")
        }
    }

    /// The line that makes a slider safe to move.
    @ViewBuilder
    private var consequenceSection: some View {
        if !anchors.isEmpty {
            let caught = anchors.catches(config.compile())
            Section {
                Label(consequenceText(caught: caught, of: anchors.count),
                      systemImage: caught == anchors.count ? "checkmark.circle" : "exclamationmark.triangle")
                    .foregroundStyle(caught == anchors.count ? Color.secondary : Color.orange)
                    .font(.footnote)
            } header: {
                Text("Against the messages you showed Aura")
            }
        }
    }

    private func consequenceText(caught: Int, of total: Int) -> String {
        if caught == total {
            return "These settings still catch all \(total)."
        }
        if caught == 0 {
            return "These settings catch none of the \(total) you gave. Aura would almost certainly stay silent."
        }
        return "These settings catch \(caught) of \(total). The other \(total - caught) would go through."
    }
}
