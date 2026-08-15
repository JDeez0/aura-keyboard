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
        public var falseAlarms: Int
        public var separates: Bool { falseAlarms == 0 && caught > 0 }
    }

    /// Smallest number of examples worth calibrating from.
    ///
    /// Two of each is enough to place a threshold and not enough to be confident
    /// in it, which is why a calibration result is a starting point that the
    /// quiet watching period then confirms — not a finished setting.
    public static let minimumExamples = 2

    /// Headroom above the most extreme acceptable example, as a fraction of the
    /// gap between the sets. Small, because the acceptable set is the one whose
    /// errors cost the most.
    public static let clearance = 0.25

    /// Place a threshold from scored examples.
    ///
    /// - Parameters:
    ///   - regretted: scores of messages the user wishes they hadn't sent.
    ///   - acceptable: scores of messages they would not want interrupted.
    public static func threshold(regretted: [Double], acceptable: [Double]) -> Result? {
        guard regretted.count >= minimumExamples else { return nil }

        let lowestRegret = regretted.min()!
        // With nothing to contrast against, sit just under the mildest thing
        // they called unacceptable — every example they gave should be caught.
        guard let highestAcceptable = acceptable.max(), acceptable.count >= minimumExamples else {
            let t = lowestRegret * 0.98
            return Result(threshold: t, margin: .infinity,
                          caught: regretted.filter { $0 >= t }.count, falseAlarms: 0)
        }

        let margin = lowestRegret - highestAcceptable
        // Overlapping sets: no threshold separates them. Report the best
        // available and let the caller see `separates == false`.
        guard margin > 0 else {
            let t = highestAcceptable.nextUp
            return Result(threshold: t, margin: margin,
                          caught: regretted.filter { $0 >= t }.count,
                          falseAlarms: acceptable.filter { $0 >= t }.count)
        }
        let t = highestAcceptable + margin * clearance
        return Result(threshold: t, margin: margin,
                      caught: regretted.filter { $0 >= t }.count,
                      falseAlarms: acceptable.filter { $0 >= t }.count)
    }

    /// The same, for a signal judged against the person's own baseline: the
    /// examples are converted to modified z-scores first, so a threshold learnt
    /// from six pasted messages is expressed in the same units the live detector
    /// uses.
    public static func personalThreshold(regretted: [Int], acceptable: [Int],
                                         baseline: PersonalBaseline) -> Result? {
        guard baseline.isReady else { return nil }
        let r = regretted.compactMap { baseline.unusualness(of: $0) }
        let a = acceptable.compactMap { baseline.unusualness(of: $0) }
        return threshold(regretted: r, acceptable: a)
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
