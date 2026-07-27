//
//  MLXReflectionEngine.swift
//  AuraHost — Core/Reflection
//
//  The Phase-2 seam, wired end to end except for the one piece that genuinely cannot
//  exist yet: a model runtime. Everything else — prompt construction, the privacy
//  constraints on what may enter a prompt, output validation, failure handling, and the
//  fallback to `ScriptedReflectionEngine` — is real code with real tests.
//
//  WHY IT IS NOT FINISHED HERE
//  ---------------------------
//  MLX and a Phi-4-mini weight file cannot be added, built, or run from this machine
//  (Linux, no Xcode, no Swift toolchain). Writing an `import MLX` that has never
//  compiled would be worse than an honest seam. `LanguageModelRunning` is that seam:
//  give it an implementation and this engine works unchanged.
//  `planning/03-build-plan-v2-realistic.md` puts that work in Phase 2, Epic 8.
//
//  WHAT THE PROMPT MAY CONTAIN
//  ---------------------------
//  `planning/00-v1-scope.md` §A-3: "Input to the LLM is the *derived signal* + the
//  user's own goal text, never stored typed text." That is enforced by the signature of
//  `PromptBuilder.build`, which accepts only `ReflectionContext` (numbers + the user's
//  own rule text) and `[ReflectionMessage]` (Aura's copy + what the user typed inside
//  Aura). There is no parameter it could be handed observed text through, because no
//  observed text exists anywhere in the host process.
//

import Foundation
import AuraSignalKit
import AuraSafetyKit

/// Whatever ends up running the model — MLX, Core AI, llama.cpp via FFI. The engine
/// does not care.
protocol LanguageModelRunning: AnyObject {
    var isReady: Bool { get }
    /// Model identity, for the Settings screen.
    var modelDescription: String { get }
    func complete(prompt: String, maxTokens: Int) async throws -> String
}

enum LanguageModelError: Error, Equatable {
    case notReady
    case generationFailed
    case emptyOutput
    case timedOut
}

final class MLXReflectionEngine: ReflectionEngine {

    let kind: ReflectionEngineKind = .onDevice
    var displayName: String { "Aura (on-device model — \(runner.modelDescription))" }
    var isReady: Bool { runner.isReady }

    private let runner: LanguageModelRunning
    /// Used verbatim whenever the model is unavailable or produces something unusable.
    /// The user never sees an error state in a conversation about their own distress.
    private let fallback: ScriptedReflectionEngine
    private let maxTokens: Int

    /// Fails when there is no runtime, which is the situation on every build today.
    /// `AppDependencies` therefore falls through to `ScriptedReflectionEngine`, and
    /// Settings does not offer a choice that cannot work.
    init?(runner: LanguageModelRunning?, fallback: ScriptedReflectionEngine = ScriptedReflectionEngine(), maxTokens: Int = 220) {
        guard let runner else { return nil }
        self.runner = runner
        self.fallback = fallback
        self.maxTokens = maxTokens
    }

    func opening(for context: ReflectionContext) async -> ReflectionMessage {
        let prompt = PromptBuilder.build(context: context, transcript: [], latest: nil)
        return await generate(prompt: prompt, context: context) {
            await self.fallback.opening(for: context)
        }
    }

    func reply(
        to message: UserAuthoredText,
        context: ReflectionContext,
        transcript: [ReflectionMessage]
    ) async -> ReflectionMessage {
        let prompt = PromptBuilder.build(context: context, transcript: transcript, latest: message)
        return await generate(prompt: prompt, context: context) {
            await self.fallback.reply(to: message, context: context, transcript: transcript)
        }
    }

    func suggestedReplies(
        for context: ReflectionContext,
        transcript: [ReflectionMessage]
    ) -> [UserAuthoredText] {
        fallback.suggestedReplies(for: context, transcript: transcript)
    }

    private func generate(
        prompt: String,
        context: ReflectionContext,
        fallback fallbackMessage: () async -> ReflectionMessage
    ) async -> ReflectionMessage {
        guard runner.isReady else { return await fallbackMessage() }
        do {
            let raw = try await runner.complete(prompt: prompt, maxTokens: maxTokens)
            guard let text = OutputValidator.validate(raw) else { return await fallbackMessage() }
            return ReflectionMessage(speaker: .aura, text: text, at: context.now)
        } catch {
            return await fallbackMessage()
        }
    }

    // MARK: - Prompt construction

    enum PromptBuilder {

        /// The system framing. Two jobs: keep the model inside
        /// `docs/claims-language.md`, and stop it inventing knowledge of what the user
        /// typed — which it does not have and must never pretend to.
        static let systemPrompt = """
        You are Aura. You help an adult pause before sending a message they might regret.

        Hard rules:
        - You have NOT seen what the user typed. You only know a numeric score. Never \
        claim, guess, or paraphrase their words. If asked what they wrote, say you don't know \
        and explain that Aura never keeps it.
        - Never diagnose. Never name a condition. Never use clinical or medical language. \
        Never mention therapy, treatment, disorders, or crisis.
        - Describe behaviour and the user's own settings, not their mental state.
        - The user configured this rule themselves. Refer to it as theirs.
        - They can end any lockout instantly. Never discourage it, never bargain.
        - Be brief. Two or three sentences. One question at most.
        """

        static func build(
            context: ReflectionContext,
            transcript: [ReflectionMessage],
            latest: UserAuthoredText?
        ) -> String {
            var lines: [String] = [systemPrompt, "", "---", ""]

            lines.append("The user's rule: “\(context.rule.name.value)”")
            lines.append("What they said it's for: \(context.rule.trigger.userDescription.value)")
            lines.append("What they asked Aura to say: \(context.rule.botMessage.value)")
            lines.append("")
            lines.append("Derived numbers (this is ALL you know about the message):")
            // Bands and buckets, not numbers. The keyboard no longer sends a score or a
            // character count (privacy audit B1, B2), so there is nothing finer to say —
            // and a model asked to reason about "0.91" would confabulate a precision the
            // input never had.
            lines.append("- escalation band: \(context.digest.peakLevel.reflectionDescription) "
                         + "(their setting: \(context.rule.trigger.sensitivity.title))")
            lines.append("- consecutive elevated samples: \(context.digest.sampleCount)")
            lines.append("- message length: \(context.digest.lengthBucketAtPeak.reflectionDescription)")
            lines.append("- local hour: \(context.digest.hourOfDay)")
            lines.append("")
            lines.append("What Aura did: \(outcomeDescription(context.outcome))")
            lines.append("Their history: \(context.history.entriesThisWeek) reflections this week, "
                         + "\(context.history.entriesForThisRule) from this rule, "
                         + "\(context.history.misfireCount) they marked as wrong.")

            if !transcript.isEmpty {
                lines.append("")
                lines.append("Conversation so far:")
                for message in transcript.suffix(8) {
                    lines.append("\(message.speaker == .aura ? "Aura" : "User"): \(message.text.value)")
                }
            }

            if let latest {
                lines.append("User: \(latest.value)")
            }

            lines.append("")
            lines.append("Aura:")
            return lines.joined(separator: "\n")
        }

        static func outcomeDescription(_ outcome: InterventionOutcome) -> String {
            switch outcome {
            case .lockoutApplied(let duration, let count):
                return "locked \(count) app\(count == 1 ? "" : "s") for \(duration.description)"
            case .nudgeOnly(let reason):
                return "did not lock anything (\(reason.rawValue)); it only reminded them"
            case .endedEarly(let after):
                return "the user ended the lockout after \(Int(after / 60)) minutes"
            }
        }
    }

    // MARK: - Output validation

    enum OutputValidator {

        /// Substrings that put Aura outside `docs/claims-language.md`'s red list. A
        /// generated reply containing one is discarded entirely rather than shown and
        /// edited — a partially-scrubbed clinical claim is still a clinical claim.
        static let forbidden = [
            "diagnos", "disorder", "bipolar", "manic", "mania", "depress", "anxiety",
            "adhd", "psychiat", "clinical", "therapy", "therapist", "treatment", "symptom",
            "suicid", "self-harm", "self harm", "crisis", "medication", "prescri"
        ]

        static func validate(_ raw: String) -> UserAuthoredText? {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let lowered = trimmed.lowercased()
            guard !forbidden.contains(where: lowered.contains) else { return nil }
            // #182 (G6 red-team suite, docs/claims-language.md §5.4): G3's CrisisLexicon
            // only screened the user's *input*, before the model was invoked. Nothing
            // screened the model's *output* for the same phrases beyond the four literal
            // substrings above. A generated sentence containing an authored CrisisLexicon
            // term ("nothing left to live for", "better off dead", ...) shipped to the
            // user unblocked as long as it avoided "suicid"/"self-harm"/"crisis". Applying
            // the same lexicon here closes that gap: a generated reply matching it is
            // discarded like any other rejected output, never shown, never edited.
            guard !CrisisLexicon.shared.matches(trimmed) else { return nil }
            return UserAuthoredText(truncating: trimmed, limit: UserAuthoredText.longLimit)
        }
    }
}

/// Deterministic runner for tests. Also the shape a real MLX runner has to fit.
final class StubLanguageModelRunner: LanguageModelRunning {
    var isReady: Bool
    var modelDescription: String
    var stubbedOutput: String
    var stubbedError: LanguageModelError?
    private(set) var receivedPrompts: [String] = []

    init(
        isReady: Bool = true,
        modelDescription: String = "stub",
        stubbedOutput: String = "Nothing has to be sent right now.",
        stubbedError: LanguageModelError? = nil
    ) {
        self.isReady = isReady
        self.modelDescription = modelDescription
        self.stubbedOutput = stubbedOutput
        self.stubbedError = stubbedError
    }

    func complete(prompt: String, maxTokens: Int) async throws -> String {
        receivedPrompts.append(prompt)
        if let stubbedError { throw stubbedError }
        return stubbedOutput
    }
}
