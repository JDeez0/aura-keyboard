//
//  SettingsView.swift
//  AuraHost — Settings
//

import SwiftUI
import UIKit
import AuraSignalKit

struct SettingsView: View {

    @EnvironmentObject private var model: AppModel
    @State private var showingDeleteConfirmation = false
    @State private var showingRestartConfirmation = false
    @State private var showingInterview = false
    @State private var exportURL: ExportPayload?

    struct ExportPayload: Identifiable {
        let id = UUID()
        let data: Data
    }

    var body: some View {
        NavigationStack {
            Form {
                safetySection
                permissionsSection
                nudgeSpeedSection
                behaviourSection
                exemptionsSection
                privacySection
                aboutSection
                restartSection
            }
            .navigationTitle("Settings")
            .confirmationDialog(
                "Delete everything Aura has about you?",
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete everything", role: .destructive) {
                    Task { await model.deleteAllData() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your rules, reflections and settings are removed from this device. There is no copy anywhere else.")
            }
            .confirmationDialog(
                "Start the conversation over?",
                isPresented: $showingRestartConfirmation,
                titleVisibility: .visible
            ) {
                Button("Start over", role: .destructive) {
                    model.clearWatchRules()
                    showingInterview = true
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Aura forgets what it currently watches for and asks you again from the beginning. Your notes, and everything else in here, stay exactly as they are.")
            }
            .sheet(isPresented: $showingInterview) {
                NavigationStack {
                    InterviewView { model.saveInterviewResult($0) }
                }
            }
            .sheet(item: $exportURL) { payload in
                ShareSheet(data: payload.data, filename: "aura-export.json")
            }
        }
    }

    // MARK: Sections

    /// How sure Aura should be before it speaks up.
    ///
    /// Founder, 2026-08-16: make this a setting rather than a constant. It was
    /// `sustainedSamplesRequired = 2` inside the keyboard — a threshold that
    /// decided whether anyone was ever interrupted, chosen by nobody and shown
    /// nowhere. The same class of thing as the 60-character minimum that stopped
    /// "kill yourself" from flagging, and it belongs to the person, not the code.
    ///
    /// Worded for what it does rather than how. Nobody has an opinion about how
    /// many consecutive elevated samples they want; everybody has one about
    /// whether an app should wait a beat before interrupting them.
    private var nudgeSpeedSection: some View {
        Section {
            Picker("Speak up", selection: Binding(
                get: { model.document.preferences.nudgeSpeed },
                set: { speed in model.updatePreferences { $0.nudgeSpeed = speed } }
            )) {
                ForEach(NudgeSpeed.allCases) { speed in
                    Text(speed.title).tag(speed)
                }
            }
            .pickerStyle(.inline)
        } header: {
            Text("How quickly")
        } footer: {
            Text(model.document.preferences.nudgeSpeed.detail)
        }
    }


    /// Bottom of the page, quiet on purpose.
    ///
    /// The row near the top edits what Aura watches for; this starts the whole
    /// conversation again from the first question. They are genuinely different
    /// things — one is changing a setting, the other is telling Aura you were
    /// wrong about yourself, which people do, and which a toggle cannot express.
    ///
    /// Placed last and styled plainly because it should be findable and never
    /// tempting: it discards work, so it asks first.
    private var restartSection: some View {
        Section {
            Button("Start the conversation over") { showingRestartConfirmation = true }
                .font(.footnote)
                .foregroundStyle(.secondary)
        } footer: {
            Text("Answer the setup questions again from scratch.")
        }
    }

    /// AB-8 permanent entry point (issue #179): reachable from the first row of the
    /// first screen someone lands on after onboarding, with no search required. See
    /// `SafetyCheckView.swift` for why this exists and what it does.
    private var safetySection: some View {
        Section {
            NavigationLink {
                SafetyCheckView()
            } label: {
                Label("Is this your Aura?", systemImage: "questionmark.circle")
            }
        } footer: {
            Text("If someone else set this up on your phone, this shows what's configured and how to remove it completely.")
        }
    }

    private var permissionsSection: some View {
        Section {
            LabeledContent("Keyboard") { Text(keyboardStatusText).foregroundStyle(.secondary) }
            LabeledContent("App locking") { Text(shieldStatusText).foregroundStyle(.secondary) }

            if case .unavailable(let reason) = model.shieldAvailability {
                Text(reason.userFacingText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if reason.isRecoverableByUser {
                    Button("Ask for Screen Time access") {
                        Task { _ = await model.requestScreenTimeAuthorization() }
                    }
                }
            }

            Button("Open iOS Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
        } header: {
            Text("Permissions")
        } footer: {
            Text("Aura re-checks these every time you open it — you can revoke either one in iOS Settings at any moment and Aura will notice.")
        }
    }

    private var behaviourSection: some View {
        Section("Behaviour") {
            Toggle("Notifications", isOn: Binding(
                get: { model.document.preferences.notificationsEnabled },
                set: { enabled in
                    model.updatePreferences { $0.notificationsEnabled = enabled }
                    if enabled { Task { await model.requestNotificationAuthorization() } }
                }
            ))

            if !model.activeLockouts.isEmpty {
                Button("End all lockouts now", role: .destructive) {
                    Task { await model.endAllLockouts() }
                }
            }

            if model.isPaused {
                Button("Resume Aura") { model.resumeAura() }
            } else {
                Menu("Pause Aura") {
                    Button("For 1 hour") { model.pauseAura(for: 3600) }
                    Button("For 4 hours") { model.pauseAura(for: 4 * 3600) }
                    Button("Until tomorrow") { model.pauseAura(for: 12 * 3600) }
                }
            }
        }
    }

    private var exemptionsSection: some View {
        Section {
            NavigationLink("Always-available apps") {
                CriticalAppsView()
            }
        } header: {
            Text("Safety")
        } footer: {
            Text("Aura will never knowingly lock these. Because iOS hides which apps you picked, this is a best effort — the reliable guarantee is that ending a lockout from Aura always works, immediately.")
        }
    }

    private var privacySection: some View {
        Section {
            NavigationLink("What Aura keeps") { PrivacyInventoryView() }
            NavigationLink("Diagnostics") { DiagnosticsView() }
            Button("Clear learned words") {
                model.requestLearnedWordsWipe()
            }
            Button("Export my data") {
                if let data = model.exportData() { exportURL = ExportPayload(data: data) }
            }
            Button("Delete everything", role: .destructive) {
                showingDeleteConfirmation = true
            }
        } header: {
            Text("Your data")
        } footer: {
            Text("The export is the actual file Aura stores, byte for byte — not a summary of it. Learned words are the keyboard's autocorrect vocabulary; clearing takes effect the next time the keyboard opens.")
        }
    }

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("Reflection", value: model.dependencies.reflection.displayName)
            LabeledContent("Rules", value: "\(model.document.rules.count)")
            LabeledContent("Reflections kept", value: "\(model.document.reflections.count)")
            Text("Aura is a wellness tool. It doesn't diagnose anything, and it isn't a substitute for talking to someone.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            // Subtle on purpose. The obligation is that the notices are
            // reachable and legible, not that they are advertised — so this is
            // the last row of the last section, in the same quiet type as the
            // disclaimer above it. Nobody needs to find this; the people who
            // come looking will look exactly here.
            NavigationLink("Acknowledgements") { AcknowledgementsView() }
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var keyboardStatusText: String {
        switch model.keyboardStatus {
        case .activeWithFullAccess:    return "On, Full Access"
        case .activeWithoutFullAccess: return "On, no Full Access"
        case .installedNotYetUsed:     return "Added, unused"
        case .unknown:                 return "Unknown"
        }
    }

    private var shieldStatusText: String {
        model.shieldAvailability.isAvailable ? "Available" : "Unavailable"
    }
}

// MARK: - Critical apps

struct CriticalAppsView: View {

    @EnvironmentObject private var model: AppModel
    @State private var newIdentifier = ""
    @State private var error: String?

    var body: some View {
        Form {
            Section("Always available") {
                ForEach(CriticalAppPolicy.builtInExemptions, id: \.self) { id in
                    LabeledContent(
                        CriticalAppPolicy.builtInExemptionNames[id] ?? id.rawValue,
                        value: id.rawValue
                    )
                    .font(.footnote)
                }
            }

            Section {
                ForEach(Array(model.document.preferences.criticalApps.userExemptions).sorted { $0.rawValue < $1.rawValue }, id: \.self) { id in
                    Text(id.rawValue)
                        .swipeActions {
                            Button(role: .destructive) {
                                model.updatePreferences { $0.criticalApps.userExemptions.remove(id) }
                            } label: {
                                Label("Remove", systemImage: "trash")
                            }
                        }
                }
                HStack {
                    TextField("com.example.app", text: $newIdentifier)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Add") { addIdentifier() }
                        .disabled(newIdentifier.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.orange)
                }
            } header: {
                Text("Your additions")
            } footer: {
                Text("Bundle identifiers, e.g. com.apple.mobilephone. iOS doesn't let Aura read the identifiers of apps you pick in the app picker, so this list only catches the ones Aura can see.")
            }
        }
        .navigationTitle("Always available")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func addIdentifier() {
        do {
            let id = try BundleIdentifier(validating: newIdentifier.trimmingCharacters(in: .whitespaces))
            model.updatePreferences { $0.criticalApps.userExemptions.insert(id) }
            newIdentifier = ""
            error = nil
        } catch let validation as ValidationError {
            error = validation.description
        } catch {
            self.error = "That isn't a bundle identifier."
        }
    }
}

// MARK: - Share sheet

struct ShareSheet: UIViewControllerRepresentable {

    let data: Data
    let filename: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        return UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
