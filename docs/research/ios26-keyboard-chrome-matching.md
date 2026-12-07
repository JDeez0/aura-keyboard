# iOS 26 keyboard chrome matching + key shadows (2026-08-11)

Research resolving #207 (keyboard background doesn't match the system top/bottom
chrome in Safari/other apps) and #208 (key-cap bottom shadow wrong in light mode).
Tags: VERIFIED = primary source read · REPORTED = secondary/consensus · INFERENCE.

## Root cause (both bugs): opaque paint over a translucent system material

On iOS 26 the system draws a **rounded translucent Liquid Glass background behind the
whole keyboard**, and the thin curved top bar + the globe/mic bottom bar are that same
material. It refracts whatever is behind the floating keyboard, so its apparent colour
shifts with the host content. Aura paints an **opaque** fill (`RGB(0.82,0.83,0.85)`
light) on top, which can only match by luck in a plain light host — and mismatches in
Safari, where the page shows through the glass. Same story for the key shadow: an opaque
mid-gray line reads wrong against the glass.

**VERIFIED (Apple Developer Forums, fetched directly — WebFetch worked though curl is
bot-gated):**
- Thread 793686 (dev "siburb"): *"This is not a gray bar at the top of the keyboard, it
  is the entire rounded background view of the keyboard and your content is inset
  vertically inside it. The idea is that your keyboard (or custom UIInputView) has a
  clear background, and therefore seamlessly shows the system's rounded background view."*
- Thread 800971 (dev "Tiank"): *"in apps that support liquid glass, when the keyboard is
  opened, Apple forces a bottom view with a liquid glass effect to wrap around it. You
  need to remove the background color for it to look right. However, in apps that do not
  support liquid glass, everything appears normal."*
- Thread 801060 (dev "Makc0n"): the keyboard now has rounded corners "under which the
  system background is visible," and a fixed light/dark opaque background "breaks all
  keyboard calls."
All developer consensus (REPORTED — no Apple-staff answer exists in these threads), but
consistent and matching the founder's exact observation.

**Hypothesis B (Safari sets a non-default `keyboardAppearance`): REFUTED as the cause.**
The mismatch is opaque-vs-translucent, not a light/dark discrepancy (Aura already
resolves light/dark correctly). Do not special-case Safari.

## The fix for #207: paint clear, ride the system surface

Stop painting the key grid and suggestion bar opaque; paint them **clear** so the
system's Liquid Glass keyboard surface shows through and matches the chrome by
construction. This is KeyboardKit's own default (VERIFIED: `KeyboardViewStyle.standard
.background == nil` — no whole-keyboard background painted). The controller's root `view`
is already `.clear` (from KNOWN-12 work); the remaining opaque fills were a KNOWN-12
stopgap now safe to reverse because arm B corrected the container sizing that stopgap was
compensating for.

**Reduce Transparency fallback (required):** when `UIAccessibility.isReduceTransparency
Enabled`, the system draws no glass — fall back to the opaque theme colour. Implemented in
`KeyboardView.resolvedChromeBackground`.

**Alternative considered — `UIInputView(inputViewStyle: .keyboard)`** (VERIFIED docs:
"Apply both blur and tinting effects to the view to mimic the keyboard background"). This
provides the material yourself. Rejected as the primary fix because on iOS 26 the system
*already* draws the backing behind a clear keyboard (KNOWN-12 pixel analysis confirmed a
system backdrop renders behind Aura's clear regions), so adding our own material would
double the glass and re-mismatch. Keep as a future option only if a host is found with no
system backing.

Reference opaque values (VERIFIED, KeyboardKit 9.9.1 asset catalog), for the Reduce-
Transparency fallback only: classic bg light `RGB(0.835,0.839,0.867)` / dark
`RGB(0.173,0.173,0.173)`; key bg light `#FFFFFF` / dark `#6B6B6B`. Aura's existing opaque
values are within rounding of these — the values were never the problem; using an opaque
value *at all* over glass was.

## The fix for #208: shadowless on iOS 26, subtle black edge on legacy

Aura's key shadow (`shadowOpacity=1`, `shadowRadius=0`, `shadowOffset=(0,1)`, colour
mid-gray `RGB(0.53,0.55,0.58)`) is wrong two ways. Ground truth from KeyboardKit 9.9.1
(VERIFIED, read directly):

1. **iOS 26 keys are shadowless.** `KeyboardAction+ButtonStyle.swift`:
   `if context.isLiquidGlassEnabled { return .noShadow }`, where liquid-glass availability
   is `operatingSystemVersion.majorVersion > 18` (there was no iOS 19–25; 26 is next).
   Keys also go semi-transparent on glass (`keyboardButtonBackgroundLiquid`, opacity 0.55)
   — not adopted yet; opaque caps are safe and were left as-is.
2. **On legacy iOS the shadow colour is BLACK, not mid-gray.** KeyboardKit's
   `keyboardButtonShadow` colorset (VERIFIED): black at **alpha 0.30 light / 0.70 dark**,
   1pt down. Aura's opaque mid-gray at opacity 1.0 is why the light-mode edge read as a
   hard gray line.
3. The "shadow" being a hard 1pt edge (radius 0) is itself the historically-correct
   *classic* look (KeyboardKit implements it as a masked overlay sliver, not a blurred
   layer shadow) — so radius 0 is fine on legacy; only the colour/opacity and the iOS-26
   removal were wrong.

Implemented: `KeyView.refreshShadow()` — `shadowOpacity = 0` when
`isLiquidGlassEra` (runtime `majorVersion >= 26`), else black at 0.30 (light) / 0.70
(dark), radius 0, offset (0,1). Runtime OS check (not `#available`, not SDK-gated) so it
compiles under the iOS 18.2 build SDK and keys correctly off the device's actual OS.

## 2026-08-11 deeper investigation (the Gemini mismatch) — root cause, and why NOT to "fix" it reactively

The clear-background fix matched Safari but not the Gemini app. Deep investigation
(committed reasoning; primary Apple docs + runtime headers + forum corroboration):

**Root cause, now fully understood:** the system-drawn glass keyboard background is gated
on the **HOST app's design mode / linked SDK, NOT the extension's**. VERIFIED: Liquid
Glass adoption is SDK-linkage-gated (Apple "Adopting Liquid Glass"); `UIDesignRequires
Compatibility` is an app-global opt-out; the glass backdrop is a system-owned host-side
layer (`_UIKBLightEffectsBackground`), and `_UIHostedWindow` stores `_hostSDKVersion` (the
*host's* SDK). So:
- Glass host (Safari) → system paints glass → Aura's clear reveals it → matches.
- Legacy/opt-out host → system paints the **legacy opaque keyboard backing** → Aura's clear
  reveals that (not raw app content).
- **Gemini** is iOS-26-SDK-linked (updated after the 2026-04-28 mandatory-SDK cutoff) yet
  renders non-glass — so it is almost certainly an explicit `UIDesignRequiresCompatibility
  = YES` opt-out and/or a custom input surface. (UNVERIFIED gap: couldn't pull Gemini's
  Info.plist; would need on-device ipa inspection. Doesn't change the recommendation.)

**No runtime detection of glass-vs-legacy is reliably possible.** No public trait; the
host signals (`_hostSDKVersion`, `__hostBundleIdentifier`) are private, KVC-only, and Apple
is actively closing that channel (KeyboardKit's `hostApplicationBundleId` began returning
nil in iOS 26.4). KeyboardKit — which has every incentive — does NOT detect it. Verdict:
don't build a detector.

**Both "obvious fixes" REGRESS Safari — do not apply them:**
- Reverting to an opaque background → mismatches every glass host again (the original bug).
- `UIInputView(inputViewStyle: .keyboard)` backing → VERIFIED it renders the **legacy**
  backdrop (UIKBRenderConfig blur), not `UIGlassEffect`; in a glass host the system already
  paints the glass, so a UIInputView composites a **second** backdrop over it → the key area
  reads denser/darker than the chrome bars → re-breaks Safari. Reject. (My earlier instinct
  to consider UIInputView was wrong; this is why.)

**Correct approach = exactly what Aura already ships (KeyboardKit's own model): clear
background + self-contained opaque keys.** KeyboardKit draws no material, no UIInputView —
it lets the system paint whatever backdrop the host warrants (glass or legacy) and relies
on self-contained key/chip fills. Aura's current state (root/keyboardView/suggestionBar
clear; KeyView caps opaque) IS this robust approach. **So the correct action on the Gemini
report is NOT a reactive code change** — the alternatives are strictly worse.

**What remains genuinely open (needs one screenshot to resolve, non-blocking):** whether
Gemini's mismatch is (a) the *inherent, acceptable* look of a legacy-mode host (keys on the
legacy backing — nothing to fix), or (b) a separate **light/dark theme-resolution** bug —
e.g. Gemini renders its UI dark (in-app override) while Aura resolves the keyboard to light
(field reports `.default`, extension `traitCollection.userInterfaceStyle` follows the
*system* not Gemini's in-app theme) → light keys in a dark context. (b) would be a real,
fixable bug distinct from the background question. Distinguishing (a) from (b) needs to SEE
the Gemini keyboard + know if Gemini is light or dark — do not guess-and-ship.

**Also: rebuilding Aura with the iOS 26 SDK (mandatory for the App Store since 2026-04-28,
#203) will NOT fix Gemini** (host-gated), but is required anyway and gives correct trait/
rounding participation — validate on-device after.

## 2026-08-11 pixel analysis of the iMessage dark-mode mismatch (IMG_0343)

Founder-supplied screenshot of Aura in iMessage, dark mode. Decoded and pixel-sampled
(16-bit PNG, manual unfilter — the venv PIL wouldn't open it):
- Aura letter keys **#6b6b6b (107)**, special keys (shift/123/return) **#424242 (66)**,
  space **#6b6b6b** — these are Aura's exact theme values and the *classic, opaque,
  pre-iOS-26* dark keyboard colors.
- Backdrop showing through Aura's clear background: **#2b2b2b (43)** — the system's dark
  keyboard backdrop. So the #207 clear-background fix IS revealing the system surface (this
  is a glass host, and it works here — the mismatch is NOT the background).
- Pure black (#000000) gap above the floating keyboard; iMessage bar #141414.

**Leading hypothesis for the perceived mismatch (measured, not guessed): opaque vs
translucent keys.** iOS 26's dark keyboard keys are **translucent Liquid Glass** (research:
`keyboardButtonBackgroundLiquid` = the key color at ~0.55 opacity, so the backdrop shows
through and the key integrates into the dark environment). Aura's keys are **flat opaque
#6b6b6b/#424242**, so against Apple's very dark UI they read slightly brighter/flatter than
the system's translucent keys. This is the classic-vs-Liquid-Glass key treatment, the same
theme the shadowless-key change (#208) already started.

**Do NOT guess the exact target — confirm first (rigor).** The definitive check is a
side-by-side: screenshot the *system* keyboard in the same dark iMessage and sample its
letter/special key colors. If the system keys sample darker/translucent than Aura's
#6b6b6b, adopt the iOS-26 translucent-key treatment (key color at reduced alpha over the
now-clear background), device-verified behind a toggle, and re-compare. Candidate: letter
key = primary color at ~0.5–0.6 alpha; special = secondary at similar; tune to the sampled
system values. Interacts with the iOS-26-SDK rebuild (#203), which may itself shift the
system key rendering. Tracked as part of #207.

## Open / unverified
- Safari's exact `keyboardAppearance` on iOS 26 (not needed — refuted as the cause).
- iOS 26.1 "Tinted/Clear" Liquid Glass toggle API surface — handled automatically by the
  system material; no per-keyboard code expected, unverified.
- Whether any host on iOS 26 lacks a system backing behind a clear keyboard (would make
  the `UIInputView` material approach necessary); none observed.

KeyboardKit 9.9.1 source referenced (cloned at `/tmp/kk991` during research):
KeyboardKit's _Keyboard/Views/Keyboard+ButtonShadow.swift, Styling/KeyboardAction+ButtonStyle.swift,
Styling/KeyboardAction+ButtonColor.swift, Resources/Colors.xcassets/
keyboardButtonShadow.colorset/Contents.json, _Keyboard/KeyboardViewStyle.swift.
