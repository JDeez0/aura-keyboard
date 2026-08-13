# Zero dead area — ground-up research on positional touch dead spots (iOS 26 hosted keyboard)

**Date:** 2026-08-12
**Requirement (founder, verbatim):** "there should be absolutely no room to ever press the keyboard
without a key being activated."
**Scope:** slow-tap (1 Hz) positional dead spots — taps in the G–H / T–Y visual gaps and on the space
bar's bottom edge that never appear even at a window-level recognizer probe inside the extension
process, while key-cap taps deliver 100%. This is a *different* symptom from the fast-typing burst
loss covered in `touch-delivery-loss.md` (that doc's mechanism — recognizer withholding — requires a
continuous touch stream; a 1 Hz tap defeats it, and these taps are silent even at the recognizer
stage where withheld touches are still visible).

---

## 0. Evidence ledger (what is actually known, with provenance)

All on the founder's iPhone, iOS 26, Reduce Transparency (RT) **ON**.

| # | Observation | Provenance |
|---|---|---|
| E1 | 5/5 slow taps on the opaque Q cap delivered; 4/5 G–H gap taps and 5/5 space-bottom taps swallowed, at 1 tap/sec | [verified: on-device probe, commit `67f04f3` message] |
| E2 | Swallowed taps never appear at the extension window's gesture-recognizer probe | [verified: probe commits `0d3ae6e`, `ce1d69f`] |
| E3 | All foreign recognizers on the hosting window (2× `_UISystemGestureGateGestureRecognizer`, 1× `UITapGestureRecognizer`) neutralized (`delaysTouchesBegan`/`cancelsTouchesInView` false) and vetoed via `gestureRecognizerShouldBegin`; dead spots persist | [verified: commits `27004b1`, `9b2d71f`] |
| E4 | `preferredScreenEdgesDeferringSystemGestures = .bottom` shipped | [verified: `AuraKeyboardController.swift:1555`] |
| E5 | Named dead spots (T–Y, G–H, space-bottom) all sit within ~±20 pt of the keyboard's horizontal center; far-left edge delivers | [verified as reported pattern; center-stripe systematic test still pending — commit `85456a5`] |
| E6 | With RT ON the founder's build painted the gap pixels **fully opaque** (`theme.keyboardBackground`) during the alpha-ladder experiments — and the dead spots persisted | [verified: `85456a5` commit message: "the pixel-alpha theory is eliminated (the alpha ladder was a no-op on his device)"] |
| E7 | Key views now TILE the full surface (gutters absorbed into key frames, gaps drawn as cap insets inside each view; Linux test guarantees exactly-one-tile coverage of every point) | [verified: commit `4f378ae`] |
| E8 | Stock Apple keyboard and Gboard type fine at the same typing speeds on this device | [verified: founder reports, `touch-delivery-loss.md`] — but note neither has been tested with deliberate slow taps at the *exact dead coordinates* |

**Correction the commit trail forces on the earlier "transparent pixels" theory.** `67f04f3` concluded
the host passes touches through fully-transparent extension pixels. But under RT-ON the code path in
effect during those measurements returned the *opaque* theme background for the gaps (the
`!isReduceTransparencyEnabled` guard failed), so the founder's gap pixels were never actually
transparent — the alpha 0.02 → 0.05 ladder changed nothing on his device, and the observed
"improvement" at 0.02 (4/5 → fewer drops) is within the noise of a 5-tap sample. `85456a5` already
records this. Net: **extension-side pixel alpha is not the lever.** [verified: code path + commit
trail] Two follow-ons:

- The cap-vs-gap difference in E1 was therefore never opacity — it was **location** (cap centers vs
  the center gap line). The dataset is consistent with a positional mechanism from the start.
- `91ba0d5` later reverted iOS 26 to a fully `.clear` background (for chrome matching). If any
  pixel-alpha pass-through effect does exist host-side, the current build re-exposes it; but E6 says
  alpha was not sufficient to fix the dead spots even when fully opaque, so this revert is safe with
  respect to *this* bug. [reasoned from E6]

---

## 1. What the window-probe silence does and does not prove

The strongest claim in circulation — "the touch never arrives at the extension process" — is *almost*
proven, with two residual in-process blind spots worth closing before treating it as fact:

1. **Multiple windows.** UIKit hit-tests each event against every window in the process
   (`UITextEffectsWindow`-class windows exist in keyboard extensions). A recognizer probe attached to
   one window never sees touches another window claims. A `UIWindow.sendEvent(_:)` swizzle (installed
   on the class, so it covers **every** window in the process) is the true process-entry instrument;
   the recognizer probe is not. [verified mechanism: Apple docs `UIWindow.sendEvent`; swizzle
   precedent sentry-cocoa — see `touch-delivery-loss.md` Q4]
2. **Hit-test-to-nothing is not a drop.** If `hitTest` resolved to no subview, the window itself
   becomes the hit view and window-attached recognizers still see the touch — so probe silence cannot
   be explained by an in-process hit-test hole. This *strengthens* the upstream-loss reading, and the
   `85456a5` coarse-zone hitTest log closes the last gap. [verified mechanism: UIView.hitTest default
   returns self when `point(inside:)` passes]

With a sendEvent-level account showing zero, "never entered the process" becomes [verified]. Until
then it is [reasoned, high confidence].

Upstream of the process there are exactly three places a physical fingertip contact can die:

- **(A) The digitizer never emits a HID event** (hardware, screen protector, or sub-threshold
  contact).
- **(B) SpringBoard/system-level consumption** (system gesture gates, host-side affordances) — would
  affect the stock keyboard too if keyed to screen regions.
- **(C) Hosting-machinery consumption specific to extensions** (the host app process or the
  `_UIHostedWindow`/remote-view plumbing eats it) — stock keyboard immune (it runs in-process in the
  host).

Every experiment in §7 is chosen to discriminate A vs B vs C.

---

## 2. Q1 — System-owned interactive elements over a hosted keyboard's area (iOS 26 iPhone)

Inventory of everything that plausibly overlays or gates the keyboard rectangle, host-side:

| Element | Region | Short-tap behavior | Developer lever | Fits the center stripe? |
|---|---|---|---|---|
| **Home-indicator system gesture band** | Bottom edge, full screen width, ≈ bottom 20–34 pt | Touch-downs in the band are gated in SpringBoard (BKS event deferring) until disambiguated from a home swipe; a short tap is normally delivered *late*, not dropped — but delivery to an out-of-process hosted keyboard is the least-tested path of that machinery | `preferredScreenEdgesDeferringSystemGestures` includes `.bottom` (shipped, E4). `prefersHomeIndicatorAutoHidden` is a view-controller property the system does not honor for keyboard extensions [reasoned — no documented support] | Only for **space-bottom**, and only if the space bar's bottom edge actually reaches within ~24 pt of the screen bottom — read the shipped geometry probe (`AuraKeyboardController.swift:1788`) to settle this. Cannot explain G–H or T–Y. Note Apple's own keyboard never places an active key in that band — the strip below its space row is passive chrome. [reasoned] |
| **Liquid Glass keyboard wrapper** (host-side surface drawn around/behind the extension) | Entire keyboard rectangle plus margins in glass-adopting hosts | Documented only as a *visual* enclosure; the two primary threads describing it (Apple forums 793686, 800838) say nothing about touch. iOS 26 glass surfaces built with `.interactive()` do carry their own recognizers (scale/shimmer/tap effects) [weak source: LiquidGlassReference, conorluddy] — but a wrapper consuming touches would produce uniform loss over the whole surface, not a ~40 pt center stripe | None documented | **No** (wrong shape) |
| **Keyboard grabber / undock / resize affordance** | iPad-only historically (floating-keyboard grabber at keyboard bottom-center) | Consumes drags at the grabber | None | No evidence any iPhone variant exists on iOS 26 [unverified — no primary source either way]. Worth one glance at a screen recording for any affordance pixel at the dead coordinates |
| **Dictation / globe pill** | Stock keyboard only (bottom corners of the *system* keyboard's chrome row); iOS shows no mic/globe overlay over third-party keyboards | n/a | n/a | No |
| **Trackpad mode (space long-press)** | A feature *inside* whichever keyboard implements it; not a host-side overlay | n/a | n/a | No |
| **Host app `UITextInteraction` / loupe / selection handles** | The text view's own bounds, which sit *above* the keyboard rectangle | n/a | n/a | No — does not extend over the keyboard [reasoned: selection UI is clipped to the text container region] |

**Conclusion of the inventory:** no documented or reverse-engineered system affordance occupies a
vertical stripe at the keyboard's horizontal center on iPhone. The one region with a real system
claim on touches — the home-indicator band — can only explain the space-bottom spot, and only
conditionally on geometry. **The center-stripe pattern matches no known software overlay**, which is
precisely why the non-software hypotheses (§4, H1/H2) must be promoted rather than assumed away.
[reasoned from the inventory above]

---

## 3. Q2 — How the hosting machinery routes touches (and what could carve out regions)

- Keyboard extensions render via remote layer hosting: the extension's layer tree is composited in
  the host by a `CALayerHost` inside `_UIRemoteView`/`_UISizeTrackingView`, under an in-host
  `_UIHostedWindow`; input is routed to the extension process by BackBoard's event-deferring
  machinery (`BKSHIDEventDeferringEnvironment` et al.), which defers *the keyboard scene's region as
  a whole* to the extension. [verified architecture: this project's own syslog captures (KNOWN-12
  investigation) + ole/RemoteViewControllers headers; deferring granularity **reasoned** — no public
  documentation of per-region carve-outs inside a hosted keyboard]
- Nothing in the known hosting design consults the extension's *view layout* or *pixel alpha* when
  deciding forwarding — routing is scene/window-granular. A mechanism that drops gap taps but
  forwards cap taps 20 pt away is therefore **not explicable by any documented hosting behavior**.
  [reasoned]
- Public-reports sweep: no report found — Apple forums, KeyboardKit/FUTO/OpenBoard/tasty issue
  trackers, Stack Overflow, Reddit — of *position-dependent* dead touch areas in iOS 18/26 keyboard
  extensions. The iOS 26 keyboard-extension threads that exist are about the glass wrapper's
  *visuals* (793686, 800838) and general latency/perf. [verified absence as of 2026-08-12, two
  research passes; secondary-source pass 2026-08-12 likewise surfaced nothing positional]
- iOS 26 does have a broad, well-reported *general* keyboard reliability regression (missed taps,
  lag) affecting even the stock keyboard (see `touch-delivery-loss.md` Q5) — relevant only as a
  reminder that the stock-keyboard control in §7 needs to be run at the exact dead coordinates, not
  taken on faith. [verified: TechRadar 2025-11-19; MacRumors 2469577]

---

## 4. Hypotheses, ranked by fit to the evidence

| Rank | Hypothesis | Fits E1–E8? | Class (§1) |
|---|---|---|---|
| **H1** | **The touch never becomes a HID event.** A deliberate slow tap *aimed at a 6 pt (~2 mm) visual gap* is executed with the fingertip's tip — small contact patch, low force — the classic sub-threshold capacitive contact. Cap taps are ordinary full-pad taps. The keyboard's horizontal center is also the highest-wear zone of any screen protector. | Explains total silence at every software stage (A-class loss), the stochastic 4/5, the cap/gap split, and "far-left works" (those taps were ordinary cap taps). Center clustering = where gaps were tested + where protector wear concentrates. | A |
| **H2** | **Digitizer defect: weak/dead sense column near x = center.** A marginal electrode column produces exactly a vertical stripe of dropped or displaced touches spanning all rows. | Fits the stripe geometry precisely; slightly disfavored because cap taps *at center* (G, H, T, Y caps) deliver — a truly dead column ~2 mm wide sparing adjacent caps is possible but tight. | A |
| **H3** | **Host-side consumption keyed to *system* keyboard geometry** — some SpringBoard/host affordance or gesture gate living at the keyboard's center (undocumented; §2 inventory found no candidate). | Only hypothesis left standing if the stock keyboard passes the same-spot control; currently has zero positive evidence and no documented mechanism. | B or C |
| **H4** | **Home-indicator band gating** for the space-bottom spot specifically. | Plausible for that one spot iff geometry puts it in the band; irrelevant to G–H/T–Y. | B |
| **H5** | **In-process loss the window probe can't see** (second window claims the touch; gate acts before recognizers). | Disfavored by E3 (gates neutralized) and §1.2; killed or confirmed outright by the sendEvent swizzle. | in-process |
| ~~H6~~ | ~~Extension pixel alpha pass-through~~ | **Retired** — refuted by E6 (opaque under RT, still dead). | — |

---

## 5. Q3 — What the stock keyboard does with a G–H gap tap (prediction)

- Apple's keyboard has **zero inactive interior area by construction**: key hit regions tile the
  full keyboard pitch (visual gaps are paint inside the targets), and target boundaries additionally
  shift dynamically toward letters the language model expects next. [verified concept: Ken Kocienda
  (iPhone keyboard author), *Creative Selection* — pat-tern of enlarged/derived tap targets;
  observable: Accessibility Inspector shows stock key frames abutting] So any tap the digitizer
  *reports* in the G–H gap types G or H — every time.
- **Prediction for the founder's control test:** on healthy hardware, slow taps at the exact Aura
  dead coordinates, on the stock keyboard, with the same finger technique, type a letter ≥ 19/20.
- **Three-way read of the result:**
  - Stock types a letter every time → the panel reports those touches → A-class loss is exonerated →
    the mechanism is B/C software, extension-specific (H3), and worth Apple's attention.
  - Stock is also silent at those spots → the touch never existed electrically (H1/H2): re-run with
    a deliberate **flat thumb pad centered on the gap**; if that registers, it's contact technique
    (H1); if even flat pads fail on a stripe, it's panel/protector (H2) — remove any screen
    protector and re-test, then hardware diagnostics.
  - Stock is intermittently silent → consistent with H1 plus the known iOS 26 general regression;
    treat as H1.

---

## 6. Q4 — How other keyboards guarantee full-surface activation

- **AOSP/Gboard model** (the industry reference): key *hitboxes* tile the full key pitch — gaps and
  paddings are drawn inside the key; there is no owner-less pixel. [verified: AOSP
  `KeyboardParams`/`Key` construct keys from the full grid pitch with visual insets applied at draw
  time] Aura now matches this exactly via `KeyboardLayoutSolver.tile()` (E7), with a Linux test
  pinning exactly-one-tile coverage. **Keep this regardless of the dead-spot outcome — it is the
  software half of the founder's requirement, now guaranteed by test.**
- **KeyboardKit** (SwiftUI): keys are padded buttons — the gesture area is the padded frame, the
  visual key is drawn inset — same tiling result. No gap-dead-zone issues on file for iOS 18/26.
  [verified: KeyboardKit source pattern + issue-tracker sweep]
- **tasty-imitation-keyboard**: flat forwarding view + nearest-key resolution over the whole
  surface (Aura's pre-tiling model). No positional-dead-zone reports. [verified: repo issues]
- **View-per-key with abutting frames vs flat container, as seen from the host:** no known
  host-side difference — forwarding is scene-granular (§3), and no evidence anywhere that the host
  inspects hosted view geometry. The tiling change is correct for in-process guarantees, but there
  is no mechanism by which it can fix a loss that precedes the process. Expect it NOT to move E1's
  numbers if §1's upstream reading is right — do not read a persisting dead spot as "tiling
  failed". [reasoned]

---

## 7. Ranked experiments (cheapest discriminator first)

Each item lists cost and exactly what each outcome means. 1–4 are a single founder device session
with zero or near-zero code.

1. **Stock-keyboard same-spot control** (zero code). Slow taps at the exact dead coordinates on the
   stock keyboard. Three-way read in §5. **This single test routes the entire remaining
   investigation** — it splits A-class (hardware/technique) from B/C-class (software) with one
   observation.
2. **Contact-patch control on Aura** (zero code). Same dead gap, two techniques: precise fingertip
   tip vs flat thumb pad centered on the gap. Flat pad delivers → H1 (sub-threshold contact);
   requirement is already met for real typing (real typing is full-pad). Also: remove any screen
   protector and repeat (H2 protector-wear variant).
3. **Geometry-shift test** (zero code — *the* clean H2/H3 discriminator). Enable **one-handed
   keyboard mode** (keyboard shifts left/right) and/or rotate to landscape, then re-probe: do the
   dead spots stay at fixed *screen* coordinates (→ H2 hardware stripe / H3-screen-keyed) or move
   with the *keys* (→ keyed to keyboard geometry, software, H3-layout-keyed)? No software dead zone
   should track physical screen position under a layout shift.
4. **Drag-through digitizer trace** (zero code, logs exist). Touch down on F, slide slowly through
   the G–H gap to J; watch `touchesMoved` (or the coarse-zone log) for a blackout or coordinate
   jump crossing the stripe. A healthy panel reports a continuous track; a weak column shows
   dropout/jump precisely there. (Stock trackpad-mode cursor smoothness across the center is the
   same test without code.)
5. **sendEvent-swizzle accounting** (small code; pattern already written in
   `touch-delivery-loss.md` §Action-plan). Class-level `UIWindow.sendEvent` hook = every window in
   the process. Confirms "never entered the process" as [verified] and kills H5. Run it in the same
   session as 1–4.
6. **Host A/B + RT A/B** (zero code). Same dead spots in a glass-native host (Messages/Safari) vs a
   non-glass host (extension's own host app / Instagram), and with Reduce Transparency OFF. Any
   per-host or per-RT difference implicates the host-side wrapper (H3/C-class) and becomes prime
   Feedback Assistant evidence.
7. **Space-bottom geometry read** (zero code — log already ships, `AuraKeyboardController.swift:1788`).
   From the geometry probe output, compute the space bar's bottom edge distance from the physical
   screen bottom. Inside ~24 pt → H4 is live for that one spot; the correct *product* response is
   Apple's own: keep the bottom band passive chrome, never an active key edge — i.e. ensure the
   space KEY's touch tile ends above the band and the chrome bar absorbs it (verify the tiled space
   frame from E7 doesn't extend into it). If outside the band, H4 is dead.
8. **If (and only if) the stock control passes and sendEvent shows zero — escalate.** Feedback
   Assistant framing:
   - *Title:* "Third-party keyboard extension: touches in specific interior regions of the hosted
     keyboard are never delivered to the extension process (iOS 26)".
   - *Body:* the E1 numbers; window-probe + sendEvent-swizzle methodology ("touches absent at
     process entry"); stock-keyboard same-spot control passing (proves digitizer reports the
     touches); recognizer-neutralization already done (rules out the usual delaysTouchesBegan
     answer); per-host A/B result; RT state; sysdiagnose captured immediately after a repro
     session; screen recording with touch indicators. Reference the glass-wrapper threads 793686 /
     800838 so it lands with iOS 26 keyboard-hosting context. Same submission mechanics as
     `apple-feedback-known12.md`.
   - *Workaround ladder to try while waiting* (each is a one-variable device test, none has
     documented efficacy — all [reasoned]): root-view style variations (`self.inputView` with
     `allowsSelfSizing`, per the KNOWN-12 machinery — changes how the host treats the hosted
     surface); a fully opaque background build (diagnostic only — re-tests H6 under RT-OFF
     conditions); keyboard height +20 pt (moves every row off the suspect screen stripe — if the
     dead spots move with the keys it also serves experiment 3); `RequestsOpenAccess` toggle
     (changes extension sandbox profile; no mechanism known, cheap to eliminate).

**Standing software posture regardless of outcome:** the tiling guarantee (E7) plus
container-level nearest-key resolution *is* the complete software half of "no room to press without
a key activating" — every deliverable pixel resolves to a key, by test. Everything upstream of the
process is diagnosis-then-escalation, not code.

---

## 8. Sources

- This repo: commits `67f04f3`, `18f63e2`, `85456a5`, `4f378ae`, `91ba0d5`, `27004b1`, `9b2d71f`,
  `0d3ae6e`, `ce1d69f`; `docs/research/touch-delivery-loss.md` (fast-typing companion, incl. its
  primary-source list); `docs/research/apple-feedback-known12.md` (FB mechanics).
- Apple docs: UIGestureRecognizer delivery order / `delaysTouchesBegan`; `UIWindow.sendEvent(_:)`;
  `preferredScreenEdgesDeferringSystemGestures`.
- Apple Developer Forums: 793686, 800838 (iOS 26 glass wrapper — visual-only), 128501, 654645
  (recognizer stealing precedents).
- ole/RemoteViewControllers headers (hosting architecture); project syslog captures (KNOWN-12).
- Ken Kocienda, *Creative Selection* (stock-keyboard tap-target design).
- AOSP keyboard source (hitbox-tiling model); KeyboardKit source + issues; tasty-imitation-keyboard
  issues.
- Secondary-source research pass 2026-08-12 (pi-research, report in session scratchpad
  `research_out.md`): [LiquidGlassReference](https://github.com/conorluddy/LiquidGlassReference)
  (glass `.interactive()` recognizer behavior — [weak source]);
  [UIKit hit-testing mechanics](https://shawnbaek.com/2024/03/26/ios-hittesting-a-view-hittest-pointinside/);
  [Apple Support thread 255478018](https://discussions.apple.com/thread/255478018) (periphery
  digitizer-defect pattern, iPhone 15 era). Its remaining claims (Liquid Glass main-thread
  starvation as a *drop* mechanism) were not adopted — no primary source, and starvation produces
  latency, not positional silence.
