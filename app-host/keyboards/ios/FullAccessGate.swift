//
//  FullAccessGate.swift
//  AuraKeyboard
//
//  `Allow Full Access` detection and the two-mode behaviour it drives.
//  (planning/00-v1-scope.md §A.0 — the App Store submission requirement, H1)
//
//  The value type `KeyboardCapabilities` is UIKit-free so the whole gating
//  matrix can be unit-tested on Linux CI.
//
//  ------------------------------------------------------------------------
//  WHAT FULL ACCESS ACTUALLY CHANGES
//  ------------------------------------------------------------------------
//  Apple's App Extension Programming Guide (Custom Keyboard → "Open Access")
//  lists exactly what the toggle buys. Off / On:
//
//    Basic keyboard functionality ........ ✓ / ✓
//    Common words lexicon (UILexicon) .... ✓ / ✓
//    Network access ...................... ✗ / ✓
//    Shared container with the app ....... ✗ / ✓
//    UIPasteboard ........................ ✗ / ✓
//    Audio playback / keyboard clicks .... ✗ / ✓
//    Location, Address Book, Camera Roll . ✗ / ✓
//    iCloud .............................. ✗ / ✓
//
//  Three consequences the previous skeleton got wrong or did not encode:
//
//  1. `UITextDocumentProxy` is NOT on that list. Reading
//     `documentContextBeforeInput` works with Full Access OFF. The gate on
//     content analysis is therefore a **policy** decision, not a technical
//     one — see `performsContentAnalysis` below for why we keep it anyway.
//
//  2. Writing to the App Group requires Full Access. `UserDefaults(suiteName:)`
//     still returns a non-nil object without it; the writes just evaporate.
//     Any code that treats a non-nil suite as "the App Group works" is wrong.
//
//  3. `UIDevice.playInputClick()` does not merely no-op without Full Access —
//     it has been reported to block for seconds. Never call it ungated.
//     Haptics via `UIImpactFeedbackGenerator` are likewise Full-Access-only.
//

import Foundation

/// An immutable snapshot of what this keyboard process is allowed to do.
/// Taken once per appearance; never re-read mid-typing (the value cannot change
/// while the keyboard is on screen — the user has to leave for Settings).
public struct KeyboardCapabilities: Equatable, Sendable {

    public let hasFullAccess: Bool

    public init(hasFullAccess: Bool) {
        self.hasFullAccess = hasFullAccess
    }

    // MARK: Technically gated by the OS

    /// Shared App Group container. Required to emit signals to the host app.
    public var canWriteSharedContainer: Bool { hasFullAccess }

    /// `UIImpactFeedbackGenerator` / `UISelectionFeedbackGenerator`.
    ///
    /// Historically these are inert in a keyboard extension until Full Access is
    /// granted (developer reports since iOS 10; KeyboardKit issue #335). One
    /// 2026 source disputes this still holds — `KeyFeedback.attemptHapticsWithoutFullAccess`
    /// exists to settle it with a single on-device test. Gated here by default.
    public var canUseHaptics: Bool { hasFullAccess }

    /// `UIDevice.current.playInputClick()` specifically DOES require Full Access
    /// and can block the calling thread for seconds without it. Aura no longer
    /// uses that API — key-click sound now goes through
    /// `AudioServicesPlaySystemSound` (see `KeyFeedback`), which needs no Full
    /// Access, respects the ringer/silent switch, and is the same mechanism the
    /// system keyboard and KeyboardKit use — so key clicks are audible for every
    /// user, not only Full-Access ones. Kept as `false`-by-policy so nothing
    /// resurrects the blocking `playInputClick()` path by accident.
    public var canPlayInputClicks: Bool { false }

    /// Key-click sound via `AudioServicesPlaySystemSound`. Available to any
    /// keyboard extension regardless of Full Access; the only gate is the user's
    /// own in-app sound preference.
    public var canPlaySystemSound: Bool { true }

    /// `UIPasteboard`.
    public var canAccessPasteboard: Bool { hasFullAccess }

    // MARK: Never, by policy

    /// Aura's keyboard makes no network requests under any circumstances.
    /// Full Access would permit it; the privacy posture forbids it.
    /// (pre-flight/03-privacy-posture.md §2 — "no raw or partial text is sent
    /// to any server, ever")
    public var canUseNetwork: Bool { false }

    // MARK: Always available

    /// Reading the document context around the cursor. Works regardless of
    /// Full Access — see the header note.
    public var canReadDocumentContext: Bool { true }

    /// The OS-supplied supplementary lexicon (contacts + text replacements).
    /// Apple lists the common-words lexicon as available in both modes.
    public var canRequestSupplementaryLexicon: Bool { true }

    /// The offline keyboard is a complete keyboard. Nothing about typing,
    /// autocorrect, the globe key, or the layout depends on Full Access.
    /// This property exists so the invariant is greppable.
    public var typingIsFullyFunctional: Bool { true }

    // MARK: Policy

    /// Whether the content classifier runs.
    ///
    /// Technically we could classify without Full Access — the proxy gives us
    /// the text either way, and doing it offline would arguably be *more*
    /// private, since without the shared container nothing could leave the
    /// process at all.
    ///
    /// We gate on Full Access anyway for two reasons:
    ///
    ///  * **Consent.** Full Access is the only opt-in signal the keyboard
    ///    process can observe. Without it we cannot even read the host app's
    ///    config (the shared container is closed), so we cannot know the user
    ///    agreed to content analysis. Analysing anyway would contradict the
    ///    onboarding copy in pre-flight/03 §"counter-narrative".
    ///  * **Usefulness.** A score that cannot reach the host app cannot drive
    ///    Screen Time shields or the reflection bot. The in-keyboard nudge
    ///    alone is a thin slice of the product.
    ///
    /// This is a product decision, not a constraint. If it is revisited, this
    /// is the single place to change it.
    public var performsContentAnalysis: Bool { hasFullAccess }

    /// Show the one-line, dismissable "enable Full Access for more" strip.
    /// Never a wall, never blocks a key. (§A.0: "never hard-block typing")
    public var showsFullAccessUpsell: Bool { !hasFullAccess }
}

#if canImport(UIKit)
import UIKit

public enum FullAccessGate {

    /// Snapshot the controller's capabilities.
    ///
    /// Read this in `viewWillAppear` or later. `hasFullAccess` is documented to
    /// be valid once the extension is running, but reading it in `init` or
    /// `loadView` is asking for a stale answer for the same reason
    /// `needsInputModeSwitchKey` is unreliable that early.
    public static func capabilities(for controller: UIInputViewController) -> KeyboardCapabilities {
        KeyboardCapabilities(hasFullAccess: controller.hasFullAccess)
    }
}
#endif
