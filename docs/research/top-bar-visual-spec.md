# iOS 26 system keyboard top bar — visual spec + strategy C implementation research

Research pass (2026-08-12) for the hybrid strategy C decided in
`keyboard-background-architecture.md`: keep `.clear` where the system draws its
Liquid-Glass keyboard wrapper, and draw OUR OWN top bar (hosting the suggestion
bar) that matches Apple's system keyboard top bar in shape and color in every
configuration. Every claim tagged [verified: source] or [reasoned].

---

## 1. Visual spec of the iOS 26 system keyboard's top region

### Architecture: one surface, not a separate bar
- The "top bar" is NOT a separate bar. It is the top portion of the **system's
  single rounded Liquid-Glass background container**; the keyboard content
  (and any custom extension's content) is **inset vertically inside it**.
  [verified: Apple forums thread 793686, siburb2: "This is not a gray bar at
  the top of the keyboard, it is the entire rounded background view of the
  keyboard and your content is inset vertically inside it"]
- The system wrapper insets content on **left, right, AND top** edges in
  Liquid-Glass hosts (Messages, Notes, Safari), and these strips "cannot be
  rendered over by the keyboard's own views." [verified: Apple forums thread
  800838]
- The suggestion bar therefore sits on the **same glass surface** as the keys —
  there is no separate material for it. In iOS 26 the whole assembly (rounded
  top + suggestion area + keys + globe/mic dock region) is one system-drawn
  surface in LG hosts. [reasoned, from 793686 + 800838; consistent with our
  own device screenshots where top bar and globe/mic bar sample identically]
- The old seamless `inputAccessoryView` model is dead: iOS 26 adds "a margin
  with edge and rounded corners above the top row," so accessory views can no
  longer visually join the keyboard — Apple treats the rounded top as part of
  the keyboard, not a dockable edge. [verified: Apple forums thread 787687,
  FB17978212]

### Height
- Suggestion/predictive bar: **45 pt** (iPhone 11; system keyboard with
  suggestions 346 pt vs 301 pt without → 45 pt delta). Reported against iOS 26
  beta. [verified: Apple forums thread 798087]
- 45 pt matches the long-standing QuickType bar height, so iOS 26 appears to
  have kept it. Height may vary by device class (Pro Max / SE-class / iPad);
  no per-device table found. [reasoned]
- **Needs device confirmation** on the founder's hardware: measure system
  keyboard height with and without predictions in a LG host and a non-LG host.

### Corner radii
- The rounded top corners exist [verified: 793686, 787687, 801060 "the
  keyboard has rounded corners under which the system background is visible"],
  but **no published radius value was found anywhere** — no teardown, forum
  post, or blog gives a number.
- iOS 26 introduced system-wide "concentric" corner geometry
  (`ConcentricRectangle`, `UICornerConfiguration.containerConcentric`): a
  nested element's radius = parent radius − padding, and top-level surfaces
  are concentric with the **display's** corner radius. The keyboard wrapper
  is almost certainly concentric with the screen: radius ≈ device display
  radius − horizontal inset of the wrapper. Display radius differs per device
  (e.g. ~55 pt class on recent Pro phones), so the value is device-dependent
  and should be measured, not hardcoded. [reasoned; concentric API verified:
  devtechie.com ConcentricRectangle article, Apple forums thread 787615]
- **CANNOT be determined without device screenshots**: exact radius in pt per
  device, and the wrapper's side/top inset in pt (thread 800838 gives no
  numbers).

### Colors / material
- In LG hosts the surface is Liquid Glass tinted by the host (our Gemini
  screenshots show host blue bleeding into the bars even with Reduce
  Transparency ON). [verified: own device measurements in
  keyboard-background-architecture.md]
- Reduce Transparency ON, neutral host (iMessage dark): system chrome renders
  **opaque (43,43,43) ≈ white 0.17** in dark; **≈ #D1D1D6 neutral
  (systemGray4-like)** in light. These are our own pixel-sampled ground-truth
  values from the founder's device. [verified: device screenshots decoded in
  keyboard-background-architecture.md]
- There is **no API that exposes the wrapper's resolved color/material**, and
  no system color asset is documented as matching it. [verified: thread
  801060 — "only light/dark background options," no answer from Apple;
  KeyboardKit's precompiled renderer also doesn't achieve pixel parity]
- iOS 26.1 added a user setting Settings → Display & Brightness → Liquid
  Glass → Clear/Tinted, which alters glass appearance system-wide; keyboard
  chrome presumably tracks it. [verified setting exists: Tom's Guide /
  Apple community threads; keyboard effect on it: reasoned — needs device check]

### Typography of the suggestion slots
No public teardown of the iOS 26 QuickType bar typography was found. What is
known/carried over:
- Three slots; the verbatim-typed string appears **in quotes** in the leftmost
  slot when autocorrect proposes a replacement. [verified for QuickType
  lineage: iphone-tricks.com QuickType guide; iOS 26 predictive bar still
  exists and is toggleable — macobserver.com]
- Pre-26 QuickType convention (visually stable since iOS 8): SF Pro (system
  font) ~17 pt regular for candidates; thin vertical hairline separators
  (~0.5 px at ~30–40% gray) between slots; tap highlight = rounded-rect fill
  behind the slot. [reasoned — long-standing observed design, no written spec]
- iOS 26 native keys moved to a **bolder font weight** than before
  [verified: keyboardkit.com blog 2025-07-28 notes "native input keys have a
  bolder font weight in iOS 26"] — whether the suggestion bar text also gained
  weight is **unknown**.
- **CANNOT be determined without device screenshots**: iOS 26 suggestion font
  size/weight, whether separators survived the redesign (glass surfaces
  elsewhere in iOS 26 dropped hairlines), center-slot highlight color/shape,
  autocorrect-primed slot styling (the old blue-tinted "will autocorrect"
  state), and inter-slot spacing.

### Screenshot request list for the founder (fills every gap above)
Capture the SYSTEM keyboard (not Aura), with predictions visible ("the "
typed is enough), cropped losslessly:
1. Notes (LG host): dark+RT-off, dark+RT-on, light+RT-off, light+RT-on.
2. Spotify (non-LG host): dark+RT-off, dark+RT-on (for the no-wrapper look).
3. One shot mid-autocorrect (typed misspelling) for slot-highlight styling.
4. One shot with a text selection active (bar shows cut/copy/paste — bar in
   toolbar mode) — optional.
From these we can measure: bar height, corner radius (circle-fit the corner),
side/top inset of wrapper, separator presence/width, font size (cap-height
ratio), and exact surface colors per mode.

---

## 2. Materials API — can the extension render glass itself?

### What exists on iOS 26
- `UIGlassEffect` (styles `.regular` / `.clear`) applied via
  `UIVisualEffectView.effect`, plus `UIGlassContainerEffect` for
  grouping/morphing; shape via `cornerConfiguration` (the beta-2
  `layer.cornerRadius` hack was killed in beta 3). SwiftUI equivalent:
  `.glassEffect(_:in:)`. [verified: WWDC25 session 284 "Build a UIKit app
  with the new design"; Apple forums 816548, 791540; appcircle.io WWDC25
  writeup]
- No documentation or forum post marks `UIGlassEffect` **unavailable in app
  extensions** — the API is plain UIKit and will link/instantiate in a
  keyboard extension. [reasoned — absence of any restriction note in docs and
  forums; not device-verified]

### Why extension-rendered glass still can't reproduce the wrapper
- Glass/blur effects sample **only the content behind the effect view within
  the extension's own rendering context**. A keyboard extension's backdrop is
  the system input surface / host content it does not own; historically
  `UIBlurEffect` in keyboard extensions cannot blur the host app behind the
  keyboard, and presented-context blurs can't sample other contexts.
  [reasoned, supported by: Apple forums 94071 lineage + the OverCurrentContext
  sampling limitation; the entire 793686 saga exists precisely because the
  system surface is outside the extension's reach]
- Therefore extension-drawn `UIGlassEffect` would refract **Aura's own
  content**, not the host app — it can decorate our bar, but can NEVER match
  the host-tinted system wrapper (which tints from host content we can't
  sample). [reasoned]
- The sanctioned material remains `UIInputView(inputViewStyle: .keyboard)`
  ("applies both blur and tinting effects … to mimic the keyboard
  background") assigned to `self.inputView` — but per the prior research this
  paints the pre-26-style neutral keyboard material, not the host-tinted iOS
  26 wrapper, and touching `self.inputView` is KNOWN-12-sensitive.
  [verified: Apple docs UIInputView.Style.keyboard; forums 778827;
  keyboard-background-architecture.md]

### Closest Apple-provided matches for OUR bar in non-LG hosts
- `UIBlurEffect` system materials (`.systemMaterial`, `.systemChromeMaterial`,
  `…Dark/Light` resolve via trait collection). [verified: Apple docs
  UIBlurEffect.Style.systemMaterial]
- **Reduce Transparency degradation**: system materials automatically render
  as near-opaque when Reduce Transparency is on; Apple's guidance is to gate
  custom transparency on `UIAccessibility.isReduceTransparencyEnabled`. The
  auto-degrade behavior is real but the resulting color is unspecified — it
  approximates the material's tint, which is NOT guaranteed to equal the
  keyboard chrome gray we calibrated ((43,43,43) dark). [verified that the
  setting exists and materials adapt: kodeco.com UIVisualEffectView tutorial,
  nutrient.io materials deep-dive; exact degraded colors: unspecified anywhere]
- BUT: in a non-LG host there is **nothing behind our view worth blurring**
  (the area renders black — Spotify observation), so a blur material buys
  nothing over an opaque calibrated color there, and adds a failure mode
  (material tint ≠ measured chrome gray). Opaque calibrated colors are the
  better match for the non-LG branch. [reasoned]
- `cursor.keyboardAppearance` (light/dark hint) **crashes on iOS 26 in
  third-party keyboards** — keep it guarded/avoided; use
  `traitCollection.userInterfaceStyle`. [verified: prior research, forums
  804509; KeyboardKit ships `…ForColorSchemeBug` workarounds because
  extensions sometimes get the wrong colorScheme]

---

## 3. Host-detection heuristics for strategy C

Ground truth first: **there is no API.** The exact question ("how do I detect
whether the host app supports liquid glass?") is asked verbatim in Apple
forums 793686/800971 and is unanswered as of mid-2026; KeyboardKit has no
detection either and, after iOS 26.4 broke host-bundle-ID reading, publicly
paused host-identification work. [verified: forums 793686, 800971;
keyboardkit.com blog 2026-03-02 and 2026-06-15; KeyboardKit issue #1014]

Ranked best → worst:

### H1. Geometry probe: is our view inset from the screen edges? (BEST)
- **How**: in `viewDidLayoutSubviews` / `viewWillTransition`, convert
  `view.bounds` to window/screen coordinates and compare against
  `view.window.windowScene.screen.bounds` (or `view.window.bounds`). In LG
  hosts the system wrapper insets the extension's paintable area on
  left/right/top ("extra strip … around the left, right and top edges" that
  "cannot be rendered over") — so `converted.minX > 0` or
  `screenWidth − converted.width > ε` (ε ≈ 2 pt) ⇒ wrapper present. In non-LG
  hosts the extension spans edge-to-edge as before. Also record
  `view.safeAreaInsets` / `view.layoutMargins` in both host types on device —
  one of them likely carries the top inset too.
- **Evidence**: the inset's existence and paintability limit are verified
  (thread 800838: left/right/top strips in Messages/Notes/Safari, absent in
  Instagram). That it is measurable from inside the extension via frame math
  is [reasoned] — the prior research doc already flagged this exact heuristic
  as "UNVERIFIED geometry heuristic; device-validate." **This is the
  must-verify item**: log frames/insets in Notes vs Spotify on device.
- **Caveat**: if the system implements the inset by shrinking OUR view's
  frame, frame-vs-screen works; if it overlays margins outside a full-width
  view, width compare fails but a safe-area/margin probe may still see it;
  if neither differs, fall back to H2. Also beware: floating/iPad split
  keyboards legitimately have inset frames — gate the heuristic to
  non-iPad-floating layouts.
- **Fragility**: moderate — geometry could change any iOS release, but a
  false answer only picks the wrong background, never crashes. Re-validate
  each major beta.
- **App Store**: safe. Pure public geometry APIs.

### H2. Superview-chain fingerprint
- **How**: walk `view.superview` chain at `viewDidAppear`, apply
  `NSStringFromClass` to each ancestor, look for the LG-era wrapper/backdrop
  class names (names TBD — dump the chain on device in Notes vs Spotify; the
  pre-26 lineage is `UIInputSetHostView` → `UIInputSetContainerView` →
  `UIRemoteKeyboardWindow` [verified as the historical hierarchy:
  appsloveworld iOS keyboard-window notes]; iOS 26 presumably adds/reshapes a
  glass background view in LG hosts).
- **Evidence**: none published for iOS 26 — requires our own on-device dump.
  [reasoned]
- **Fragility**: high — private class names churn between releases; also the
  hierarchy may be identical in both host types with only the *drawing*
  differing (wrapper lives in the host process, in which case the extension's
  own window chain shows nothing — plausible given remote view hosting).
- **App Store**: gray-but-common. Reading class name strings calls no private
  API; many shipped apps do this. Don't touch `value(forKey:)` on private
  properties (that's what got `_hostBundleID` blocked — forums 811992).
  Keep it as a *signal*, never a hard dependency.

### H3. Keyboard-height / vertical-inset delta
- **How**: compare granted height vs expected: in LG hosts the top inset means
  our content area is shorter for the same total keyboard height (or total
  height is larger for same content). Calibrate per device from H1's logs.
- **Evidence**: none directly; derived from the same inset facts. [reasoned]
- **Fragility**: high — heights vary by device, locale row, orientation
  (KeyboardKit: "key heights and insets differ between languages, screen
  orientations and device types"). Use only to corroborate H1.
- **App Store**: safe.

### H4. Trait-collection probing
- **How**: hope a trait leaks the host's UIKit design mode (e.g. anything akin
  to `UIDesignRequiresCompatibility` surfacing in traits).
- **Evidence**: none found. No documented trait exposes host SDK linkage; the
  forum threads never mention one. Likely a dead end. [reasoned]
- **Fragility/App Store**: n/a — appears not to exist. Worth one device dump
  of `traitCollection` in both host types to close it out.

### H5. Host bundle ID + allowlist of known non-LG apps
- **How**: identify host, look up in a shipped list of legacy apps (Spotify…).
- **Evidence it's DEAD**: `_hostBundleID` / `_hostApplicationBundleIdentifier`
  return nil (blocked) and the XPC lookup broke in iOS 26.4; KeyboardKit
  treats it as permanent loss. Also inherently unmaintainable (apps recompile
  with new SDKs). [verified: forums 811992, 826851; KeyboardKit issue #1014,
  keyboardkit.com blog 2026-03-02]
- **App Store**: the KVC path is private-API usage. **Do not use.**

### H6. User-facing escape hatch (not detection, but the safety net)
- A setting in Aura's app/long-press menu: "Keyboard background: Auto /
  Always opaque". Precedent: Apple itself added the 26.1 Clear/Tinted
  Liquid-Glass toggle. Ship this alongside H1 so a mis-detection is
  user-fixable without an app update. [reasoned; precedent verified]

**Recommendation**: H1 primary + H3 as corroboration, H2 as a logged
diagnostic (not a decision input), H6 as the override. All device-validation
happens in one instrumented build that logs {frame vs screen, safeAreaInsets,
layoutMargins, superview chain, traitCollection} across the host matrix.

---

## 4. How Gboard / SwiftKey handle iOS 26

- **Gboard iOS is abandoned**: last iOS release 2.3.19, May 2022; Wikipedia
  marks the iOS build "discontinued." It predates Liquid Glass by three years
  and does zero iOS 26 adaptation. [verified: en.wikipedia.org/wiki/Gboard]
- **SwiftKey iOS**: no evidence found of any iOS 26-specific visual update or
  per-host adaptation. [verified absence in searches; not proof]
- Both follow the classic **own-chrome-everywhere** model (opaque painted
  background + own toolbar). On iOS 26 in LG hosts that model now renders
  "framed by unwanted grey" — the system wrapper strips surround the opaque
  slab and cannot be painted over; user complaints about exactly this
  (Messages/Notes/Safari) are the substance of forums thread 800838.
  [verified: 800838; framing conclusion reasoned]
- **Nobody found does per-host hybrid adaptation (strategy C).** If Aura's H1
  heuristic validates, it would leapfrog the field: glass-native in LG hosts
  (which opaque-chrome keyboards can't match) AND clean in legacy hosts
  (which pure-transparent keyboards fail). [reasoned]

---

## 5. Implementation plan for Aura's own top bar

### View structure
```
UIInputViewController.view (.clear always — never paint the root)
└── ChromeContainer (UIView, .clear; pinned to safeAreaLayoutGuide)
    ├── AuraTopBar (height 45pt — confirm on device)
    │   ├── barBackground (CALayer/UIView; per-config, see matrix;
    │   │     maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner],
    │   │     cornerRadius = measured-from-screenshots, non-LG mode only)
    │   └── SuggestionRow (3 slots, equal widths; optional hairline
    │         separators pending screenshot verdict)
    └── KeyGridView (existing)
```
- Keep the KNOWN-12 rules: no `self.inputView` reassignment, no
  required-priority height fights, content inside safe-area/margins.
- The bar is ALWAYS present (it is Aura's suggestion bar); only its
  *background* switches. In LG hosts the system's rounded top region shows
  through the bar's `.clear` background and our suggestions sit on the system
  glass — shape parity is automatic because the shape is Apple's own drawing.
  In non-LG hosts our painted rounded top *becomes* the top bar Spotify never
  had.

### Background matrix (host × appearance × Reduce Transparency)
| Config | Bar background | Why |
|---|---|---|
| LG host, light/dark, RT off | `.clear` | system glass wrapper shows through [verified mechanism: 793686] |
| LG host, light/dark, RT on | `.clear` | system draws opaque neutral behind inset content [inferred in prior doc — device-verify residual] |
| non-LG host, dark, RT any | opaque `white 0.17` (#2B2B2B) + top corner radius | matches calibrated system chrome; blur has nothing to sample here [verified color: own measurements] |
| non-LG host, light, RT any | opaque `(0.82,0.82,0.84)` (#D1D1D6) + top corner radius | same calibration [verified color: own measurements] |

Notes:
- RT never needs a *special* branch: LG path inherits the system's RT
  handling for free; non-LG path is already opaque. This is the "inherit the
  degrade for free" goal achieved structurally rather than via materials.
- Do NOT use `UIBlurEffect`/`UIGlassEffect` for the non-LG bar: it would
  sample only Aura's own (black-backed) context and its RT-degraded color is
  unspecified, i.e., strictly worse than the calibrated constants. [reasoned]
- Host tint (Gemini blue) remains unmatchable in the opaque branch — accepted;
  non-LG hosts have no tint to match anyway, and LG hosts use `.clear`.
- Non-LG bottom dock stays black: it is outside our paintable frame. Known,
  accepted limitation (same for every keyboard including system-model ones).

### Detection wiring
1. Instrumented build FIRST: log frame-vs-screen, safeAreaInsets,
   layoutMargins, superview classes, traits across {Notes, Safari, Spotify,
   Instagram, Gemini} × {portrait/landscape} × {RT on/off}. One batch device
   session per the collaboration cadence.
2. Implement H1 (edge-inset probe) from the logged numbers with a 2 pt
   epsilon; re-evaluate on every layout pass (host apps can differ per
   screen?— assume constant per session until logs say otherwise).
3. Default on ambiguity: **opaque** (non-LG look). Wrongly-opaque in an LG
   host = slightly mismatched but legible (status quo of every big keyboard);
   wrongly-clear in a non-LG host = black hole (the Spotify bug). Fail safe.
4. Ship H6 user override in the same release.
5. Re-run the instrumented matrix on each iOS beta (26.x majors).

### Open items blocked on founder screenshots/logs
- iOS 26 suggestion-bar typography (size/weight/separators/highlight) — §1.
- Corner radius + wrapper inset values per device — §1.
- H1 verification numbers (does the extension see the inset?) — §3.
- RT-on LG-host behind-fill confirmation — carried over from prior doc.

---

## Sources
- https://developer.apple.com/forums/thread/793686 (wrapper mechanism, inset content, LG-host dependence)
- https://developer.apple.com/forums/thread/800838 (left/right/top strips, native vs third-party hosts, unpaintable)
- https://developer.apple.com/forums/thread/800971 (detection question, unanswered)
- https://developer.apple.com/forums/thread/801060 (inaccessible background, light/dark only)
- https://developer.apple.com/forums/thread/787687 (inputAccessoryView break, rounded top margin, FB17978212)
- https://developer.apple.com/forums/thread/798087 (346/301/45 pt heights, iPhone 11, iOS 26 beta)
- https://developer.apple.com/forums/thread/811992, /826851 (host bundle ID blocked / nil)
- https://developer.apple.com/videos/play/wwdc2025/284/ (UIGlassEffect API)
- https://developer.apple.com/forums/thread/816548, /791540, /787615 (glass corner config, containers, concentric)
- https://keyboardkit.com/blog/2025/07/28/custom-ios-keyboard-extensions-and-liquid-glass (iOS 26 key styling, bolder weight)
- https://keyboardkit.com/blog/2026/03/02/ios-26-4-host-application-bundle-id-bug + https://github.com/KeyboardKit/KeyboardKit/issues/1014
- https://keyboardkit.com/blog/2026/06/15/wrapping-up-an-eventful-q2 (host-ID loss treated permanent)
- https://developer.apple.com/documentation/uikit/uiblureffect/style/systemmaterial
- https://en.wikipedia.org/wiki/Gboard (iOS build discontinued 2022)
- https://www.devtechie.com/blog/98c83c2f-0a12-4945-89f5-9f5489400ede (ConcentricRectangle)
- Own device measurements: docs/research/keyboard-background-architecture.md

---

## 2026-08-15 — STRATEGY C IS DEAD. Measured on device, both hosts, same day.

Built the detector, measured it, deleted it. Kept the measurements.

### Capture: Notes and Spotify, one session each, iOS 26.6 / iPhone 15 (iPhone15,4)

Emitted from `viewDidLayoutSubviews` at `notice` with `privacy: .public`:

    view=0.00,609.67 393.00x242.33  win=393.00x852.00  screenW=393.00
    safe=0.00/0.00/0.00/0.00  margin=0.00/16.00/16.00  hInset=0.00

- `hInset` was **0.00 in every line of both hosts**.
- The hosted window was never narrower than the screen (`win` == `screenW` == 393).
- `safeAreaInsets` were zero throughout; `layoutMargins` were UIKit's default
  16pt readable margin, identical in both.
- Our view spans the **full 393pt screen width at all times**.
- The ancestor chain was character-for-character identical in both:
  `UIInputView < UIView < UIView < UIView < UIDropShadowView < UITransitionView
  < _UIHostedWindow`.

**H1 is dead, and so are H2 and H3.** The reserved strips thread 800838 describes
are composited OVER the extension by the host's process; they are not subtracted
from what this process is given. From inside the extension the two host types are
indistinguishable. There is no geometric signal, no hierarchy signal, and no
height signal — and there is no API (confirmed again: nothing added in 26.1→26.6).

### And there was nothing to detect it FOR

Screenshot of Spotify in the same session, decoded and band-sampled:

| Region | RGB |
|---|---|
| Our chrome above the keys | **(47, 47, 47)** |
| Our background at the left edge | (52, 52, 53) |
| System dock strip below our frame | **(49, 49, 49)** |
| Spotify's own content above the keyboard | (18, 18, 18) |

Ours and the system's agree **within two levels**, and Spotify's own content two
rows up is (18,18,18) — so the system IS drawing a keyboard surface in Spotify.
The 2026-08-12 "Spotify's dock is black" report is **stale**: Spotify has since
shipped an iOS 26 SDK build. That is the direction Apple is forcing everyone —
Xcode 27 removes the `UIDesignRequiresCompatibility` opt-out, so the non-glass
host population goes to zero on Apple's schedule.

### Decision

Dropped. No signal to read, nothing to read it for, in a host population that is
disappearing — and the code would have sat directly beside the one rendering path
the founder confirmed perfect the same morning. Removed in the same session it
was written.

### What survived

`KeyboardChromePolicy` — the chrome decision itself, lifted out of
`KeyboardView.resolvedChromeBackground` into pure Swift. That file imports UIKit
and is excluded from the Linux package, so the single most-reverted choice in the
product had **no test anywhere**. Six now pin it, including the founder's own
configuration (iOS 26 + Reduce Transparency ON → the tinted veil, not opaque),
plus one that fails if a host-dependent input is ever reintroduced without
re-reading the measurements above.

---

## 2026-08-15 (superseded, kept for the reasoning) — the plan before the measurement


### What shipped (no pixel changed)
- `HostChromeProbe` (pure Swift, Linux-tested): a `Geometry` value the controller
  fills from `view`/`window`/`screen`, and a `verdict` — `systemWrapper`,
  `bareHost`, `unknown` — computed from H1 (edge insets), plus the two backup
  discriminators (top inset, window narrower than screen).
- `AuraKeyboardController.logHostChromeProbe()` emits one `[chrome]` line per
  genuine geometry change at `notice` level with `privacy: .public` — the file's
  usual static-string style redacts numbers to `<private>`, which is exactly
  what a measurement pass cannot afford. `logViewHierarchyFingerprint()` dumps
  the ancestor class chain once per appearance (H2, diagnostic only).
- `scripts/capture_chrome_probe.sh <label>` — turnkey per-host capture.
- `KeyboardChromePolicy`: the chrome decision itself, lifted OUT of
  `KeyboardView.resolvedChromeBackground` into pure Swift. Until now the single
  most-reverted decision in the product — the one confirmed perfect on
  2026-08-15 — lived in a UIKit file excluded from the Linux package and had no
  test anywhere. Nine tests now pin it, including that the host verdict is inert
  while `adaptiveToHost` is off.
- `KeyboardChromePolicy.adaptiveToHost = false`. The `bareHost` branch is
  written and tested; nothing reaches it.

### Why nothing was enabled
The thresholds are a hypothesis. Whether a glass host's reserved strips are
visible from inside the extension has never been measured, and the asymmetry is
severe: a false `bareHost` in Notes paints an opaque slab inside the system's
rounded container (the seam bug already fixed once), while a false
`systemWrapper` in Spotify is merely today's behaviour. So `unknown` resolves to
the glass path, and the flag waits on a two-host capture.

### The finding that changes the value of the feature
Live research 2026-08-15 (pi-research, depth 1):

1. **No detection API was added in iOS 26.1 → 26.6.** The release notes cover
   keyboard fixes (diacritic selection in 26.1) but introduce nothing for host
   identification; `UITraitCollection` in fact *lost* API to deprecation
   (`init(traitsFrom:)`, `containsTraits(in:)`). Detection stays heuristic.
   [1][2][4][5]
2. **Xcode 27 removes `UIDesignRequiresCompatibility` entirely, making Liquid
   Glass mandatory for App Store submissions.** [8] Every app that ships an
   update after that becomes a glass host. **The bare-host population that
   strategy C exists to serve is shrinking to zero on Apple's own schedule.**
3. **The production consensus is not detection — it is opaque components.** The
   ecosystem answer to "transparent renders black in legacy hosts" is to make
   every keycap, callout and button opaque in its own right and stop depending
   on the background at all. [13][15] Aura already does this: caps are
   `white 0.42` opaque and were measured correct on device 2026-08-12.
4. Host identification is treated as permanently lost by KeyboardKit, which
   moved to user-facing configuration instead. [1]

### What this implies
The remaining bare-host defect is narrow. The black globe/mic dock is **outside
our paintable frame** and strategy C cannot fix it — that was already accepted.
The rounded top is absent because the system did not draw one. What is left is
the key-grid backing compositing near-black under the 5% veil, between key caps
that are already correct. **It has never been reported by the founder**, and the
2026-08-14 veil-tint change is the first build where it would look any different
from before.

So the honest sequence is: capture the two hosts (evidence, cheap), and look at
Spotify with fresh eyes (is there a defect at all?). If the probe cannot tell
the hosts apart, or the bare-host look is fine, strategy C should be *dropped*
rather than shipped — carrying a fragile per-release heuristic next to the one
rendering path that is currently perfect, for a host population Apple is
deleting, is a bad trade.

Sources as numbered in the research report: [1] developer.apple.com/documentation/uikit/uiinputviewcontroller,
[2] .../uikit/uitraitcollection, [4] .../ios-ipados-26_1-release-notes,
[5] .../ios-ipados-26_6-release-notes, [8] byteiota.com/liquid-glass-ios27-mandatory,
[13] developer.apple.com/forums/thread/793686,
[15] keyboardkit.com/blog/2025/07/28/custom-ios-keyboard-extensions-and-liquid-glass.
