//
//  PersonalBaseline.swift
//  AuraKeyboard
//
//  "Is this message unusual FOR THIS PERSON?" — not "is this message angry".
//
//  WHY THIS EXISTS
//  ---------------
//  Founder, 2026-08-15, correcting the whole direction of the flagging system:
//
//      "we aren't trying to just categorize emotions like 'anger' and flag angry
//       messages... we aren't trying to flag any normal messages at all even if
//       they are angry... for me it would only flag extremely long messages...
//       its not normal stuff, but writing for an abnormal length or rage level
//       towards another person."
//
//  The word doing the work is ABNORMAL. A 400-character angry message is
//  unremarkable from someone who always writes long; from someone whose messages
//  are usually a line and a half it is the thing they will regret. The same text
//  is a different event depending on who typed it, and no globally-trained
//  classifier can see that difference because it never sees the person.
//
//  So this measures a message against the user's OWN distribution.
//
//  WHY MEDIAN AND MAD, NOT MEAN AND STANDARD DEVIATION
//  ---------------------------------------------------
//  Message lengths are heavy-tailed — a handful of very long messages, most of
//  them short. Research (2026-08-15) on personal-baseline anomaly detection is
//  blunt about what that does to the classical z-score: heavy tails "violently
//  distort the empirical mean and variance, generating cascading false
//  positives", and robust variants achieved full recall on log-normal data where
//  the classical method missed a substantial share of true anomalies.
//
//  The failure is self-inflicted and specific: the long messages we are trying to
//  detect are themselves what inflate the mean and the standard deviation, so
//  every one of them drags the threshold up behind it. A person who sends one
//  enormous message a week trains the detector to expect enormous messages. The
//  median and the median absolute deviation do not move when the tail moves,
//  which is the entire property this needs.
//
//  The modified z-score is Iglewicz & Hoaglin's:
//
//      z = 0.6745 * (x - median) / MAD
//
//  where 0.6745 is the 0.75 quantile of the standard normal, so that MAD is
//  scaled to be comparable to a standard deviation on normal data and the
//  familiar "how many sigma" intuition survives.
//
//  PRIVACY
//  -------
//  Lengths only. Integers. No text, nothing reconstructable from it, and nothing
//  that leaves the keyboard process — the host receives the same coarse
//  `LengthBucket` it always has. This is exactly the kind of derived number the
//  privacy posture already permits, and it is why the personal baseline can live
//  in the keyboard while the host stays text-blind.
//

import Foundation

/// A rolling record of how long this user's messages usually are.
public struct PersonalBaseline: Equatable, Sendable {

    /// How many observations before the baseline is trusted.
    ///
    /// Under this, `isUnusuallyLong` refuses rather than guessing. A baseline
    /// built from three messages says nothing about a person, and the cost of
    /// getting this wrong is the product interrupting someone on their first
    /// day — which is the one moment it has no credit to spend. The research
    /// framing is a "calibration protocol": collect a short, explicit baseline
    /// before personalising, rather than personalising from noise.
    public static let minimumObservations = 30

    /// How much history to keep. Long enough to be stable, short enough to
    /// follow a real change in how someone writes.
    public static let capacity = 200

    /// Modified z-score at which a message counts as unusual.
    ///
    /// 3.5 is Iglewicz & Hoaglin's own recommended cut for the modified
    /// z-score, and it is deliberately conservative: the founder's requirement
    /// is that ordinary messages are NEVER flagged, so this errs toward
    /// silence. It is a starting point to be tuned against a real distribution,
    /// not a derived constant.
    public static let defaultThreshold = 3.5

    /// Most recent lengths, oldest first. Plain integers.
    private var lengths: [Int]

    public init(lengths: [Int] = []) {
        self.lengths = Array(lengths.suffix(Self.capacity))
    }

    public var count: Int { lengths.count }
    public var isReady: Bool { lengths.count >= Self.minimumObservations }
    public var observations: [Int] { lengths }

    /// Record a completed message's length.
    ///
    /// Only completed messages — sampling a half-typed one would fill the
    /// baseline with prefixes of itself and teach the detector that this user
    /// writes short, which is precisely backwards.
    public mutating func record(length: Int) {
        guard length > 0 else { return }
        lengths.append(length)
        if lengths.count > Self.capacity { lengths.removeFirst(lengths.count - Self.capacity) }
    }

    public var median: Double? { Self.median(of: lengths) }

    /// Median absolute deviation — the median of |x - median|.
    public var medianAbsoluteDeviation: Double? {
        guard let m = median else { return nil }
        return Self.median(of: lengths.map { abs(Double($0) - m) })
    }

    /// How unusual `length` is for this person, in modified z-score units.
    ///
    /// Returns nil when there is not enough history to have an opinion.
    public func unusualness(of length: Int) -> Double? {
        guard isReady, let m = median else { return nil }
        guard let mad = medianAbsoluteDeviation else { return nil }

        // ZERO MAD is not an edge case to shrug at — it happens whenever more
        // than half the window holds the same value, which for message lengths
        // is entirely possible ("ok", "yes", "haha" from a terse texter). The
        // classical formula divides by zero and every message becomes infinitely
        // unusual. Research flagged this exact trap: it "renders the calculation
        // mathematically undefined and demands rigorous explicit handling rather
        // than benign algorithmic defaults".
        //
        // Falling back to the MEAN absolute deviation keeps a scale that is
        // still resistant to the tail (it is an average of distances from the
        // median, not from the mean) while being zero only if EVERY observation
        // is identical — and in that genuinely degenerate case there is no
        // dispersion to measure, so this declines to have an opinion.
        guard mad > 0 else {
            let meanAbsolute = lengths.reduce(0.0) { $0 + abs(Double($1) - m) } / Double(lengths.count)
            guard meanAbsolute > 0 else { return nil }
            return 0.7979 * (Double(length) - m) / meanAbsolute
        }
        return 0.6745 * (Double(length) - m) / mad
    }

    /// Is this message unusually long for this person?
    ///
    /// False when the baseline is not ready — silence, never a guess. Only ever
    /// true on the LONG side: a short message is not the thing anyone regrets,
    /// so the two-sided test would only add false positives.
    public func isUnusuallyLong(_ length: Int,
                                threshold: Double = PersonalBaseline.defaultThreshold) -> Bool {
        guard let z = unusualness(of: length) else { return false }
        return z >= threshold
    }

    /// The length at which a message becomes unusual, for showing the user what
    /// their own setting means in a unit they recognise.
    public func lengthThreshold(at threshold: Double = PersonalBaseline.defaultThreshold) -> Int? {
        guard isReady, let m = median, let mad = medianAbsoluteDeviation, mad > 0 else { return nil }
        return Int((threshold * mad / 0.6745 + m).rounded())
    }

    static func median(of values: [Int]) -> Double? {
        median(of: values.map(Double.init))
    }

    static func median(of values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }
}
