//
//  RuleEditorView.swift
//  AuraHost — Rules
//
//  The core differentiator, as one form: trigger → apps → duration → what Aura says.
//  Section order matches the sentence in `planning/00-v1-scope.md` §D, because the form
//  is the mental model.
//

import SwiftUI
import AuraSignalKit

struct RuleEditorView: View {

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var draft: Rule
    @State private var nameText: String
    @State private var triggerText: String
    @State private var botMessageText: String
    @State private var shieldMessageText: String
    @State private var cueText: String = ""
    @State private var showAdvanced = false
    @State private var validationWarnings: [CriticalAppPolicy.Warning] = []

    private let onSave: (Rule) -> Void

    init(rule: Rule, onSave: @escaping (Rule) -> Void) {
        _draft = State(initialValue: rule)
        _nameText = State(initialValue: rule.name.value)
        _triggerText = State(initialValue: rule.trigger.userDescription.value)
        _botMessageText = State(initialValue: rule.botMessage.value)
        _shieldMessageText = State(initialValue: rule.shield.shieldMessage.value)
        self.onSave = onSave
    }

    var body: some View {
        Form {
            nameSection
            watchSection
            triggerSection
            appsSection
            durationSection
            messageSection
            if !validationWarnings.isEmpty { warningsSection }
            advancedSection
        }
        .navigationTitle(draft.name.value.isEmpty ? "New rule" : "Edit rule")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.disabled(!isValid)
            }
        }
        .onChange(of: draft.shield.apps) { _, _ in revalidate() }
        .onAppear { revalidate() }
    }

    // MARK: Sections

    /// What Aura watches for, from the interview.
    ///
    /// This lived in Settings, which split one idea across two screens: a rule
    /// has always claimed to be "when this happens, do this", and the interview
    /// defines the WHEN. Editing it two taps from the rule it belongs to, in a
    /// different tab, is the kind of split that makes people believe there are
    /// two features when there is one.
    @ViewBuilder
    private var watchSection: some View {
        Section {
            if draft.watchConfig != nil {
                NavigationLink {
                    WatchListView(
                        config: Binding(
                            get: { draft.watchConfig ?? RuleConfig() },
                            set: { draft.watchConfig = $0 }),
                        baseline: nil,
                        anchors: CalibrationAnchors())
                } label: {
                    Label("What Aura watches for", systemImage: "eye")
                }
            } else {
                Label("Set up in Settings", systemImage: "eye.slash")
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text(draft.watchConfig != nil
                 ? "The answers you gave, as toggles and sliders."
                 : "This rule came from the editor rather than the setup questions, so there is nothing here to tune.")
        }
    }

    private var nameSection: some View {
        Section("Name") {
            TextField("Late-night replies", text: $nameText)
                .textInputAutocapitalization(.sentences)
            Toggle("Rule is on", isOn: $draft.isEnabled)
        }
    }

    private var triggerSection: some View {
        Section {
            TextField(
                "When I'm writing a long, angry message I'll regret",
                text: $triggerText,
                axis: .vertical
            )
            .lineLimit(2...4)

            Picker("How eager", selection: $draft.trigger.sensitivity) {
                ForEach(Sensitivity.allCases) { level in
                    Text(level.title).tag(level)
                }
            }
            .pickerStyle(.segmented)

            Text(draft.trigger.sensitivity.subtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("When should Aura step in?")
        } footer: {
            Text("Your description is a label for you and for what Aura says — Aura doesn't match it against what you type.")
        }
    }

    private var appsSection: some View {
        Section {
            AppSelectionField(selection: $draft.shield.apps)
        } header: {
            Text("Which apps")
        } footer: {
            Text(appsFooter)
        }
    }

    private var appsFooter: String {
        if draft.shield.apps.isEmpty {
            return "Leave this empty and Aura will only nudge and notify — nothing gets locked."
        }
        return "Phone, Messages, Maps and the other essentials in Settings are never locked. "
             + "You can end any lockout from Aura instantly."
    }

    private var durationSection: some View {
        Section {
            Picker("Hold for", selection: $draft.shield.duration) {
                ForEach(LockoutDuration.presets(policy: model.document.preferences.lockoutPolicy), id: \.self) { duration in
                    Text(duration.description).tag(duration)
                }
            }
            Picker("If locking isn't available", selection: $draft.shield.whenUnavailable) {
                ForEach(DegradedBehavior.allCases, id: \.self) { behavior in
                    Text(behavior.title).tag(behavior)
                }
            }
        } header: {
            Text("How long")
        } footer: {
            Text("Aura caps lockouts at \(LockoutDuration(clamping: model.document.preferences.lockoutPolicy.effectiveMaximum, policy: model.document.preferences.lockoutPolicy).description). "
                 + "Lockouts under 15 minutes rely on a timer iOS doesn't guarantee — Aura also clears them whenever you open the app.")
        }
    }

    private var messageSection: some View {
        Section {
            TextField("What Aura says", text: $botMessageText, axis: .vertical)
                .lineLimit(2...5)
            TextField("What the lock screen says", text: $shieldMessageText, axis: .vertical)
                .lineLimit(2...4)
        } header: {
            Text("What Aura says")
        } footer: {
            Text("Aura says this back to you word for word. Write it as if to yourself in a calmer hour.")
        }
    }

    private var warningsSection: some View {
        Section("Worth knowing") {
            ForEach(Array(validationWarnings.enumerated()), id: \.offset) { _, warning in
                Label {
                    Text(warning.userFacingText)
                        .font(.footnote)
                } icon: {
                    Image(systemName: warning.isBlocking ? "exclamationmark.triangle.fill" : "info.circle")
                        .foregroundStyle(warning.isBlocking ? Color.orange : Color.secondary)
                }
            }
        }
    }

    private var advancedSection: some View {
        Section(isExpanded: $showAdvanced) {
            Stepper(
                "Minimum length: \(draft.trigger.minimumMessageLength) characters",
                value: $draft.trigger.minimumMessageLength,
                in: 0...1000,
                step: 20
            )
            Stepper(
                "Needs \(draft.trigger.sustain.requiredSamples) elevated check\(draft.trigger.sustain.requiredSamples == 1 ? "" : "s")",
                value: Binding(
                    get: { draft.trigger.sustain.requiredSamples },
                    set: { draft.trigger.sustain = SustainCondition(requiredSamples: $0, window: draft.trigger.sustain.window) }
                ),
                in: 1...10
            )
            Picker("Cool down for", selection: $draft.trigger.cooldown) {
                Text("5 min").tag(TimeInterval(300))
                Text("15 min").tag(TimeInterval(900))
                Text("1 hour").tag(TimeInterval(3600))
                Text("4 hours").tag(TimeInterval(14400))
            }

            // Kept visible, and labelled honestly, rather than hidden: the field is real
            // and persisted, but the keyboard build in `app-host/keyboards/ios/` does not
            // read it yet.
            LabeledContent("Words that signal trouble") {
                Text("Not active yet")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack {
                TextField("e.g. \"whatever\"", text: $cueText)
                Button("Add") {
                    if let cue = UserAuthoredText(truncating: cueText, limit: UserAuthoredText.shortLimit) {
                        draft.trigger.keywordCues.append(cue)
                        cueText = ""
                    }
                }
                .disabled(cueText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(Array(draft.trigger.keywordCues.enumerated()), id: \.offset) { index, cue in
                Text(cue.value)
                    .swipeActions {
                        Button(role: .destructive) {
                            draft.trigger.keywordCues.remove(at: index)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
            }
        } header: {
            Text("Advanced")
        }
    }

    // MARK: Validation and save

    private var isValid: Bool {
        UserAuthoredText(truncating: nameText, limit: UserAuthoredText.shortLimit) != nil
            && UserAuthoredText(truncating: triggerText, limit: UserAuthoredText.shortLimit) != nil
            && UserAuthoredText(truncating: botMessageText) != nil
            && !validationWarnings.contains(where: \.isBlocking)
    }

    private func revalidate() {
        let result = model.document.preferences.criticalApps.filter(draft.shield.apps)
        validationWarnings = result.warnings
        // Apply the sanitised selection immediately, so what is shown is what is saved.
        if result.selection != draft.shield.apps {
            draft.shield.apps = result.selection
        }
    }

    private func save() {
        guard let name = UserAuthoredText(truncating: nameText, limit: UserAuthoredText.shortLimit),
              let trigger = UserAuthoredText(truncating: triggerText, limit: UserAuthoredText.shortLimit),
              let botMessage = UserAuthoredText(truncating: botMessageText) else { return }

        draft.name = name
        draft.trigger.userDescription = trigger
        draft.botMessage = botMessage
        if let shieldMessage = UserAuthoredText(truncating: shieldMessageText) {
            draft.shield.shieldMessage = shieldMessage
        }
        onSave(draft)
        dismiss()
    }
}
