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
        guard scores.count >= ScoreBaseline.minimumObservations,
              let quantile = PersonalCalibration.thresholdForRate(targetRate, in: scores)
        else { return nil }

        // A rate the sample CAN express is answered by the quantile directly.
        guard targetRate < resolvableRate else {
            return min(ScoreBaseline.highestUsableBar, quantile)
        }

        // Asked for rarer than the sample can measure. Rather than silently
        // returning the same bar for every strict budget — which is what made
        // "monthly" and "rarely" identical — sit ABOVE everything observed, by
        // more the rarer they asked for. This is what the interview already
        // promises in words: "ask for rarely and only your genuinely extreme
        // messages can reach the bar".
        //
        // `shortfall` is how far past the sample's resolution the request goes:
        // 1.0 means just barely finer, approaching 0 means far finer. The bar
        // then travels that fraction of the remaining headroom above the
        // highest score this person has produced. Derived from the request and
        // the sample rather than picked, so it stays honest as the capacity or
        // the budgets change.
        let observedMax = scores.max() ?? quantile
        let shortfall = min(1.0, targetRate / resolvableRate)
        let raised = observedMax + (1.0 - observedMax) * (1.0 - shortfall)
        // NEVER a bar nothing can clear. Someone whose ordinary writing has
        // touched 1.0 leaves no headroom, and the arithmetic above would hand
        // them an unreachable threshold — flagging silently switched off, with
        // the setting still claiming to be on. A ceiling is the honest failure:
        // if a person's normal writing already saturates the model, no
        // threshold can separate their budgets and the bar should say so by
        // stopping rather than by disappearing.
        return min(ScoreBaseline.highestUsableBar, raised)
    }

    /// The most a personal bar may ever be raised to.
    ///
    /// Above this, nothing the classifier can produce would reach it, and a
    /// rule that cannot fire is worse than no rule — it looks switched on.
    public static let highestUsableBar = 0.98

    /// The bar to actually use: the model's threshold, raised if this person's
    /// ordinary writing already reaches it.
    ///
    /// Never lowered. See the file comment — a calm writer keeps the shipped
    /// behaviour, and only someone whose own writing would otherwise interrupt
    /// them gets moved.
    public func effectiveThreshold(modelThreshold: Double, targetRate: Double) -> Double {
        // NOTHING TO FIX, SO FIX NOTHING. If this person's ordinary writing has
        // never reached the model's bar, they are not being interrupted by it
        // and raising it only costs them catches.
        //
        // This is the guarantee the file claims — "only someone whose everyday
        // writing would otherwise interrupt them is moved" — and the first
        // version did not honour it. Measured 2026-08-16 on the founder's own
        // messages, whose highest score is 0.76 against a 0.78 bar: every
        // budget raised him to 0.90 or above, buying no reduction in
        // interruptions he was never getting and quietly costing recall.
        guard let observedMax = scores.max(), observedMax >= modelThreshold,
              let floor = rateFloor(targetRate: targetRate)
        else { return modelThreshold }
        return max(modelThreshold, floor)
    }
}
