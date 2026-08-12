//
//  LanguageModelLoader.swift
//  AuraKeyboard
//
//  Loads the bundled context language-model data — a unigram log-probability
//  table and a bigram conditional-log-probability table — into a
//  `BigramLanguageModel`. This is the context signal that makes all-length,
//  short-word correction safe (docs/research/autocorrect-context-policy.md):
//  "how are" is a known bigram, "his are" is not, so context can pick "how" for
//  the typo "hiw" without ever flipping the validly-typed word "his".
//
//  Data source: the MIT SymSpell en-80k / bigram dictionaries (SCOWL + Google
//  Books Ngram derived), pruned to the shipped 10k vocab (see
//  docs/research/autocorrect-build-vs-buy.md — open-source, no purchase). The
//  files are plain text:
//    unigram-en.txt : `word<TAB>logProb`
//    bigram-en.txt  : `prev<TAB>word<TAB>logProb(word|prev)`
//
//  PURE parse — no UIKit; testable on Linux. `load(in:)` reads the bundled
//  resources at runtime and degrades to a spatial-only `UniformLanguageModel`
//  on any failure (a missing model must never break typing).
//

import Foundation

public enum LanguageModelLoader {

    /// Parse the unigram + bigram text into a `BigramLanguageModel`. Lines
    /// starting with `#` and malformed lines are skipped.
    public static func parse(unigram: String,
                             bigram: String,
                             backoffPenalty: Double = 2.0,
                             oovLogProbability: Double = -20.0) -> BigramLanguageModel {
        var unigrams: [String: Double] = [:]
        unigrams.reserveCapacity(12_000)
        unigram.enumerateLines { line, _ in
            guard !line.hasPrefix("#") else { return }
            let parts = line.split(separator: "\t", omittingEmptySubsequences: true)
            guard parts.count == 2, let lp = Double(parts[1]) else { return }
            unigrams[String(parts[0]).lowercased()] = lp
        }

        var bigrams: [String: Double] = [:]
        bigrams.reserveCapacity(70_000)
        bigram.enumerateLines { line, _ in
            guard !line.hasPrefix("#") else { return }
            let parts = line.split(separator: "\t", omittingEmptySubsequences: true)
            guard parts.count == 3, let lp = Double(parts[2]) else { return }
            bigrams[BigramLanguageModel.key(String(parts[0]).lowercased(),
                                            String(parts[1]).lowercased())] = lp
        }

        return BigramLanguageModel(unigramLogProbabilities: unigrams,
                                   bigramLogProbabilities: bigrams,
                                   backoffPenalty: backoffPenalty,
                                   oovLogProbability: oovLogProbability)
    }

    /// Load `unigram-en.txt` + `bigram-en.txt` from a bundle. Returns a
    /// `UniformLanguageModel` (spatial-only, context off) on any failure — a
    /// missing model degrades correction quality but must never prevent typing.
    public static func load(unigramNamed unigramName: String = "unigram-en",
                            bigramNamed bigramName: String = "bigram-en",
                            extension ext: String = "txt",
                            in bundle: Bundle) -> ContextLanguageModel {
        guard let uURL = bundle.url(forResource: unigramName, withExtension: ext),
              let bURL = bundle.url(forResource: bigramName, withExtension: ext),
              let uText = try? String(contentsOf: uURL, encoding: .utf8),
              let bText = try? String(contentsOf: bURL, encoding: .utf8)
        else {
            return UniformLanguageModel()
        }
        return parse(unigram: uText, bigram: bText)
    }
}
