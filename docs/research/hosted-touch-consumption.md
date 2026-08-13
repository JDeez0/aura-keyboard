# Host-side touch consumption on the hosted keyboard surface — evidence file (iOS 26)

**Date:** 2026-08-13
**Predecessors:** `touch-delivery-loss.md` (fast-typing burst loss — different mechanism),
`zero-dead-area.md` (positional dead spots, hypothesis ladder H1–H6). This document
supersedes `zero-dead-area.md` §4's ranking: the experiments it called for have since been
run and they eliminate every in-process and hardware hypothesis.

---

## 1. Evidence ledger (all on the founder's device, iPhone 393×852 pt class, iOS 26)

| # | Observation | Provenance |
|---|---|---|
| L1 | Three-depth in-process instrumentation — `UIWindow.sendEvent` swizzle installed at the class level (process raw-event entry, covers every window in the process), a window-level passive probe recognizer, and container `hitTest` logging — agree **38/38/38** on the same session: every touch that enters the process is seen at all three depths; the missing presses appear at **none** of them. | [verified: on-device instrumented session; instruments per `touch-delivery-loss.md` §Action-plan, closure of `zero-dead-area.md` §1] |
| L2 | Presses on key caps always arrive (100%). | [verified: same session] |
| L3 | Hard, slow, repeated presses in the visual gaps between keys usually do NOT arrive — fat finger, high force, deliberate. Not a digitizer-threshold artifact (force/contact-patch controls run). | [verified: same session; kills `zero-dead-area.md` H1] |
| L4 | The STOCK Apple keyboard on the same device registers a key on EVERY press including deliberate gap presses at the same coordinates. | [verified: founder-run control — the discriminator `zero-dead-area.md` §7.1 called for. Kills H1/H2 (digitizer, protector, contact patch): the panel demonstrably reports these touches] |
| L5 | All foreign gesture recognizers on the hosting window inside the extension process (2× `_UISystemGestureGateGestureRecognizer`, 1× `UITapGestureRecognizer`) neutralized — `delaysTouchesBegan`/`cancelsTouchesInView` forced false, `gestureRecognizerShouldBegin` veto. No effect. | [verified: commits `27004b1`, `9b2d71f`; kills in-process recognizer withholding (H5)] |
| L6 | Extension key views tile 100% of the surface (exactly-one-tile coverage pinned by Linux test); background opaque (Reduce Transparency ON). No view-less or transparent pixels. | [verified: commit `4f378ae`; `zero-dead-area.md` E6/E7 — kills pixel-alpha pass-through (H6)] |
| L7 | Extension window is full-width, content bottom-anchored; hosted in `_UIHostedWindow`. | [verified: instrumentation logs] |
| L8 | Aura's portrait layout closely matches stock QWERTY geometry for the device: `KeyboardMetrics` base values rowHeight 44, rowSpacing 9, keySpacing 6, horizontalInset 3 at 393 pt reference width → letter-key pitch (393 − 2×3 − 9×6)/10 ≈ 33.3 pt with 6 pt inter-key gaps. | [verified: `app-host/keyboards/ios/KeyboardLayout.swift` (`KeyboardMetrics.forWidth`, lines ~560–595)] |

**Net position after L1–L7:** touch loss occurs **upstream of the extension process** — the
missing presses never enter it at any depth — while the digitizer provably reports the same
presses (L4). The loss is therefore in the host/system layer that routes keyboard-region
touches to the hosted extension, and it is **position-dependent** (caps always delivered,
inter-key gaps usually swallowed). This is `zero-dead-area.md`'s class C (hosting-machinery
consumption), now the only class left standing. [reasoned from verified L1–L7 — the
elimination chain is exhaustive over the documented alternatives]

---

## 2. The hypothesis under test

> The iOS 26 host-side keyboard infrastructure (the Liquid Glass keyboard container drawn
> by the host process around hosted keyboards) performs its own hit-testing / touch
> classification using the SYSTEM'S OWN keyboard layout model — the stock key frames it
> knows for this device — consuming or discarding touches that land in ITS layout's
> inter-key regions before forwarding to the hosted extension. A custom keyboard whose
> layout aligns with stock (gaps where stock has gaps) loses exactly those touches; the
> stock keyboard resolves the same touches to neighbouring keys because its own layout
> model tiles the surface with hit targets.

**Verdict: NEITHER CONFIRMED NOR REFUTED by primary sources — but it survives as the
only hypothesis consistent with all verified evidence, with one mechanical refinement.**

- **Not confirmed:** no public documentation, class dump, disassembly write-up, or
  community report describes host-side per-region touch filtering, or any use of the
  system's keyboard layout model to classify touches on hosted keyboard surfaces. Three
  research passes (two prior, one this session: DuckDuckGo sweeps on
  `UIRemoteKeyboardWindow`/`UIInputSetHostView` hit-testing, `BKSHIDEventDeferring`
  routing, iOS 26 keyboard-extension touch loss; KeyboardKit issue tracker; Apple
  forums site-search) surfaced nothing. [verified absence as of 2026-08-13]
- **Not refuted either** — and the architectural seat for exactly this consumption is
  now [verified]: WWDC23 "Keep up with the keyboard" (session 10281) states that from
  iOS 17 "the keyboard has been moved to its own process, running almost completely
  outside your app," and that this system keyboard process "will await **any touch
  events that occur within the bounds of the keyboard** and convert them into text
  insertions for your app." So a system-side process demonstrably receives the entire
  keyboard-region touch stream before anything is forwarded onward. Our L1–L4 evidence
  shows that for a hosted third-party keyboard, *not* all in-bounds touches survive
  that stage — something system-side eats the inter-key ones. [transcript quotes
  verified via fetch 2026-08-13; the inference from L1–L4 is reasoned]
- **Refinement of the mechanism** [reasoned]: the host cannot see the extension's view
  tree (remote layer hosting — the host composites a `CALayerHost`; hosted `UIView`
  hit-test metadata never crosses the process boundary). So the consumer cannot be
  keyed to OUR layout; the only layout it can possess is the system's own model of the
  stock keyboard for this device. The behavior that fits all evidence is
  **within-stock-frame forwarding**: touches landing inside the system model's key
  frames are forwarded to the hosted extension; touches landing outside every stock
  key frame (the ~6 pt gutters) are dropped rather than resolved to the nearest key.
  The stock keyboard is immune because its own in-process(-of-the-keyboard-process)
  resolver maps every touch to a key (Kocienda-style tiled/expanded targets, L4).
  Calling it a deliberate "classifier" overstates what we know — a plain hit-test in
  the host-side container hierarchy whose interactive regions mirror stock key frames
  (e.g. iOS 26 glass key elements) would look identical from our side.
- **Honest counter-evidence** [reasoned]: no other keyboard developer has reported
  positional gap-dead-zones on iOS 17/18/26 (KeyboardKit, FUTO, tasty — trackers swept
  in three passes). Weight this lightly: deliberate slow presses centered in a ~6 pt
  (2 mm) gutter are outside normal typing and outside anyone's test protocol, ordinary
  users' occasional gutter hits read as generic missed keystrokes, and iOS 26 has a
  *widespread* "missed taps" complaint wave affecting even stock
  (`touch-delivery-loss.md` Q5) into which such losses would disappear. It remains
  possible the consumption is conditional (device class, iOS 26 build, host app,
  Reduce Transparency) — the §5a experiment plus per-host A/B discriminates.

---

## 3. What primary sources say

- **iOS 17+ out-of-process keyboard architecture** [verified]: WWDC23 session 10281
  ("Keep up with the keyboard", developer.apple.com/videos/play/wwdc2023/10281/) —
  keyboard UI in its own process; the keyboard process receives *all* touch events
  within keyboard bounds; app-side, adoption-free, asynchronous. The session does NOT
  discuss third-party keyboard extensions or hit-testing details. This is the
  strongest primary-source anchor: since iOS 17 there is system keyboard
  infrastructure between the digitizer and whatever keyboard UI shows, and it owns the
  keyboard-region touch stream.
- **Hosting hierarchy** [verified, community]: `UITextEffectsWindow >
  UIInputSetContainerView > UIInputSetHostView` is the host-side chain around input
  views (gist.github.com/hoemoon/426dbba155bbddaaa8828a63851b3ec1); extension content
  is composited via `CALayerHost` under `_UIHostedWindow` (project syslogs, KNOWN-12;
  ole/RemoteViewControllers headers). No public material documents per-region touch
  carve-outs anywhere in this chain. [verified absence]
- **iOS 26 Liquid Glass keyboard wrapper** [verified]: real, system-owned, drawn by
  the host around hosted keyboards, with extra margins in glass-adopting native apps
  only (Apple forums threads 793686, 800838). Documented ONLY as a visual enclosure;
  neither thread mentions touch. [verified: both threads read in full, prior pass]
- **Stock keyboard geometry is unpublished** [verified absence]: no
  UIKeyboardLayoutStar / KB6 dumps with authoritative key frames for modern devices
  are publicly available, and Accessibility Inspector cannot interrogate the stock
  keyboard's hierarchy from an app because the keyboard runs out-of-process (pi-research
  run B, 2026-08-13; Apple accessibility-inspector docs).
- **Known in-process stealers are real but already excluded** [verified]:
  edge-gesture/recognizer interference is the documented cause of most custom-keyboard
  touch complaints (forums 128501, 654645; hamdiqbal gist) — Aura has shipped all of
  those fixes and the L1 instrumentation proves the missing touches never reach the
  process at all, so this entire class is not our bug.
- **No ecosystem reports of positional dead zones** [verified absence as of
  2026-08-13]: KeyboardKit issues (incl. #1063 latency thread), Apple forums, Reddit,
  openradar — three sweeps, nothing positional. The iOS 26 extension threads that
  exist are about wrapper visuals and latency.

---

## 4. Geometry: stock key frames at 393 pt vs Aura's, and where the dead stripes sit

**Research outcome on exact stock frames: they are not publicly available.** No
UIKeyboardLayoutStar / KB6 plist dump with authoritative per-key frames for the 393 pt
class exists in public sources, and Accessibility Inspector cannot dump the stock
keyboard's hierarchy from an app because the keyboard runs out-of-process since iOS 17.
[verified absence: pi-research runs A+B, 2026-08-13] The grid model below is therefore
the best available reconstruction; the on-device way to get ground truth is a screenshot
of the stock keyboard overlaid with a pt grid (screenshot px ÷ scale), which the founder
can produce in one minute — worth doing before the §5a experiment.

- Aura at 393 pt (portrait): letter-key pitch 39.3 pt — 33.3 pt visual cap + 6 pt gap —
  side margins 3 pt, row pitch 53 pt (44 pt row + 9 pt spacing), top/bottom insets
  4.5 pt each. Top-row cap centers at x = 3 + 33.3/2 + n×39.3. [verified:
  `KeyboardLayout.swift` `KeyboardMetrics.forWidth` + `KeyboardLayoutSolver`]
- Stock at 393 pt (portrait): 10 letter columns; the classic scaling series (320 pt →
  26 pt caps/6 pt gaps, 375 pt → 31.5 pt caps/6 pt gaps) extrapolates to ~33 pt caps
  with ~6 pt gaps and ~3 pt side margins at 393 pt — i.e. essentially identical to
  Aura's grid. Row caps ~42–43 pt tall with ~11–12 pt vertical gutters. [reasoned —
  community-measured series; confirm against researched numbers / an on-device
  Accessibility-Inspector dump of the stock keys]
- Where stock has NO interior gap in its *visual* grid: nowhere — every adjacent letter
  pair is separated by the ~6 pt gutter; the only gap-free stripes are the 3 pt edge
  margins (where the outer caps run nearly to the screen edge) and the interior of the
  space bar. If the consumer is keyed to stock VISUAL gaps, no stock-aligned 10-column
  layout has a safe interior seam; safety requires misalignment (§5a). [reasoned from
  the grid model]
- Consistency check: the reported dead spots (G–H, T–Y, between rows, space-bottom) all
  sit on stock inter-key gutters under the ~33.3/6 grid. T–Y seam center = exactly
  screen center x = 196.5 pt (columns 5/6 of the 10-key top row). Home row is 9 keys
  centered, so G's *cap center* sits at 196.5 and the G–H seam center is at
  ≈ 216.2 pt (196.5 + 16.65 + 3) — 19.7 pt right of center. Both prior "center stripe
  within ±20 pt" observations (`zero-dead-area.md` E5) and the gap-press observations
  are the same fact under this model: the tested gaps WERE the central ones. [reasoned;
  matches L8]

---

## 5. Workarounds, ranked

None has documented efficacy — no keyboard vendor has shipped (or publicly discussed) an
iOS 26 touch-reliability fix of this class; KeyboardKit's iOS 26-era issues are latency
and visuals, not positional loss. [verified absence: issue-tracker sweeps, runs A+B]
Ranking is by (cost × information value × expected product benefit).

### 5a. RANK 1 — Height-shift / misalignment probe (the decisive experiment; possibly a fix)

One build: grow keyboard height ~+20 pt (moves every row seam relative to stock's rows)
and/or shift the key grid ~4 pt horizontally (asymmetric side margins: 0/6 instead of
3/3). Then re-probe the known dead spots AND Aura's new cap centers that now sit over
stock's old seam positions.

Prediction under the refined model [reasoned]: the host cannot see our layout, so the
dead stripes are keyed to STOCK frames only and will stay at **fixed screen positions**
— they will land ON our shifted caps, and misalignment makes delivery *worse*, not
better. The prompt's alternative ("consumes only where both layouts have gaps") has no
mechanical path — "both layouts" would require the host to know our layout, which it
cannot, short of pixel-content analysis (no precedent anywhere).

Both outcomes pay:
- Stripes stationary at stock-seam screen positions → hypothesis graduates to
  [verified-by-experiment]; misalignment is ruled out as a fix; alignment with stock
  frames becomes a REQUIREMENT (see 5b); the FB report (§6) gains its strongest
  possible signature.
- Stripes move with our keys or vanish → the stock-frame model is wrong; layout
  geometry IS the lever, and this same build is the starting point of the fix.

This is `zero-dead-area.md` §7.3's discriminator, upgraded. Do it first; it re-ranks
everything below.

### 5b. RANK 2 — Align caps to the delivered region; make visual gaps hairline (shippable mitigation)

If delivery is within-stock-frame forwarding, then the *delivered* surface is exactly
the stock key frames — and the correct product response is: (i) keep Aura's key grid
ALIGNED to stock frames (do not misalign — 5a's predicted outcome makes alignment
load-bearing), and (ii) shrink the *visual* gaps to hairlines so users never aim at an
inter-key region; every aimed press lands inside a stock frame and is delivered. Presses
exactly on a seam can still die (delivery, not visuals, is the constraint), but real
typing aims at visible caps, so the user-facing symptom collapses to the tail of the
touch distribution — which nearest-key decoding + the L6 tiling already handle for every
touch that IS delivered. [reasoned mechanism; visual-tiling precedent verified: AOSP/
Gboard draw full-pitch hitboxes with painted insets, `zero-dead-area.md` §6]
Honest limit: under this model the founder's "absolutely no pixel can miss" bar is not
reachable from inside the extension — the residual seam-press loss is Apple's to fix
(§6).

### 5c. RANK 3 — Hosting-mode / input-view-style variations (cheap one-variable tests)

`UIInputView(style: .keyboard)` vs `.default`, `allowsSelfSizing` on/off, keyboard
height change (shared with 5a), `RequestsOpenAccess` on/off, per-host A/B
(Messages/Safari glass hosts vs non-glass third-party hosts), Reduce Transparency
on/off. Each changes host-side treatment of the hosted surface in *some* dimension
(KNOWN-12 proved the host observes `allowsSelfSizing`/fitting-size), and per-host or
per-RT deltas would localize the consumer to the glass wrapper — prime FB evidence. No
documented link from any of these to touch routing. [reasoned; KNOWN-12 machinery
verified in `apple-feedback-known12.md`]

### 5d. RANK 4 (rejected) — One giant key / single full-surface view

The host cannot see the extension's view tree (remote layer hosting; `CALayerHost`
composites pixels, hit-test metadata never crosses the boundary), so consumption cannot
be keyed to our per-key views — L6's exactly-one-tile coverage already IS the
"one giant key" from every observable angle and did not help. The only host-visible
artifact of our keys is painted pixels; the appearance half of that test is subsumed by
5b's hairline gaps. Run A's generic-UIKit finding (any host-side overlay wins hit-testing
over deeper content) reinforces that the fix lives host-side, not in our hierarchy.
[reasoned + verified architecture]

---

## 6. Ready-to-file Feedback Assistant report

Submit via Feedback Assistant (feedbackassistant.apple.com), signed in with the developer
Apple ID. Area: **UIKit** → Keyboard (or "Something else not on this list").
Classification: **Incorrect/Unexpected Behavior**. Before filing, update the two
bracketed version/build strings from the device, and capture a fresh sysdiagnose
immediately after a repro session (Settings → Privacy & Security → Analytics &
Improvements → Analytics Data, or button-chord capture right after the repro).

---

**Title:**
Third-party keyboard extension: touches landing in the inter-key gap regions of the
hosted keyboard surface are never delivered to the extension process; same-spot touches
are delivered to the stock keyboard (iOS 26)

**Platform:** iOS 26 [fill exact version + build, e.g. 26.6 (23G71)], iPhone15,4
(393×852 pt logical display). Extension built with [Xcode version / SDK], deployment
target iOS 17.0.

**Description:**

Our custom keyboard extension (UIKit, hosted in `_UIHostedWindow`) does not receive
certain touches at any depth of the extension process, and the missing touches are
position-dependent: touches on key caps always arrive; hard, slow, deliberate presses in
the visual gaps between keys usually never arrive.

We instrumented the extension at three independent depths simultaneously:
1. a class-level swizzle of `-[UIWindow sendEvent:]` — the raw event entry point for
   every window in the extension process;
2. a passive `UIGestureRecognizer` subclass attached at window level (never leaves
   `.possible`, `cancelsTouchesInView = false`);
3. `hitTest`/`touchesBegan` logging on the container view.

In a controlled session all three depths agreed exactly (38/38/38 touches): every touch
that reaches the process is seen at all three depths, and the missing presses appear at
**none** of them — including the sendEvent swizzle. The touches never enter the
extension process.

Hardware is ruled out: on the same device, the stock Apple keyboard registers a key for
EVERY press at the same physical locations, including deliberate presses aimed at the
visual gaps between keys (stock resolves them to a neighbouring key). The digitizer
demonstrably reports these touches. The presses are hard, slow, repeated,
large-contact-patch presses — not sub-threshold contacts.

In-process interference is ruled out: all system gesture recognizers on the hosting
window inside the extension process (2× `_UISystemGestureGateGestureRecognizer`,
1× `UITapGestureRecognizer`) were neutralized (`delaysTouchesBegan` and
`cancelsTouchesInView` forced false, plus a `gestureRecognizerShouldBegin` veto) — no
change. `preferredScreenEdgesDeferringSystemGestures` is set. The extension's key views
tile 100% of the surface with no view-less pixels, and the background is fully opaque
(Reduce Transparency ON).

Geometry correlation: our keyboard's layout closely matches the stock QWERTY geometry
for this device (letter-key pitch ≈ 39.3 pt: ~33.3 pt caps with ~6 pt gaps at 393 pt
width). The undelivered touches fall in the inter-key regions that coincide with the
STOCK layout's inter-key regions. This is consistent with host-side keyboard
infrastructure hit-testing or classifying touches against the system's own keyboard
layout model for the device and consuming touches that land between its keys, before
forwarding to the hosted extension. A third-party keyboard aligned with stock geometry
loses exactly those touches, with no API to opt out and no way to observe or intercept
them from the extension process.

**Steps to reproduce:**
1. Install the attached sample keyboard extension (or any custom keyboard whose key
   frames match stock QWERTY geometry: ~33 pt caps, ~6 pt gaps at 393 pt) with
   sendEvent-level touch logging.
2. Add the keyboard, open any host app text field, switch to it.
3. Slowly and firmly press directly on a key cap 10 times — observe 10/10 delivered.
4. Slowly and firmly press in the visual gap between two letter keys (e.g. between G and
   H) 10 times.
5. Compare: switch to the stock keyboard and repeat step 4 at the same spots.

**Expected:** every touch on the keyboard surface is forwarded to the extension process
(as the full surface belongs to the hosted keyboard), matching stock behavior where every
press activates a key.

**Actual:** most gap presses are never delivered to the extension process at any depth
(sendEvent sees nothing), while the stock keyboard registers a key for every identical
press. Users experience missed keystrokes.

**Impact:** any custom keyboard that matches the stock layout geometry — which is what
users expect visually — silently drops real keystrokes. There is no API to detect,
prevent, or compensate for this; the touches are invisible to the extension.

**Attachments:** sysdiagnose captured immediately after a repro session; screen recording
with touch indicators showing gap presses (stock registering, extension not);
instrumentation log of the 38/38/38 session showing sendEvent-level silence for the
missing presses.

(Related but distinct previously-filed issue on keyboard hosting: the host-side
keyboard-height ratchet report per `apple-feedback-known12.md` — reference its FB number
when filing so both land with the keyboard-hosting team.)

---

## 7. Sources

Primary / verified:
- WWDC23 session 10281 "Keep up with the keyboard" (Spencer Lewson, Apple) —
  https://developer.apple.com/videos/play/wwdc2023/10281/ (transcript fetched
  2026-08-13; quotes in §2/§3); community notes
  https://wwdcnotes.com/documentation/wwdc23-10281-keep-up-with-the-keyboard/
  (adds: single system-wide keyboard instance since iOS 17).
- Apple docs: Configuring a custom keyboard interface (system sets keyboard width;
  height via Auto Layout) —
  https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface;
  Configuring open access —
  https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard;
  UIWindow.sendEvent, UIGestureRecognizer delivery-order docs (via
  `touch-delivery-loss.md`).
- Apple Developer Forums: 793686, 800838 (iOS 26 glass wrapper, visual-only); 128501,
  654645 (in-process recognizer stealing — excluded class); 801726 (DTS→FB precedent).
- This repo: instrumented 38/38/38 session (L1); commits `27004b1`, `9b2d71f`,
  `4f378ae`; `app-host/keyboards/ios/KeyboardLayout.swift`;
  `docs/research/touch-delivery-loss.md`, `zero-dead-area.md`,
  `apple-feedback-known12.md`; KNOWN-12 syslog captures (`_UIRemoteKeyboards`,
  hosting hierarchy).
- gist.github.com/hoemoon/426dbba155bbddaaa8828a63851b3ec1 (UITextEffectsWindow >
  UIInputSetContainerView > UIInputSetHostView hierarchy);
  gist.github.com/hamdiqbal/f642e2d73d58e76f65a76dc10b44e725 (edge-touch fix — the
  excluded in-process class).

Secondary / research passes:
- pi-research run A 2026-08-13 (host-side architecture; scratchpad `researchA.md`):
  verified absences — no public docs/dumps of `UIInputSetHostView`, `_UIHostedWindow`,
  `BKSHIDEventDeferring` internals; no iOS 26 Liquid Glass touch-routing write-ups; no
  community reports of extension dead zones. Generic UIKit hit-test-precedence analysis
  (technetexperts.com article, 2026-07-01).
- pi-research run B 2026-08-13 (geometry + workarounds; scratchpad `researchB.md`):
  verified absence of public stock key-frame data (UIKeyboardLayoutStar/KB6);
  Accessibility Inspector cannot inspect the out-of-process stock keyboard;
  RequestsOpenAccess mechanics (SO 33257374); tejavineel/keyboard-26 reference project.
- DuckDuckGo sweeps via WebFetch 2026-08-13 (queries in session log): no positional
  dead-zone reports; KeyboardKit tracker negative.
- Ken Kocienda, *Creative Selection* (stock tiled/expanded tap targets); AOSP keyboard
  source (full-pitch hitboxes) — via `zero-dead-area.md`.
