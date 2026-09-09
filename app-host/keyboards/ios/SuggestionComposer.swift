//
//  SuggestionComposer.swift
//  AuraKeyboard
//
//  Turns decoder output into the 3-slot suggestion bar, in the two modes the
//  big keyboards use (docs/research/suggestion-bar-and-next-word-prediction.md):
//
//  CORRECTION (cursor mid-word):
//    left  = the literal in quotes — the always-available escape hatch
//    center = what SPACE WILL DO, bold when it will auto-apply — the bar is an
//             honest preview of the commit, driven by the same ranked decision
//    right = the runner-up candidate or a completion
//
//  PREDICTION (at a word boundary):
//    left  = revert chip (the pre-correction literal, only right after an
//            automatic correction — tap restores it; doubles as the subtle
//            "a correction just happened" signal)
//    center/right = most likely next words
//
//  PURE SWIFT — no UIKit. Testable on Linux.
//

import Foundation

public enum SuggestionComposer {

    /// The bar during typing. `ranked` is `TapAwareCorrector.rankedDecide`'s
    /// ordering (cheapest first, includes the literal); `commitTarget` is what
    /// space would actually replace the word with (`barCommitTarget`), nil when
    /// space will leave it alone. `completions` fill any remaining slot.
    public static func correctionBar(literal: String,
                                     commitTarget: String?,
                                     ranked: [WordCorrectionDecider.RankedCandidate],
                                     completions: [String],
                                     literalIsKnownWord: Bool = false,
                                     contraction: String? = nil,
                                     limit: Int = 3) -> [Suggestion] {
        guard !literal.isEmpty, limit > 0 else { return [] }
        // A REAL word the user typed leads the bar as itself, plain — quotes
        // are the "unknown word, tap to keep" affordance and would wrongly
        // mark a valid word as suspect (founder rule, 2026-08-13). Similar
        // words may follow; they never come first.
        let literalKind: Suggestion.Kind = literalIsKnownWord ? .prediction : .literal
        var result: [Suggestion] = [Suggestion(text: literal, kind: literalKind)]
        var used: Set<String> = [literal.lowercased()]

        func append(_ text: String, kind: Suggestion.Kind, isDefault: Bool = false) {
            let key = text.lowercased()
            guard !used.contains(key), result.count < limit else { return }
            used.insert(key)
            result.append(Suggestion(text: matchCase(of: literal, to: text),
                                     kind: kind, isDefault: isDefault))
        }

        // Center: the commit preview, bold. The user's eye learns one rule —
        // "the bold word is what space gives me".
        if let target = commitTarget {
            append(target, kind: .correction, isDefault: true)
        }
        // Remaining slots: runners-up by fused cost, then prefix completions.
        for candidate in ranked where candidate.word.lowercased() != literal.lowercased() {
            append(candidate.word, kind: .correction)
        }
        for completion in completions {
            append(completion, kind: .completion)
        }
        // The contraction counterpart of a validly-typed word ("were" ->
        // "we're", "its" -> "it's") as a one-tap suggestion, only if a slot
        // remains. NEVER the default and never a completion of the typed
        // spelling — "were" does not prefix-match "we're", so the bar would
        // otherwise never show it (see `apostropheRestoration` for the OOV
        // auto-restore counterpart, which this must not double with).
        if let contraction {
            append(contraction, kind: .correction)
        }
        return result
    }

    /// The bar at a word boundary. `revertLiteral` is non-nil only immediately
    /// after an automatic correction.
    public static func predictionBar(predictions: [String],
                                     revertLiteral: String? = nil,
                                     capitalized: Bool = false,
                                     limit: Int = 3) -> [Suggestion] {
        guard limit > 0 else { return [] }
        var result: [Suggestion] = []
        var used: Set<String> = []
        if let literal = revertLiteral, !literal.isEmpty {
            result.append(Suggestion(text: literal, kind: .revertCorrection))
            used.insert(literal.lowercased())
        }
        for word in predictions {
            guard !used.contains(word.lowercased()), result.count < limit else { break }
            used.insert(word.lowercased())
            let text = capitalized ? word.prefix(1).uppercased() + word.dropFirst() : word
            result.append(Suggestion(text: text, kind: .prediction))
        }
        return result
    }

    /// Left context for PREDICTION mode, derived from the text before the
    /// cursor: which word conditions the bigram, and whether the next word
    /// starts a sentence (→ capitalize the offered predictions).
    public struct PredictionContext: Equatable, Sendable {
        public let previousWord: String?
        public let capitalized: Bool

        public static func derive(from precedingText: String) -> PredictionContext {
            let trimmed = precedingText.reversed().drop { $0 == " " || $0 == "\n" || $0 == "\t" }
            guard let last = trimmed.first else {
                return PredictionContext(previousWord: nil, capitalized: true)
            }
            // A sentence boundary resets the bigram context — "went." tells us
            // nothing about the next sentence's first word — and wants a capital.
            if last == "." || last == "!" || last == "?" {
                return PredictionContext(previousWord: nil, capitalized: true)
            }
            let tokens = precedingText.split { !$0.isLetter && $0 != "'" }
            return PredictionContext(previousWord: tokens.last.map(String.init),
                                     capitalized: false)
        }
    }

    /// Mirror the literal's typed casing onto a candidate: all-caps stays
    /// all-caps, a leading capital is kept. (Same behaviour as
    /// `LexiconSuggestionEngine.matchCase`, here so this file stays standalone.)
    static func matchCase(of literal: String, to candidate: String) -> String {
        guard let first = literal.first else { return candidate }
        if literal.count > 1, literal == literal.uppercased(), literal != literal.lowercased() {
            return candidate.uppercased()
        }
        if first.isUppercase {
            return candidate.prefix(1).uppercased() + candidate.dropFirst()
        }
        return candidate
    }
}
