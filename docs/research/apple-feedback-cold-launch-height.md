# Apple Feedback draft — custom keyboard window is 216 pt on a cold app launch (2026-12-08)

A ready-to-send report for the defect measured in gh#276. Keep it in the repo so
the numbers travel with the claim.

## Summary

A third-party keyboard extension that declares a 242.4 pt input view via Auto
Layout is given a **216 pt** window on the first keyboard session after its host
app is launched from a terminated state. The extension's view keeps its
declared height and is clipped by the window; the top of the keyboard (the
suggestion band) disappears. After the app is backgrounded and re-opened, the
same session type is given **242 pt** and renders correctly.

## Environment

- iPhone 15 (`iPhone15,4`), iOS **27.0**
- Custom keyboard extension (`com.jasperdeen.aura.keyboard`) embedded in
  `com.jasperdeen.aura`, development-signed build with Xcode 26.6
- Host app: Messages

## Reproduction

1. Force-quit Messages (app switcher, swipe up).
2. Launch Messages, open a conversation, tap the text field.
3. First keyboard appearance: the top ~26 pt of the keyboard is missing.
4. Dismiss and re-open the keyboard any number of times: still missing.
5. Swipe to the Home Screen, then return to Messages and type: keyboard is full
   height and correct.

## Measured values

Rendered from inside the extension (no logging; the values are drawn on screen
so the privacy constraint on keyboard-target logging is respected):

| state | extension view `bounds.height` | `superview.bounds.height` | `window.bounds.height` | requested |
|---|---|---|---|---|
| first session after cold launch | 242 | **216** | **216** | 242.4 |
| session after app activation | 242 | **242** | **242** | 242.4 |

The extension's constraints are `.required` (view height == 242.4, bottom-pinned
to the superview), so the view genuinely is 242 pt while the containing window
is 216 pt. `UIView-Encapsulated-Layout-Height` is not present on the view; the
window is sized by the host.

Installing the extension's constraint graph at `viewDidLoad` instead of
`viewWillAppear` does not change the outcome, so the host is not simply asking
too early — it appears to choose the session height itself and reuse a
remembered value (216 default on first sight, the previous 242 afterwards).
`inputView.allowsSelfSizing = true` and `preferredContentSize` do not change the
first session either.

## Expected

A keyboard extension that declares a height should either be given at least that
height, or be told that it cannot have it, so it can lay out to fit. Silent
clipping of the top of the input view makes the keyboard's own content
unreachable and is indistinguishable, from inside the extension, from a correct
smaller session.

## Notes

- 216 pt is the classic iOS keyboard height; 242 pt matches the stock keyboard
  container on this device (240.5 pt) plus sub-point scaling.
- The same first-session shortfall is what makes third-party keyboards look
  "short" the first time they appear in a freshly launched app; the reported
  symptom is common enough that several keyboards ship workarounds.

Attach: two screenshots (cold/warm), a sysdiagnose captured immediately after
the cold appearance, and the build's `Info.plist` (keyboard extension
`NSExtension` dictionary, which declares no custom height keys).
