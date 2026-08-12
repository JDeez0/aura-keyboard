//
//  SpaceCursorDrag.swift
//  AuraKeyboard
//
//  The math of "long-press the space bar and drag to move the cursor" — the
//  pure, testable core, separate from the UIKit gesture/proxy wiring. Ported
//  from KeyboardKit 9.9.1's verified space-drag handler (see
//  docs/research/cursor-navigation.md).
//
//  It converts horizontal finger travel into single-character caret steps. The
//  key design point (from KeyboardKit): track the *cumulative* applied offset
//  and emit only the incremental delta each update — usually ±1 — so the caller
//  calls `adjustTextPosition(byCharacterOffset:)` in small steps instead of big
//  jumps (which the async text proxy coalesces or drops). A vertical gate stops
//  caret movement when the finger strays too far off the horizontal, matching
//  the system feel (it is a suppressor, not line-up/down — computing line
//  boundaries through the proxy is unreliable).
//
//  PURE SWIFT — no UIKit. The emoji/UTF-16 grapheme multiplier lives at the
//  proxy layer (it needs the document context), not here; this returns raw
//  character-step deltas, positive = move the caret toward the end (right).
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

    /// Beyond this vertical deviation from the anchor, caret movement pauses
    /// (KeyboardKit default 50pt). A suppressor, not line navigation.
    public var verticalThreshold: Double
    private let pointsPerStep: Double

    private var anchor: TouchDecoder.Point?
    /// The cumulative caret offset applied since the drag began.
    private(set) public var appliedOffset: Int = 0

    public init(sensitivity: Sensitivity = .medium, verticalThreshold: Double = 50) {
        self.pointsPerStep = sensitivity.points
        self.verticalThreshold = verticalThreshold
    }

    /// Whether the caret has moved during this drag — used by the caller to
    /// decide whether the space key's release should still type a space (it
    /// should not, if the drag moved the cursor).
    public var didMoveCaret: Bool { appliedOffset != 0 }

    /// Begin a drag at the touch-down point (the anchor).
    public mutating func begin(at point: TouchDecoder.Point) {
        anchor = point
        appliedOffset = 0
    }

    /// Feed the current touch point; returns the caret delta to apply right now
    /// (in character steps, positive = toward the end). 0 when nothing should
    /// move this update (no anchor, finger too far vertical, or the target step
    /// hasn't changed).
    public mutating func update(to point: TouchDecoder.Point) -> Int {
        guard let anchor else { return 0 }
        guard abs(point.y - anchor.y) < verticalThreshold else { return 0 }

        // Right of the anchor → move the caret toward the end (positive).
        let target = Int((point.x - anchor.x) / pointsPerStep)
        guard target != appliedOffset else { return 0 }
        let delta = target - appliedOffset
        appliedOffset = target
        return delta
    }

    /// End the drag. Reset with `begin` for the next one.
    public mutating func end() {
        anchor = nil
    }
}
