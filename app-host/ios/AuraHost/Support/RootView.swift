//
//  RootView.swift
//  AuraHost — Support
//

import SwiftUI

struct RootView: View {

    @EnvironmentObject private var model: AppModel

    /// AB-8 automatic entry point (issue #179, `docs/audits/threat-model.md` §4.4):
    /// shown once, the very first time the app opens after install, regardless of who
    /// is doing the onboarding and regardless of onboarding progress. Deliberately a
    /// standalone flag rather than a step inside `OnboardingState` (`AppModel.swift`) —
    /// this must appear even if someone skips or never finishes onboarding, and it must
    /// keep working after "delete everything" resets the document back to a fresh
    /// install (`AppModel.deleteAllData()`), which is exactly the moment this screen's
    /// own promise ("Aura will ask you to set up fresh afterward") needs to hold.
    @AppStorage("aura.safetyCheck.shownAutomatically") private var hasShownSafetyCheckAutomatically = false

    var body: some View {
        Group {
            if model.needsOnboarding {
                OnboardingView()
            } else {
                MainTabView()
            }
        }
        .animation(.default, value: model.needsOnboarding)
        .fullScreenCover(isPresented: Binding(
            get: { !hasShownSafetyCheckAutomatically },
            set: { isPresented in
                if !isPresented { hasShownSafetyCheckAutomatically = true }
            }
        )) {
            SafetyCheckView(isAutomaticPresentation: true)
        }
    }
}

struct MainTabView: View {

    @EnvironmentObject private var model: AppModel
    @State private var selection: Tab = .home

    enum Tab: Hashable { case home, rules, reflections, insights, settings }

    var body: some View {
        TabView(selection: $selection) {
            HomeView()
                .tabItem { Label("Home", systemImage: "circle.hexagongrid") }
                .tag(Tab.home)

            RuleListView()
                .tabItem { Label("Rules", systemImage: "slider.horizontal.3") }
                .tag(Tab.rules)

            ReflectionListView()
                .tabItem { Label("Reflections", systemImage: "text.bubble") }
                .tag(Tab.reflections)

            InsightsView()
                .tabItem { Label("Counts", systemImage: "chart.bar") }
                .tag(Tab.insights)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .alert(
            model.banner?.title ?? "",
            isPresented: Binding(
                get: { model.banner != nil },
                set: { if !$0 { model.banner = nil } }
            ),
            presenting: model.banner
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { banner in
            Text(banner.message)
        }
    }
}

// MARK: - Home

struct HomeView: View {

    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                if !model.activeLockouts.isEmpty {
                    Section {
                        ForEach(model.activeLockouts) { lockout in
                            ActiveLockoutRow(lockout: lockout)
                        }
                        // The escape hatch. No confirmation dialog by design — a person
                        // who needs their apps back should not have to argue with a
                        // modal. See CriticalAppPolicy, mechanism 4.
                        Button(role: .destructive) {
                            Task { await model.endAllLockouts() }
                        } label: {
                            Label("End all lockouts now", systemImage: "lock.open")
                        }
                    } header: {
                        Text("Right now")
                    }
                }

                Section("Status") {
                    StatusRow(
                        title: "Keyboard",
                        value: keyboardStatusText,
                        isGood: model.keyboardStatus.isConfirmedActive
                    )
                    StatusRow(
                        title: "App locking",
                        value: shieldStatusText,
                        isGood: model.shieldAvailability.isAvailable
                    )
                    StatusRow(
                        title: "Rules",
                        value: "\(model.document.enabledRules.count) on, \(model.document.rules.count) total",
                        isGood: !model.document.enabledRules.isEmpty
                    )
                    if model.isPaused {
                        Button("Resume Aura") { model.resumeAura() }
                    }
                }

                if let latest = model.document.reflections.last {
                    Section("Latest") {
                        NavigationLink {
                            ReflectionDetailView(entryID: latest.id)
                        } label: {
                            ReflectionRow(entry: latest)
                        }
                    }
                }

                Section {
                    Menu("Pause Aura") {
                        Button("For 1 hour") { model.pauseAura(for: 3600) }
                        Button("For 4 hours") { model.pauseAura(for: 4 * 3600) }
                        Button("Until tomorrow") { model.pauseAura(for: 12 * 3600) }
                    }
                } footer: {
                    Text("Pausing stops every rule. Nothing is analysed and nothing is locked.")
                }
            }
            .navigationTitle("Aura")
            .refreshable { await model.refresh() }
        }
    }

    private var keyboardStatusText: String {
        switch model.keyboardStatus {
        case .activeWithFullAccess:    return "On, with Full Access"
        case .activeWithoutFullAccess: return "On, Full Access off"
        case .installedNotYetUsed:     return "Added, not used yet"
        case .unknown:                 return "Can't tell yet"
        }
    }

    private var shieldStatusText: String {
        model.shieldAvailability.isAvailable ? "Ready" : "Off — nudges only"
    }
}

struct StatusRow: View {
    let title: String
    let value: String
    let isGood: Bool

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(isGood ? .secondary : Color.orange)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value)")
    }
}

struct ActiveLockoutRow: View {

    @EnvironmentObject private var model: AppModel
    let lockout: ActiveLockout

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(lockout.ruleNameSnapshot.value)
                .font(.headline)
            Text("\(lockout.itemCount) app\(lockout.itemCount == 1 ? "" : "s") · ends \(lockout.expiresAt.formatted(date: .omitted, time: .shortened))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("End this one") {
                Task { await model.endLockout(id: lockout.id) }
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}
