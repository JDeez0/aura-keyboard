//
//  HostChromeProbe.swift
//  AuraKeyboard
//
//  What the key grid and suggestion bar paint behind themselves.
//
//  WHAT THIS FILE USED TO BE, AND WHY IT ISN'T
//  ------------------------------------------
//  On 2026-08-15 this file held `HostChromeProbe`: a geometric detector meant
//  to tell a Liquid-Glass host (system draws the rounded keyboard surface
//  behind us) from a bare one (nothing behind us but black), so the background
//  could adapt — "strategy C". It was measured on device the same day and
//  removed the same day. Both halves of the premise turned out to be false, and
//  the measurements are worth more than the code was:
//
//  1. THERE IS NO GEOMETRIC SIGNAL. Captured in Notes and in Spotify, one
//     session each, on iOS 26.6 / iPhone 15:
//
//       view=0.00,609.67 393.00x242.33  win=393.00x852.00  screenW=393.00
//       safe=0/0/0/0  margin=0.00/16.00/16.00  hInset=0.00
//
//     `hInset` was 0.00 in EVERY line of both hosts, the window was never
//     narrower than the screen, the safe-area insets were always zero, and the
//     ancestor chain was character-for-character identical:
//     `UIInputView < UIView < UIView < UIView < UIDropShadowView <
//     UITransitionView < _UIHostedWindow`. Our view spans the full 393pt screen
//     width at all times. The "strips around the left, right and top edges"
//     that Apple Developer Forums thread 800838 describes are composited OVER
//     us by the host's process; they are not subtracted from what we are given,
//     so from inside this process the two host types are indistinguishable.
//
//  2. THERE WAS NOTHING TO FIX. The bare-host defect strategy C existed to
//     solve — key area compositing to near-black under our 5% veil — does not
//     happen. Screenshot of Spotify, decoded and band-sampled the same day:
//
//       our chrome above the keys      (47, 47, 47)
//       our background at the left edge (52, 52, 53)
//       system dock strip below us      (49, 49, 49)
//       host content above the keyboard (18, 18, 18)
//
//     Ours and the system's agree within two levels, and the host content two
//     rows up is (18,18,18) — so the system IS drawing a surface behind the
//     keyboard in Spotify. The 2026-08-12 report of a black dock is stale;
//     Spotify has since shipped an iOS 26 SDK build, which is precisely the
//     direction Apple is forcing everyone (Xcode 27 removes the
//     `UIDesignRequiresCompatibility` opt-out entirely).
//
//  So: no signal to detect, and nothing to detect it for, in a host population
//  Apple is deleting. Carrying a per-release-fragile heuristic next to the one
//  rendering path that is currently correct would have been a bad trade. Full
//  write-up in docs/research/top-bar-visual-spec.md, 2026-08-15.
//
//  WHAT SURVIVED
//  -------------
//  The decision itself, lifted out of `KeyboardView.resolvedChromeBackground`.
//  That file imports UIKit and is excluded from the Linux package, so until now
//  the single most-reverted choice in the product — the one the founder
//  confirmed perfect on 2026-08-15 — had no test anywhere. It does now.
//

import Foundation

/// What the key grid and suggestion bar paint behind themselves.
///
/// Pure Swift on purpose: this is the decision, and `KeyboardView` is only the
/// mapping from the answer to a `UIColor`.
public enum KeyboardChromePolicy {

    public enum Paint: Equatable, Sendable {
        /// The theme's keyboard background at `touchCarryingAlpha`.
        ///
        /// Two jobs at once. It composites to the system chrome colour over the
        /// Liquid-Glass surface — the veil is painted in our best estimate of
        /// what it covers, so it cancels rather than tints, and any error in the
        /// estimate is attenuated to 5% of itself. And it stays opaque enough
        /// for the render server to route touches to this process instead of
        /// the host app: at alpha 0 the 2026-08-14 counted test lost 22 of 40
        /// presses to MobileNotes.
        case tintedVeil
        /// The theme's keyboard background at full strength. Pre-26 under
        /// Reduce Transparency, where the system draws nothing behind us and a
        /// solid calibrated colour is the only correct answer.
        case opaque
    }

    /// Everything the decision depends on. Both are facts about the
    /// environment; neither is a preference.
    public struct Environment: Equatable, Sendable {
        public var isOS26OrLater: Bool
        public var reduceTransparency: Bool
        /// `KeyboardView.useSystemChromeBackground` — the pre-26 kill switch.
        public var useSystemChromeBackground: Bool

        public init(isOS26OrLater: Bool, reduceTransparency: Bool,
                    useSystemChromeBackground: Bool = true) {
            self.isOS26OrLater = isOS26OrLater
            self.reduceTransparency = reduceTransparency
            self.useSystemChromeBackground = useSystemChromeBackground
        }
    }

    public static func paint(for environment: Environment) -> Paint {
        // iOS 26 draws the whole rounded keyboard surface behind us — including
        // an opaque neutral one under Reduce Transparency, and including the
        // host's tint. Measured 2026-08-15 to be true even in a host once
        // believed not to draw one. Ride it, always.
        if environment.isOS26OrLater { return .tintedVeil }

        // Pre-26: no system surface at all, so Reduce Transparency has to be
        // honoured by painting the calibrated colour ourselves.
        guard environment.useSystemChromeBackground, !environment.reduceTransparency else {
            return .opaque
        }
        return .tintedVeil
    }
}
