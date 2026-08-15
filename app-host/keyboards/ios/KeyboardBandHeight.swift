//
//  KeyboardBandHeight.swift
//  AuraKeyboard
//
//  How tall the extension's root view has to be.
//
//  Three views stack inside a keyboard extension: a band across the top, and
//  the key grid under it. The band is normally the suggestion bar, and is the
//  reflect card whenever one is up — the card being several times taller than
//  the bar is the entire reason this arithmetic is worth naming.
//
//  WHY THIS IS ITS OWN FILE. It used to be two lines inside
//  `AuraKeyboardController.updateContentDrivenHeightConstants`, and it was
//  wrong: the view's height was written as `bar + keyboard` before the card's
//  contribution had been worked out, and the correct total was then computed
//  into a local that only a diagnostic read. The root view stayed REQUIRED at
//  the height of a bar that was hidden, the constraint chain demanded room for
//  the card, and Auto Layout broke the one link that was not required — so the
//  card hung from its bottom anchor, grew up out of the view's bounds, and the
//  user saw a sliver of it clipped above the keys.
//
//  `AuraKeyboardController.swift` is UIKit, so Package.swift excludes it from
//  the Linux build and no test in this repo can reach it. That is the second
//  time that exact gap has hidden a bug that made a feature useless (see
//  `Evidence.forSample`), so the arithmetic lives here, where a test can hold
//  it, and the controller is left with nothing but the call.
//

import Foundation

public enum KeyboardBandHeight {

    /// The card's own margins: 8pt above it, 8pt between it and the keys.
    ///
    /// Must equal the two constants `presentReflectCard` installs. If they ever
    /// disagree the root view is the wrong size by exactly the difference, and
    /// the symptom is a card that is slightly clipped rather than obviously
    /// broken — the worst kind, because it looks like a rendering artefact
    /// rather than an arithmetic error.
    public static let cardMargins: CGFloat = 16

    /// The band above the keys: the card when one is up, the bar otherwise.
    ///
    /// A hidden suggestion bar still has a height constraint, and it is
    /// tempting to keep adding it. Do not: while a card is up the bar is
    /// hidden and occupies nothing, and adding both makes the keyboard taller
    /// than its contents by 45pt.
    public static func band(bar: CGFloat, card: CGFloat?) -> CGFloat {
        guard let card else { return bar }
        return card + cardMargins
    }

    /// What the root view's height constraint must be set to.
    public static func contentHeight(bar: CGFloat, card: CGFloat?,
                                     keyboard: CGFloat) -> CGFloat {
        band(bar: bar, card: card) + keyboard
    }
}
