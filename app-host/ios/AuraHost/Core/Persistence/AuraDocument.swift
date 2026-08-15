//
//  AuraDocument.swift
//  AuraHost — Core/Persistence
//
//  The entire host-private on-disk state, as one versioned Codable value.
//
//  WHY A PLAIN FILE AND NOT SwiftData / Core Data
//  ----------------------------------------------
//  The privacy posture (`pre-flight/03-privacy-posture.md`) makes a claim Aura has to be
//  able to *demonstrate*: "here is everything we keep about you." That claim is
//  auditable when the answer is one JSON document a reviewer can print, and much less
//  auditable when the answer is a SQLite store with an opaque, framework-owned schema
//  plus WAL and `-shm` sidecar files whose residual contents nobody on the team can
//  characterise. The app also has to export and delete that state on request, which is
//  one line here.
//
//  The volume argues the same way: a heavy user generates a handful of rules and a few
//  hundred reflection entries a year. There is no query workload, no relational shape,
//  and no sync. Core Data and SwiftData both cost migration machinery, an object graph,
//  and (for SwiftData) an app-group/extension configuration that is still fiddly — to
//  solve problems this app does not have.
//
//  What a plain file gives up, and what is done about it:
//    • No partial writes  → the whole document is rewritten atomically on save. At this
//      size that is sub-millisecond. `AtomicFileStore` handles the temp-file dance.
//    • No schema migration for free → `DocumentMigration` supplies an explicit,
//      testable, version-chained migration path that fails loudly rather than silently.
//    • No lazy loading → irrelevant at this size; if the journal ever grows past a few
//      thousand entries, `ReflectionArchive` splits by year without touching this type.
//
//  ENCRYPTION AT REST
//  ------------------
//  No custom crypto. iOS Data Protection already encrypts these files with a per-file
//  key; the only decision that matters is the protection class, and it is a real
//  trade-off (see `AuraDocumentStore`):
//    • This document → `.completeUnlessOpen`. Written and read only by the host app.
//    • Shared state read by extensions → `.completeUntilFirstUserAuthentication`,
//      because a `DeviceActivityMonitor` or shield extension runs at arbitrary times and
//      a `.complete` file is unreadable while the device is locked.
//

import Foundation
import AuraSignalKit

// MARK: - Preferences

struct Preferences: Codable, Sendable, Equatable {

    var notificationsEnabled: Bool
    /// Hours during which Aura will not post a notification (it still records the entry).
    var notificationQuietHours: TimeWindow?
    var reflectionEngine: ReflectionEngineKind
    var lockoutPolicy: LockoutPolicy
    var criticalApps: CriticalAppPolicy
    /// Opt-in, default off, and currently unused — no analytics endpoint exists in v1.
    /// Present so the Settings screen can state the default truthfully.
    var aggregateStatsOptIn: Bool

    init(
        notificationsEnabled: Bool = true,
        notificationQuietHours: TimeWindow? = nil,
        reflectionEngine: ReflectionEngineKind = .scripted,
        lockoutPolicy: LockoutPolicy = .default,
        criticalApps: CriticalAppPolicy = .default,
        aggregateStatsOptIn: Bool = false
    ) {
        self.notificationsEnabled = notificationsEnabled
        self.notificationQuietHours = notificationQuietHours
        self.reflectionEngine = reflectionEngine
        self.lockoutPolicy = lockoutPolicy
        self.criticalApps = criticalApps
        self.aggregateStatsOptIn = aggregateStatsOptIn
    }

    static let `default` = Preferences()
}

/// Which `ReflectionEngine` implementation the user has selected. `.onDevice` is only
/// offered when an `MLXReflectionEngine` can actually be constructed.
enum ReflectionEngineKind: String, Codable, Sendable, CaseIterable {
    case scripted
    case onDevice
}

// MARK: - Onboarding

enum OnboardingStep: String, Codable, Sendable, CaseIterable, Identifiable {
    case welcome
    case ageGate
    case privacy
    case installKeyboard
    case fullAccess
    case screenTime
    case firstRule
    case done

    var id: String { rawValue }

    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

struct OnboardingState: Codable, Sendable, Equatable {

    /// 18+ gate (`planning/00-v1-scope.md`, "Audience: 18+ only … explicit age gate").
    ///
    /// Only the *instant of confirmation* is stored. The date of birth the user enters
    /// is used to compute the answer and then discarded — it never reaches this struct,
    /// the disk, or a log. An app that does not need someone's birthday should not hold
    /// their birthday.
    var adultConfirmedAt: Date?

    var privacyExplainerSeenAt: Date?
    var keyboardWalkthroughSeenAt: Date?
    var fullAccessExplainedAt: Date?
    /// When Screen Time authorization was *requested* — not whether it was granted.
    /// Grant state is read live from `AuthorizationCenter`, never cached, because the
    /// user can revoke it in iOS Settings at any time.
    var screenTimeRequestedAt: Date?
    var firstRuleCreatedAt: Date?

    /// When Aura seeded `Rule.starter` on first launch, or nil if it never has.
    ///
    /// This exists so seeding happens EXACTLY ONCE, and specifically so that a
    /// user who deletes the starter rule does not get it silently recreated on
    /// the next launch. "Are there no rules?" cannot answer that question —
    /// a fresh install and a deliberately emptied list look identical — so the
    /// fact of having seeded has to be recorded rather than inferred.
    ///
    /// Optional with no `CodingKeys` entry of its own, so an existing document
    /// written before this field decodes as nil and seeds on next launch, which
    /// is the desired behaviour for anyone already carrying an empty rule list.
    var starterRuleSeededAt: Date?

    var completedAt: Date?

    /// Furthest step reached, so a killed app resumes where it left off.
    var furthestStep: OnboardingStep

    init(
        adultConfirmedAt: Date? = nil,
        privacyExplainerSeenAt: Date? = nil,
        keyboardWalkthroughSeenAt: Date? = nil,
        fullAccessExplainedAt: Date? = nil,
        screenTimeRequestedAt: Date? = nil,
        firstRuleCreatedAt: Date? = nil,
        starterRuleSeededAt: Date? = nil,
        completedAt: Date? = nil,
        furthestStep: OnboardingStep = .welcome
    ) {
        self.adultConfirmedAt = adultConfirmedAt
        self.privacyExplainerSeenAt = privacyExplainerSeenAt
        self.keyboardWalkthroughSeenAt = keyboardWalkthroughSeenAt
        self.fullAccessExplainedAt = fullAccessExplainedAt
        self.screenTimeRequestedAt = screenTimeRequestedAt
        self.firstRuleCreatedAt = firstRuleCreatedAt
        self.starterRuleSeededAt = starterRuleSeededAt
        self.completedAt = completedAt
        self.furthestStep = furthestStep
    }

    var isComplete: Bool { completedAt != nil }
    var isAdultConfirmed: Bool { adultConfirmedAt != nil }

    static let fresh = OnboardingState()
}

// MARK: - Signal ingestion bookkeeping

struct IngestionState: Codable, Sendable, Equatable {

    static let maxRecentRejections = 50

    /// Newest signal timestamp already ingested.
    var watermark: Date?
    /// Fingerprints of signals sharing exactly `watermark`, so ties are not re-ingested
    /// and not dropped. The keyboard rewrites its whole rolling array on every emit, so
    /// the host re-reads overlapping windows constantly; this is what makes ingestion
    /// idempotent.
    var fingerprintsAtWatermark: Set<String>

    var totalAccepted: Int
    var totalRejected: Int
    /// Shown in Settings → Diagnostics. A non-zero `unexpectedField` count here means
    /// a keyboard build started emitting a field the host does not recognise — the
    /// privacy tripwire.
    var recentRejections: [SignalRejection]

    init(
        watermark: Date? = nil,
        fingerprintsAtWatermark: Set<String> = [],
        totalAccepted: Int = 0,
        totalRejected: Int = 0,
        recentRejections: [SignalRejection] = []
    ) {
        self.watermark = watermark
        self.fingerprintsAtWatermark = fingerprintsAtWatermark
        self.totalAccepted = totalAccepted
        self.totalRejected = totalRejected
        self.recentRejections = recentRejections
    }

    static let fresh = IngestionState()

    mutating func record(rejections: [SignalRejection]) {
        guard !rejections.isEmpty else { return }
        totalRejected += rejections.count
        recentRejections.append(contentsOf: rejections)
        if recentRejections.count > Self.maxRecentRejections {
            recentRejections.removeFirst(recentRejections.count - Self.maxRecentRejections)
        }
    }

    var hasUnexpectedFieldRejections: Bool {
        recentRejections.contains { $0.reason == .unexpectedField }
    }
}

// MARK: - Snooze

struct SnoozeRecord: Codable, Sendable, Hashable {
    var ruleID: RuleID
    var until: Date
}

// MARK: - The document

struct AuraDocument: Codable, Sendable, Equatable {

    /// Bump when the on-disk shape changes, and add a `SchemaMigration` for the step.
    static let currentVersion = 1

    /// Reflection entries kept on device. Beyond this the oldest are dropped — bounded
    /// storage is part of the privacy posture, not a performance concern.
    static let maxReflectionEntries = 2_000

    var version: Int
    var rules: [Rule]
    var reflections: [ReflectionEntry]
    var preferences: Preferences
    var onboarding: OnboardingState
    var ingestion: IngestionState
    /// Per-rule snoozes. An array rather than `[RuleID: Date]` because a dictionary with
    /// a non-string key encodes as a flat alternating array, which is unreadable in a
    /// file whose whole point is being readable.
    var snoozes: [SnoozeRecord]
    /// App-wide "give me an hour off".
    var globalPauseUntil: Date?

    init(
        version: Int = AuraDocument.currentVersion,
        rules: [Rule] = [],
        reflections: [ReflectionEntry] = [],
        preferences: Preferences = .default,
        onboarding: OnboardingState = .fresh,
        ingestion: IngestionState = .fresh,
        snoozes: [SnoozeRecord] = [],
        globalPauseUntil: Date? = nil
    ) {
        self.version = version
        self.rules = rules
        self.reflections = reflections
        self.preferences = preferences
        self.onboarding = onboarding
        self.ingestion = ingestion
        self.snoozes = snoozes
        self.globalPauseUntil = globalPauseUntil
    }

    static let empty = AuraDocument()

    // MARK: Mutation helpers (kept here so the store stays a dumb byte pipe)

    mutating func upsert(_ rule: Rule) {
        if let index = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[index] = rule
        } else {
            rules.append(rule)
        }
    }

    mutating func removeRule(id: RuleID) {
        rules.removeAll { $0.id == id }
    }

    func rule(id: RuleID) -> Rule? { rules.first { $0.id == id } }

    var enabledRules: [Rule] { rules.filter(\.isEnabled) }

    mutating func append(_ entry: ReflectionEntry) {
        reflections.append(entry)
        if reflections.count > Self.maxReflectionEntries {
            reflections.removeFirst(reflections.count - Self.maxReflectionEntries)
        }
    }

    mutating func updateReflection(id: UUID, _ mutate: (inout ReflectionEntry) -> Void) {
        guard let index = reflections.firstIndex(where: { $0.id == id }) else { return }
        mutate(&reflections[index])
    }

    // MARK: Snooze

    mutating func snooze(ruleID: RuleID, until: Date) {
        snoozes.removeAll { $0.ruleID == ruleID }
        snoozes.append(SnoozeRecord(ruleID: ruleID, until: until))
    }

    mutating func pruneExpiredSnoozes(now: Date) {
        snoozes.removeAll { $0.until <= now }
        if let pause = globalPauseUntil, pause <= now { globalPauseUntil = nil }
    }

    var snoozeLookup: [RuleID: Date] {
        snoozes.reduce(into: [:]) { $0[$1.ruleID] = $1.until }
    }

    /// When each rule last fired, derived from history rather than stored separately —
    /// one source of truth, and it survives an export/import round trip.
    var lastFiredByRule: [RuleID: Date] {
        reflections.reduce(into: [RuleID: Date]()) { acc, entry in
            if let existing = acc[entry.ruleID] {
                acc[entry.ruleID] = max(existing, entry.createdAt)
            } else {
                acc[entry.ruleID] = entry.createdAt
            }
        }
    }

    /// Everything Aura knows about the user, gone. Backs the Settings "Delete all my
    /// data" button — which must not leave onboarding state behind either.
    static func erased() -> AuraDocument { .empty }
}
