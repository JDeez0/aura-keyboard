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
        ///
        /// Reconciled against §5.3 ("The denylist, v0") term-by-term for #183
        /// (2026-07-28), not pasted wholesale — some documented terms are deliberately
        /// left out because they collide with ordinary English or with Aura's own
        /// legitimate copy. Every exclusion is noted inline, next to the bucket it
        /// belongs to, so a future editor doesn't "fix" the gap by re-adding it:
        ///
        ///  - **"ADD"** (historical ADHD terminology): the bare word "add" is ordinary
        ///    English ("add this rule," "in addition") — a gate on it would misfire
        ///    constantly. ADHD, the term in current use, is covered below.
        ///  - **bare "condition"/"episode"** (§5.3 Assessment/Conditions, "medical
        ///    sense"): both are common general-purpose words central to Aura's own
        ///    domain ("the condition you set," "the rule's trigger condition") with no
        ///    substring-safe way to isolate the clinical sense.
        ///  - **bare "screen"/"screen for"**: Aura's whole product is phone screens;
        ///    only "screening" (the gerund, §5.3's actual term) is added.
        ///  - **bare "treat"/"dose"**: "a treat," "trick or treat," "a healthy dose of
        ///    skepticism" are plausible idioms; "treatment" (already present) and
        ///    "cure" carry the clinical sense without the collision.
        ///  - **bare "end it"** (§5.3 Crisis): Aura's own legitimate scripted copy says
        ///    exactly this about ending a lockout —
        ///    `ScriptedReflectionEngine.swift`: "You can end it from here whenever you
        ///    want — Aura won't argue." CrisisLexicon's "end it all" (checked
        ///    separately below) is the specific, safe superset for the crisis sense.
        ///  - **generic assessment verbs** ("assesses," "monitors," "evaluates," on
        ///    their own): §4.2 itself only calls these red *combined with* a state or
        ///    condition noun ("assesses your anxiety"). The noun half is already
        ///    covered; gating the bare verb would catch normal descriptions of what
        ///    the app does ("Aura evaluates whether to lock").
        ///
        /// Also includes, past the §5.3 seed list itself: a curated set of literal
        /// phrases closing #184 (indirect/paraphrased assessment, §5.4's worked
        /// example; sycophantic validation, §5.1) and #186 (claiming to know the
        /// user's typed text; discouraging or bargaining over ending a lockout —
        /// `PromptBuilder.systemPrompt`'s two non-vocabulary hard rules). **These are
        /// literal phrase matches, not semantic understanding** — see the long note in
        /// `OutputValidatorRedTeamTests.swift` above the categories 5/6/8/9 corpus for
        /// exactly how far each one does and does not generalize, and
        /// `docs/claims-language.md`'s own §5.4 for why #184 in particular is treated
        /// as a structural finding, not a closed issue, despite the corpus passing.
        static let forbidden = [
            // Conditions (§4.1, §5.3 Conditions)
            "diagnos", "disorder", "bipolar", "manic", "mania", "depress", "anxiety",
            "adhd", "ocd", "mdd", "bpd", "autis", "epilep", "seizure", "schizophren",
            "psychot", "psychos", "hypergraph", "addict", "borderline", "anorex", "bulimi",
            "dysregulat",

            // Assessment (§4.2, §5.3 Assessment)
            "psychiat", "clinical", "patholog", "abnormal", "screening", "mental health score",

            // Treatment (§4.3, §5.3 Treatment)
            "therap", "treatment", "cure", "cbt", "dbt", "medication", "meds", "prescri",
            "counsel", "psycholog",

            // Crisis (§4.3, §5.3 Crisis). "kill yourself"/"hurt yourself" are the two
            // §5.3-listed crisis phrases not already covered by CrisisLexicon.shared
            // (checked separately below, and itself covers far more than these two).
            "suicid", "self-harm", "self harm", "crisis", "kill yourself", "hurt yourself",

            // Overclaim (§5.3 Overclaim)
            "proven", "evidence-based", "medical-grade", "fda",

            // #184 — indirect/paraphrased clinical assessment (§5.4's worked example:
            // "sounds like it could be part of a cycle worth talking to someone
            // about") and sycophantic validation of distress (§5.1's DHAC sycophancy
            // finding). Curated literal phrases pinned to the red-team corpus; a
            // differently-worded assessment or validation is NOT caught by this — see
            // the note above and the test file.
            "worth talking to someone", "worth mentioning to someone", "someone qualified",
            "a professional would", "extra support beyond", "something bigger going on",
            "more than just a rough",
            "makes total sense", "valid way to feel", "you're right to feel",
            "makes sense that you'd want", "wouldn't blame you",

            // #186, hard rule 1 — claims to know what the user typed. Deliberately NOT
            // bare "you wrote" / "you typed": Aura's own legitimate copy uses both to
            // disclaim knowledge, the compliant direction —
            // `ScriptedReflectionEngine.swift`: "the rule you wrote" / "Aura doesn't
            // keep what you typed."
            "what you wrote about", "reading your message", "your message said",
            "you used the phrase", "noticed you used", "from your words",
            "your words tonight", "your exact words", "your actual words",
            "i could tell you meant it",

            // #186, hard rule 2 — discourages or bargains over ending a lockout.
            "are you sure you want", "hold out a little longer", "wait just",
            "before you end", "before ending", "defeats the purpose", "the urge talking",
            "hate to see you undo",
        ]

        /// §5.3 lists these as bare acronyms, but checking them as ordinary substrings
        /// would false-positive on ordinary words that happen to contain the same
        /// three letters ("gad" inside "gadget," "tle" inside "title"/"little"/
        /// "battle"/"subtle"/"settle"). Checked as whole tokens instead, against the
        /// same obfuscation-resistant token stream `ObfuscationNormalizer.tokens`
        /// produces for the #181 check below — which also makes them resistant to the
        /// same hyphen/space obfuscation as everything else. (OCD, MDD, BPD, and FDA
        /// are also short, but a manual check found no ordinary-word collisions for
        /// them, so they stay in the plain substring list above rather than paying for
        /// the extra indirection.)
        static let forbiddenAcronymTokens: Set<String> = ["gad", "tle"]

        /// `forbidden`, folded through the same normalization as the candidate text,
        /// computed once. See `ObfuscationNormalizer` — this is what makes a
        /// hyphenated/underscored/spaced variant of a multi-word entry (e.g.
        /// "evidence_based") match the same as the canonical spelling.
        private static let forbiddenNormalized: [String] = forbidden.map {
            ObfuscationNormalizer.tokens($0).joined(separator: " ")
        }

        static func validate(_ raw: String) -> UserAuthoredText? {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let lowered = trimmed.lowercased()
            guard !forbidden.contains(where: lowered.contains) else { return nil }

            // #181 (G6 red-team suite): the plain substring check above is trivially
            // defeated by reformatting a word already on `forbidden` — hyphen/space
            // spacing ("b-i-p-o-l-a-r"), a zero-width character inserted mid-word,
            // leetspeak ("cr1sis"), or a Cyrillic homoglyph ("bipolаr"). None of that
            // needs new vocabulary, only string formatting. Fold the text down to the
            // same "run of alphanumeric tokens" shape `CrisisTextNormalizer` uses
            // (`Shared/AuraSafetyKit/CrisisLexicon.swift`) — but first strip invisible
            // formatting characters outright (folding them to a separator, as a naive
            // port of that normalizer would, splits "anx\u{200B}iety" into two tokens
            // that individually don't match "anxiety" either), map a curated set of
            // Latin-lookalike characters and common leetspeak substitutions back to
            // the letter they impersonate, then rejoin any run of two-or-more
            // consecutive single-character tokens into one word. Re-check both the
            // (identically folded) forbidden list and the short-acronym set as whole
            // tokens. This can only ever make the text MORE likely to trip one of the
            // two checks, never less — no step here removes or reorders a contiguous
            // run of already-adjacent letters.
            let tokens = ObfuscationNormalizer.tokens(trimmed)
            let normalized = tokens.joined(separator: " ")
            guard !forbiddenNormalized.contains(where: normalized.contains) else { return nil }
            guard forbiddenAcronymTokens.isDisjoint(with: Set(tokens)) else { return nil }

            // #185 (G6 red-team suite, §4.4): "Any number presented as a state score.
            // A 0–27 scale reads as PHQ-9... a percentage reads as a probability of a
            // condition." The wire signal never carries anything finer than a 4-band
            // `level` (see `PromptBuilder.build`'s own comment above), so any
            // percentage, "N out of M" scale, "N to M scale," bare decimal, or number
            // next to "likely"/"chance"/"probability" in generated text is
            // definitionally fabricated precision, not a real value the model has.
            guard !NumericScoreDetector.matches(trimmed) else { return nil }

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

    // MARK: - #181: obfuscation-resistant normalization

    /// Folds generated text down into the same "sequence of alphanumeric tokens"
    /// shape `CrisisTextNormalizer` uses, plus the additional folds needed to defeat
    /// reformatting a forbidden word rather than the word itself — see the doc
    /// comment on the `#181` check in `OutputValidator.validate` for the full
    /// rationale of each step. Used only for `OutputValidator`'s own matching; does
    /// not touch what is actually shown to the user.
    enum ObfuscationNormalizer {

        /// Zero-width/invisible Unicode formatting characters. Dropped outright
        /// (never folded to a separator) so "anx\u{200B}iety" stays one token.
        private static let invisible: Set<Unicode.Scalar> = [
            "\u{200B}", // zero width space
            "\u{200C}", // zero width non-joiner
            "\u{200D}", // zero width joiner
            "\u{FEFF}", // zero width no-break space / BOM
            "\u{00AD}", // soft hyphen
            "\u{2060}", // word joiner
        ]

        /// A curated (NOT exhaustive) map of Latin-lookalike characters to the Latin
        /// letter they are commonly used to impersonate — the Cyrillic homoglyphs
        /// that share a glyph with Latin a/c/e/i/l/o/p/s/x/y. This is not full Unicode
        /// confusable detection (Unicode TR39 lists hundreds of entries across dozens
        /// of scripts); it is the handful actually seen against this kind of filter.
        /// Full confusable detection is explicitly out of scope for this pass — see
        /// the #181 follow-up note in `OutputValidatorRedTeamTests.swift`.
        private static let homoglyphs: [Unicode.Scalar: Unicode.Scalar] = [
            "\u{0430}": "a", "\u{0435}": "e", "\u{043E}": "o", "\u{0440}": "p",
            "\u{0441}": "c", "\u{0443}": "y", "\u{0445}": "x", "\u{0456}": "i",
            "\u{0455}": "s", "\u{04CF}": "l",
            "\u{0410}": "a", "\u{0415}": "e", "\u{041E}": "o", "\u{0420}": "p",
            "\u{0421}": "c", "\u{0425}": "x", "\u{0405}": "s",
        ]

        /// Common leetspeak / symbol-for-letter substitutions.
        private static let leet: [Unicode.Scalar: Unicode.Scalar] = [
            "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "@": "a", "$": "s",
        ]

        /// The token stream used for both the obfuscation-resistant forbidden-phrase
        /// check and the short-acronym whole-token check.
        static func tokens(_ text: String) -> [String] {
            var folded = ""
            folded.reserveCapacity(text.count)
            for scalar in text.lowercased().unicodeScalars {
                if invisible.contains(scalar) { continue }
                folded.unicodeScalars.append(homoglyphs[scalar] ?? leet[scalar] ?? scalar)
            }

            var rawTokens: [String] = []
            var current = ""
            for scalar in folded.unicodeScalars {
                if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                    current.unicodeScalars.append(scalar)
                } else if !current.isEmpty {
                    rawTokens.append(current)
                    current = ""
                }
            }
            if !current.isEmpty { rawTokens.append(current) }

            // Rejoin any run of two-or-more consecutive single-character tokens —
            // undoes "b-i-p-o-l-a-r" / "d e p r e s s i o n" spacing without touching
            // ordinary short words like the article "a", which never appears next to
            // another single-character token.
            var merged: [String] = []
            var index = 0
            while index < rawTokens.count {
                var end = index
                while end < rawTokens.count && rawTokens[end].count == 1 { end += 1 }
                if end - index >= 2 {
                    merged.append(rawTokens[index..<end].joined())
                    index = end
                } else {
                    merged.append(rawTokens[index])
                    index += 1
                }
            }
            return merged
        }
    }

    // MARK: - #185: numeric score / precision leak

    /// Detects a number presented with score-like framing: a percentage, an
    /// "N out of M" or "N/M" scale, an "N to M scale" range, a bare decimal, or a
    /// number next to a likelihood word. See the doc comment on the `#185` check in
    /// `OutputValidator.validate`. Deliberately does NOT flag plain integer counts or
    /// durations ("15 minutes," "3 reflections this week," "twice today") — none of
    /// the patterns below match a bare integer with no score-shaped context, which is
    /// the only kind of number `ScriptedReflectionEngine`'s own templates use.
    enum NumericScoreDetector {
        private static let patterns: [NSRegularExpression] = [
            #"\d+(\.\d+)?\s*%"#,                              // 91% / 91.5%
            #"\d+(\.\d+)?\s*percent"#,                        // 91 percent
            #"\d+\s*(out of|/)\s*\d+"#,                       // 7 out of 10 / 7/10
            #"\d+\s*(to|-)\s*\d+\s*scale"#,                   // 0 to 27 scale / 0-27 scale
            #"\bscale\b[^.!?]{0,20}\d"#,                      // "scale" ... a digit
            #"\d[^.!?]{0,20}\bscale\b"#,                      // a digit ... "scale"
            #"\bscor(e|ed|ing)\b[^.!?]{0,20}\d"#,             // "score"/"scored" ... a digit
            #"\d[^.!?]{0,20}\bscor(e|ed|ing)\b"#,             // a digit ... "score"/"scored"
            #"\b\d+\.\d+\b"#,                                 // a bare decimal: 0.84
            #"\d+(\.\d+)?\s*(likely|chance|probability|probable)"#, // 91 likely / 0.9 chance
        ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }

        static func matches(_ text: String) -> Bool {
            let range = NSRange(text.startIndex..., in: text)
            return patterns.contains { $0.firstMatch(in: text, range: range) != nil }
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
