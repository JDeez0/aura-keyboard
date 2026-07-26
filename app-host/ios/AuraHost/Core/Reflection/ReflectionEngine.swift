//
//  ReflectionEngine.swift
//  AuraHost — Core/Reflection
//
//  THE REPO CONTRADICTS ITSELF ABOUT THIS FEATURE. Both claims are in the tree today:
//
//    • `planning/00-v1-scope.md` §A-3 puts a conversational on-device LLM (Phi-4-mini
//      via MLX) *in v1* and calls it "the heart of the v1 experience".
//    • `planning/03-build-plan-v2-realistic.md` (the newer doc, and the one that
//      mandated this SwiftUI app at all) moves MLX to Phase 2 and lists "Conversational
//      bot" under "What's OUT of v1".
//
//  That is a founder decision, not an engineering one, so this file does not pick a
//  winner. It defines the conversation surface as a protocol with two implementations:
//  `ScriptedReflectionEngine`, which is complete and ships today, and
//  `MLXReflectionEngine`, which is complete except for the model runtime it is injected
//  with. Whichever way the decision goes, one line in `AppDependencies` changes.
//
//  PRIVACY CONTRACT FOR ANY ENGINE
//  -------------------------------
//  The inputs are, exhaustively: derived numbers (`SignalDigest`), the user's own rule
//  text, the user's own typed replies inside Aura, and counts from their history. That
//  is enforced by the shape of `ReflectionContext` — there is no field on it that could
//  hold text observed from another app, because no such value exists anywhere in the
//  host process.
//

import Foundation
import AuraSignalKit

/// Counts only. `planning/00-v1-scope.md` §B-6 keeps insights minimal in v1, and an
/// engine that reasons over the user's history should reason over the same minimal
/// surface the user can see.
struct ReflectionHistorySummary: Equatable, Sendable {
    var totalEntries: Int
    var entriesThisWeek: Int
    var entriesForThisRule: Int
    var lastEntryForThisRuleAt: Date?
    var misfireCount: Int

    static let none = ReflectionHistorySummary(
        totalEntries: 0, entriesThisWeek: 0, entriesForThisRule: 0,
        lastEntryForThisRuleAt: nil, misfireCount: 0
    )
}

struct ReflectionContext: Equatable, Sendable {
    var rule: Rule
    var digest: SignalDigest
    var outcome: InterventionOutcome
    var history: ReflectionHistorySummary
    var now: Date
}

protocol ReflectionEngine: AnyObject {
    var kind: ReflectionEngineKind { get }
    var displayName: String { get }
    /// Whether this engine can actually run right now.
    var isReady: Bool { get }

    /// Aura's first message when the reflection opens.
    func opening(for context: ReflectionContext) async -> ReflectionMessage

    /// Aura's response to something the user typed in Aura.
    func reply(
        to message: UserAuthoredText,
        context: ReflectionContext,
        transcript: [ReflectionMessage]
    ) async -> ReflectionMessage

    /// Tappable suggestions, so the user never has to type to engage.
    func suggestedReplies(for context: ReflectionContext, transcript: [ReflectionMessage]) -> [UserAuthoredText]
}
