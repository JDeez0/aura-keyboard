//
//  SafetyCheckView.swift
//  AuraHost — Settings
//
//  AB-8, "the Is Aura yours? safety screen" — `docs/audits/threat-model.md` §4.4,
//  tracking issue #179. A person with the device passcode can install and fully
//  configure Aura against someone else in about four minutes (§4.1: max sensitivity,
//  every messaging app shielded, a lockout duration set to the cap, an iOS Screen Time
//  passcode the victim doesn't know). Nothing else in the app today helps the person
//  it was configured against recognise that, or undo it. This screen is that control.
//
//  Reachable two ways, per the issue's acceptance criteria:
//    1. Automatically, once, on first launch after install — wired as a
//       `.fullScreenCover` in `Support/RootView.swift`, gated on a local "have I shown
//       this" flag that is independent of onboarding state, so it appears regardless of
//       who is doing the onboarding.
//    2. Permanently, from Settings — the app's first screen once onboarding is done —
//       as the very first row, per AB-7: this must never be the thing a search is
//       needed to find.
//
//  Deletion here calls the same `AppModel.deleteAllData()` that backs Settings' own
//  "Delete everything" — see that method's doc comment for exactly what it clears
//  (document store, signal buffer, shared state, any running lockout). One
//  confirmation step, no PIN, no delay: AB-1 forbids gating Aura's own controls behind
//  any secret, including a "friendly" one, and a destructive, irreversible, no-undo
//  action is exactly the case that earns the one confirmation tap it gets (contrast
//  with `endAllLockouts()`, which by design gets none — see `HomeView` in RootView.swift).
//
//  This screen is not a concealment tool and must never become one (AB-7: Aura is
//  conspicuous, never discreet). It does not hide itself, it does not offer to hide
//  Aura, and finding it does not require knowing it exists — it is a first-class,
//  permanently visible row, not a gesture or a hidden menu.
//

import SwiftUI

struct SafetyCheckView: View {

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    /// Set only by the automatic first-launch presentation, so the closing button reads
    /// as "Continue" into the app rather than "Done" out of a settings sub-screen.
    var isAutomaticPresentation = false

    @State private var showingDeleteConfirmation = false
    @State private var justDeleted = false

    var body: some View {
        NavigationStack {
            Form {
                introSection
                statusSection
                if !model.activeLockouts.isEmpty {
                    endLockoutsSection
                }
                deleteSection
                notYoursSection
                helpSection
            }
            .navigationTitle("Is this your Aura?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: isAutomaticPresentation ? .confirmationAction : .cancellationAction) {
                    Button(isAutomaticPresentation ? "Continue" : "Done") { dismiss() }
                }
            }
            .confirmationDialog(
                "Delete everything Aura has recorded on this phone?",
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete everything", role: .destructive) {
                    Task {
                        await model.deleteAllData()
                        justDeleted = true
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Every rule, reflection, and recorded signal is removed from this device right now. There's no copy anywhere else, and no way to undo this.")
            }
        }
    }

    // MARK: Sections

    /// Founder, 2026-08-15: lead with what Aura keeps, and move "if you did not
    /// install this yourself" down the screen.
    ///
    /// The screen opened by telling everybody that somebody might be spying on
    /// them, which is the right thing to say to the person AB-8 is for and the
    /// wrong first sentence for everyone else, who came here to find out what
    /// the app is holding. That question has the same answer either way — the
    /// inventory below is what makes coercion visible in the first place — so
    /// nothing is lost by leading with it.
    ///
    /// NOT a concealment change (AB-7). Every control is still here, in the same
    /// order of destructiveness, on a screen that is still the first row of
    /// Settings and still appears once automatically on first launch. What moved
    /// is emphasis inside the screen, not reachability of it.
    private var introSection: some View {
        Section {
            Text("What Aura keeps on this phone")
                .font(.title3.weight(.semibold))
            Text("All of it stays here. Aura reads what's typed only in apps where its keyboard is on, only while you're typing, and sends nothing anywhere.")
                .foregroundStyle(.secondary)
            NavigationLink("See everything Aura keeps") { PrivacyInventoryView() }
        }
    }

    /// The AB-8 sentence, kept verbatim and moved below the controls it points
    /// at. Someone who needs it is reading the whole screen; someone who does
    /// not should not be met with it in the first line.
    private var notYoursSection: some View {
        Section {
            Text("If you did not install Aura yourself, someone else may have set it up on your phone.")
            Text("Everything above works without anyone's permission and without a passcode — what Aura has recorded, how to stop it, and how to remove it completely.")
                .foregroundStyle(.secondary)
        } header: {
            Text("If this isn't your Aura")
        }
    }

    private var statusSection: some View {
        Section {
            LabeledContent("Keyboard", value: keyboardStatusText)
            LabeledContent("App locking", value: shieldStatusText)
            LabeledContent("Rules turned on", value: "\(model.document.enabledRules.count) of \(model.document.rules.count)")
            if !model.activeLockouts.isEmpty {
                LabeledContent("Apps locked right now", value: "\(model.activeLockouts.count)")
            }
        } header: {
            Text("What's set up on this phone")
        } footer: {
            // The reading/sending half of this moved up into `introSection`.
            // What stays is the part that is specifically about the rules listed
            // directly above it, and it is the one line on this screen that has
            // to keep its edge: it is the whole reason a settings list is a
            // safety control.
            Text("Whoever set the rules above can still see what those rules produced.")
        }
    }

    private var endLockoutsSection: some View {
        Section {
            Button(role: .destructive) {
                Task { await model.endAllLockouts() }
            } label: {
                Label("End all app locks now", systemImage: "lock.open")
            }
        } footer: {
            Text("This works immediately and doesn't need anyone's permission or a passcode.")
        }
    }

    private var deleteSection: some View {
        Section {
            Button(role: .destructive) {
                showingDeleteConfirmation = true
            } label: {
                Label("Delete everything, permanently", systemImage: "trash")
            }
            .disabled(justDeleted)

            if justDeleted {
                Label("Deleted. Aura has nothing left on this phone.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Remove Aura's data")
        } footer: {
            Text("This removes every rule, reflection, and recorded signal — not just what you can see on this screen. It can't be undone, and Aura will ask you to set up fresh afterward.")
        }
    }

    private var helpSection: some View {
        Section {
            if let url = URL(string: Self.stalkerwareCoalitionURL) {
                Link(destination: url) {
                    Label("Coalition Against Stalkerware", systemImage: "safari")
                }
            }
            if let url = URL(string: Self.hotlineTelURL) {
                Link(destination: url) {
                    Label("National Domestic Violence Hotline — call 1-800-799-7233", systemImage: "phone")
                }
            }
            if let url = URL(string: Self.hotlineWebURL) {
                Link(destination: url) {
                    Label("National Domestic Violence Hotline — thehotline.org", systemImage: "safari")
                }
            }
        } header: {
            Text("If you'd like to talk to someone")
        } footer: {
            Text("Both are free, confidential, and separate from Aura. Neither is told that you visited from here.")
        }
    }

    // MARK: Status text

    private var keyboardStatusText: String {
        switch model.keyboardStatus {
        case .activeWithFullAccess:    return "On, with Full Access"
        case .activeWithoutFullAccess: return "On, Full Access off"
        case .installedNotYetUsed:     return "Added, not used yet"
        case .unknown:                 return "Not detected"
        }
    }

    private var shieldStatusText: String {
        model.shieldAvailability.isAvailable ? "Set up" : "Not set up"
    }

    // MARK: External resources
    //
    // Verified live and current 2026-07-26: the Coalition Against Stalkerware
    // (international DV-org/security-researcher coalition, stopstalkerware.org — the
    // resource issue #179 names by example) and the National Domestic Violence Hotline
    // (1-800-799-SAFE / thehotline.org, free, confidential, 24/7). Both fetched and
    // confirmed reachable at the URLs below on the date of this commit.

    private static let stalkerwareCoalitionURL = "https://www.stopstalkerware.org"
    private static let hotlineTelURL = "tel:18007997233"
    private static let hotlineWebURL = "https://www.thehotline.org"
}

#Preview {
    SafetyCheckView()
        .environmentObject(AppModel(dependencies: .inMemory()))
}
