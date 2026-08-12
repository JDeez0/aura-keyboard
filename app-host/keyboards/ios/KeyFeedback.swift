//
//  KeyFeedback.swift
//  AuraKeyboard
//
//  Key-click sound and haptics.
//
//  ------------------------------------------------------------------------
//  SOUND — no Full Access required (2026-08-11 rewrite)
//  ------------------------------------------------------------------------
//  Aura used to click via `UIDevice.playInputClick()`, which Apple's App
//  Extension Programming Guide gates behind Full Access, which can block the
//  main thread for seconds without it, and which only fires when the *input
//  view* adopts `UIInputViewAudioFeedback` — a requirement this codebase never
//  reliably satisfied (KeyboardView is a subview of the controller's `view`,
//  not the controller's `inputView`), so key clicks were silent. That is the
//  long-standing "silent clicks" bug in README's known-gaps table.
//
//  The fix, matching what the system keyboard and KeyboardKit actually do:
//  play the real system key-click sounds directly with
//  `AudioServicesPlaySystemSound`. This needs no Full Access, respects the
//  ringer/silent switch on its own, and is deterministic — so clicks now work
//  for EVERY user, not only Full-Access ones. The system sound IDs are the
//  same ones UIKit's own keyboard plays:
//     1104  key_press_click.caf     — character / space
//     1155  key_press_delete.caf    — backspace
//     1156  key_press_modifier.caf  — shift / return / page-switch / globe
//  `AudioServicesPlaySystemSound` does NOT consult Settings → Sounds → Keyboard
//  Feedback the way `playInputClick()` did, so Aura carries its own
//  `soundEnabled` preference to give the user that control back.
//
//  ------------------------------------------------------------------------
//  HAPTICS
//  ------------------------------------------------------------------------
//  `UIImpactFeedbackGenerator`/`UISelectionFeedbackGenerator` have historically
//  been inert in a keyboard extension without Full Access; a 2026 report claims
//  that changed. `attemptHapticsWithoutFullAccess` lets one on-device test
//  settle it without shipping a guess. A prepared generator keeps the Taptic
//  Engine warm (~4 KB, battery cost), so generators are created on first use,
//  re-prepared opportunistically, and released in `teardown()` on dismissal —
//  never held across appearances.
//

#if canImport(UIKit)
import UIKit
import AudioToolbox

/// The system key-click sounds, by key class. Kept as a pure, testable mapping
/// separate from the `AudioServicesPlaySystemSound` call so the ID choice can
/// be verified on Linux without a device.
enum KeyClickSound: UInt32 {
    case character = 1104
    case delete = 1155
    case modifier = 1156
}

final class KeyFeedback {

    /// One on-device experiment, then delete this: attempt haptics even when
    /// Full Access is off, to test the disputed 2026 claim that keyboard
    /// extensions no longer need it. Shipped `false`.
    static let attemptHapticsWithoutFullAccess = false

    private let capabilities: KeyboardCapabilities
    /// User preferences from the host app. Both default to on.
    private let hapticsEnabled: Bool
    private let soundEnabled: Bool

    private var impactGenerator: UIImpactFeedbackGenerator?
    private var selectionGenerator: UISelectionFeedbackGenerator?

    init(capabilities: KeyboardCapabilities,
         hapticsEnabled: Bool = true,
         soundEnabled: Bool = true) {
        self.capabilities = capabilities
        self.hapticsEnabled = hapticsEnabled
        self.soundEnabled = soundEnabled
    }

    deinit { teardown() }

    private var hapticsAvailable: Bool {
        guard hapticsEnabled else { return false }
        return capabilities.canUseHaptics || Self.attemptHapticsWithoutFullAccess
    }

    /// Warm the Taptic Engine just before a burst of typing. BOTH generators:
    /// the selection generator (shift/123/globe) used to never be prepared, so
    /// every shift press paid the full Taptic spin-up — 20–70 ms of exactly the
    /// "haptics feel delayed" the founder reported (latency audit finding #6).
    func prepare() {
        guard hapticsAvailable else { return }
        if impactGenerator == nil {
            impactGenerator = UIImpactFeedbackGenerator(style: .light)
        }
        if selectionGenerator == nil {
            selectionGenerator = UISelectionFeedbackGenerator()
        }
        impactGenerator?.prepare()
        selectionGenerator?.prepare()
    }

    // In every method below the HAPTIC fires before the sound: the finger
    // feels a key before it hears it, and `AudioServicesPlaySystemSound`'s
    // first-call latency (mediaserverd connection) must never sit between the
    // touch and the tap sensation (latency audit finding #13). Each fire is
    // followed by `prepare()` — Apple documents prepared state as lasting only
    // seconds, so re-preparing after every use is what keeps the engine hot
    // through a typing burst.

    /// A character key was pressed.
    func characterKey() {
        if hapticsAvailable {
            if impactGenerator == nil {
                impactGenerator = UIImpactFeedbackGenerator(style: .light)
            }
            impactGenerator?.impactOccurred()
            impactGenerator?.prepare()
        }
        play(.character)
    }

    /// A mode key (shift, page switch, globe) was pressed.
    func modeKey() {
        if hapticsAvailable {
            if selectionGenerator == nil {
                selectionGenerator = UISelectionFeedbackGenerator()
            }
            selectionGenerator?.selectionChanged()
            selectionGenerator?.prepare()
        }
        play(.modifier)
    }

    /// Backspace. The sound fires on every delete event (including auto-repeat,
    /// matching the system keyboard), but the haptic fires only on the initial
    /// press — a haptic on every repeat at 10–20 Hz is unpleasant and burns
    /// battery.
    func deleteKey(isRepeat: Bool) {
        if !isRepeat, hapticsAvailable {
            if impactGenerator == nil {
                impactGenerator = UIImpactFeedbackGenerator(style: .light)
            }
            impactGenerator?.impactOccurred(intensity: 0.7)
            impactGenerator?.prepare()
        }
        play(.delete)
    }

    /// Release the generators. Call on keyboard dismissal.
    func teardown() {
        impactGenerator = nil
        selectionGenerator = nil
    }

    // MARK: Clicks

    private func play(_ sound: KeyClickSound) {
        guard soundEnabled, capabilities.canPlaySystemSound else { return }
        AudioServicesPlaySystemSound(SystemSoundID(sound.rawValue))
    }
}
#endif
