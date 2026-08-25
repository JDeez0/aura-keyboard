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

        await refresh()
    }

    /// Edit one rule's watch configuration from Settings.
    func updateWatchConfig(_ config: RuleConfig, atRuleIndex index: Int) {
        guard document.rules.indices.contains(index) else { return }
        document.rules[index].watchConfig = config
        document.rules[index].updatedAt = deps.clock.now
        save()
        pushKeyboardConfig()
    }

    /// Turn a finished interview into a rule.
    ///
    /// APPENDS. It used to update `rules.first`, which was fine while the
    /// interview produced exactly one rule and became a bug the moment it could
    /// produce two: answering "there's something else" silently overwrote the
    /// answer before it. Someone who told Aura two things would have been left
    /// with one and no indication which.
    func saveInterviewResult(_ config: RuleConfig) {
        let now = deps.clock.now
        var rule = Rule.seeded(now: now)
        // `truncating:` is the validated path for text a person typed into
        // Aura's own UI — it is the initialiser the rule editor uses, and it
        // returns nil rather than storing something malformed.
        if let described = UserAuthoredText(truncating: config.describedAs,
                                            limit: UserAuthoredText.shortLimit) {
            rule.name = described
            rule.trigger.userDescription = described
        }
        rule.watchConfig = config
        // A rule the interview built says nothing about length unless the person
        // asked it to, and `Rule.starter`'s trigger carries a 60-character
        // minimum that the interview never mentions and no screen ever shows.
        //
        // Founder, 2026-08-15, on his own rule about being told to kill
        // yourself: "i said nothing abouut length. but when I type 'kill
        // yourself' the flagger doesnt flag". It could not: at 13 characters the
        // sample was discarded before it ever reached the classifier, by a floor
        // he never set and could not see. If length matters to somebody, they
        // say so and it becomes a watch in `watchConfig` — which is evaluated
        // properly, is visible in Settings, and is theirs.
        //
        // Zero, not a smaller number. `NudgePolicy.minimumScoreableLength` still
        // applies underneath and is the honest floor: below about 20 characters
        // the classifier is measuring noise rather than meaning. That one is a
        // statement about the model, not a rule about the user.
        rule.trigger.minimumMessageLength = 0
        rule.isEnabled = true
        rule.updatedAt = now
        document.upsert(rule)
        if document.onboarding.firstRuleCreatedAt == nil {
            document.onboarding.firstRuleCreatedAt = now
        }
        save()
        pushKeyboardConfig()
    }

    /// Forget what Aura watches for, so the conversation can start clean.
    ///
    /// Only rules that CAME from the interview. A rule someone built in the
    /// editor is theirs and is not the dialogue's to discard, and neither are
    /// reflections, preferences or anything else — this is deliberately much
    /// narrower than `deleteAllData`.
    func clearWatchRules() {
        document.rules.removeAll { $0.watchConfig != nil }
        save()
        pushKeyboardConfig()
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
        let config = KeyboardConfig.derive(from: document.rules, prompt: prompt,
                                           nudgeSpeed: document.preferences.nudgeSpeed)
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

    /// Ask the keyboard to wipe its learned-vocabulary file. The words live
    /// in the KEYBOARD's own sandbox — the host never sees typed text
    /// (pre-flight/03) — so this raises a monotonic token in shared defaults
    /// and the keyboard honours it on its next activation.
    func requestLearnedWordsWipe() {
        let defaults = UserDefaults(suiteName: AuraWire.sharedContainerIdentifier)
        let current = (defaults?.object(forKey: AuraWire.learnedWordsWipeRequestKey)
            as? NSNumber)?.uint64Value ?? 0
        defaults?.set(NSNumber(value: current + 1),
                      forKey: AuraWire.learnedWordsWipeRequestKey)
    }

    /// Everything. Rules, reflections, preferences, onboarding, the signal buffer, the
    /// shared state, and any running lockout.
    func deleteAllData() async {
        await endAllLockouts()
        requestLearnedWordsWipe()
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
