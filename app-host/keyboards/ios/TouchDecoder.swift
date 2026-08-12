//
//  TouchDecoder.swift
//  AuraKeyboard
//
//  Statistical key-target selection: given a touch point and a set of
//  candidate key frames, which key was most likely intended.
//
//  PURE SWIFT — no UIKit. This answers the ranking question only; it does
//  not know about UITouch, UIControl, or how a touch reaches this code.
//  `KeyView` currently answers this question itself, independently per key,
//  via `point(inside:with:)` — the ordinary "does the point fall inside my
//  rendered boundary" test. That is the Visual Boundary criterion this file
//  replaces the ranking logic for; wiring it into the live touch path is
//  separate, UIKit-side work (`AuraKeyboardController`/`KeyView`) that this
//  file does not attempt.
//
//  WHY: Bi, X. & Zhai, S., "Bayesian Touch: A Statistical Criterion of
//  Target Selection with Finger Touch," UIST 2013. Measured on a phone-sized
//  capacitive touchscreen (18 participants, 14,400 calibration trials):
//  Visual Boundary hit-testing scored 19.6% target-selection error on
//  3-7mm keys; ranking candidates by Bayesian Touch Distance instead scored
//  5.9% — a 70% relative reduction, using the same (x, y) the touchscreen
//  already reports, no extra sensors.
//

import Foundation

/// Ranks candidate keys by Bayesian Touch Distance instead of testing
/// whether a touch point falls inside a rendered boundary.
public enum TouchDecoder {

    /// A tap location in the keyboard's coordinate space. A typealias for the
    /// `(x, y)` tuple `distance(from:...)` already takes, so callers and the
    /// spatial word scorer share one spelling of "a point."
    public typealias Point = (x: Double, y: Double)

    /// The dual-Gaussian model's fitted constants. Variance in each axis is
    /// `α · size² + σₐ²`, where `size` is the candidate's own extent in that
    /// axis: `α` is the "relative precision" term — touch spread scales with
    /// how large the target is — and `σₐ²` is the absolute-imprecision floor
    /// that does not shrink no matter how large the target is (this is why
    /// simply enlarging keys has diminishing returns past a point).
    public struct Constants: Equatable, Sendable {
        public var alphaX: Double
        public var absoluteVarianceX: Double
        public var alphaY: Double
        public var absoluteVarianceY: Double

        public init(alphaX: Double, absoluteVarianceX: Double,
                    alphaY: Double, absoluteVarianceY: Double) {
            self.alphaX = alphaX
            self.absoluteVarianceX = absoluteVarianceX
            self.alphaY = alphaY
            self.absoluteVarianceY = absoluteVarianceY
        }

        /// Bi & Zhai's fitted values (Table 1 of the paper), measured in
        /// millimetres on a Galaxy Nexus, converted here to points using
        /// Apple's 163-points-per-inch reference density — the physical size
        /// iOS's point system is defined to preserve across devices — i.e.
        /// `1mm ≈ 6.42pt`, so a variance in mm² scales by `6.42² ≈ 41.22`.
        ///
        /// UNVALIDATED against Aura's actual device mix or finger data. This
        /// is a reasonable day-one default, not a measured one — re-fitting
        /// needs real touch/key-size data from a physical device, the same
        /// way `KeyboardMetrics`'s base numbers are flagged as "eyeballed...
        /// genuinely needs on-device verification."
        public static let paperDefault: Constants = {
            let mmToPoints = 6.42
            let varianceScale = mmToPoints * mmToPoints
            return Constants(
                alphaX: 0.0075,
                absoluteVarianceX: 1.68 * varianceScale,
                alphaY: 0.0108,
                absoluteVarianceY: 1.33 * varianceScale
            )
        }()
    }

    /// One candidate key: its touch-target frame, and an opaque identity the
    /// caller uses to map the winner back to whatever it actually represents
    /// (a `KeySpec`, an index, anything `Equatable`-free — this file has no
    /// dependency on `KeySpec` in either direction).
    public struct Candidate<ID> {
        public let id: ID
        public let frame: LayoutRect

        public init(id: ID, frame: LayoutRect) {
            self.id = id
            self.frame = frame
        }
    }

    /// The Bayesian Touch Distance from `point` to `frame`'s center. Lower
    /// means more likely. This is Eq. 16 in Bi & Zhai, generalized from a
    /// single target width `W` to a rectangle's independent width and
    /// height — each axis's variance is driven by the candidate's own extent
    /// in that axis, exactly as the paper's `α` term already intends ("the
    /// precision is specified... by W", generalized here from one W to two).
    static func distance(from point: (x: Double, y: Double),
                         to frame: LayoutRect,
                         constants: Constants) -> Double {
        let centerX = frame.x + frame.width / 2
        let centerY = frame.y + frame.height / 2
        let varianceX = constants.alphaX * frame.width * frame.width + constants.absoluteVarianceX
        let varianceY = constants.alphaY * frame.height * frame.height + constants.absoluteVarianceY

        let dx = point.x - centerX
        let dy = point.y - centerY

        return 0.5 * (dx * dx / varianceX + dy * dy / varianceY)
             + 0.5 * log(varianceX) + 0.5 * log(varianceY)
    }

    /// The candidate with the lowest Bayesian Touch Distance to `point`, or
    /// `nil` if `candidates` is empty. A tie resolves to whichever candidate
    /// appears first — deterministic, but callers should not rely on ties
    /// resolving toward a "better" key; construct non-overlapping,
    /// distinctly-centered candidates and ties will not arise in practice.
    ///
    /// Every touch point resolves to *some* candidate, however far away —
    /// this file assumes every touch on the keyboard is meant for one of the
    /// keys it is given, the same simplifying assumption the paper itself
    /// states outright ("we assumed each touch point is always meant for one
    /// of the objects on the screen"). Filtering touches that land nowhere
    /// near the keyboard at all is the caller's job, not this ranker's.
    public static func bestCandidate<ID>(for point: (x: Double, y: Double),
                                         among candidates: [Candidate<ID>],
                                         constants: Constants = .paperDefault) -> ID? {
        var bestID: ID?
        var bestDistance = Double.infinity
        for candidate in candidates {
            let candidateDistance = distance(from: point, to: candidate.frame, constants: constants)
            if candidateDistance < bestDistance {
                bestDistance = candidateDistance
                bestID = candidate.id
            }
        }
        return bestID
    }
}
