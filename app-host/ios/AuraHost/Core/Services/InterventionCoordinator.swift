//
//  InterventionCoordinator.swift
//  AuraHost — Core/Services
//
//  ingest → evaluate → shield (or degrade) → reflect → notify → persist.
//
//  Every dependency is a protocol, so the whole pipeline runs in a unit test with an
//  in-memory signal store, a fake shield, a fake notifier and a fixed clock. That is the
//  point: the most important logic in the app is the part that cannot be exercised on
//  this machine through the UI.
//
//  The coordinator never touches the filesystem. It takes an `inout AuraDocument`,
//  mutates it, and lets the caller decide when to save — which keeps "what changed" and
//  "when it was written" separable, and makes the tests assertions about values rather
//  than about I/O.
//

import Foundation
import AuraSignalKit
#if canImport(OSLog)
import OSLog
#endif

struct InterventionReport: Equatable {
    var createdEntries: [ReflectionEntry]
    var suppressions: [(ruleID: RuleID, reason: SuppressionReason)]
    var rejections: [SignalRejection]
    var activeLockouts: [ActiveLockout]
    var ingestedSignalCount: Int

    static let empty = InterventionReport(
        createdEntries: [], suppressions: [], rejections: [],
        activeLockouts: [], ingestedSignalCount: 0
    )

    static func == (lhs: InterventionReport, rhs: InterventionReport) -> Bool {
        lhs.createdEntries == rhs.createdEntries
            && lhs.rejections == rhs.rejections
            && lhs.activeLockouts == rhs.activeLockouts
            && lhs.ingestedSignalCount == rhs.ingestedSignalCount
            && lhs.suppressions.count == rhs.suppressions.count
            && zip(lhs.suppressions, rhs.suppressions).allSatisfy {
                $0.ruleID == $1.ruleID && $0.reason == $1.reason
            }
    }
}

final class InterventionCoordinator {

    /// Aura acts on at most one rule per ingestion pass. Three lockouts and three
    /// notifications for one angry message is a worse product than one, and the
    /// reflection conversation only makes sense about a single rule. The winner is the
    /// firing with the highest peak score; ties break toward the stricter threshold,
    /// then by rule creation order so the choice is deterministic.
    static let maxFiringsPerPass = 1

    private let signals: SignalStore
    private let evaluator: RuleEvaluating
    private let shield: ShieldControlling
    private let reflection: ReflectionEngine
    private let guardedReflection: GuardedReflectionEngine
    private let notifications: NotificationScheduling
    private let sharedState: SharedStateStore
    private let clock: AuraClock
    #if canImport(OSLog)
    private let log = Logger(subsystem: AppGroup.hostBundleID, category: "intervention")
    #endif

    init(
        signals: SignalStore,
        evaluator: RuleEvaluating,
        shield: ShieldControlling,
        reflection: ReflectionEngine,
        crisisInterlock: CrisisInterlock,
        notifications: NotificationScheduling,
        sharedState: SharedStateStore,
        clock: AuraClock
    ) {
        self.signals = signals
        self.evaluator = evaluator
        self.shield = shield
        self.reflection = reflection
        // Every user reply on the conversation surface goes through this, not through
        // `reflection` directly — see CrisisInterlock.swift. `opening(for:)` carries no
        // user text (Aura speaks first), so it is exempt and still calls `reflection`.
        self.guardedReflection = GuardedReflectionEngine(engine: reflection, interlock: crisisInterlock)
        self.notifications = notifications
        self.sharedState = sharedState
        self.clock = clock
    }

    // MARK: - The pass

    @discardableResult
    func processPendingSignals(document: inout AuraDocument) async -> InterventionReport {

        let now = clock.now
        document.pruneExpiredSnoozes(now: now)

        // Lift anything that has expired first, so a rule blocked by `alreadyActive`
        // gets a fair evaluation on this pass.
        let stillActive = await shield.reconcile(now: now)
        await syncSharedState(stillActive)

        let read = signals.readAll(now: now)
        let ingestion = SignalIngestor.ingest(read, state: document.ingestion)
        document.ingestion = ingestion.state

        if !ingestion.rejections.isEmpty {
            #if canImport(OSLog)
            log.notice("rejected \(ingestion.rejections.count, privacy: .public) signal(s)")
            #endif
        }

        guard !ingestion.newSignals.isEmpty else {
            return InterventionReport(
                createdEntries: [],
                suppressions: [],
                rejections: ingestion.rejections,
                activeLockouts: stillActive,
                ingestedSignalCount: 0
            )
        }

        let context = RuleEvaluationContext(
            now: now,
            calendar: clock.calendar,
            // The keyboard's rolling buffer *is* the recent history — everything it holds
            // is available on every read, so no separate signal store is needed host-side.
            recentSignals: read.signals,
            lastFired: document.lastFiredByRule,
            activeRuleIDs: Set(stillActive.map(\.ruleID)),
            snoozedUntil: document.snoozeLookup,
            globalPauseUntil: document.globalPauseUntil
        )

        let decisions = evaluator.evaluate(
            rules: document.rules,
            newSignals: ingestion.newSignals,
            context: context
        )

        var suppressions = decisions.compactMap { decision -> (ruleID: RuleID, reason: SuppressionReason)? in
            if case .suppressed(let ruleID, let reason) = decision { return (ruleID, reason) }
            return nil
        }

        let firings = decisions.compactMap(\.firing).sorted { lhs, rhs in
            if lhs.digest.peakLevel != rhs.digest.peakLevel {
                return lhs.digest.peakLevel > rhs.digest.peakLevel
            }
            if lhs.rule.trigger.effectiveThreshold != rhs.rule.trigger.effectiveThreshold {
                return lhs.rule.trigger.effectiveThreshold > rhs.rule.trigger.effectiveThreshold
            }
            return lhs.rule.createdAt < rhs.rule.createdAt
        }

        let winners = Array(firings.prefix(Self.maxFiringsPerPass))
        for loser in firings.dropFirst(Self.maxFiringsPerPass) {
            suppressions.append((ruleID: loser.rule.id, reason: .supersededByAnotherRule))
        }

        var created: [ReflectionEntry] = []
        for firing in winners {
            let entry = await act(on: firing, document: &document)
            created.append(entry)
        }

        let active = shield.activeLockouts
        await syncSharedState(active)

        return InterventionReport(
            createdEntries: created,
            suppressions: suppressions,
            rejections: ingestion.rejections,
            activeLockouts: active,
            ingestedSignalCount: ingestion.newSignals.count
        )
    }

    // MARK: - Acting on one firing

    private func act(on firing: RuleFiring, document: inout AuraDocument) async -> ReflectionEntry {

        let now = clock.now
        let rule = firing.rule
        let entryID = UUID()

        let outcome = await applyShieldIfPossible(
            rule: rule,
            entryID: entryID,
            policy: document.preferences.criticalApps,
            now: now
        )

        let context = ReflectionContext(
            rule: rule,
            digest: firing.digest,
            outcome: outcome,
            history: InsightsCalculator.historySummary(
                reflections: document.reflections,
                ruleID: rule.id,
                now: now,
                calendar: clock.calendar
            ),
            now: now
        )

        let opening = await reflection.opening(for: context)

        let entry = ReflectionEntry(
            id: entryID,
            createdAt: now,
            ruleID: rule.id,
            ruleNameSnapshot: rule.name,
            triggerDescriptionSnapshot: rule.trigger.userDescription,
            digest: firing.digest,
            outcome: outcome,
            transcript: [opening]
        )
        document.append(entry)

        await postInterventionNotification(rule: rule, outcome: outcome, entry: entry, document: document, now: now)

        if case .lockoutApplied = outcome,
           let lockout = shield.activeLockouts.first(where: { $0.reflectionEntryID == entryID }) {
            await scheduleExpiryNotification(for: lockout)
        }

        return entry
    }

    private func applyShieldIfPossible(
        rule: Rule,
        entryID: UUID,
        policy: CriticalAppPolicy,
        now: Date
    ) async -> InterventionOutcome {

        guard rule.canShield else {
            return .nudgeOnly(reason: .noAppsSelected)
        }
        guard shield.availability.isAvailable else {
            let reason = shield.availability.reason ?? .entitlementUnavailable
            return .nudgeOnly(
                reason: reason.isRecoverableByUser ? .authorizationNotGranted : .entitlementUnavailable
            )
        }

        // Critical-app exemption is enforced here, on the way to the shield — not in the
        // editor alone. A rule saved before an exemption was added must still respect it.
        let sanitized: CriticalAppPolicy.FilterResult
        do {
            sanitized = try policy.sanitized(rule.shield.apps)
        } catch let reason as CriticalAppPolicy.RejectionReason {
            return .nudgeOnly(reason: ShieldFailure.rejectedSelection(reason).degradeReason)
        } catch {
            return .nudgeOnly(reason: .shieldFailed)
        }

        let plan = LockoutPlan(
            ruleID: rule.id,
            ruleNameSnapshot: rule.name,
            selection: sanitized.selection,
            duration: rule.shield.duration,
            shieldMessage: rule.shield.shieldMessage,
            startedAt: now,
            reflectionEntryID: entryID
        )

        switch await shield.begin(plan) {
        case .success(let lockout):
            return .lockoutApplied(duration: lockout.duration, itemCount: lockout.itemCount)
        case .failure(let failure):
            #if canImport(OSLog)
            log.error("shield failed: \(String(describing: failure), privacy: .public)")
            #endif
            return .nudgeOnly(reason: failure.degradeReason)
        }
    }

    // MARK: - Ending lockouts

    /// The user chose to end it. Records the real elapsed time on the journal entry so
    /// history is honest about how long the lockout actually lasted.
    func endLockout(id: UUID, document: inout AuraDocument) async {
        let now = clock.now
        guard let lockout = shield.activeLockouts.first(where: { $0.id == id }) else { return }
        await shield.end(lockoutID: id, at: now)
        await notifications.cancel(identifiers: [Self.expiryNotificationIdentifier(lockout)])

        let elapsed = now.timeIntervalSince(lockout.startedAt)
        document.updateReflection(id: lockout.reflectionEntryID) { entry in
            entry.outcome = .endedEarly(after: elapsed)
        }
        await syncSharedState(shield.activeLockouts)
    }

    /// The unconditional escape hatch. No confirmation, no policy, no failure path.
    func endAllLockouts(document: inout AuraDocument) async {
        let now = clock.now
        let ending = shield.activeLockouts
        await shield.endAll(at: now)
        await notifications.cancel(identifiers: ending.map(Self.expiryNotificationIdentifier))
        for lockout in ending {
            let elapsed = now.timeIntervalSince(lockout.startedAt)
            document.updateReflection(id: lockout.reflectionEntryID) { entry in
                entry.outcome = .endedEarly(after: elapsed)
            }
        }
        await syncSharedState([])
    }

    /// Called on every foreground. Clears anything past expiry regardless of whether
    /// `DeviceActivityMonitor` ever fired.
    @discardableResult
    func reconcile(document: inout AuraDocument) async -> [ActiveLockout] {
        let now = clock.now
        document.pruneExpiredSnoozes(now: now)
        let active = await shield.reconcile(now: now)
        await syncSharedState(active)
        return active
    }

    // MARK: - Conversation

    /// What happened to a conversation turn. Two cases, matching
    /// `GuardedReflectionEngine.Response` — a refusal is never appended to the
    /// transcript (`document`, which is persisted), so the caller needs this to
    /// know whether there is anything to show the user this call.
    enum ConversationTurnOutcome: Equatable {
        case appended
        case crisisRefusal(CrisisCard)
    }

    /// Appends the user's message and Aura's response to a reflection entry —
    /// unless the message matches the crisis interlock, in which case **no
    /// model is called and nothing is appended**; the caller gets the static
    /// card back to show transiently instead.
    @discardableResult
    func continueConversation(
        entryID: UUID,
        userMessage: UserAuthoredText,
        document: inout AuraDocument
    ) async -> ConversationTurnOutcome {
        guard let entry = document.reflections.first(where: { $0.id == entryID }),
              let rule = document.rule(id: entry.ruleID) ?? reconstructedRule(from: entry) else {
            return .appended
        }

        let now = clock.now

        let context = ReflectionContext(
            rule: rule,
            digest: entry.digest,
            outcome: entry.outcome,
            history: InsightsCalculator.historySummary(
                reflections: document.reflections,
                ruleID: entry.ruleID,
                now: now,
                calendar: clock.calendar
            ),
            now: now
        )

        let result = await guardedReflection.reply(
            to: userMessage,
            context: context,
            transcript: entry.transcript,
            now: now
        )

        switch result {
        case .refusal(let card):
            return .crisisRefusal(card)
        case .message(let response):
            let userTurn = ReflectionMessage(speaker: .user, text: userMessage, at: now)
            document.updateReflection(id: entryID) { stored in
                stored.transcript.append(userTurn)
                stored.transcript.append(response)
            }
            return .appended
        }
    }

    /// A reflection can outlive the rule that created it. The snapshotted name and
    /// trigger text are enough to keep the conversation coherent.
    private func reconstructedRule(from entry: ReflectionEntry) -> Rule? {
        Rule(
            id: entry.ruleID,
            name: entry.ruleNameSnapshot,
            isEnabled: false,
            trigger: Trigger(userDescription: entry.triggerDescriptionSnapshot),
            createdAt: entry.createdAt,
            updatedAt: entry.createdAt
        )
    }

    // MARK: - Notifications

    private func postInterventionNotification(
        rule: Rule,
        outcome: InterventionOutcome,
        entry: ReflectionEntry,
        document: AuraDocument,
        now: Date
    ) async {
        guard document.preferences.notificationsEnabled else { return }
        // `whenUnavailable == .reflectOnly` is the user saying "log it, don't buzz me"
        // for the degraded case specifically. A real lockout still warrants a notification.
        if case .nudgeOnly = outcome, rule.shield.whenUnavailable == .reflectOnly { return }
        if let quiet = document.preferences.notificationQuietHours,
           quiet.contains(now, calendar: clock.calendar) {
            // The reflection is still recorded — the user just is not woken for it.
            return
        }
        let copy = NotificationCopy.intervention(rule: rule, outcome: outcome)
        await notifications.post(AuraNotification(
            identifier: "aura.intervention.\(entry.id.uuidString)",
            title: copy.title,
            body: copy.body,
            category: .intervention,
            fireAt: nil,
            reflectionEntryID: entry.id,
            lockoutID: nil
        ))
    }

    private func scheduleExpiryNotification(for lockout: ActiveLockout) async {
        let copy = NotificationCopy.lockoutEnded(rule: lockout.ruleNameSnapshot)
        await notifications.post(AuraNotification(
            identifier: Self.expiryNotificationIdentifier(lockout),
            title: copy.title,
            body: copy.body,
            category: .lockoutEnded,
            fireAt: lockout.expiresAt,
            reflectionEntryID: lockout.reflectionEntryID,
            lockoutID: lockout.id
        ))
    }

    static func expiryNotificationIdentifier(_ lockout: ActiveLockout) -> String {
        "aura.lockout-ended.\(lockout.id.uuidString)"
    }

    // MARK: - Shared state

    private func syncSharedState(_ lockouts: [ActiveLockout]) async {
        do {
            try sharedState.save(SharedState(activeLockouts: lockouts))
        } catch {
            #if canImport(OSLog)
            log.error("shared state write failed — shield extensions will show default copy")
            #endif
        }
    }
}
