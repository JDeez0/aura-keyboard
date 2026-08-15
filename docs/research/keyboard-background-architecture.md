# Keyboard background architecture — how real iOS keyboards match the system chrome

## ⭐ FINAL DECISION (2026-08-12, supersedes the UIInputView lean below)

Dedicated deep research (Apple Developer Forums 793686/800971/801060/778827/
813579/808167 + KeyboardKit source) resolved the architecture definitively:

**On iOS 26, paint NO background — make the keyboard fully `.clear` in EVERY case
(Reduce Transparency ON and OFF, light/dark, tinted host). The system draws the
entire rounded keyboard surface BEHIND the extension's inset content, including
the opaque neutral surface under Reduce Transparency and the host Liquid-Glass
tint. There is no API to read or reproduce that surface, so transparency is the
only thing that matches every app + every setting in one code path.**

- The "opaque calibrated gray under Reduce Transparency" fix shipped earlier
  (commit 5bbfba2) is, on iOS 26, THE BUG: it can't track host tint AND it leaves
  a square-corner seam inside the system's rounded container (the founder's
  "curved edge isn't smooth" observation). SHIPPED FIX: `resolvedChromeBackground`
  returns `.clear` on iOS 26 regardless of Reduce Transparency (runtime
  `isOperatingSystemAtLeast(26)` check); the pre-26 opaque path is kept only in
  the `else`, because pre-26 the system draws no surface.
- **Do NOT reassign `self.inputView` / change constraints / adopt
  `UIInputView(inputViewStyle:.keyboard)` for this.** VERIFIED that would (a) not
  even solve iOS 26 host-tint (the tint is a system glass wrapper OUTSIDE the
  extension; UIInputView paints the keyboard's own neutral material, no channel to
  host tint), and (b) re-enter the KNOWN-12 regression surface. The KNOWN-12 class
  has two real mechanisms: **memory jetsam** (>~60MB → iOS silently switches back
  to the previous keyboard, no crash log) and **setup-time exception / bad height
  constraint** (required-priority height constraint fighting UIKit, or a wrongly
  sized inputView → blank/fallback). The pure color change touches neither.
- The edge-seam fix is the same fix: with a clear background there is no
  Aura-drawn rectangle to misalign with the system's curve. Keep content inside
  `safeAreaLayoutGuide` / `directionalLayoutMargins` so nothing intrudes on the
  corners. `keyboardLayoutGuide` is for HOST apps avoiding the keyboard, not for
  content layout inside an extension.
- KeyboardKit's shipping renderer is now a precompiled `binaryTarget` (NOT open
  source); its public stance is likewise "clear background, let the system draw,"
  and it still doesn't achieve pixel-parity — confirming this is the ceiling.
- RESIDUAL / test: this relies on the system filling BEHIND the inset region under
  Reduce Transparency (siburb: "the ENTIRE rounded background view … your content
  is inset inside it" — high confidence but the reduce-transparency-fills-behind
  claim is INFERRED; verify on device). If a non-Liquid-Glass host on iOS 26 ever
  shows host content through a clear keyboard, revisit. Single-variable device
  test matrix: {Notes, Gemini(tinted)} × {RT off, RT on} × {light, dark} + Increase
  Contrast; watch for silent switch-back (=jetsam, not this change).

---


Source-level teardown (2026-08-12) of how shipped iOS custom keyboard extensions
handle their background so it matches the surrounding iOS keyboard chrome and
adapts to light/dark + iOS 26 Liquid Glass. Companion to
`ios26-keyboard-chrome-matching.md`. Primary sources read directly; VERIFIED vs
INFERRED called out per claim.

## The one-line answer
The "keyboard gray" is **not something a well-behaved keyboard paints** — it is
the **system input surface** showing through. Real keyboards paint *only the key
caps* and keep everything else transparent, OR anchor their view to a
`UIInputView(inputViewStyle: .keyboard)` which supplies the system blur+tint
material. Hardcoding a backing gray (the thing Aura does today via
`theme.keyboardBackground` fallbacks and opaque caps) is the known failure mode:
it drifts from the neighbouring system chrome — exactly the mismatch reported.

## Correction to a prior assumption
**FUTO Keyboard has no iOS version** — it is Android-only (verified against the
whole `futo-org` GitHub org; the "Support for iOS" request #1594 is still open).
FUTO stays a valid blueprint for the *autocorrect algorithm* (ggml/GGUF subword
transformer) but supplies **no** iOS chrome/background code to copy. Any note
that called FUTO an iOS-keyboard blueprint should be corrected.

## Per-codebase findings (VERIFIED = read the source)

### KeyboardKit (tag 7.9.8 — last fully-open version)
- Host mounted **fully transparent**: `KeyboardHostingController.add(to:)` sets
  `view.backgroundColor = .clear` before pinning edges.
- Default whole-keyboard background is **nil/transparent**
  (`KeyboardStyle.Background.standard` = all layers nil).
- **Only key caps are painted**, with hardcoded asset colors (NOT semantic):
  - letter/number caps: `#FFFFFF` light / `#6B6B6B` dark
  - system keys (shift/backspace): `#ABB1BA` light / `#474747` dark
  - `standardKeyboardBackground` (used only behind the emoji bar): `#D5D6DD`
    light / `#2C2C2C` dark
  - light caps drawn at ~0.95 opacity so the system material blends through.
- Inter-key gaps/margins are `.clear` — the gray between keys **is** the system
  surface, not a painted rectangle.
- Ships parallel `…ForColorSchemeBug` color sets + switches on
  `keyboardContext.hasDarkColorScheme` because iOS reports the wrong
  `colorScheme` to extensions in some configs — the concrete tax of hardcoding.
- iOS 26 design update (9.9, 2025-07): "system and input keys now have the same
  color" — achieved by changing *key* styling, not by adding a background.

### magnuskahr "Creating a custom input in Swift" (VERIFIED)
- `class BinaryKeyboard: UIInputView { super.init(frame:…, inputViewStyle:
  .keyboard) }`. Note: "By setting `inputViewStyle` to `.keyboard`, iOS will
  provide a background that looks like the real keyboard."

### Apple docs / API contract (VERIFIED for the contract)
- `UIInputView.Style.keyboard` "applies both blur and tinting effects to the
  view to mimic the keyboard background" — Apple's sanctioned way to get the
  system-matching material. Assign your `UIInputView` to
  `UIInputViewController.inputView`, `translatesAutoresizingMaskIntoConstraints
  = true` so the system sizes it.

### Tasty Imitation Keyboard (archagon, iOS 8) — the cautionary one (VERIFIED)
- Paints an **opaque hardcoded gray**: `view.backgroundColor = UIColor(hue:
  216/360, saturation: 0.05, brightness: 0.86, alpha: 1)` and hand-rolls dark
  mode off `textDocumentProxy.keyboardAppearance`. Fixed color that will NOT
  track system material / Increase Contrast / Liquid Glass. **This is Aura's
  current model.**

## The three architectures

| | Base backing from | Validated by | Tradeoffs |
|---|---|---|---|
| **A. Transparent overlay** — whole tree `.clear`, paint only caps | system input surface | KeyboardKit; Aura's own transparent test view | auto-matches light/dark/contrast/glass for free; **one opaque intermediate view breaks it** |
| **B. `UIInputView(inputViewStyle:.keyboard)` container** | the UIInputView's own blur+tint | magnuskahr, Apple docs | same benefit, anchored to *your* view → more robust than A (doesn't depend on the host handing you a backed view) |
| **C. Opaque hardcoded gray** | you paint it | Tasty; KeyboardKit *caps only* | full control but drifts from neighbouring chrome, manual dark mode, ignores Reduce/Increase-Transparency + glass = **the reported bug** |

## Diagnosis of Aura's symptom (INFERRED, tightly constrained)
Aura's key-grid/suggestion-bar are `.clear` (via `resolvedChromeBackground`),
yet the grid reads a different color than the rounded-top bar above and the
globe/mic bar below — while a *fully transparent test view matched perfectly*.
That combination means **something between the clear key-grid and the system
input surface is not actually transparent**, OR **the root view is not backed by
the system keyboard material at all** (Aura defines `AuraInputView: UIInputView`
but never installs it; the plain `UIView` root has no keyboard material, so
"clear" may reveal a non-keyboard backdrop rather than the system gray). The
standard iOS look paints **no** app-side backing gray.

## Recommendation for Aura
Adopt **B for the container, A inside it, C for caps only**:
1. Make the root a `UIInputView(inputViewStyle: .keyboard)` (or install the
   existing `AuraInputView`) assigned to `self.inputView` — one system-matched
   material surface, correct in light/dark/contrast/glass automatically.
2. Everything above the base `.clear`: suggestion bar, key-grid container,
   globe/mic bar. This single change makes the three regions share one material.
3. Paint **only** key caps. For iOS 26 give input + system keys the *same* cap
   color (KeyboardKit 9.9). Use adaptive colors, not fixed RGB. KeyboardKit's
   values are a good reference for the pre-26 look.
4. Do **not** hardcode the backing gray (Tasty's model = today's mismatch).

**Do not go see-through to the HOST APP.** No shipped keyboard does this. Let the
*system keyboard material* show, not the host's content — a see-through-to-app
background breaks legibility over arbitrary colors, fights Reduce Transparency,
and mismatches light/dark. "Matching iOS 26" means using the system material
that is *designed* to sit between host and keys, which is what
`inputViewStyle: .keyboard` gives you.

## MECHANISM CONFIRMED (2026-08-12, Apple Developer Forums, iOS 26)

The founder's "rounded-top bar + globe/mic bar in a color that never matches the
keys" is now explained by a **VERIFIED** primary source — Apple's own forums,
iOS 26 thread 793686 ("Custom keyboard always displays a gray bar above it"):

- **siburb2:** *"This is not a gray bar at the top of the keyboard, it is the
  entire rounded background view of the keyboard and your content is inset
  vertically inside it."*
- Recommended fix: *"The idea is that your keyboard (or custom UIInputView) has a
  clear background, and therefore seamlessly shows the system's rounded
  background view. If you remove the white background of that top section in your
  keyboard, then it will look correct."*
- **Tiank:** *"in apps that support liquid glass, when the keyboard is opened,
  Apple forces a bottom view with a liquid glass effect to wrap around it. You
  need to remove the background color for it to look right. However, in apps that
  do not support liquid glass, everything appears normal."*
- Confirmed **working as intended**, not a bug (persisted beta3–beta7).

Second thread (800838): the extra grey strip around the keyboard in **native
Apple apps** (Messages/Notes/Safari) but NOT third-party apps (Instagram) — it is
**system-drawn and cannot be painted over by the extension's own views**. This is
why behaviour differs per host app: it tracks whether the *host* adopts Liquid
Glass, which the extension cannot detect or change.

### What this means for Aura — the diagnosis is now complete
- The bars ARE the system's rounded Liquid-Glass keyboard background. They are
  **not paintable** by us; trying to match their color with an opaque fill is the
  wrong goal and can never track them (they are host-and-appearance dependent).
- The ONLY correct answer is Apple's: **every layer clear, paint only key caps**,
  and let the system surface show through — exactly what the founder's transparent
  "test keyboard" proved.
- Aura is *already* mostly there (`view`, `keyboardView`, `suggestionBar` all
  `.clear` via `resolvedChromeBackground`) — so the residual mismatch the founder
  still sees must be one of:
  1. **The opaque key CAPS** are a shade that reads wrong against the system
     glass (a cap-color problem, not a background problem). Likely the main
     remaining issue → adopt iOS-26 same-color adaptive caps.
  2. **Reduce Transparency** on the test device → `resolvedChromeBackground`
     falls back to the opaque `theme.keyboardBackground`, reintroducing the
     mismatch. Check the device setting.
  3. A residual opaque layer somewhere (e.g. the ReflectCard, or a cap's shadow
     backing) painting into the inset area.
- Installing a real `UIInputView(inputViewStyle:.keyboard)` (option B) is the
  belt-and-braces upgrade: it guarantees a system-matched material anchored to
  our own view even if a host hands us an unbacked view. Worth doing regardless.

### Verdict on the founder's two options
- "Get rid of the bars": **NOT possible** — they are system-drawn and unpaintable
  (thread 800838, working-as-intended).
- "Be transparent like the test keyboard": **This is the correct and only durable
  answer**, and it is Apple's official guidance. Adopt it fully.

Sources: developer.apple.com/forums/thread/793686,
developer.apple.com/forums/thread/800838,
developer.apple.com/documentation/uikit/uiinputview/style/keyboard.

## Reduce Transparency — the decisive variable (2026-08-12)

The founder's device has **Reduce Transparency ON**. That changes everything:
`resolvedChromeBackground` returns `.clear` only when transparency is allowed;
with Reduce Transparency on it returns the **opaque** `theme.keyboardBackground`.
So on this device Aura has NEVER used the transparent path — it has been painting
a hardcoded gray between the system's opaque chrome bars the whole time. Matching
that gray to the system is the actual task for reduce-transparency users; the
`.clear`/glass path already handles everyone else.

### Pixel measurements (device screenshots, Reduce Transparency ON)
Decoded the PNGs with a pure-Python 16-bit PNG reader (no PIL on this box) and
sampled regions. Ground truth on the founder's exact device/iOS:

| Region | iMessage dark | Gemini dark | Gemini light |
|---|---|---|---|
| System chrome (top bar + globe/mic bar) | **(43,43,43)** neutral | ~(45,47,65)* | ~(203,212,224)* |
| Aura key-grid backing (what we paint) | (33,33,33) = white 0.13 | (33,33,33) | (209,211,216) |
| Aura key caps | (107,107,107) = white 0.42 | (107,107,107) | white ~230–238 |

*Gemini's values carry a blue tint — the host bleeds into the system bars even
under Reduce Transparency (or shows at the rounded-corner gaps). iMessage on a
black background is the clean neutral reference.

Confirmed against code: dark `keyboardBackground` = `white 0.13` = (33,33,33)
EXACTLY; `primaryKeyBackground` = `white 0.42` = (107,107,107) EXACTLY. So the
measured backing IS Aura's paint, and the caps are already the correct iOS gray.

### The defect, quantified
Aura's dark backing (#212121) is ~10 levels **darker** than the system chrome
(#2B2B2B) it sits between → the visible "key area is a different color than the
bars." Light was already close (#D1D4D9 vs neutral ~#D1D1D6).

### Fix shipped (2026-08-12) — the value calibration
- dark `keyboardBackground`: `white 0.13` → **`white 0.17`** (= (43,43,43) =
  system chrome).
- light `keyboardBackground`: (0.82,0.83,0.85) → **(0.82,0.82,0.84)** (neutral
  systemGray4 #D1D1D6).
- Caps unchanged (already correct). Touches ONLY the Reduce-Transparency path;
  the glass/`.clear` path is unaffected.

### The residual + the durable upgrade
A fixed value matches a **neutral** host perfectly (iMessage) but cannot track a
host that tints its glass (Gemini blue). Perfect tracking in BOTH transparency
modes AND all hosts requires letting the system supply the surface via
**`UIInputView(inputViewStyle:.keyboard)`**. VERIFIED constraint (Apple forum
thread 778827): a `UIInputView` must be assigned to
`UIInputViewController.inputView`, NOT used as a subview (subviews leak
`_inputViewContent` and don't render the material). That assignment is in the
KNOWN-12-sensitive area (self.inputView / self-sizing regressed twice before), so
it must be a single-variable, revertible, device-tested change behind a toggle —
proposed, not yet done. Sources: developer.apple.com/forums/thread/778827,
developer.apple.com/forums/thread/801060.

## Spotify / per-app inconsistency — can Aura control the system bars? (2026-08-12)

Founder: in Spotify the rounded TOP bar is absent and the globe/mic BOTTOM bar is
black; in Safari it looks right. Research (Apple forums 793686/800838/801060/
811992/804509/822177/802419 + KeyboardKit):

- The top "bar" and the surface behind the globe/mic dock are the **system's
  Liquid-Glass rounded background**, drawn **only when the HOST app is a
  Liquid-Glass app** (built against iOS 26 SDK, not opting out via
  `UIDesignRequiresCompatibility`). Safari is LG; Spotify is not -> no wrapper ->
  Aura's clear background reveals black. VERIFIED (siburb2/Tiank, thread 793686).
- Aura CANNOT: summon glass in a non-LG host, recolor/remove the system globe/mic
  dock (only `hasDictationKey`/`needsInputModeSwitchKey` toggle existence), read
  the host bundle id / bg color / "is LG" (`_hostBundleID` blocked, 811992), or
  draw over system inset margins. `keyboardAppearance` is readable but CRASHES on
  iOS 26 in 3rd-party keyboards -> guard it (804509); only tells light/dark.
- Aura CAN: paint its own opaque background + draw its OWN top suggestion/toolbar
  bar inside `inputView` (a top bar always exists), own its next-keyboard control.
  This is what Gboard/SwiftKey do -- consistent everywhere, forfeits glass in LG.
- STRATEGY DECISION (founder's):
  - A. Glass-native (current): clear everywhere. Perfect in LG hosts, black/broken
    in legacy (Spotify).
  - B. Own-chrome (Gboard): always opaque Aura bg + own top bar. Consistent incl.
    Spotify, but opaque panel in Safari not glass.
  - C. Hybrid: clear when wrapper present, opaque when not -- needs LG detection,
    NO API, only an UNVERIFIED geometry heuristic (LG hosts inset the extension;
    legacy don't). Fragile per iOS release; device-validate.
  Research recommends B refined by the C heuristic. The suggestion bar we're
  building supplies the "own top bar" half of B. Apple adds a Clear/Tinted keyboard
  opacity SETTING in 26.1 -- a user toggle is a legitimate escape hatch.

## 2026-08-14 — the veil, measured and cancelled

The 2026-08-14 dropped-press fix changed `resolvedChromeBackground` on iOS 26 from
`.clear` to `UIColor(white: 0.5, alpha: 0.05)`, because the render server routes
touches over fully-transparent pixels to the HOST app (22 of 40 presses lost). That
restored the keys — and silently reintroduced the colour mismatch this whole document
is about, in a new form. The founder reported it the same evening: "the color behind
the keycaps doesn't match those bars, in many/all apps and settings."

### Measured, not inferred (device screenshot via `pymobiledevice3 developer dvt screenshot`)
Notes, light mode, iOS 26.6. Band profile down the keyboard:

| Region | RGB |
|---|---|
| System chrome above the keys (y 1553–1603) | **(209, 211, 217)** |
| Aura's key grid + suggestion bar (y 1604–2330) | **(205, 207, 212)** |
| System chrome below, globe/mic dock (y 2331–2555) | **(209, 211, 217)** |

`white 0.5 @ 5%` composited over (209,211,217) predicts (205,207,212|213). The
measurement IS the prediction — two channels exact, the third inside one rounding
step. **The veil was the whole mismatch**, and nothing else about the chrome is wrong.

### Why it could never be tuned away
Mid-gray lightens a dark surface (+4 levels over (43,43,43)) and darkens a light one
(−4 over (209,211,217)). The error changes SIGN with appearance, so no single
brightness fixes both.

### The fix: cancel the veil, don't weaken it
`theme.keyboardBackground.withAlphaComponent(touchCarryingAlpha)` — same alpha, so
touch delivery is bit-identical, but the veil is now painted in our best estimate of
the surface it covers. Over a neutral host the composite equals the chrome exactly
(the theme values were calibrated against this very chrome on 2026-08-12). Any error
in the estimate is attenuated to 5% of itself: a hard-tinted host (Gemini blue,
(45,47,65)) composites to within **one level**.

### Do NOT lower the alpha — the old advice in the code was wrong
The previous comment suggested tuning "DOWN toward 0.01" if a tint mismatch appeared.
Research (2026-08-14, pi-research) found the standard hit-testing rejection threshold
is **alpha ≤ 0.01, explicitly skipped during traversal** [1]. That advice pointed
straight at the cliff the touch fix exists to avoid. Removed.

### Do NOT add our own glass either
`UIGlassEffect` / `UIVisualEffectView` / `UIBackgroundExtensionView` are available to
extensions on iOS 26 [2], but Apple's own Liquid Glass adoption guidance warns against
custom backgrounds on components the system already renders glass for, and community
reports describe manual glass on the hosted keyboard hierarchy producing redundant or
conflicting visuals [3] — i.e. our glass would composite ON TOP of the system's, which
is the same class of error as the veil, only larger.

[1] https://livsycode.com/uikit/passthroughwindow-in-ios26-an-overlay-window-that-doesnt-steal-your-gestures/
[2] https://developer.apple.com/documentation/updates/wwdc2025
[3] https://docs.developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass
