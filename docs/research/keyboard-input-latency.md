# Keyboard Input Latency: Making Aura Feel as Snappy as the System Keyboard

**Date:** 2026-08-12
**Context:** Founder reports Aura feels "slightly slower/muddier" than Apple's keyboard at full typing speed — haptics and visual feedback feel slightly delayed/inaccurate. This doc covers every technical layer contributing to perceived key-press latency and accuracy, with sources. Claims are tagged `[verified: source]` or `[reasoned]`.

---

## 0. Why small latencies matter (the perceptual budget)

- Human motor control is affected by feedback latency *below* the threshold of conscious perception: "One does not necessarily need to perceive latency consciously to be affected by it." Increased typing latency measurably causes slower typing, more errors, more eye/muscle strain, and more conscious attention spent on typing. [verified: Pavel Fatin, "Typing with Pleasure"](https://pavelfatin.com/typing-with-pleasure/)
- Jitter (variable latency) is worse than a constant delay, because the motor system's forward model can compensate for a *predictable* delay but not an unpredictable one. "Even small delays in feedback data might result in much bigger disturbances in typing." [verified: same source]
- **Implication for Aura:** the complaint "slightly muddier" is exactly what sub-conscious latency + jitter feels like. The goal isn't just lower average latency; it's *consistent, same-frame* feedback with near-zero variance. [reasoned]
- The iOS touch pipeline baseline: WWDC 2015 "Advanced Touches" states a well-optimized iOS 8 app had ~4 frames (~67ms) of touch-to-display latency; with iOS 9 low-latency techniques (coalescing, prediction, low-latency CA path) "you can get down to approximately one and a half frames of latency." [verified: WWDC 2015 session 233 transcript, asciiwwdc.com/2015/sessions/233]
- Even the recent OS itself isn't immune: Apple shipped "improved keyboard accuracy when typing quickly" in iOS 26.4 after months of missed-keystroke complaints from fast typists (bug appeared only at speed; disabling swipe typing / predictive text mitigated it). This confirms fast-typing rollover paths are the fragile part even for Apple. [verified: Notebookcheck, "Apple took months to fix a basic iPhone keyboard issue"; Apple Community thread 256143189]

**Latency budget targets** [reasoned, derived from the above]:
- Touch-down → key highlight visible: same frame or next frame (≤ 8–16ms of app work; display adds its own scanout).
- Touch-down → haptic fired: < 10ms of app work (haptic hardware adds its own; prepared Taptic Engine minimizes it).
- Touch-up (or rollover-commit) → character in proxy: not visually critical, but must never block the *next* touch's feedback.

---

## 1. Touch delivery: how events reach you, and what adds delay

### 1.1 Delivery mechanics
- Touch events are delivered to the main thread's run loop; UIKit delivers one "main" touch update per display frame, with intermediate samples available via coalescing (see §1.4). [verified: WWDC 2015 session 233]
- The biggest app-controlled contributor is main-thread availability: if the main thread is busy when the touch event arrives, delivery waits. "Minimize the amount of work that your application needs to do" is Apple's #1 latency advice. [verified: WWDC 2015 session 233]

### 1.2 Gesture recognizers add latency — use raw touch handling for keys
- `delaysTouchesBegan` (default `false`): when `true`, the window *suspends delivery* of began-phase touches to the view until the recognizer resolves — guaranteed added latency. Keep it `false` everywhere in the keyboard's view hierarchy, and audit for any recognizer that sets it. [verified: Apple docs, UIGestureRecognizer.delaysTouchesBegan]
- Even with `delaysTouchesBegan = false`, recognizers introduce *conceptual* latency: a `UITapGestureRecognizer` only fires on touch-up; a `UILongPressGestureRecognizer` waits `minimumPressDuration` (default 0.5s); requiring-failure dependencies (`require(toFail:)`) make one recognizer wait for another to fail before firing. Any key feedback driven by recognizer *recognition* (rather than raw touch phase) inherits these waits. [verified: Apple UIGestureRecognizer docs; WWDC 2010 session 121 "gesture recognizers are set to delay touchesBegan… will guarantee to introduce latency"]
- System edge gestures add their own delay near screen edges (iOS waits to see if the user is performing a system gesture) — relevant for bottom-row keys near the home indicator. `preferredScreenEdgesDeferringSystemGestures` exists for full apps; keyboard extensions can't control the host app's setting, so bottom-edge keys inherently see slightly deferred touches. [verified: Igor Kulman, "Why iOS gestures lag at the screen edges"; deferral control in extensions: reasoned]
- **Established practice:** the canonical open-source Apple-keyboard clone (`tasty-imitation-keyboard`) uses **no gesture recognizers at all** — a single `ForwardingView` overrides `touchesBegan/Moved/Ended/Cancelled` and dispatches `UIControl`-style events (`.touchDown`, `.touchDragEnter/Exit`, `.touchUpInside`, `.touchCancel`) itself. [verified: github.com/archagon/tasty-imitation-keyboard, ForwardingView.swift]
- KeyboardKit learned this the hard way: their old multi-gesture setup had "an almost undetectable delay" vs the native keyboard; they rebuilt the engine so "the gesture engine now works with *one single gesture*, which means that feedback will be immediate and there is no risk of conflicting gestures." One unified touch pipeline, no competing recognizers. [verified: KeyboardKit blog "Keyboard Typing Explained" + KeyboardKit gestures feature page]

**Recommended architecture** [reasoned, matching tasty-imitation-keyboard + KeyboardKit convergent design]: one full-keyboard touch-interception view handling raw touches, owning a `[UITouch: Key]` map, dispatching down/drag/up semantics to key models. No per-key UIButtons, no per-key recognizers. Long-press (alt characters), repeat (backspace), and drag (space cursor) implemented as timers/thresholds *inside* the raw-touch state machine so the touch-down path never waits on them.

### 1.3 Multitouch and rollover (the fast-typist case)
- Fast typists overlap touches: finger 2 lands on the next key before finger 1 lifts. If the keyboard tracks only one touch (or lets UIKit's default single-touch behavior drop the second), keys get swallowed at speed — the classic "muddy at full speed" symptom. [reasoned]
- Requirements:
  - `isMultipleTouchEnabled = true` on the touch-interception view (default is `false` on UIView — a silent key-swallower). [verified: tasty-imitation-keyboard sets `self.isMultipleTouchEnabled = true` and keeps `var touchToView: [UITouch: UIView]` to track each touch independently]
  - Every touch phase handler must iterate **all** touches in the set and resolve each against its own tracked key — never `touches.first`. [reasoned]
  - `touchesCancelled` must be handled identically to ended-without-commit (system can cancel touches at any time, e.g. incoming call, system gesture); leaking an entry in the touch→key map leaves a key stuck highlighted. [verified: ForwardingView implements touchesCancelled firing `.touchCancel`; consequence reasoned]
- **Rollover commit:** Apple's keyboard lets a second key press begin while the first finger is still down, and typing at speed works with fully overlapping touches (two-thumb typing has worked since iPhone OS 1; shift is documented to support hold-shift-tap-letter multitouch). The precise commit rule — whether the first character commits on the *second* touch-down or each commits on its own touch-up — is not documented anywhere Apple-official that I could find. [verified: multitouch typing/shift-hold: Apple Support "Type with the onscreen keyboard"; exact commit timing: **unverified — needs a 2-minute device test**, see checklist item 2]
- What is safe to implement regardless [reasoned]: on `touchesBegan` for touch N+1, if touch N is still down on a character key, commit touch N's character immediately (rollover commit). This makes overlapped typing feel instant, matches observed system-keyboard behavior, and can't lose keystrokes. It also means per-key feedback (highlight/haptic) is *always* on touch-down, so commit timing never affects feel.

### 1.4 Coalesced and predicted touches; ProMotion touch scanning
- Since iPad Air 2, hardware scans touches at 120Hz even when the display refreshes at 60Hz: "it scans for touches at twice the rate of all other iOS devices." iOS delivers one main touch per frame plus intermediates via `UIEvent.coalescedTouches(for:)`. [verified: WWDC 2015 session 233]
- `UIEvent.predictedTouches(for:)` returns the system's predicted future touch positions; use only the *latest* event's predictions and never mix them into stored stroke data. [verified: WWDC 2015 session 233; Apple docs predictedTouches(for:)]
- **Relevance to a keyboard** [reasoned]: coalesced/predicted touches matter mainly for *swipe typing* and space-bar cursor drag (smoother, lower-latency path sampling), not for discrete taps — a tap's `touchesBegan` is already delivered at first opportunity. Don't add coalescing work to the tap path; it's pure overhead there.
- ProMotion iPhones scan touch input at higher rates and deliver touches aligned to the current refresh cadence; the practical win for taps comes from the display running at 120Hz (next-frame feedback in ~8ms instead of ~16ms), which is §7's topic. [reasoned; display side verified in Apple ProMotion doc]

---

## 2. When to register the key

What the system keyboard does, per the best available non-Apple documentation (KeyboardKit's write-up of native behavior, which they reverse-engineered to imitate) [verified: KeyboardKit blog, "Keyboard Typing Explained"]:

| Event | System keyboard behavior |
|---|---|
| Touch-down on character key | Key highlight + input callout ("popup") appears; haptic/audio fires |
| Touch-up inside | Character is inserted ("a character key should just insert the character when it's **released**, but only if it's released within its bounds") |
| Touch-down on backspace | Deletes **on press**, then repeats while held |
| Space | Inserts on release; long-press+drag moves cursor |
| Shift | Toggles on release; double-tap = caps lock; supports hold-shift-multitouch |
| Drag off a key | Callout follows the finger; release outside cancels or commits the key under the finger |

Key points:

- **All *feedback* is on touch-down; only the *text mutation* is on touch-up** (for character keys). This is the crucial separation: perceived latency is governed by the touch-down path, which must be feedback-only and dirt cheap. Commit-on-release is what enables slide-to-adjacent-key correction and callout selection. [verified: KeyboardKit blog for the down/up split; framing reasoned]
- Note: an Apple accessibility page says "iPhone responds to a tap when you lift your finger" — that's describing tap semantics/Touch Accommodations, and is consistent with commit-on-release. [verified: Apple Support, keyboard/touch accessibility settings]
- **Nearest-key hit testing, not strict bounds.** tasty-imitation-keyboard doesn't hit-test key frames at all — `findNearestView()` computes distance from the touch point to every key's frame and picks the nearest, so touches in gutters and slightly outside a key still resolve. "This enables detection of touches on nearby keys even when not directly over them, critical for keyboard usability." [verified: ForwardingView.swift]
- Apple goes further with **dynamic hit areas**: invisible touch zones around keys grow/shrink based on what the language model expects next (Ken Kocienda's "touch zones" / key-charge model from the original iPhone keyboard; autocorrect also considers neighbors of the tapped key). A static nearest-key resolve is the floor; probability-weighted key targeting is the ceiling. [verified: Kocienda, *Creative Selection*, via multiple secondary summaries — the book itself is the primary source; implementation details reasoned]
- **Perceived "accuracy" at speed is mostly hit-tolerance, not latency** [reasoned]: at full speed, touch centroids drift toward key edges and gutters. Strict-bounds hit testing converts that drift into wrong/missed keys, which users describe as the keyboard feeling "off" or "muddy" even when frames are fast. If Aura hit-tests strict key frames (or worse, relies on per-key views' default hitTest), this alone could explain the accuracy half of the complaint.
- Sloppy-touch interplay with commit-on-release [reasoned]: since commit happens on release, the *release* position matters too. System behavior commits the key that the touch is currently resolved to (with drag-enter/exit updating it), with nearest-key tolerance. Make sure a release 2pt into the gutter doesn't cancel the key.

---

## 3. Visual feedback rendering (highlight + popup on touch-down)

Goal: highlight visible in the same CA transaction as the `touchesBegan` that caused it — i.e., the very next frame the display shows.

- **Do the state change synchronously in `touchesBegan`.** Touch delivery → your handler → CA commit for that frame is the fast path; anything deferred (async dispatch to main, `setNeedsLayout` + wait for layout pass, notification hops) risks slipping a frame. [reasoned, from WWDC 2015's "minimize work" + CA commit model]
- **Kill implicit animations on the press path.** Changing a CALayer property outside `UIView.animate` creates an implicit ~0.25s animation on standalone layers; UIView-backed layer property changes via UIKit are not implicitly animated, but any direct sublayer manipulation (popup layers, highlight layers) *is*. Wrap press-path layer changes in `CATransaction.begin(); CATransaction.setDisableActions(true); … commit()` — "the new values are reflected immediately." [verified: Apple Core Animation Programming Guide, "Changing a Layer's Default Behavior"]
- **No `UIView.animate` on press.** Default UIKit animation curves ease in — a 0.2–0.3s ease-in on a highlight means the first frames are nearly invisible, which reads as delay. Press feedback should be a hard cut (or ≤50ms linear); release feedback can animate. [reasoned; standard practice — Apple's own key popups appear instantly on press, verified by observation of system keyboard]
- **Preallocate, don't create.** Creating the popup view/layer, its text layer, and its shadow on first press costs allocation + first-layout + first-raster inside the touch handler. Pre-build one (or a small pool of, for multitouch) popup layer(s) at keyboard load; on press, only set `position`, `string`/contents, and `hidden = false`. [reasoned; consequence of CA rendering model]
- **Shadow cost:** a `CALayer` shadow without `shadowPath` forces offscreen rendering to compute the shadow from alpha each frame. Set an explicit `shadowPath`, and for static key chrome enable `shouldRasterize` (with correct `rasterizationScale`) *or* bake shadows into images. The popup's shadow especially — it appears the same frame as touch-down. [verified: long-standing Apple guidance in Core Animation docs/Instruments "offscreen rendering" checks; specific cost magnitude reasoned]
- **Avoid layout invalidation on press.** Highlighting must not trigger Auto Layout (`setNeedsLayout` on ancestors, constraint changes, `systemLayoutSizeFitting`). A keyboard full of constraints that gets invalidated per keypress will hitch at speed. Position popups by setting layer frames/positions directly. [reasoned; tasty-imitation-keyboard likewise does manual frame layout]
- **CADisplayLink alignment:** for discrete taps you don't need a display link — synchronous handling inside the touch callback already lands in the current frame's commit. A display link is useful for *continuous* feedback (swipe trail, cursor drag) to align updates to refresh. [reasoned]
- One quirk from the imitation keyboard: it found an empty `draw(_:)` override "fixes touch recognition behavior" on its forwarding view — i.e., ensure your touch-interception view actually has renderable content/backing store, or hitTest can behave unexpectedly with `isOpaque`/empty views. [verified: ForwardingView.swift comment; mechanism reasoned]

---

## 4. Haptics

### 4.1 What's available in a keyboard extension
- **Haptics in keyboard extensions require Full Access.** Without Full Access, `UIFeedbackGenerator` calls are silently no-ops in the extension. This has been true since at least 2016 and remains the state on current iOS — Gboard's key-press haptics likewise require Full Access. [verified: Apple Developer Forums thread 63493; Gboard behavior via Gadget Hacks/KnowTechie writeups]
- The system keyboard's own haptics (Settings → Sounds & Haptics → Keyboard Feedback → Haptic, iOS 16+) use private system integration; third-party keyboards do not inherit that setting and must implement their own haptics (Full Access permitting). [verified: Apple Support HT/102463 for the setting; "not inherited by third-party keyboards" reasoned + consistent with Gboard shipping its own toggle]
- **CoreHaptics (`CHHapticEngine`) is unreliable in app extensions** — reports of missing `hapticpatternlibrary.plist` (error 260) and unavailable APIs in extension contexts. Even in apps, CHHapticEngine has engine-start latency you'd have to manage. Use `UIFeedbackGenerator` family in the extension. [verified: Apple Dev Forums threads on CHHapticEngine in extensions; recommendation reasoned]

### 4.2 Getting minimum haptic latency
- `prepare()` is the whole game: "While the generator is prepared, you can trigger feedback with lower latency." But: "Calling prepare() and then immediately triggering feedback (without any time in between) does not improve latency" — the engine needs lead time. The Taptic Engine idles again after feedback fires, after "a short period of time passes (typically seconds)," or on dealloc. Repeatedly calling prepare() without ever firing eventually gets ignored. [verified: Apple docs, UIFeedbackGenerator.prepare()]
- **Pattern for a keyboard** [reasoned, direct application of the doc]:
  - Keep one long-lived generator (don't allocate per keypress — allocation + engine spin-up per key is exactly the "delayed haptic" feel).
  - Call `prepare()` when the keyboard appears, and **immediately after every `impactOccurred()`** ("If you might trigger additional feedback within the next few seconds, immediately call prepare()"). During a typing burst this keeps the engine hot continuously.
  - Optionally re-`prepare()` on `touchesBegan` for the *next* expected key — but the same-key fire must not wait on it.
- **Fire the haptic synchronously in `touchesBegan`,** before any other work in the handler (even before the visual update — the haptic hardware path has its own latency, so give it the earliest possible start). Never dispatch it async. [reasoned]
- **Which generator/parameters:** Apple's keyboard haptic is a very light, crisp tick. Closest public equivalents people converge on: `UIImpactFeedbackGenerator(style: .light)` with `impactOccurred(intensity: ~0.7)`, or `.rigid` at low intensity (`.rigid`/`.soft` styles exist since iOS 13; `impactOccurred(intensity:)` allows 0–1 scaling). `UISelectionFeedbackGenerator` is another candidate (it's the light "picker tick") but offers no intensity control. Exact system-keyboard parameters are private — pick by A/B on device against the system keyboard with Keyboard Feedback → Haptic enabled. [verified: API surface (styles, intensity param) Apple docs; specific values reasoned/community practice]
- iPad note: most iPads have no Taptic Engine; guard with capability checks and don't build feel around haptics there. [verified: Nutrient blog "Haptic feedback across iPad and iPhone"]

---

## 5. Audio (key click)

- The sanctioned path: adopt `UIInputViewAudioFeedback` on your input view, return `true` from `enableInputClicksWhenVisible`, and call `UIDevice.current.playInputClick()` on key-down. "A click plays only if the user has enabled keyboard clicks in Settings > Sounds, and only if the input view is itself enabled and visible." This is the system click — same sound, system-managed, respects ringer/silent, no audio session needed. [verified: Apple docs, UIDevice.playInputClick() + UIInputViewAudioFeedback]
- **Known failure mode:** called from a keyboard extension *without Full Access*, `playInputClick()` has been reported to hang for several seconds instead of clicking — i.e., gate it on `hasFullAccess`. (Historically click sound also simply didn't play without Full Access.) [verified: Apple Dev Forums threads 84252 / 63493-adjacent reports; treat as "gate on full access + test per-OS-version"]
- Alternative: `AudioServicesPlaySystemSound(1104)` (classic keyboard click ID). System Sound Services is the low-latency, no-session path for short UI sounds and follows the ringer switch, unlike `AVAudioPlayer` which routes to the media bus and ignores ringer volume. Avoid `AVAudioPlayer`/`AVAudioEngine` for clicks: session activation is expensive and can interrupt host-app audio. [verified: dev.to "Three hard constraints of an iOS keyboard extension" (AudioServices vs AVAudioPlayer routing); sound ID 1104 is community-documented, not officially listed: reasoned]
- Custom click sounds: pre-register short PCM files as system sounds once (`AudioServicesCreateSystemSoundID`) at load, then trigger by ID — the pattern the constraints article converged on ("scaling PCM samples once, writing to temp files, and registering those as system sounds — avoiding audio sessions and decoded buffer overhead entirely"). [verified: same article]
- Fire audio on touch-down, same as haptics. Audio+haptic+visual landing in the same ~10ms window is what makes a keypress read as one crisp event; spread over 30–50ms it reads as mushy. [reasoned; multisensory-integration rationale per Pavel Fatin]

---

## 6. Main-thread hygiene and extension constraints

- **The touch-down handler's only jobs:** update touch→key map, fire haptic, fire audio, flip highlight/popup layers, (maybe) rollover-commit the previous key's character. Everything else — autocorrect scoring, LM/lexicon queries, suggestion-bar updates, logging, analytics — must leave the tap path. [reasoned; direct application of WWDC 2015 "minimize work"]
- Character insertion itself (`textDocumentProxy.insertText`) is IPC to the host process. It's normally fast but is outside your control; don't put it *ahead* of feedback in the handler, and never make feedback wait on proxy state reads (`documentContextBeforeInput` can be slow/stale — it's a cross-process fetch). Read context lazily/async for autocorrect, not in the touch path. [verified that the proxy is a cross-process API: Apple App Extension Programming Guide, Custom Keyboard; latency characterization reasoned]
- **Defer decode/predict work:** run suggestion generation on a background queue (QoS `.userInitiated`), keyed by a generation counter so stale results are dropped; UI applies results on a later runloop turn. One practitioner's budget: "One frame is 16.7ms and the whole suggestion pipeline lives inside it" — and they still had to optimize mmap access (`withUnsafeBytes` vs `Data.copyBytes`, 15.8ms → 11.5ms worst case) to hold it. If the pipeline can't reliably fit well under a frame, it must not run synchronously on the tap. [verified: dev.to keyboard-constraints article; policy reasoned]
- Suggestion-bar UI updates should not force layout of the whole keyboard; update label contents in place. Avoid `UIStackView` re-layout per keystroke. [reasoned]
- **Memory ceiling ≈ 60–70MB phys_footprint** (measured 63–66MB on device; commonly cited as "48MB" from older OSes). Exceeding it = silent jetsam kill ("no crash log, no signal, no exception" — iOS just switches the user back to the previous keyboard). Two latency-relevant corollaries: (a) memory pressure triggers GC-ish churn and paging that shows up as frame hitches; (b) `UIInputViewController` never releases its view — leaked view hierarchies accumulate ~3MB per host-app switch, so long sessions get slower then die. Mmap large resources (word lists, models) — "mapped files are nearly free" against the limit. [verified: dev.to keyboard-constraints article + Apple Dev Forums / RN issue 31910]
- Keyboard extensions run as a separate process hosted inside the host app's UI; launch time and per-keystroke work both compete with the host app for CPU. Keep the extension's thread count and QoS modest; a background thread at `.userInteractive` fighting the main thread is self-defeating. [verified: extension = separate process, Apple App Extension Programming Guide; QoS guidance reasoned]
- Watch for hidden main-thread work: `UserDefaults(suiteName:)` first access, file I/O for sounds/themes, `NSAttributedString` creation for suggestion text, and date/number formatters. Instrument with Time Profiler on-device with "hide system libraries" off, looking at the `touchesBegan` stack specifically. [reasoned]

---

## 7. Frame rate: 120Hz in a keyboard extension

- On ProMotion iPhones, apps are **capped at 60Hz for CADisplayLink and CAAnimation unless** the Info.plist contains `CADisableMinimumFrameDurationOnPhone = true`; then `preferredFrameRateRange` hints (e.g. `CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)`) are honored. "If you don't enable this support, Core Animation won't access higher frame rates." iPad Pro doesn't need the key. [verified: Apple, "Optimizing iPhone and iPad apps to support ProMotion displays"]
- "The system automatically handles frame pacing for UIKit, SpriteKit, SwiftUI, and CAAnimation animations for you" — i.e., UIKit-driven animation can run high-rate once unlocked; you don't hand-pace it. [verified: same doc]
- **Extensions:** Apple's doc says nothing about extensions. An extension has its own Info.plist, but its UI is hosted in the host app's render context, so it's plausible the *host app's* plist/frame-rate posture matters, or that extension content follows the host's current refresh rate. **Unverified — test empirically:** add `CADisableMinimumFrameDurationOnPhone` to the extension's Info.plist, run a `CADisplayLink` with `preferredFrameRateRange` in the keyboard, and log actual callback cadence inside hosts like Notes (which, as a system app on ProMotion hardware, runs at 120Hz). [reasoned + explicit test]
- Perspective check [reasoned]: 120Hz halves worst-case feedback-visible time (~8ms vs ~16ms after commit). It's a real but *secondary* win — a same-frame highlight at 60Hz beats a one-frame-late highlight at 120Hz. Fix §§1–3 first; treat 120Hz as polish. Where 120Hz matters most is continuous gestures (swipe trail, space-cursor) — there, also consume coalesced touches so input isn't stuck at 60Hz sampling.
- Touch scanning on ProMotion/120Hz-scan devices happens at up to 120Hz regardless of display rate; coalesced touches expose the extra samples (§1.4). [verified: WWDC 2015 for 120Hz scan hardware; applicability to current devices reasoned]

---

## 8. What the open-source keyboards actually do

- **tasty-imitation-keyboard** (Alexei Baboulevitch's Apple-keyboard clone; the reference iOS implementation): single `ForwardingView` over the whole keyboard; raw `touchesBegan/Moved/Ended/Cancelled`; `isMultipleTouchEnabled = true`; `[UITouch: UIView]` tracking; `findNearestView` distance-based hit testing (no strict bounds); UIControl-style event dispatch (`.touchDown` triggers highlight+popup, `.touchUpInside` commits); zero gesture recognizers. [verified: repo source]
- **KeyboardKit** (the main commercial/open iOS keyboard SDK): converged on a single unified gesture per key after their multi-gesture approach produced "an almost undetectable delay" vs native; documents native behavior as press-feedback/release-commit with per-key exceptions (backspace on press + autorepeat). Their gesture engine broke under Xcode 16/iOS 18 inside scroll views (multi-gesture button conflict) — a warning about nesting keyboard touch handling inside `UIScrollView`s at all. [verified: KeyboardKit blog + features pages + GitHub issue 791]
- **HeliBoard/OpenBoard (AOSP LatinIME lineage, Android):** one `PointerTracker` object per touch pointer — the same touch→key-tracking-object pattern as ForwardingView's dictionary; key preview on down, commit on up, sliding between keys supported. Principle transfers directly: model each pointer as an independent state machine over keys. [verified: HeliBoard repo/issues reference PointerTracker-per-pointer for multitouch; AOSP behavior details reasoned from LatinIME design]
- **FUTO Keyboard** (Android): no published iOS-relevant latency writeup found; their public materials focus on on-device (vs server) models for swipe precisely because "in production, it runs on-device with much lower latency." Transferable principle only: decode work must be local and off the input path. [verified: FUTO Swipe page; absence of latency blog verified by search]
- **Gboard iOS:** ships its own haptic toggle (requires Full Access), historically the first big keyboard to do key-press haptics on iOS (2019, v1.40) — evidence that Full-Access `UIFeedbackGenerator` haptics on key-down is viable and shippable at scale on iOS. Google's published Gboard research covers decoding/spatial models, not iOS touch plumbing. [verified: Gadget Hacks/press coverage of Gboard 1.40]

---

## 9. Latency audit checklist for Aura

Ordered by expected perceptual impact. Items 1–6 are the "muddy at speed" core.

1. **Touch path uses raw `touchesBegan`, not recognizers.** Verify the key-press path contains zero `UIGestureRecognizer`s; grep for `delaysTouchesBegan`, `require(toFail:)`, `minimumPressDuration`, and any `UITapGestureRecognizer` driving key commits. Long-press/repeat/drag must be timers inside the raw-touch state machine. Also confirm no `UIScrollView` wraps the key area (its pan recognizer delays touches ~150ms via `delaysContentTouches`).
2. **Multitouch rollover: run the 2-minute device test, then match it.** On the system keyboard: hold `a`, press `s` — note exactly when each letter appears (expected: `a` commits at `s`'s touch-down or each on its own up; popup for both simultaneously). Then verify Aura: `isMultipleTouchEnabled = true` on the interception view; all-touches iteration (never `touches.first`); per-touch key tracking dictionary; `touchesCancelled` cleans up. **This is the single most likely cause of dropped/late keys at full typing speed.**
3. **Feedback strictly on touch-down, synchronously.** In `touchesBegan`, in order: haptic fire → audio fire → highlight/popup layer flip → (rollover commit). No `DispatchQueue.main.async`, no notification hops, no `UIView.animate` on press. Character insertion on touch-up (or rollover), *after* feedback concerns.
4. **Nearest-key hit testing with generous tolerance.** Replace strict-bounds resolution with distance-to-nearest-key (ForwardingView pattern); make sure gutter touches and slightly-outside releases still resolve; check drag-enter/exit updates the resolved key so release commits the key under the finger. Then (later, with autocorrect work) consider LM-weighted dynamic hit areas à la Kocienda.
5. **Haptic engine kept hot.** One long-lived `UIImpactFeedbackGenerator`; `prepare()` on keyboard appear and immediately after every `impactOccurred()`; fire is first statement in the touch handler; gated on `hasFullAccess`; A/B intensity/style (`.light` @ ~0.7 vs `.rigid` low intensity) against system keyboard with haptic keyboard feedback enabled. If any per-press `UIImpactFeedbackGenerator()` allocation exists, that's the "delayed haptic" bug.
6. **Time Profiler the `touchesBegan` stack on device.** Anything besides feedback + map updates in that stack — autocorrect scoring, `documentContextBeforeInput` reads, layout, JSON/theme/file I/O, logging — moves off the tap path (background queue + generation counter, results applied later). Target: touch handler ≤ 1–2ms.
7. **Press visuals are preallocated layer flips.** Popup + highlight layers pre-built at load (pool for multitouch); press path only sets `position`/`isHidden`/contents inside `CATransaction.setDisableActions(true)`; `shadowPath` set explicitly on anything with a shadow; zero Auto Layout invalidation per keypress (check with Instruments' Core Animation template: no offscreen-render flashes on press, no layout passes per key).
8. **Audio: system-sanctioned path, gated correctly.** `UIInputViewAudioFeedback` + `playInputClick()` on touch-down, guarded by `hasFullAccess` (known multi-second hang without it); or pre-registered `AudioServicesPlaySystemSound` IDs for custom clicks. No `AVAudioPlayer`/audio session on the click path.
9. **Memory headroom.** Profile phys_footprint during a long typing session across app switches (UIInputViewController view-leak accumulation); mmap lexicon/model files; stay comfortably under ~50MB so pressure never causes hitches (and jetsam never causes the "keyboard vanished" bug report).
10. **120Hz experiment.** Add `CADisableMinimumFrameDurationOnPhone` to the *extension's* Info.plist; measure real CADisplayLink cadence inside Notes/Messages on a ProMotion device. If honored: let UIKit pace taps (no work needed beyond the plist), and consume coalesced touches for swipe/cursor-drag paths. Low cost either way; do after 1–7.
11. **Jitter check (the "muddy" metric).** Instrument touch-down → highlight-commit and touch-down → haptic-call timestamps (`os_signpost`) across a 200-keystroke burst; look at variance, not mean. Spikes correlate with GC of autocorrect structures, suggestion-bar layout, or proxy reads sneaking onto the main thread. Consistency is what separates "crisp" from "slightly off."

---

## Sources

Primary:
- WWDC 2015 Session 233, "Advanced Touch Input on iOS" — transcript: https://asciiwwdc.com/2015/sessions/233
- Apple: `UIGestureRecognizer.delaysTouchesBegan` — https://developer.apple.com/documentation/uikit/uigesturerecognizer/delaystouchesbegan
- Apple: `UIFeedbackGenerator.prepare()` — https://developer.apple.com/documentation/uikit/uifeedbackgenerator/prepare()
- Apple: `UIDevice.playInputClick()` / `UIInputViewAudioFeedback` — https://developer.apple.com/documentation/uikit/uidevice/playinputclick()
- Apple: Optimizing for ProMotion displays — https://developer.apple.com/documentation/quartzcore/optimizing-iphone-and-ipad-apps-to-support-promotion-displays
- Apple: Core Animation Programming Guide, "Changing a Layer's Default Behavior" — https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CoreAnimation_guide/ReactingtoLayerChanges/ReactingtoLayerChanges.html
- Apple: App Extension Programming Guide, Custom Keyboard — https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html
- Apple Developer Forums: haptics require Full Access in keyboard extensions — https://developer.apple.com/forums/thread/63493 ; playInputClick hang without full access — https://developer.apple.com/forums/thread/84252
- Apple Support: Type with the onscreen keyboard — https://support.apple.com/guide/iphone/type-with-the-onscreen-keyboard-iph3c50f96e/ios ; Keyboard sounds/haptics — https://support.apple.com/en-us/102463
- tasty-imitation-keyboard source (ForwardingView.swift) — https://github.com/archagon/tasty-imitation-keyboard/blob/master/Keyboard/ForwardingView.swift

Secondary/engineering writeups:
- KeyboardKit: "Keyboard Typing Explained" — https://keyboardkit.com/blog/2022/11/24/keyboard-typing-explained ; Gestures — https://keyboardkit.com/features/gestures/ ; iOS 18 gesture regression — https://github.com/KeyboardKit/KeyboardKit/issues/791
- "The three hard constraints of an iOS keyboard extension" — https://dev.to/tbds_2dadf2b626f315902eae/the-three-hard-constraints-of-an-ios-keyboard-extension-46af
- Pavel Fatin, "Typing with Pleasure" (latency perception research survey) — https://pavelfatin.com/typing-with-pleasure/
- Igor Kulman, "Why iOS gestures lag at the screen edges" — https://blog.kulman.sk/why-ios-gestures-lag-at-the-screen-edges/
- Ken Kocienda, *Creative Selection* (iPhone keyboard touch zones / autocorrect design)
- React Native issue on keyboard-extension memory kills — https://github.com/facebook/react-native/issues/31910
- Notebookcheck on iOS 26.4 fast-typing keyboard fix — https://www.notebookcheck.net/Apple-took-months-to-fix-a-basic-iPhone-keyboard-issue.1254700.0.html
- Gboard iOS haptics coverage — https://ios.gadgethacks.com/how-to/use-gboards-haptic-feedback-your-iphone-feel-everything-you-type-0193810/
- FUTO Swipe — https://swipe.futo.tech/
- Nutrient, "Haptic feedback across iPad and iPhone" — https://www.nutrient.io/blog/haptic-feedback-across-ipad-and-iphone/
