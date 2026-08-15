//
//  SpaceCursorDrag.swift
//  AuraKeyboard
//
//  The math of "hold the space bar, then drag to move the cursor" — the pure,
//  testable core, separate from the UIKit gesture/proxy wiring. Originally
//  ported from KeyboardKit 9.9.1's space-drag handler (see
//  docs/research/cursor-navigation.md).
//
//  Two things this owns:
//
//  1. ARMING. The gesture is inert until the finger has been held still for
//     `holdDuration`. Without that, every fast swipe across the space bar moves
//     the caret and eats the space — which is why the feature shipped disabled.
//     The hold is what separates "I want a space" from "I want the trackpad",
//     and it is the interaction the founder asked for (2026-08-14).
//
//  2. TRAVEL → STEPS. Track the *cumulative* applied offset and emit only the
//     incremental delta each update — usually ±1 — so the caller moves the
//     caret in small steps instead of one big jump, which the async text proxy
//     coalesces or drops.
//
//  SIDE TO SIDE ONLY. Vertical finger travel is ignored outright (founder
//  decision, 2026-08-14). Apple exposes no way to move a caret by line from an
//  extension, and a line's on-screen extent depends on the host's wrapping,
//  which is invisible to us — so up/down could only ever have been an
//  approximation, and a caret that sometimes jumps somewhere unintended is
//  worse than one that only ever goes left and right.
//
//  PURE SWIFT — no UIKit, no clock of its own. Time is passed in, so the hold
//  is testable on Linux.
//

import Foundation

public struct SpaceCursorDrag: Sendable {

    /// Points of finger travel per one-character caret step. Fewer points = more
    /// sensitive. KeyboardKit's presets; `.medium` (5pt) is its default.
    public enum Sensitivity: Equatable, Sendable {
        case low, medium, high
        case custom(points: Double)

        var points: Double {
            switch self {
            case .low: return 10
            case .medium: return 5
            case .high: return 2
            case .custom(let p): return Swift.max(1, p)
            }
        }
    }

    /// How long the finger must be down before the trackpad engages. Apple does
    /// not publish its own figure; 0.5s is what the founder asked for and sits
    /// inside the 0.3–0.45s range observed for the system keyboard.
    public var holdDuration: TimeInterval

    /// Finger travel before the hold completes that means "this is a swipe, not
    /// a hold" and abandons arming for the rest of the touch. Generous, because
    /// a finger resting on glass drifts a little.
    public var allowableMovement: Double

    private let pointsPerStep: Double

    private var anchor: TouchDecoder.Point?
    private var startedAt: TimeInterval = 0
    private var abandoned = false

    /// The trackpad is engaged: the hold completed without being abandoned.
    private(set) public var isArmed = false

    /// The cumulative caret offset applied since arming.
    private(set) public var appliedOffset: Int = 0

    public init(sensitivity: Sensitivity = .medium,
                holdDuration: TimeInterval = 0.5,
                allowableMovement: Double = 16) {
        self.pointsPerStep = sensitivity.points
        self.holdDuration = holdDuration
        self.allowableMovement = allowableMovement
    }

    /// Whether the caret moved during this drag — the caller uses it to decide
    /// whether release should still type a space.
    ///
    /// Deliberately keyed on movement, NOT on `isArmed`: holding the space bar
    /// a beat too long and letting go must still produce a space. Suppressing
    /// it would make a press vanish, and no press may ever be lost.
    public var didMoveCaret: Bool { appliedOffset != 0 }

    /// Touch-down. Starts the hold clock; nothing is armed yet.
    public mutating func begin(at point: TouchDecoder.Point, at time: TimeInterval) {
        anchor = point
        startedAt = time
        abandoned = false
        isArmed = false
        appliedOffset = 0
    }

    /// Engage the trackpad and re-anchor at the finger's current position, so
    /// travel is measured from where the drag actually starts. Called by the
    /// hold timer, and by `update` as its own backstop.
    ///
    /// Refuses once the touch has been abandoned as a swipe.
    @discardableResult
    public mutating func arm(at point: TouchDecoder.Point) -> Bool {
        guard !abandoned, anchor != nil, !isArmed else { return false }
        isArmed = true
        anchor = point
        appliedOffset = 0
        return true
    }

    /// Feed the current touch point and the current time; returns the caret
    /// steps to apply right now (positive = toward the end of the text).
    ///
    /// Before the hold completes this returns 0, and travel past
    /// `allowableMovement` abandons the gesture for the rest of the touch.
    /// Vertical movement is ignored: only `x` is ever read once armed.
    public mutating func update(to point: TouchDecoder.Point, at time: TimeInterval) -> Int {
        guard let anchor else { return 0 }

        if !isArmed {
            // Still holding. A finger that travels has decided this is a swipe.
            if abs(point.x - anchor.x) > allowableMovement
                || abs(point.y - anchor.y) > allowableMovement {
                abandoned = true
                return 0
            }
            // The timer normally arms this; the clock is checked here too so
            // the core is correct on its own and testable without a run loop.
            guard time - startedAt >= holdDuration else { return 0 }
            arm(at: point)
            return 0
        }

        let target = Int((point.x - anchor.x) / pointsPerStep)
        guard target != appliedOffset else { return 0 }
        let delta = target - appliedOffset
        appliedOffset = target
        return delta
    }

    /// End the drag. Reset with `begin` for the next one.
    public mutating func end() {
        anchor = nil
        isArmed = false
        abandoned = false
    }
}
