//
//  AppModel.swift
//  AuraHost — Support
//
//  The one observable object the UI reads. It owns the document, drives the coordinator,
//  and holds nothing the UI could not derive — everything here is either persisted state
//  or a cheap projection of it.
//
//  `ObservableObject` rather than the `@Observable` macro: deliberate. This code cannot
//  be compiled on the machine it was written on, so it uses the API with the fewest
//  ways to be subtly wrong.
//
//  Note the `var working = document; await …(&working); document = working` shape in
//  every async mutation. Passing a `@MainActor`-isolated stored property `inout` to an
//  `async` function is rejected by the compiler (exclusivity across a suspension point);
//  the local copy is the standard way through it, not an accident.
//

import Foundation
import SwiftUI
import OSLog
import AuraSignalKit

@MainActor
final class AppModel: ObservableObject {

    // MARK: Published state

    @Published private(set) var document: AuraDocument = .empty
    @Published private(set) var loadOutcome: DocumentLoadOutcome = .freshInstall
    @Published private(set) var activeLockouts: [ActiveLockout] = []
    @Published private(set) var shieldAvailability: ShieldAvailability = .unavailable(.authorizationNotDetermined)
    @Published private(set) var keyboardStatus: KeyboardStatus = .unknown
    @Published private(set) var insights: Insights = .empty
    @Published private(set) var isProcessing = false
    /// Set when a pass produced something the user should see.
    @Published var latestEntryID: UUID?
    /// Non-nil when a user-visible error needs surfacing.
    @Published var banner: Banner?

    struct Banner: Identifiable, Equatable {
        enum Kind { case info, warning }
        let id = UUID()
        let kind: Kind
        let title: String
        let message: String
    }

    // MARK: Dependencies

    let dependencies: AppDependencies
    private var deps: AppDependencies { dependencies }
    private let log = Logger(subsystem: AppGroup.hostBundleID, category: "app")

    /// `nonisolated` on purpose: `@StateObject private var model = AppModel(...)` is a
    /// property initializer on an `App` struct, which is not a main-actor context. A
    /// main-actor-isolated `init` there is a compile error under strict concurrency.
    /// Nothing here touches isolated state — every `@Published` property has a default.
    nonisolated init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    // MARK: Lifecycle

    func start() async {
        let result = deps.documentStore.load()
        document = result.document
        loadOutcome = result.outcome

        switch result.outcome {
        case .recoveredFromCorruption:
            banner = Banner(
                kind: .warning,
                title: "Aura couldn't read its saved data",
                message: "Your rules and reflections have been set aside rather than deleted. "
                       + "You can start fresh, or discard the unreadable copy in Settings."
            )
        case .refusedFutureVersion(let found, let supported):
            banner = Banner(
                kind: .warning,
                title: "This data came from a newer version of Aura",
                message: "Aura won't touch it (v\(found) vs v\(supported)). Update the app to open it."
            )
        default:
            break
        }

        // BEFORE refresh(), because refresh() pushes the keyboard config and a
        // config derived from an empty rule list switches flagging off.
        seedStarterRuleIfNeeded()

        await refresh()
    }

    /// Give a new install one working rule, exactly once.
    ///
    /// 2026-08-15. Without this the product shipped with its headline feature
    /// inert: `KeyboardConfig.derive(from:)` reads the ENABLED rule list, and an
    /// empty one deliberately returns `isContentAnalysisEnabled: false`,
    /// `minimumMessageLength: Int.max / 2` and `lowestThreshold: 1.0` — three
    /// independent kill switches. A fresh document has no rules, nothing seeded
    /// one, and onboarding's create-a-rule step has a Skip button, so the
    /// default state of the app was "flagging never fires" with nothing saying
    /// so. Measured end-to-end in FlaggingPipelineTests.
    ///
    /// `Rule.starter` already existed for this and its own doc comment says so
    /// ("so a new user leaves onboarding with something real rather than an
    /// empty list") — it was only ever offered as an editable draft, and lost
    /// on Skip.
    ///
    /// EXACTLY ONCE, keyed on `starterRuleSeededAt` rather than on the rule
    /// list being empty. Those are different questions: a fresh install and a
    /// list the user deliberately emptied look identical, and silently
    /// recreating a rule somebody deleted would be worse than shipping none.
    ///
    /// Nudge-only by construction: `Rule.starter` carries no apps, so
    /// `ShieldConfig.isActionable` is false and nothing here can lock an app.
    /// It sets the keyboard's operating point to `.balanced` = 0.78, which is
    /// the model's own calibrated threshold, not a number picked here.
    private func seedStarterRuleIfNeeded() {
        guard document.onboarding.starterRuleSeededAt == nil else { return }
        guard document.rules.isEmpty else {
            // Rules already exist — an upgrade, not a fresh install. Record the
            // marker anyway so this never runs against their list later.
            document.onboarding.starterRuleSeededAt = deps.clock.now
            save()
            return
        }
        let now = deps.clock.now
        // `Rule.seeded`, not `Rule.starter`: a seeded rule may not use nudge copy
        // that claims the user wrote it. See `Rule.seededBotMessage`.
        document.upsert(Rule.seeded(now: now))
        document.onboarding.starterRuleSeededAt = now
        save()
    }

    /// Everything that has to happen when the app comes to the foreground.
    func refresh() async {
        shieldAvailability = await deps.shield.refreshAvailability()
        keyboardStatus = deps.keyboard.status(now: deps.clock.now)

        var working = document
        activeLockouts = await deps.coordinator.reconcile(document: &working)
        document = working

        await processSignals()
        pushKeyboardConfig()
        recomputeInsights()
    }

    /// Ingest, evaluate, act. Safe to call repeatedly — ingestion is idempotent.
    func processSignals() async {
        guard !isProcessing else { return }
        isProcessing = true
        defer { isProcessing = false }

        var working = document
        let report = await deps.coordinator.processPendingSignals(document: &working)
        document = working
        activeLockouts = report.activeLockouts
        save()
        recomputeInsights()

        if let newest = report.createdEntries.last { latestEntryID = newest.id }

        if report.rejections.contains(where: { $0.reason == .unexpectedField }) {
            // The privacy tripwire. Loud on purpose.
            banner = Banner(
                kind: .warning,
                title: "Aura rejected data from the keyboard",
                message: "The keyboard sent a field Aura doesn't recognise, so Aura threw it "
                       + "away instead of storing it. Details are in Settings → Diagnostics."
            )
        }
    }

    // MARK: Persistence

    func save() {
        do { try deps.documentStore.save(document) }
        catch { log.error("save failed: \(String(describing: error), privacy: .public)") }
    }

    private func recomputeInsights() {
        insights = InsightsCalculator.compute(
            reflections: document.reflections,
            rules: document.rules,
            now: deps.clock.now,
            calendar: deps.clock.calendar
        )
    }

    private func pushKeyboardConfig() {
        let prompt = document.rules.first(where: \.isEnabled)?.botMessage ?? KeyboardConfig.defaultPrompt
        let config = KeyboardConfig.derive(from: document.rules, prompt: prompt)
        do { try deps.keyboard.writeConfig(config) }
        catch { log.error("keyboard config write failed") }
    }

    // MARK: Rules

    func upsert(_ rule: Rule) {
        var rule = rule
        rule.updatedAt = deps.clock.now
        document.upsert(rule)
        if document.onboarding.firstRuleCreatedAt == nil {
            document.onboarding.firstRuleCreatedAt = deps.clock.now
        }
        save()
        pushKeyboardConfig()
    }

    func deleteRule(id: RuleID) {
        document.removeRule(id: id)
        save()
        pushKeyboardConfig()
    }

    func setRuleEnabled(id: RuleID, enabled: Bool) {
        guard var rule = document.rule(id: id) else { return }
        rule.isEnabled = enabled
        upsert(rule)
    }

    func newRuleDraft() -> Rule { Rule.starter(now: deps.clock.now) }

    // MARK: Lockouts

    func endLockout(id: UUID) async {
        var working = document
        await deps.coordinator.endLockout(id: id, document: &working)
        document = working
        activeLockouts = deps.shield.activeLockouts
        save()
        recomputeInsights()
    }

    /// The escape hatch. Reachable from Home, Settings, and any reflection.
    func endAllLockouts() async {
        var working = document
        await deps.coordinator.endAllLockouts(document: &working)
        document = working
        activeLockouts = []
        save()
        recomputeInsights()
    }

    func snooze(ruleID: RuleID, for interval: TimeInterval) {
        document.snooze(ruleID: ruleID, until: deps.clock.now.addingTimeInterval(interval))
        save()
    }

    func pauseAura(for interval: TimeInterval) {
        document.globalPauseUntil = deps.clock.now.addingTimeInterval(interval)
        save()
    }

    func resumeAura() {
        document.globalPauseUntil = nil
        save()
    }

    var isPaused: Bool {
        guard let until = document.globalPauseUntil else { return false }
        return deps.clock.now < until
    }

    // MARK: Reflection

    func entry(id: UUID) -> ReflectionEntry? { document.reflections.first { $0.id == id } }

    /// Returns the crisis card to show, transiently, if `message` matched the
    /// crisis interlock. `nil` means the turn was appended normally — nothing
    /// about a refusal is ever written into `document` (CrisisInterlock.swift).
    @discardableResult
    func send(message: UserAuthoredText, in entryID: UUID) async -> CrisisCard? {
        var working = document
        let outcome = await deps.coordinator.continueConversation(
            entryID: entryID,
            userMessage: message,
            document: &working
        )
        document = working
        save()

        if case .crisisRefusal(let card) = outcome {
            return card
        }
        return nil
    }

    func setNote(_ note: UserAuthoredText?, on entryID: UUID) {
        document.updateReflection(id: entryID) { $0.userNote = note }
        save()
    }

    func markMisfire(_ isMisfire: Bool, on entryID: UUID) {
        document.updateReflection(id: entryID) { $0.markedAsMisfire = isMisfire }
        save()
        recomputeInsights()
    }

    func suggestedReplies(for entry: ReflectionEntry) -> [UserAuthoredText] {
        guard let rule = document.rule(id: entry.ruleID) else { return [] }
        let context = ReflectionContext(
            rule: rule,
            digest: entry.digest,
            outcome: entry.outcome,
            history: InsightsCalculator.historySummary(
                reflections: document.reflections,
                ruleID: entry.ruleID,
                now: deps.clock.now,
                calendar: deps.clock.calendar
            ),
            now: deps.clock.now
        )
        return deps.reflection.suggestedReplies(for: context, transcript: entry.transcript)
    }

    // MARK: Permissions

    func requestScreenTimeAuthorization() async -> ShieldAuthorizationOutcome {
        document.onboarding.screenTimeRequestedAt = deps.clock.now
        let outcome = await deps.shield.requestAuthorization()
        shieldAvailability = await deps.shield.refreshAvailability()
        save()
        return outcome
    }

    func requestNotificationAuthorization() async {
        let granted = await deps.notifications.requestAuthorization()
        document.preferences.notificationsEnabled = granted
        save()
    }

    // MARK: Onboarding

    /// Records only that the user is an adult, and when — never the date of birth they
    /// entered. See `OnboardingState.adultConfirmedAt`.
    func confirmAdult() {
        document.onboarding.adultConfirmedAt = deps.clock.now
        save()
    }

    func markOnboardingStep(_ step: OnboardingStep) {
        let now = deps.clock.now
        switch step {
        case .privacy:         document.onboarding.privacyExplainerSeenAt = now
        case .installKeyboard: document.onboarding.keyboardWalkthroughSeenAt = now
        case .fullAccess:      document.onboarding.fullAccessExplainedAt = now
        case .done:            document.onboarding.completedAt = now
        default:               break
        }
        reachStep(step)
    }

    /// Record that onboarding is *displaying* this step, so a cold relaunch —
    /// e.g. after the user leaves for Settings to install the keyboard or grant
    /// Full Access, and iOS reclaims the app — resumes exactly here instead of
    /// at the welcome screen. Forward-only (never rewinds) and persisted
    /// immediately, so the resume point survives a process death. This is the
    /// fix for the "returning from Settings sends me back to the start" bug: the
    /// old code only recorded a step when the user *left* it, and only restored
    /// once in `.onAppear`, which loses to the async document load on a cold
    /// launch.
    func reachStep(_ step: OnboardingStep) {
        guard step.order > document.onboarding.furthestStep.order else { return }
        document.onboarding.furthestStep = step
        save()
    }

    func completeOnboarding() {
        document.onboarding.completedAt = deps.clock.now
        document.onboarding.furthestStep = .done
        save()
        pushKeyboardConfig()
    }

    var needsOnboarding: Bool { !document.onboarding.isComplete }

    // MARK: Preferences

    func updatePreferences(_ mutate: (inout Preferences) -> Void) {
        mutate(&document.preferences)
        save()
        pushKeyboardConfig()
    }

    // MARK: Data control

    func exportData() -> Data? {
        try? deps.documentStore.exportJSON(document)
    }

    /// Everything. Rules, reflections, preferences, onboarding, the signal buffer, the
    /// shared state, and any running lockout.
    func deleteAllData() async {
        await endAllLockouts()
        deps.signals.clear()
        try? deps.documentStore.erase()
        deps.crisisCounter.resetCrisisEncounterCount()
        document = .empty
        activeLockouts = []
        insights = .empty
        latestEntryID = nil
        banner = Banner(
            kind: .info,
            title: "Deleted",
            message: "Everything Aura had about you is gone from this device."
        )
    }
}
