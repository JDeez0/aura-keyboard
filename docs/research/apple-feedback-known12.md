# Apple Feedback draft — KNOWN-12 platform half (host-side keyboard-height ratchet)

Submit via Feedback Assistant (feedbackassistant.apple.com), signed in with the developer
Apple ID. Area: **UIKit** → **Something else not on this list** (or "Keyboard" if offered).
Attach a sysdiagnose if the form asks (Settings → Privacy & Security → Analytics, or
capture one right after a repro). The raw syslog captures backing every number below are
archived locally (session scratchpad, `reeval_syslog_1786482218.log`).

---

**Title:**
Keyboard extension host adds a fixed height offset to its remembered keyboard size on
every attach; extensions without a content-derived fitting size grow unboundedly until
undismissable

**Platform:** iOS 26.5 (23F77) and iOS 26.6 (23G71), iPhone 15 Pro Max (iPhone15,4).
Reproduced identically on both versions. Extension built with the iOS 18.2 SDK
(Xcode 16.2), deployment target iOS 17.0.

**Description:**

When a third-party keyboard extension is attached, the host applies a remembered height
for that keyboard before the extension's view controller exists, then (normally) corrects
the container to the extension's content-derived fitting size within ~30 ms. The
remembered height is inflated by a **fixed, host-app-dependent offset on every single
attach** and the inflation is never undone by the memory itself — only by the post-attach
correction rewriting it.

Measured with a **stock Xcode-template keyboard extension** (no height constraint, no
timers, nothing beyond the template) plus a trivial host app logging
`keyboardWillShowNotification` frames:

- Ten consecutive attaches of the stock keyboard produced transient container heights of
  **801, 996, 1191, 1386, 1581, 1776, 1971, 2166, 2166, 2361 pt** — exactly **+195 pt per
  attach** in our test host app — before settling to the correct 216 pt each time. Screen
  height is 852 pt; the transient reaches 2.7× the screen.
- In Safari the step is **+228 pt per attach** (`-[_UIRemoteKeyboards
  signalToProxyKeyboardChanged:]` logs the tracked rect; we observed it reach
  `position {{0, -807}, {393, 1659}}` — a keyboard nominally 1659 pt tall, extending
  807 pt above the top of the screen — reported by the host *before* the extension
  process's view controller was created for that attach).
- The remembered value is tracked **per keyboard identity, per host app process**: it
  survives the extension process being killed and relaunched, and resets only when the
  host app is terminated. Switching keyboards mid-session shows each keyboard's own
  remembered value (the system keyboard's stays correct throughout).
- During the hide/attach churn, SpringBoard logs repeated
  `+[UIInputViewSetPlacementInvisible placementWithPlacement:]: Should not be called with
  an invisible placement` errors (UIKitCore).

**Impact:**

For keyboards whose root view yields a content-derived fitting size, the bug is a ~30 ms
oversized flash on every attach (visible in every third-party keyboard we tested,
including Google's). But if an extension's root view tracks/fills its container — so the
post-attach correction has no content size to correct to — **the container renders at the
accumulated height, the accumulation compounds every attach, and within a few
dismiss/reopen cycles the keyboard covers the entire screen and cannot be dismissed by
any user interaction; the only recovery is force-quitting the host app.** We shipped
around this by restructuring our keyboard so the correction path can engage, but the
accumulation itself is host-side and reachable by any extension.

**Steps to reproduce (transient variant, stock template):**

1. Create a new iOS app with a Custom Keyboard Extension target from the Xcode template;
   add the keyboard in Settings.
2. In the host app, log `keyboardFrameEndUserInfoKey` for
   `keyboardWillShowNotification`/`keyboardDidShowNotification`.
3. Focus a text field with the custom keyboard active; dismiss and re-summon (or
   globe-cycle away and back) 8–10 times.
4. Observe the logged willShow/didShow end-frame height climbing by a fixed step
   (+195 pt in our plain SwiftUI host; +228 pt in Safari via system logs) on every attach,
   with a correction back to the true height following each time.

**Expected:** the remembered/announced keyboard height for an attach should match the
keyboard's last settled height; repeated attaching should not inflate it.

**Actual:** each attach adds a fixed offset to the announced height; only the post-attach
content-size correction resets it, and extensions that do not produce a usable fitting
size accumulate without bound until the keyboard is unusable and undismissable.
