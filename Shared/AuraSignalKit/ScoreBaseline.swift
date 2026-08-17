//
//  ScoreBaseline.swift
//  AuraSignalKit
//
//  What this person's ordinary writing usually scores.
//
//  THE PROBLEM THIS SOLVES. One threshold cannot fit everybody. Someone who
//  texts bluntly or swears as a matter of course scores higher on every message
//  than someone who does not, so a fixed bar over-fires for the first person and
//  under-fires for the second. Measured on 2026-08-16: the founder's own 41
//  messages produced ZERO false alarms at the shipped 0.78, while a public SMS
//  corpus produced 5.7% at the same bar. Same model, same threshold, different
//  people — and neither of them chose it.
//
//  This is the personalisation that asks nothing of the user. It needs no
//  examples, no labels, and no second model: only the scores their own writing
//  produces, which the keyboard is computing anyway.
//
//  WHY SCORES AND NOT EMBEDDINGS. The richer version of this idea is to keep
//  embeddings of what someone types and model their normal directly. That is
//  forbidden here and should stay forbidden: sentence embeddings are reversible.
//  Published inversion work recovers around 40% of personal details from
//  sentence-length embeddings exactly, and 92% of short ones, and EDPB Opinion
//  28/2024 treats a vector store built from user text as carrying the full
//  sensitivity of that text. Keeping embeddings of a person's messages would
//  build precisely the recoverable record this product promises never to hold.
//
//  A score is a single number with no path back to a sentence, which is the same
//  reasoning that already permits `PersonalBaseline` to keep message lengths.
//  Scores are additionally rounded to two decimals before they are kept — the
//  quantile does not need more, and less precision is less to explain.
//
//  ONLY EVER RAISES THE BAR. The floor this produces is applied as a MAXIMUM
//  against the model's own threshold, never as a replacement. A person whose
//  writing is calm keeps the shipped behaviour; a person whose writing runs hot
//  gets a bar that moves up to meet them. Lowering the bar for a calm writer
//  would trade their silence for catches nobody asked for, and silence is the
//  thing this product must protect.
//

import Foundation

/// A rolling record of what this person's own messages score.
public struct ScoreBaseline: Codable, Equatable, Sendable {

    /// Enough to place a 1-in-100 quantile with the tail actually populated,
    /// and small enough that the whole thing is a few hundred bytes.
    public static let capacity = 300

    /// Below this the quantile is noise: at 40 observations a 1% rate is one
    /// message, so a single unusual evening would set the bar for weeks. Until
    /// then the model's own threshold stands unchanged.
    public static let minimumObservations = 40

    public private(set) var scores: [Double]

    public init(scores: [Double] = []) {
        self.scores = Array(scores.suffix(ScoreBaseline.capacity))
    }

    public var count: Int { scores.count }

    /// Oldest out first. Someone's writing changes, and a bar set from how they
    /// wrote a year ago is not personalisation.
    public mutating func record(_ score: Double) {
        guard score.isFinite else { return }
        scores.append((min(max(score, 0), 1) * 100).rounded() / 100)
        if scores.count > ScoreBaseline.capacity {
            scores.removeFirst(scores.count - ScoreBaseline.capacity)
        }
    }

    /// RATES FINER THAN THE SAMPLE CANNOT BE HONOURED, and pretending otherwise
    /// would be the interesting kind of wrong.
    ///
    /// A quantile over `n` observations can only resolve rates down to `1/n`.
    /// At the 300-observation capacity that is 0.33%, so "monthly" (0.3%) and
    /// "rarely" (0.1%) both land on the single highest-scoring message this
    /// person has written and produce an identical bar — measured 2026-08-16,
    /// where all three budgets gave 0.91 on the same corpus. The user picks
    /// three options and the strictest two do the same thing.
    ///
    /// That is not fixed by inflating the capacity: at 1000 observations 0.1%
    /// is still one message. It is a property of estimating a tail from a
    /// sample, and the honest description of the strict budgets is "just above
    /// the strongest thing you normally write". Where the budgets DO differ is
    /// everywhere else in the decision — the sustain count and the cooldown —
    /// and that is where the difference between "once a week" and "only when
    /// it's really bad" should be made to live.
    public var resolvableRate: Double { 1.0 / Double(max(scores.count, 1)) }

    /// The score below which all but `targetRate` of this person's messages sit,
    /// or nil while there is too little to say.
    ///
    /// `targetRate` is the share of their messages they agreed could interrupt
    /// them — `Interview.Budget.targetRate`, which the interview already asks
    /// for in words ("how often would be too often?"). Turning that answer into
    /// a number is exactly what this is for.
    public func rateFloor(targetRate: Double) -> Double? {
        guard scores.count >= ScoreBaseline.minimumObservations else { return nil }
        return PersonalCalibration.thresholdForRate(targetRate, in: scores)
    }

    /// The bar to actually use: the model's threshold, raised if this person's
    /// ordinary writing already reaches it.
    ///
    /// Never lowered. See the file comment — a calm writer keeps the shipped
    /// behaviour, and only someone whose own writing would otherwise interrupt
    /// them gets moved.
    public func effectiveThreshold(modelThreshold: Double, targetRate: Double) -> Double {
        guard let floor = rateFloor(targetRate: targetRate) else { return modelThreshold }
        return max(modelThreshold, floor)
    }
}
