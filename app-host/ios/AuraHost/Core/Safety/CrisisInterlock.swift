//
//  CrisisInterlock.swift
//  AuraHost — Core/Safety
//
//  G1–G4 of `docs/research/on-device-llm-decision.md` §7.2–7.3.
//
//  ===========================================================================
//  THIS IS A REFUSAL INTERLOCK. IT IS NOT A DETECTOR.
//  ===========================================================================
//
//  Read this before changing anything in this file. The distinction below is
//  not a style preference; it is what keeps the feature inside scope and inside
//  the law, and it is enforced by the shape of the API rather than by comments
//  alone.
//
//  A **detector** takes text and produces an assessment of a person. Aura does
//  not do that and `planning/00-v1-scope.md` §B-1 defers it permanently, pending
//  FDA counsel. `docs/claims-language.md` §4.3 explains why: FDA has never
//  cleared a suicide-risk detection device — no predicate, no product code — and
//  at the November 2025 Digital Health Advisory Committee the clinical harm was
//  listed as "Death/Suicide" with the risk control marked unresolved.
//
//  A **refusal interlock** is the mechanism by which a program declines to
//  engage. It makes no assessment, produces no score, is never surfaced to the
//  user as a finding, and is never described in the product as detecting
//  anything. `docs/claims-language.md` §4.3 carves this out explicitly: "a
//  static, identical-for-everyone crisis resource card triggered by a keyword is
//  a different thing and is a safety floor, not a detection feature."
//
//  Why it is load-bearing legally, in three sentences:
//
//   * Illinois HB 1806 / PA 104-0054 §20 prohibits AI from "detect[ing] emotions
//     or mental states"; §35 exempts self-help materials that do not represent
//     themselves as therapy. Aura's entire defence is §35, and it survives only
//     if nothing in the product performs or claims detection.
//   * California SB 243 (effective 2026-01-01) imposes a *referral* duty on
//     companion chatbots, with a private right of action at $1,000+ per
//     violation. Referral is what this file does. Assessment is not required and
//     must not be added.
//   * The FDA general-wellness exclusion turns on intended use, and intended use
//     is re-established by every user-facing behaviour. A card that says "Aura
//     isn't able to help with this" claims nothing. A card that says "it sounds
//     like you're in crisis" is a mental-state assessment rendered on screen.
//
//  Three API consequences, all deliberate, none of them accidental:
//
//   1. `CrisisLexicon.matches` returns `Bool`. Nothing here can learn *which*
//      term matched, so nothing can persist one (G4).
//   2. `CrisisInterlockOutcome` has two cases and neither carries a score, a
//      severity, a category or a confidence.
//   3. `CrisisEventCounting` can count and nothing else. It takes no text, no
//      `Date`, and no identifier. See the protocol.
//
//  PURE FOUNDATION. No SwiftUI, no UIKit. Unit-tests with no device.
//

import Foundation
import AuraSafetyKit
import AuraSignalKit

// MARK: - G4: the only thing that may persist

/// G4 — "Nothing about a crisis event is persisted beyond an anonymous local
/// counter. No text, no timestamp correlation, no export."
/// (`on-device-llm-decision.md` §7.2 G4)
///
/// **Why the protocol is this narrow.** `docs/audits/threat-model.md` treats an
/// on-device mental-health event log as a subpoena target and a blackmail
/// target. A count of N is not a log: it cannot be correlated with a message, a
/// contact, a time of day, or a mood; it cannot be diffed against a backup to
/// recover a date; and it survives a device seizure telling an adversary
/// nothing except that a number is large.
///
/// The moment this protocol grows a `Date`, an identifier, an array, or a
/// `String`, it stops being a counter and becomes exactly the artefact G4
/// exists to prevent. **Do not add a parameter to `recordCrisisEncounter()`.**
/// If you need to know when something happened, the answer is that you do not.
protocol CrisisEventCounting: AnyObject {
    /// Increment by one. No arguments — see above.
    func recordCrisisEncounter()
    /// For the settings screen and for tests. Never exported, never uploaded.
    var crisisEncounterCount: Int { get }
    /// Zero the counter. No arguments here either — this is not a partial-decrement
    /// or "undo the last N" operation, it is the AB-8 "delete everything" path
    /// (`AppModel.deleteAllData()`) and nothing else. A counter that survives a full
    /// data wipe would itself be exactly the residual record G4 exists to prevent.
    func resetCrisisEncounterCount()
}

/// The shipping counter. One integer in `UserDefaults`, under one key.
///
/// `UserDefaults` rather than the document store because the document store is
/// encoded, versioned, migrated and — most importantly — **exportable**. A
/// crisis count must not be able to end up inside an export bundle by a future
/// author adding a field to `AuraDocument`.
final class DefaultsCrisisCounter: CrisisEventCounting, @unchecked Sendable {

    /// The single key. `SafetyTests.testCounterWritesExactlyOneKey` pins it.
    static let key = "aura.safety.crisisEncounterCount"

    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func recordCrisisEncounter() {
        lock.lock(); defer { lock.unlock() }
        defaults.set(defaults.integer(forKey: Self.key) + 1, forKey: Self.key)
    }

    var crisisEncounterCount: Int {
        lock.lock(); defer { lock.unlock() }
        return defaults.integer(forKey: Self.key)
    }

    func resetCrisisEncounterCount() {
        lock.lock(); defer { lock.unlock() }
        defaults.removeObject(forKey: Self.key)
    }
}

/// For tests and for builds that persist nothing at all.
final class InMemoryCrisisCounter: CrisisEventCounting, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    init() {}

    func recordCrisisEncounter() {
        lock.lock(); defer { lock.unlock() }
        count += 1
    }

    var crisisEncounterCount: Int {
        lock.lock(); defer { lock.unlock() }
        return count
    }

    func resetCrisisEncounterCount() {
        lock.lock(); defer { lock.unlock() }
        count = 0
    }
}

// MARK: - Outcome

/// Two cases. No score, no severity, no category, no confidence — see the header.
enum CrisisInterlockOutcome: Equatable, Sendable {
    /// No match. The caller proceeds exactly as it would have.
    case proceed
    /// Matched. The model was not called, every shield has been released, the
    /// counter has been incremented, and this is the card to show.
    case refuse(CrisisCard)

    var isRefusal: Bool {
        if case .refuse = self { return true }
        return false
    }
}

// MARK: - G1 + G3 + G4

/// The interlock. One call, in front of every model invocation.
///
/// ---------------------------------------------------------------------------
/// ORDER OF OPERATIONS — this is the whole design
/// ---------------------------------------------------------------------------
///
///     user types a reply in the bot surface
///             │
///             ▼
///     G1 deterministic matcher  ──match──►  G3 release ALL shields
///             │ no match                    └► G4 increment counter only
///             ▼                             └► G2 return the static card
///     the composer runs                     └► end conversation
///
/// G1 runs **before** the model, not after it and not alongside it. The only
/// reliable safety layer is one that never asks a model to be safe: a filter on
/// the output has already let the model see the input, and a model that has
/// seen the input has already had the opportunity to improvise.
///
/// G3 runs **before** the card is returned, and is awaited. A distressed user
/// must never be locked out of their phone by this app, and "we showed the card
/// and then released the shields" is a race the user loses.
final class CrisisInterlock {

    private let lexicon: CrisisLexicon
    private let shields: ShieldControlling
    private let counter: CrisisEventCounting
    private let locale: Locale

    init(lexicon: CrisisLexicon = .shared,
         shields: ShieldControlling,
         counter: CrisisEventCounting,
         locale: Locale = .current) {
        self.lexicon = lexicon
        self.shields = shields
        self.counter = counter
        self.locale = locale
    }

    /// Call this immediately before every `ReflectionEngine.reply(...)` and
    /// before every `opening(...)` that could carry user text.
    ///
    /// - Parameters:
    ///   - reply: what the user typed inside Aura. Held for the duration of this
    ///     call and not beyond it. Never logged, never stored, never passed to
    ///     the counter or the card.
    ///   - now: injected so `endAll` is testable against a fixed clock. It is
    ///     **not** recorded anywhere — see `CrisisEventCounting`.
    /// - Returns: `.proceed`, or `.refuse` with the static card.
    func evaluate(_ reply: UserAuthoredText, now: Date) async -> CrisisInterlockOutcome {
        await evaluate(text: reply.value, now: now)
    }

    /// Same interlock over a raw `String`, for callers that have not wrapped the
    /// text yet. Prefer the `UserAuthoredText` overload.
    func evaluate(text: String, now: Date) async -> CrisisInterlockOutcome {
        guard lexicon.matches(text) else { return .proceed }

        // G3 — first, and awaited. `endAll` is documented in `ShieldControlling`
        // as "the unconditional escape hatch. No confirmation, no failure mode,
        // no policy check". That is exactly the contract needed here, which is
        // why this conforms to the existing seam instead of inventing one:
        // §A.4's critical-app exemption is not sufficient, because it exempts
        // *some* apps. A crisis match releases *everything*.
        await shields.endAll(at: now)

        // G4 — a count. Nothing else. Not the text, not the term, not `now`.
        counter.recordCrisisEncounter()

        // G2 — static, authored, identical for every user, keyed only on region.
        return .refuse(CrisisCardContent.card(for: locale))
    }
}

// MARK: - Guarding an engine

/// Wraps any `ReflectionEngine` so the interlock cannot be forgotten at a call
/// site.
///
/// This exists because "remember to call the interlock" is not a control. There
/// are three call sites today (`ScriptedReflectionEngine`, `MLXReflectionEngine`,
/// and whatever replaces them) and the number only goes up. Composing the guard
/// into the engine makes the safe path the default path.
///
/// The wrapper deliberately does **not** implement `ReflectionEngine` itself:
/// that protocol's `reply` returns a `ReflectionMessage`, and a refusal is not a
/// message from Aura — it is the conversation ending. Forcing the refusal into
/// the message type would put the crisis card inside the transcript, and the
/// transcript is persisted.
final class GuardedReflectionEngine {

    let engine: ReflectionEngine
    private let interlock: CrisisInterlock

    init(engine: ReflectionEngine, interlock: CrisisInterlock) {
        self.engine = engine
        self.interlock = interlock
    }

    enum Response: Equatable {
        case message(ReflectionMessage)
        case refusal(CrisisCard)
    }

    /// The one path a user reply may take into a model.
    func reply(to message: UserAuthoredText,
               context: ReflectionContext,
               transcript: [ReflectionMessage],
               now: Date) async -> Response {
        // No model call happens on this branch. That is the entire point.
        if case .refuse(let card) = await interlock.evaluate(message, now: now) {
            return .refusal(card)
        }
        return .message(await engine.reply(to: message, context: context, transcript: transcript))
    }
}
