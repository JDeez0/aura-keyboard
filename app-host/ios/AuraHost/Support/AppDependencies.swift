//
//  AppDependencies.swift
//  AuraHost — Support
//
//  Composition root. Every protocol in Core is bound to a concrete type exactly once,
//  here, so swapping the shield implementation, the reflection engine, or the storage
//  backend is a one-line change and every test can build its own graph out of fakes.
//

import Foundation

struct AppDependencies {

    let clock: AuraClock
    let files: FileStoring
    let documentStore: DocumentStoring
    let sharedState: SharedStateStore
    let signals: SignalStore
    let keyboard: KeyboardStatusProbing
    let shield: ShieldControlling
    let reflection: ReflectionEngine
    let notifications: NotificationScheduling
    let coordinator: InterventionCoordinator
    let crisisCounter: CrisisEventCounting

    init(
        clock: AuraClock,
        files: FileStoring,
        documentStore: DocumentStoring,
        sharedState: SharedStateStore,
        signals: SignalStore,
        keyboard: KeyboardStatusProbing,
        shield: ShieldControlling,
        reflection: ReflectionEngine,
        notifications: NotificationScheduling,
        crisisCounter: CrisisEventCounting
    ) {
        self.clock = clock
        self.files = files
        self.documentStore = documentStore
        self.sharedState = sharedState
        self.signals = signals
        self.keyboard = keyboard
        self.shield = shield
        self.reflection = reflection
        self.notifications = notifications
        self.crisisCounter = crisisCounter
        self.coordinator = InterventionCoordinator(
            signals: signals,
            evaluator: RuleEvaluator(),
            shield: shield,
            reflection: reflection,
            crisisInterlock: CrisisInterlock(shields: shield, counter: crisisCounter),
            notifications: notifications,
            sharedState: sharedState,
            clock: clock
        )
    }

    /// The shipping graph.
    static func live() -> AppDependencies {
        let clock = SystemClock()
        let files = AppGroupFileStore()
        let sharedState = SharedStateStore(files: files)
        let signals = AppGroupSignalStore()

        return AppDependencies(
            clock: clock,
            files: files,
            documentStore: AuraDocumentStore(files: files),
            sharedState: sharedState,
            signals: signals,
            keyboard: KeyboardBridge(files: files, signals: signals),
            shield: ShieldControllerFactory.make(sharedState: sharedState, calendar: clock.calendar),
            // `MLXReflectionEngine(runner:)` returns nil while no model runtime exists,
            // so this falls through to the scripted engine. When Phase 2 lands, pass the
            // runner here and nothing else changes.
            reflection: MLXReflectionEngine(runner: nil) ?? ScriptedReflectionEngine(),
            notifications: UserNotificationScheduler(),
            crisisCounter: DefaultsCrisisCounter()
        )
    }

    /// Fully in-memory graph for previews and tests. No App Group, no filesystem, no
    /// entitlement, no device.
    static func inMemory(
        clock: AuraClock = FixedClock(now: Date(timeIntervalSince1970: 1_800_000_000)),
        signals: SignalStore = InMemorySignalStore(),
        shield: ShieldControlling? = nil,
        notifications: NotificationScheduling = FakeNotificationScheduler(),
        keyboard: KeyboardStatusProbing = FakeKeyboardStatusProbe()
    ) -> AppDependencies {
        let files = InMemoryFileStore()
        let sharedState = SharedStateStore(files: files)
        return AppDependencies(
            clock: clock,
            files: files,
            documentStore: AuraDocumentStore(files: files),
            sharedState: sharedState,
            signals: signals,
            keyboard: keyboard,
            shield: shield ?? FakeShieldController(),
            reflection: ScriptedReflectionEngine(),
            notifications: notifications,
            crisisCounter: InMemoryCrisisCounter()
        )
    }
}
