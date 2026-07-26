//
//  KeyFeedback.swift
//  AuraKeyboard
//
//  Haptics and key clicks, both of which are Full-Access-only in a keyboard
//  extension.
//
//  ------------------------------------------------------------------------
//  WHY BOTH ARE GATED
//  ------------------------------------------------------------------------
//  Apple's App Extension Programming Guide (Custom Keyboard → Open Access)
//  lists "audio playback / keyboard clicks" as available only with open access.
//  `UIDevice.playInputClick()` does not fail quietly without it — it has been
//  reported to block the calling thread for *seconds*. On the keyboard's main
//  thread that is a frozen keyboard, so this gate is load-bearing, not
//  cosmetic.
//
//  `UIImpactFeedbackGenerator` behaves the same way: developers have reported
//  since iOS 10 that `UIFeedbackGenerator` produces nothing in a keyboard
//  extension until Full Access is granted. It does not crash, so the gate here
//  is about not paying for a generator we know will do nothing.
//
//  Net effect: with Full Access OFF the keyboard is silent and still. That is
//  correct and expected; typing is unaffected. (§A.0)
//
//  ------------------------------------------------------------------------
//  MEMORY / POWER
//  ------------------------------------------------------------------------
//  A prepared `UIImpactFeedbackGenerator` keeps the Taptic Engine warm and
//  drains battery. It is created on first use, re-prepared opportunistically,
//  and released in `teardown()` on keyboard dismissal — never held across
//  appearances. Roughly 4 KB while alive.
//

#if canImport(UIKit)
import UIKit

final class KeyFeedback {

    private let capabilities: KeyboardCapabilities
    /// User preference from the host app. Defaults to on.
    private let hapticsEnabled: Bool

    private var impactGenerator: UIImpactFeedbackGenerator?
    private var selectionGenerator: UISelectionFeedbackGenerator?

    init(capabilities: KeyboardCapabilities, hapticsEnabled: Bool = true) {
        self.capabilities = capabilities
        self.hapticsEnabled = hapticsEnabled
    }

    deinit { teardown() }

    private var hapticsAvailable: Bool {
        capabilities.canUseHaptics && hapticsEnabled
    }

    /// Warm the Taptic Engine just before a burst of typing.
    func prepare() {
        guard hapticsAvailable else { return }
        if impactGenerator == nil {
            impactGenerator = UIImpactFeedbackGenerator(style: .light)
        }
        impactGenerator?.prepare()
    }

    /// A character key was pressed.
    func characterKey() {
        playClick()
        guard hapticsAvailable else { return }
        if impactGenerator == nil {
            impactGenerator = UIImpactFeedbackGenerator(style: .light)
        }
        impactGenerator?.impactOccurred()
        impactGenerator?.prepare()
    }

    /// A mode key (shift, page switch, globe) was pressed.
    func modeKey() {
        playClick()
        guard hapticsAvailable else { return }
        if selectionGenerator == nil {
            selectionGenerator = UISelectionFeedbackGenerator()
        }
        selectionGenerator?.selectionChanged()
    }

    /// Backspace, including auto-repeat. Deliberately click-only: a haptic on
    /// every repeat at 10–20 Hz is unpleasant and burns battery.
    func deleteKey(isRepeat: Bool) {
        guard !isRepeat else { return }
        playClick()
        guard hapticsAvailable else { return }
        if impactGenerator == nil {
            impactGenerator = UIImpactFeedbackGenerator(style: .light)
        }
        impactGenerator?.impactOccurred(intensity: 0.7)
    }

    /// Release the generators. Call on keyboard dismissal.
    func teardown() {
        impactGenerator = nil
        selectionGenerator = nil
    }

    // MARK: Clicks

    /// `playInputClick()` respects the user's Settings → Sounds → Keyboard
    /// Clicks preference by itself, so there is no toggle to read here. It only
    /// produces sound when the input view adopts `UIInputViewAudioFeedback`
    /// (see `AuraInputView` in KeyboardView.swift).
    private func playClick() {
        guard capabilities.canPlayInputClicks else { return }
        UIDevice.current.playInputClick()
    }
}
#endif
