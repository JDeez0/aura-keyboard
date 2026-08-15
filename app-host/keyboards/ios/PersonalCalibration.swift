//
//  PersonalCalibration.swift
//  AuraKeyboard
//
//  Put the threshold between the messages a person regrets and the ones they
//  don't — measured on their writing, not on anyone else's.
//
//  WHY THIS REPLACES MY JUDGEMENT
//  ------------------------------
//  I authored 270 example messages, calibrated a threshold to them, and showed
//  the founder the ones scoring 0.93. He called them "extremely normal" and said
//  the ones he'd want caught would be "at like 5+/1.0" on that scale. The
//  distance between my bar and his was not a tuning error, it was a category
//  error: I was locating a population's average bar, and there is no such thing
//  as the average person's threshold for regret.
//
//  Six messages from the person concerned settle it exactly. Ask for a few they
//  wish they hadn't sent and a few they'd be annoyed to be interrupted on, and
//  the threshold goes between the two sets.
//
//  WHERE THE THRESHOLD GOES, AND WHY NOT THE MIDDLE
//  ------------------------------------------------
//  The two sets are tiny and the acceptable ones are the ones that matter: a
//  missed catch is a disappointment, an interrupted ordinary message is the
//  thing that gets the feature turned off. So the threshold sits just ABOVE the
//  most extreme acceptable message rather than midway between the groups — the
//  asymmetry is deliberate and matches the product's precision-first stance.
//
//  When the sets overlap — an acceptable message scores higher than a regretted
//  one — no threshold separates them, and this says so rather than picking one.
//  That is a real answer: it means this signal does not capture what the person
//  is describing, and the interview should offer them a different one instead of
//  shipping a rule that cannot work.
//

import Foundation

public enum PersonalCalibration {

    public struct Result: Equatable, Sendable {
        /// Threshold to use, in the signal's own units.
        public var threshold: Double
        /// How cleanly the two sets separated: the gap between the lowest
        /// regretted example and the highest acceptable one, in the same units.
        /// Negative means they overlap.
        public var margin: Double
        /// How many of the regretted examples this threshold would catch.
        public var caught: Int
        /// How many acceptable examples it would wrongly interrupt. Should be 0.
        /// How many of their ORDINARY messages it would interrupt. The number
        /// the whole design is trying to keep at zero.
        public var falseAlarms: Int
        /// True when no threshold is both rare enough and complete enough —
        /// their ordinary writing already reaches the level they called out.
        public var conflicts: Bool
        public var separates: Bool { !conflicts && caught > 0 }

        public init(threshold: Double, margin: Double, caught: Int,
                    falseAlarms: Int, conflicts: Bool = false) {
            self.threshold = threshold
            self.margin = margin
            self.caught = caught
            self.falseAlarms = falseAlarms
            self.conflicts = conflicts
        }
    }

    /// Kept for callers that still contrast two explicit sets.
    ///
    /// Two of each is enough to place a threshold and not enough to be confident
    /// in it, which is why a calibration result is a starting point that the
    /// quiet watching period then confirms — not a finished setting.
    public static let minimumExamples = 2

    /// Headroom above the most extreme acceptable example, as a fraction of the
    /// gap between the sets. Small, because the acceptable set is the one whose
    /// errors cost the most.
    public static let clearance = 0.25

    /// Place a threshold from the messages a user called out, against the
    /// assumption that everything else they write is fine.
    ///
    /// DEFAULT ACCEPT (founder, 2026-08-15): "assume that literally everything
    /// is acceptable except things that have been called out in the
    /// onboarding/settings." So nobody is asked to paste an ordinary message —
    /// a strange request that made people justify their own normal writing.
    /// Their whole distribution is the acceptable set, which is both a larger
    /// and a more honest sample than three sentences they picked deliberately.
    ///
    /// Two forces set the threshold and they can disagree:
    ///
    ///   * the CALLED-OUT messages pull it down — every one must be caught, so
    ///     it can be no higher than the mildest of them;
    ///   * the ORDINARY distribution and the frequency budget push it up — it
    ///     must be rare against how this person actually writes.
    ///
    /// When they conflict — catching everything they named would mean firing far
    /// more often than they agreed to — this reports it rather than silently
    /// picking a side. That conflict is real information: it means the messages
    /// they regret are not distinguishable, on this signal, from the ones they
    /// send happily, and the honest response is to offer a different signal.
    ///
    /// - Parameters:
    ///   - regretted: scores of messages the user called out.
    ///   - ordinary: scores from their own ordinary writing. May be empty on day
    ///     one, in which case only the called-out messages constrain it.
    ///   - budget: the most often they agreed to be interrupted.
    public static func threshold(regretted: [Double],
                                 ordinary: [Double] = [],
                                 budget: Interview.Budget = .monthly) -> Result? {
        guard !regretted.isEmpty else { return nil }
        let lowestRegret = regretted.min()!

        // Just under the mildest called-out message: everything they named is
        // caught. `clearance` of the gap is added back below when there is a
        // distribution to measure the gap against.
        var threshold = lowestRegret * (1 - clearance * 0.1)
        var margin = Double.infinity
        var conflicts = false

        if let rateFloor = thresholdForRate(budget.targetRate, in: ordinary) {
            margin = lowestRegret - rateFloor
            if rateFloor >= lowestRegret {
                // Their ordinary writing already reaches the level they called
                // out. No threshold is both rare and complete.
                conflicts = true
                threshold = rateFloor.nextUp
            } else {
                // Sit above the budget floor but still below everything named.
                threshold = min(threshold, rateFloor + margin * clearance)
            }
        }

        return Result(threshold: threshold,
                      margin: margin,
                      caught: regretted.filter { $0 >= threshold }.count,
                      falseAlarms: ordinary.filter { $0 >= threshold }.count,
                      conflicts: conflicts)
    }

    /// The same, for a signal judged against the person's own baseline: the
    /// examples are converted to modified z-scores first, so a threshold learnt
    /// from six pasted messages is expressed in the same units the live detector
    /// uses.
    public static func personalThreshold(regretted: [Int],
                                         baseline: PersonalBaseline,
                                         budget: Interview.Budget = .monthly) -> Result? {
        guard baseline.isReady else { return nil }
        let called = regretted.compactMap { baseline.unusualness(of: $0) }
        let ordinary = baseline.observations.compactMap { baseline.unusualness(of: $0) }
        return threshold(regretted: called, ordinary: ordinary, budget: budget)
    }

    /// Solve a threshold from a frequency budget instead of examples: the value
    /// only the top `rate` share of this person's messages exceed.
    ///
    /// This is what "at most once a month" compiles to. It needs no labels at
    /// all — only the person's own distribution — which is why it works on day
    /// one for signals where nobody can articulate a number.
    public static func thresholdForRate(_ rate: Double, in observations: [Double]) -> Double? {
        guard !observations.isEmpty, rate > 0, rate < 1 else { return nil }
        let sorted = observations.sorted()
        // The index below which `1 - rate` of the mass sits, clamped so a tiny
        // sample cannot produce a threshold under the observed maximum.
        let index = Int((Double(sorted.count) * (1 - rate)).rounded(.down))
        return sorted[min(max(index, 0), sorted.count - 1)]
    }
}
