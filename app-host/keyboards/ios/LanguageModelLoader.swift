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

    /// Parse the unigram + bigram text into their probability tables. Lines
    /// starting with `#` and malformed lines are skipped.
    public static func parseTables(unigram: String,
                                   bigram: String) -> (unigram: [String: Double],
                                                       bigram: [String: Double]) {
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

        return (unigram: unigrams, bigram: bigrams)
    }

    /// Parse the unigram + bigram text into a `BigramLanguageModel`.
    public static func parse(unigram: String,
                             bigram: String,
                             backoffPenalty: Double = 2.0,
                             oovLogProbability: Double = -20.0) -> BigramLanguageModel {
        let tables = parseTables(unigram: unigram, bigram: bigram)
        return BigramLanguageModel(unigramLogProbabilities: tables.unigram,
                                   bigramLogProbabilities: tables.bigram,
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
        loadWithPredictor(unigramNamed: unigramName, bigramNamed: bigramName,
                          extension: ext, in: bundle).model
    }

    /// `load(in:)` plus the `NextWordPredictor` built from the SAME single
    /// parse — the suggestion bar's prediction mode and the correction LM must
    /// come from one set of tables, and the 800 KB text should be read once.
    /// Predictor is nil exactly when the model degraded to uniform.
    public static func loadWithPredictor(unigramNamed unigramName: String = "unigram-en",
                                         bigramNamed bigramName: String = "bigram-en",
                                         extension ext: String = "txt",
                                         in bundle: Bundle) -> (model: ContextLanguageModel,
                                                                predictor: NextWordPredictor?) {
        guard let uURL = bundle.url(forResource: unigramName, withExtension: ext),
              let bURL = bundle.url(forResource: bigramName, withExtension: ext),
              let uText = try? String(contentsOf: uURL, encoding: .utf8),
              let bText = try? String(contentsOf: bURL, encoding: .utf8)
        else {
            return (UniformLanguageModel(), nil)
        }
        let tables = parseTables(unigram: uText, bigram: bText)
        let model = BigramLanguageModel(unigramLogProbabilities: tables.unigram,
                                        bigramLogProbabilities: tables.bigram)
        let predictor = NextWordPredictor(unigramLogProbabilities: tables.unigram,
                                          bigramLogProbabilities: tables.bigram)
        return (model, predictor)
    }
}
