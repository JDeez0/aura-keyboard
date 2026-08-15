//
//  HostChromeProbe.swift
//  AuraKeyboard
//
//  Does the host app draw the iOS 26 Liquid-Glass keyboard wrapper behind us,
//  or is there nothing back there but black?
//
//  WHY THIS EXISTS
//  ---------------
//  On iOS 26 the system draws the entire rounded keyboard surface — the bar
//  above the keys, the globe/mic dock below them, the rounded corners — and
//  insets this extension's content inside it. We paint a 5%-alpha veil tinted
//  to match that surface, which composites to the chrome colour exactly
//  (measured 2026-08-14, Notes: bars (209,211,217), ours (205,207,212) before
//  the tint, matching after). That is the perfect result the founder confirmed
//  on 2026-08-15, and nothing here may disturb it.
//
//  But the system only draws that wrapper when the HOST app is a Liquid-Glass
//  app — built against the iOS 26 SDK and not opting out. Spotify is not, and
//  in Spotify there is no wrapper: no rounded top, and the globe/mic strip
//  renders black. Our veil, being 95% transparent, composites over that black
//  and the key area goes near-black while the key caps stay grey. Same code,
//  same settings, completely different result — because the difference is in
//  the host process, not ours.
//
//  There is NO API for this. The question is asked verbatim in Apple Developer
//  Forums 793686 and 800971 and is unanswered; `_hostBundleID` is blocked and
//  KeyboardKit has publicly given up on host identification (issue #1014). The
//  one thing the forums do establish is a GEOMETRIC consequence: in
//  Liquid-Glass hosts the system reserves strips "around the left, right and
//  top edges" that "cannot be rendered over" (thread 800838), and in non-glass
//  hosts it does not. If those strips are taken out of what this process is
//  given to draw in, they are measurable from inside — and that is the whole
//  bet this file makes.
//
//  WHAT THIS FILE DOES *NOT* DO
//  ----------------------------
//  It does not choose a background. `Verdict` is computed and logged and
//  nothing reads it yet — see `KeyboardView.enableHostAdaptiveChrome`. The
//  thresholds below are a hypothesis until device logs from a glass host and a
//  non-glass host say otherwise, and shipping a hypothesis into the one thing
//  the founder just confirmed is perfect would be the exact mistake this
//  project keeps a rule about. Measure first.
//
//  PURE SWIFT — no UIKit — so `Geometry` and every threshold are unit-tested on
//  Linux against the numbers we capture, rather than being reasoned about.
//

import Foundation

public enum HostChromeProbe {

    /// Everything the extension can see about where it was put, in points.
    ///
    /// Deliberately a plain value type filled in by the controller: the whole
    /// decision is then a pure function of numbers we can write tests against,
    /// including numbers we have not measured yet.
    public struct Geometry: Equatable, Sendable {

        /// Our root view's frame, converted into its window's coordinates.
        public var viewMinXInWindow: Double
        public var viewMinYInWindow: Double
        public var viewWidth: Double
        public var viewHeight: Double

        /// The hosted keyboard window we were placed in.
        public var windowWidth: Double
        public var windowHeight: Double

        /// The screen that window is on. Nil when there is no window yet.
        public var screenWidth: Double?

        /// `view.safeAreaInsets`.
        public var safeAreaTop: Double
        public var safeAreaLeft: Double
        public var safeAreaRight: Double
        public var safeAreaBottom: Double

        /// `view.layoutMargins`.
        public var layoutMarginTop: Double
        public var layoutMarginLeft: Double
        public var layoutMarginRight: Double

        public init(viewMinXInWindow: Double, viewMinYInWindow: Double,
                    viewWidth: Double, viewHeight: Double,
                    windowWidth: Double, windowHeight: Double,
                    screenWidth: Double?,
                    safeAreaTop: Double, safeAreaLeft: Double,
                    safeAreaRight: Double, safeAreaBottom: Double,
                    layoutMarginTop: Double, layoutMarginLeft: Double,
                    layoutMarginRight: Double) {
            self.viewMinXInWindow = viewMinXInWindow
            self.viewMinYInWindow = viewMinYInWindow
            self.viewWidth = viewWidth
            self.viewHeight = viewHeight
            self.windowWidth = windowWidth
            self.windowHeight = windowHeight
            self.screenWidth = screenWidth
            self.safeAreaTop = safeAreaTop
            self.safeAreaLeft = safeAreaLeft
            self.safeAreaRight = safeAreaRight
            self.safeAreaBottom = safeAreaBottom
            self.layoutMarginTop = layoutMarginTop
            self.layoutMarginLeft = layoutMarginLeft
            self.layoutMarginRight = layoutMarginRight
        }
    }

    /// What we believe is behind the keyboard.
    public enum Verdict: String, Equatable, Sendable {
        /// The system's Liquid-Glass wrapper is drawing behind us. Ride it.
        case systemWrapper
        /// No wrapper — whatever we do not paint renders black.
        case bareHost
        /// Not enough to say. Must behave exactly as `systemWrapper`, because
        /// that is the configuration that is currently correct and the one the
        /// overwhelming majority of hosts are in.
        case unknown
    }

    /// How many points of edge inset count as real rather than as rounding.
    ///
    /// A hypothesis, not a measurement. Layout arithmetic on a 3x screen lands
    /// on thirds of a point, so anything under a point is noise; the forum
    /// descriptions of the reserved strips read as several points at least.
    /// Re-derive from the first device capture that has both host types in it.
    public static var edgeInsetEpsilon: Double = 1.0

    /// Left/right inset of our drawable area inside the hosted window.
    public static func horizontalInset(_ g: Geometry) -> Double {
        let left = g.viewMinXInWindow
        let right = g.windowWidth - (g.viewMinXInWindow + g.viewWidth)
        return max(left, right)
    }

    /// How much narrower the hosted window is than the screen it is on. The
    /// alternative place the same reserved strip could show up, if the system
    /// implements it by shrinking the window rather than our view inside it.
    public static func windowNarrowerThanScreen(_ g: Geometry) -> Double? {
        guard let screenWidth = g.screenWidth else { return nil }
        return screenWidth - g.windowWidth
    }

    /// The reading, from geometry alone.
    ///
    /// Fails towards `systemWrapper`/`unknown`, never towards `bareHost`: a
    /// wrong `bareHost` paints an opaque slab inside the system's rounded
    /// container, which is the visible-seam bug this project already fixed
    /// once, while a wrong `systemWrapper` is simply today's behaviour.
    public static func verdict(for g: Geometry) -> Verdict {
        // No window, zero-sized view — a layout pass before anything is real.
        guard g.windowWidth > 0, g.viewWidth > 0 else { return .unknown }

        // Our view being wider than its window means the conversion is not
        // measuring what this assumes. Say nothing rather than guess.
        guard g.viewWidth <= g.windowWidth + edgeInsetEpsilon else { return .unknown }

        if horizontalInset(g) >= edgeInsetEpsilon { return .systemWrapper }
        if g.viewMinYInWindow >= edgeInsetEpsilon { return .systemWrapper }
        if let narrower = windowNarrowerThanScreen(g), narrower >= edgeInsetEpsilon {
            return .systemWrapper
        }

        // Edge to edge, top to bottom. Consistent with a bare host — and also
        // with a glass host that reserves its strip somewhere we cannot see,
        // which is exactly why nothing acts on this yet.
        return .bareHost
    }

    /// The last reading the controller took, for the paint policy to consult.
    ///
    /// A static because the keyboard is one process, one keyboard, one main
    /// thread, and the alternative is threading a value through three view
    /// types that each want it for the same one reason. Written only from
    /// `AuraKeyboardController.logHostChromeProbe`, on the main thread, during
    /// layout; read only by `KeyboardChromePolicy`, likewise.
    nonisolated(unsafe) public static var lastVerdict: Verdict = .unknown

    /// One line, fixed field order, safe to log: pure layout numbers, no text
    /// the user typed and nothing derived from it.
    ///
    /// Written to be diffed between two hosts by eye — the point of capturing
    /// it is to find which field, if any, actually differs.
    public static func description(of g: Geometry) -> String {
        func f(_ v: Double) -> String { String(format: "%.2f", v) }
        return [
            "verdict=\(verdict(for: g).rawValue)",
            "view=\(f(g.viewMinXInWindow)),\(f(g.viewMinYInWindow)) \(f(g.viewWidth))x\(f(g.viewHeight))",
            "win=\(f(g.windowWidth))x\(f(g.windowHeight))",
            "screenW=\(g.screenWidth.map(f) ?? "nil")",
            "safe=\(f(g.safeAreaTop))/\(f(g.safeAreaLeft))/\(f(g.safeAreaRight))/\(f(g.safeAreaBottom))",
            "margin=\(f(g.layoutMarginTop))/\(f(g.layoutMarginLeft))/\(f(g.layoutMarginRight))",
            "hInset=\(f(horizontalInset(g)))",
        ].joined(separator: " ")
    }
}

/// What the key grid and suggestion bar paint behind themselves.
///
/// Lifted out of `KeyboardView.resolvedChromeBackground` so it can be tested on
/// Linux. That file imports UIKit and is excluded from the Linux package, which
/// meant the single most-reverted decision in the product — the one the founder
/// confirmed perfect on 2026-08-15 — had no test at all. Now the DECISION is
/// pure and pinned here, and `KeyboardView` only maps the answer to a `UIColor`.
///
/// Behaviour is unchanged from the shipped version, deliberately and provably:
/// `.tintedVeil` in every configuration that produced it before, `.opaque` in
/// every configuration that produced that. The one new outcome is reachable
/// only through `adaptiveToHost`, which is off.
public enum KeyboardChromePolicy {

    public enum Paint: Equatable, Sendable {
        /// The theme's keyboard background at `touchCarryingAlpha`. Composites
        /// to the system chrome colour over the Liquid-Glass surface, and stays
        /// opaque enough for the render server to route touches to us rather
        /// than to the host app. The iOS 26 default and the confirmed-good one.
        case tintedVeil
        /// The theme's keyboard background at full strength — pre-26, where the
        /// system draws nothing behind us, and (once enabled) in a host that
        /// draws no wrapper either.
        case opaque
    }

    /// Everything the decision depends on. All four are facts about the
    /// environment; none is a preference.
    public struct Environment: Equatable, Sendable {
        public var isOS26OrLater: Bool
        public var reduceTransparency: Bool
        /// `KeyboardView.useSystemChromeBackground` — the pre-26 kill switch.
        public var useSystemChromeBackground: Bool
        public var hostSurface: HostChromeProbe.Verdict

        public init(isOS26OrLater: Bool, reduceTransparency: Bool,
                    useSystemChromeBackground: Bool = true,
                    hostSurface: HostChromeProbe.Verdict = .unknown) {
            self.isOS26OrLater = isOS26OrLater
            self.reduceTransparency = reduceTransparency
            self.useSystemChromeBackground = useSystemChromeBackground
            self.hostSurface = hostSurface
        }
    }

    /// OFF, and it must stay off until a device capture from a Liquid-Glass
    /// host and a bare host proves the probe can tell them apart.
    ///
    /// Turning this on without that evidence risks the one thing that is
    /// currently perfect: a false `bareHost` in Notes paints an opaque slab
    /// inside the system's rounded container, which is the visible-seam bug
    /// this project already fixed once. There is no symmetric upside — a false
    /// `systemWrapper` in Spotify is just today's behaviour.
    public static var adaptiveToHost = false

    public static func paint(for environment: Environment) -> Paint {
        if environment.isOS26OrLater {
            // The system draws the whole rounded surface — including under
            // Reduce Transparency, and including the host's tint. Ride it.
            if adaptiveToHost, environment.hostSurface == .bareHost {
                // Nothing behind us but black, so the veil composites to black
                // while the key caps stay grey. Paint the calibrated chrome
                // colour ourselves. `.unknown` deliberately does NOT land here.
                return .opaque
            }
            return .tintedVeil
        }
        // Pre-26: no system surface at all. Clear-ish only where transparency
        // is allowed and the kill switch says so.
        guard environment.useSystemChromeBackground, !environment.reduceTransparency else {
            return .opaque
        }
        return .tintedVeil
    }
}
