//
//  SpatialDecoderHarnessTests.swift
//  AuraKeyboardTests
//
//  The first slice of autocorrect step 0 — the offline evaluation harness
//  (docs/research/autocorrect-master-plan.md). It synthesizes realistic typing
//  by sampling each tap from the key's own Gaussian (the same model the decoder
//  scores against), runs the spatial word scorer over a candidate vocabulary,
//  and measures top-1 recovery accuracy at a given noise level.
//
//  This does two jobs: (1) it proves the scorer actually recovers the intended
//  word under fat-finger noise, not just on exact center taps; (2) it is the
//  tuning/regression loop every later step (LM fusion, neural rescoring,
//  personalization) will extend with more corpora and metrics. It uses a
//  SEEDED PRNG so the accuracy numbers are deterministic and the test is stable.
//
//  Not yet here (later step-0 growth): real corpora (Enron Mobile / Vertanen–
//  MacKenzie phrase sets), cognitive-error injection (spell-errors.txt), the
//  language-model term, and the full metric panel (CER/WER/KSPC/false-correction
//  rate). This is the scaffold and the first metric.
//

import XCTest
@testable import AuraKeyboard

final class SpatialDecoderHarnessTests: XCTestCase {

    // A deterministic linear-congruential PRNG + Box–Muller normal sampler, so
    // the synthesized taps (and thus the measured accuracy) are reproducible.
    private struct SeededGaussian {
        private var state: UInt64
        init(seed: UInt64) { state = seed &* 2862933555777941757 &+ 3037000493 }
        private mutating func nextUnit() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            // top 53 bits → [0,1)
            return Double(state >> 11) * (1.0 / 9007199254740992.0)
        }
        /// One sample from N(mean, sd²).
        mutating func sample(mean: Double, sd: Double) -> Double {
            let u1 = Swift.max(nextUnit(), 1e-12)
            let u2 = nextUnit()
            let z = (-2.0 * Foundation.log(u1)).squareRoot() * Foundation.cos(2.0 * .pi * u2)
            return mean + sd * z
        }
    }

    // A standard 3-row QWERTY geometry: 10/9/7 keys, ~26pt-wide × 42pt-tall keys
    // abutting horizontally, rows stacked with a small gap. Enough to exercise
    // realistic adjacency (u/i/o, a/s/d, etc.).
    private func qwerty() -> (SpatialWordScorer.Keyboard, [Character: LayoutRect]) {
        let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        let keyW = 26.0, keyH = 42.0, rowGap = 8.0
        var frames: [Character: LayoutRect] = [:]
        for (r, row) in rows.enumerated() {
            let letters = Array(row)
            // Center each row.
            let rowWidth = Double(letters.count) * keyW
            let startX = (10.0 * keyW - rowWidth) / 2
            let y = Double(r) * (keyH + rowGap)
            for (i, ch) in letters.enumerated() {
                frames[ch] = LayoutRect(x: startX + Double(i) * keyW, y: y, width: keyW, height: keyH)
            }
        }
        return (SpatialWordScorer.Keyboard(keyFrames: frames), frames)
    }

    /// Synthesize the taps a user would make aiming for `word`, sampling each tap
    /// from the target key's Gaussian at the given noise scale (1.0 = the touch
    /// model's own spread; higher = sloppier typing).
    private func synthesizeTaps(for word: String,
                                frames: [Character: LayoutRect],
                                noise: Double,
                                rng: inout SeededGaussian) -> [TouchDecoder.Point] {
        word.compactMap { ch -> TouchDecoder.Point? in
            guard let f = frames[Character(ch.lowercased())] else { return nil }
            // Spread proportional to key size × noise, roughly the model's sd.
            let sdX = (f.width * 0.28) * noise
            let sdY = (f.height * 0.28) * noise
            return (x: rng.sample(mean: f.x + f.width / 2, sd: sdX),
                    y: rng.sample(mean: f.y + f.height / 2, sd: sdY))
        }
    }

    private let vocabulary = [
        "the", "and", "you", "that", "was", "for", "are", "with", "his", "they",
        "this", "have", "from", "one", "had", "word", "but", "not", "what", "all",
        "were", "when", "your", "said", "there", "use", "each", "which", "she",
        "how", "their", "will", "other", "about", "out", "many", "then", "them",
        "hello", "world", "keyboard", "typing", "cursor", "correct", "little"
    ]

    /// Top-1 recovery accuracy: for each vocabulary word, synthesize noisy taps
    /// and check the scorer ranks the true word first among the whole vocabulary.
    private func topOneAccuracy(noise: Double, seed: UInt64) -> Double {
        let (keyboard, frames) = qwerty()
        var rng = SeededGaussian(seed: seed)
        var correct = 0
        for word in vocabulary {
            let taps = synthesizeTaps(for: word, frames: frames, noise: noise, rng: &rng)
            let ranked = SpatialWordScorer.rank(vocabulary, taps: taps, keyboard: keyboard)
            if ranked.first?.word == word { correct += 1 }
        }
        return Double(correct) / Double(vocabulary.count)
    }

    func testRecoversWordsAtLowNoise() {
        // At the model's own spread, the spatial scorer alone (no language model
        // yet) should recover nearly every word.
        let acc = topOneAccuracy(noise: 1.0, seed: 0xA11CE)
        XCTAssertGreaterThan(acc, 0.9, "low-noise top-1 accuracy was \(acc)")
    }

    func testDegradesGracefullyAtHighNoise() {
        // Sloppier typing lowers accuracy but should not collapse — this is the
        // regime where the language model (next step) earns its keep.
        let acc = topOneAccuracy(noise: 2.0, seed: 0xB0B)
        XCTAssertGreaterThan(acc, 0.5, "high-noise top-1 accuracy was \(acc)")
        XCTAssertLessThanOrEqual(acc, 1.0)
    }

    func testDeterministicUnderSameSeed() {
        // The harness must be reproducible so accuracy is a stable regression
        // signal, not a flaky number.
        XCTAssertEqual(topOneAccuracy(noise: 1.5, seed: 42),
                       topOneAccuracy(noise: 1.5, seed: 42), accuracy: 1e-12)
    }
}
