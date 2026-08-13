# Touch accuracy models: offsets, LM priors, same-key multitouch, dead zones, lost-touch pitfalls

2026-08-11. Research for the "keys sometimes fully don't register at speed" report.
Every claim is tagged `[verified: source]` (primary source read during this research) or
`[reasoned]` (inference, extrapolation, or secondhand). Where a number is a suggested
starting value rather than a published one, it says so.

**Aura's current touch path** (ground truth, read from source):

- Container-level Bayesian arbitration: `KeyboardView.hitTest` ranks all keys by
  Bayesian Touch Distance (Bi & Zhai UIST 2013 dual-Gaussian, size-weighted, no LM
  prior, no offset) and returns the winning `KeyView`
  (`app-host/keyboards/ios/KeyboardView.swift:353`, `TouchDecoder.swift`).
- Keys are one-touch `UIControl`s (`isMultipleTouchEnabled = false`,
  `KeyView.swift:123`); letters fire on touch-DOWN in `beginTracking`
  (`KeyView.swift:347`).
- The suggestion bar is a **sibling above** the key grid
  (`suggestionBar.bottomAnchor == keyboardView.topAnchor`,
  `AuraKeyboardController.swift:1421`), so `KeyboardView.hitTest` never sees touches
  that land in the bar band — arbitration covers only the grid's own bounds.
- Known defect: a second touch-down on the SAME key while the first is still down is
  dropped (UIControl single-touch tracking).

---

## 1. Touch offset models

### 1.1 The measured phenomenon

- Touch centroids land systematically off intended targets because users aim with
  the visual top of the fingertip while hardware reports the contact-patch
  centroid — so "touches land below targets" and "hit zones should extend below
  the visual key" are the same statement (Holz & Baudisch's "generalized
  perceived input point" framing, as cited by Weir et al.).
  [verified: Weir et al. UIST 2012 PDF, which frames it this way]
- Henze, Rukzio & Boll, "100,000,000 Taps" (MobileHCI 2011): 120.6M touch events
  from 91,731 game installs — "touch positions are systematically skewed"; a
  compensation function (5th-order polynomial over screen position, per device
  class — the skew is NOT a constant vector) reduced error rate by **7.79%** on
  12,201 fresh installs. [verified: Lancaster EPrints abstract; polynomial form
  via Weir et al. UIST 2012, read in full]
- Henze et al. CHI 2012 (Best Paper; 47.8M keystrokes on the Android keyboard
  layout): per-key tap clouds are displaced from visual key centers, bulging
  **below** the keys, worst on the bottom row and space bar. Their validation
  (6.6M keystrokes): **shifting touch positions: 9% lower error rate, 2% faster;
  showing the touched position: 17% lower error but 5% slower; shifting key
  labels: worse on all metrics ("bad idea")**. [verified: authors' full talk
  slides, nhenze.net]
- Azenkot & Zhai (MobileHCI 2012): paywalled — exact mm figures unavailable
  first-hand. Verified secondhand: per-user, per-key **bivariate Gaussian**
  distributions; offsets change with posture and keyboard region (right thumb →
  right-region taps land right of center); Zhai himself: the finding showed "the
  early idea of a universal offset in decoding was naive."
  [verified: Zhai's blog; Sivek & Riley 2022 citing it. Exact magnitudes:
  reasoned/secondhand only — do not cite mm numbers from this paper]
  Follow-up (Yin, Ouyang, Partridge, Zhai, CHI 2013): adapting Gaussians to
  keys/postures/individuals cut error **13.2%**, posture classifier 86.4%
  accurate. [reasoned: Semantic Scholar summary, paper not read]

### 1.2 What production keyboards ship

- **AOSP LatinIME (pre-Gboard Google keyboard) — the one published production
  calibration.** The shipped `touch-position-correction.xml` defines per-ROW
  sweet-spot displacement as (touch_center − hitbox_center)/hitbox_size:

  | Row | x offset (× key width) | y offset (× key height) | sweet-spot radius (× key diagonal) |
  |---|---|---|---|
  | Top (QWERTY) | +0.0039 | −0.0006 | 0.158 |
  | Middle (home) | −0.0237 | +0.0382 | 0.153 |
  | Bottom (ZXCV) | −0.0087 | +0.0881 | 0.152 |

  I.e., a static per-row model: effective key centers sit **~0% (top), ~4%
  (middle), ~9% (bottom) of key height BELOW the visual center**; horizontal
  ≈ 0. [verified:
  https://raw.githubusercontent.com/LineageOS/android_packages_inputmethods_LatinIME/lineage-20.0/java/res/values/touch-position-correction.xml]
- **Gboard today** (Sivek & Riley, "Spatial model personalization in Gboard,"
  MobileHCI 2022, arXiv:2209.11311 — read in full):
  - Spatial score per tap: `min((Δx² + Δy²)/2σ², substitution_cost)` with Δ in
    key-width/height-normalized units around the key center — isotropic Gaussian,
    **clamped** so one wild tap can't kill a word. **Baseline σ = 0.55** (key
    units); after per-user offsets are learned, retuned to **σ = 0.4–0.5**.
  - Per-user adaptation: rolling window of **~800 taps** (≥250 already helps;
    decay weighting bought nothing), per-key (count, ΣΔx, ΣΔy), pooled into
    **~7 rectangular key clusters**, cluster-mean offsets applied to key centers.
    Full covariances gave **no significant benefit** — offsets only.
  - Pooled cross-user offsets center near **zero** even though almost no
    individual user is centered — different users miss the same key in different
    directions. A single global offset bought Gboard nothing; the per-row
    vertical component is the one piece that survives pooling.
  - Gains at Gboard polish level: WMR −0.26% to −1.88%, WPM +0.2–0.6% across 11
    language arms. [all verified: arXiv:2209.11311]
- **Apple:** no published runtime numbers. Patent US 7,900,156 (Andre, Ording,
  Christie; priority 2004) activates keys by **weighted nearest distance to
  invisible "key locations"** that need not coincide with displayed keys;
  dictionary/letter-frequency enlarges likely keys; "dangerous" keys
  (delete) get deliberately small effective areas; and **successful touch points
  are accumulated as additional key locations** — per-user drift of effective key
  centers, patented in 2004. [verified:
  https://patents.google.com/patent/US7900156B2/en] Kocienda's book describes
  the "pattern skew" word scorer (typed tap constellation vs each word's ideal
  constellation) and per-keystroke dynamic hit regions. [reasoned: book
  summaries; not read directly]
- The often-repeated "iOS keys respond N px above their visual bounds" has **no
  primary source**; the verified evidence (AOSP data, Henze) points the opposite
  way — sweet spots sit BELOW visual centers, i.e., shift incoming touch y UP
  before scoring. [reasoned: absence of source + direction of verified data]
  Note this is compatible with Aura's existing upward `verticalTouchSlop`:
  extending hit areas upward ≈ shifting the touch up ≈ modeling centroids
  landing low. [reasoned]

### 1.3 Per-user offset models (academic, for later)

- Weir et al. UIST 2012 (GP offset regression, read in full): offset functions
  are **highly nonlinear and user-specific**; user-specific beat pooled for all
  8 subjects (for one atypical user, the pooled model was worse than NO
  correction). ~200 training touches suffice; miss-rate reductions 23.8%/14.8%/
  5.1% for 2/3/4 mm targets. Two-thumb grips show a sharp horizontal-offset
  ridge at mid-keyboard where the user switches thumbs — a linear model misses
  it, so if modeling two-thumb typing, allow a left/right-half split.
  [verified: http://www.dcs.gla.ac.uk/~rod/publications/WeiRogMur12.pdf]
- Findlater & Wobbrock CHI 2012 (read in full): invisibly-adaptive personalized
  keyboard **+12.9% speed** (+15.2% by session 3) at unchanged error; the
  visually-adaptive variant (keys drawn at learned centroids) gave **no speed
  benefit** — visual adaptation's cognitive cost cancelled the model's gains.
  Design law: **adapt the model invisibly; never move the pictures of the
  keys.** [verified: http://faculty.washington.edu/wobbrock/pubs/chi-12.03.pdf]
- Posture effects (secondhand via Sivek & Riley's related work): WalkType cut
  uncorrected errors 10.5%→5.8% while walking; ContextType per-posture models
  −20.6% error vs posture-agnostic. [reasoned: cited, not read]

### 1.4 Starting values for Aura

1. Apply the AOSP per-row vertical offset to `TouchDecoder`'s key centers before
   scoring: effective center = slot center + (0%, +4%, +9%, and ~+9% for the
   bottom/space row) of key height for rows 1–4. Horizontal: none. This is the
   only production-published calibration in existence and its direction/shape is
   corroborated by two independent 100M+-tap datasets.
   [verified: values; reasoned: transplanting Android values to iOS unvalidated —
   flag for on-device A/B]
2. Keep Aura's Bi & Zhai variance model, but compare against Gboard's simpler
   clamped isotropic σ = 0.55 key-units on replayed tap logs; add Gboard's
   substitution-cost clamp regardless (bounds the damage of any single outlier
   tap in word-level scoring). [reasoned: both models verified; which wins on
   Aura's data is an open empirical question]
3. Per-user adaptation later, Gboard-shaped: per-key (count, ΣΔx, ΣΔy) from
   committed non-autocorrected words, ~7 clusters, ~800-tap window, offsets only
   (no covariances), never visible. [verified: mechanism; reasoned: applicability]

---

## 2. Language-model-weighted hit targets

### 2.1 Apple's mechanism (the patent that describes the shipping iPhone keyboard)

- Apple patent **US 8,232,973 B2** ("Method, device, and graphical user interface
  providing word recommendations for text input"; Kocienda, Christie, Ording,
  Forstall, Williamson, Bellegarda; filed 2008, granted 2012) describes each key `i`
  as a constant visible area plus a dynamic **hidden** hit area:
  `A_Total(i) = A_Visible(i) · {1 + [P(i) · K]}`, where `P(i)` is the
  next-character probability from previously entered characters + word-frequency
  data, and `K` is a positive tuning constant that "approaches zero as the size
  of the visible keys increases" (i.e., the prior matters more when keys are
  small; "if the key icons become comparable to or larger than the finger
  contact areas... hidden hit regions are no longer needed"). The tapped key is
  the one whose total hit region (visible + hidden) contains the touch, largest
  region winning: "A user interface object is activated if the determined touch
  point position falls within a user interface object's 'hit region'... and
  there are no overlapping objects with larger hit regions."
  [verified: https://patents.google.com/patent/US8232973B2/en — formula checked
  against the raw patent HTML; an initial summarized fetch rendered it as
  `1 + (P − K)`, which is wrong]
- **Apple's bound on the prior:** the patent guarantees `A_Total(i) ≥ A_Visible(i)` —
  a key's hit region never shrinks below its painted cap. A tap inside a key's
  visible bounds can't be lost to the LM making that key "improbable."
  [verified: US 8,232,973] (The patent does not spell out tie-breaking when a
  neighbor's hidden region overlaps another key's visible area — that visible-area
  taps always stay home is strongly implied but not quoted claim language.
  [reasoned])
- At a word's first character there is no context; hit regions start equal to
  visible areas. [verified: US 8,232,973 provides no first-character mechanism]
- Kocienda's *Creative Selection* and his 2018 Wired piece corroborate: single-letter
  QWERTY was made usable by autocorrect plus dynamically adjusted invisible touch
  targets, built from "the words we type most commonly, the frequency of words
  relative to others, and the errors we're most likely to make on a touchscreen
  keyboard." [reasoned: secondhand via 9to5Mac excerpt and MacDailyNews quoting
  Wired; book not read directly]
- Independent confirmation the shipping iPhone did key-target resizing:
  Gunawardana et al. (IUI 2010) state the iPhone "actually markets key-target
  resizing as one of its key features," citing Pogue, NYT 2007.
  [verified: Gunawardana et al. IUI 2010 PDF]

### 2.2 The Bayesian formulation and what it buys

- The original source-channel statement is Goodman, Venolia, Steury, Parker,
  "Language Modeling for Soft Keyboards" (IUI '02):
  `argmax P(letters) · P(touch points | letters)` — a per-key bivariate Gaussian
  touch model times a smoothed character n-gram (~6 chars of history). Error
  reduction: **factor of 1.67–1.87** vs visual-boundary keyboards (8 users, stylus
  PDA). Their Gaussians were fit per key and showed: mean touch position is NOT the
  key center (shifted **down and toward the keyboard's center**), x/y variances
  differ, and distributions are rotated (nonzero covariance).
  [verified: https://www.microsoft.com/en-us/research/wp-content/uploads/2016/02/p194-goodman.pdf]
- Gboard uses the same speech-recognition-shaped decomposition: Gaussian spatial
  model per key (later an LSTM), composed with lexicon and n-gram LM as weighted
  FSTs; "recognition candidates with high combined spatial and language model
  scores." Per-letter tap error on smartphones is **~8–9%** (citing Azenkot & Zhai
  2012); their FST decoder cut word error 6.31% → 5.78% (tap), and 5.07% with
  conservative post-corrections. On-device LM: 64K words, 5–10 MB, low-order
  n-grams. [verified: Ouyang, Rybach, Beaufays, Riley, arXiv:1704.03987, full PDF]
- No production vendor publishes the Gaussian sigma or the LM weight.
  [verified: absence confirmed across US 8,232,973, arXiv:1704.03987, Google
  Research blog 2017, Goodman IUI'02, Gunawardana IUI'10]

### 2.3 How the prior is bounded so it can't override deliberate taps

Three distinct production mechanisms, all verified:

1. **Apple:** hit region never smaller than the visible key
   (`A_Total ≥ A_Visible`). [verified: US 8,232,973]
2. **Microsoft (Gunawardana, Paek, Meek, "Usability Guided Key-Target Resizing for
   Soft Keyboards," IUI 2010 — the definitive treatment):**
   - Failure mode stated exactly: with unrestricted resizing "it may be impossible
     to type the 'y' key after 'habi'" — improbable keys' targets shrink or vanish.
     Their measured result: **unanchored LM resizing was 10% WORSE than a plain
     static keyboard** on standard text and email test sets.
     [verified: Gunawardana IUI 2010 PDF]
   - Fix: an **anchor** — a region centered on each visible key guaranteed to
     return that key under *every* LM history. Proposition 1 (proved): the ONLY
     way to guarantee an anchor is to **truncate every other key's touch-model
     support to zero over it**; tuning the LM weight down cannot guarantee it.
     Implemented as Gaussians support-clipped to a rectangle ~20 px beyond each
     key's own edge (keys 46×100 px; best anchor a 6×60 px central strip;
     support = key rect + 40 px in each dimension ≈ key + ~43% of key width per
     side). [verified: Gunawardana IUI 2010]
   - Result: anchored dynamic beat static by **17%/6%/8%/13%** relative keystroke
     error (four test sets, p<.01), fixed 22% of unanchored's regressions, kept
     96% of its corrections, introduced **zero** new errors. Users didn't notice
     the mechanism and "assumed the soft keyboard had 'awesome intelligence.'"
     [verified: Gunawardana IUI 2010]
   - LM weighting: `p_L^w(k|h)` "exponentially weighted, to balance the dynamic
     range... as is commonly done in speech recognition"; `w` tuned on held-out
     data, value unpublished. LM was Kneser-Ney interpolated character 8-grams.
     [verified: Gunawardana IUI 2010]
3. **Google:** the **literal tap sequence is always a live hypothesis** (only the
   actually-tapped key can generate its spatial score); autocorrect fires only when
   the best candidate beats the literal **by a margin**; an **extra cost is charged
   for correcting away from an already-valid word** ("auto-corrupts"); committed-word
   revisions are restricted to a small recent window at very high confidence.
   [verified: arXiv:1704.03987]

### 2.4 Starting formula for Aura

Structure fully sourced; starting numbers are engineering suggestions where the
literature is silent [reasoned]:

```
score(k) = log p_T(touch | k) + w · log p_L(k | h)      → argmax k
p_T(touch | k) = N(touch; μ_k, Σ_k) · 1[touch ∈ R_k]
```

- `μ_k` = key center + vertical offset (see §1); `Σ_k` from the existing Bi & Zhai
  dual-Gaussian constants Aura already uses (`TouchDecoder.Constants.paperDefault`)
  until on-device data allows a refit.
- `R_k` (the anchoring clip) = key slot expanded by ~40% of key width/height per
  side. Inside a key's own central strip no neighbor has support, so the LM can
  only bend boundaries in the ambiguous margin between keys — Gunawardana's
  provably safe construction. [verified: mechanism; reasoned: exact expansion ratio
  transplanted from their 46×100 px geometry]
- `p_L(k|h)` = smoothed character n-gram (Aura already ships `bigram-en.txt`;
  Gunawardana used 8-grams, Goodman ~7 chars of history). Must be smoothed so
  every key has p > 0 in every context (required for the anchor guarantee).
  [verified: requirement, Gunawardana Prop. 1]
- `w` ≈ **0.3–0.5 to start**, tuned by replaying logged (touch, intended-key) pairs
  and minimizing keystroke error. [reasoned: mechanism verified, value unpublished]
- Set `w = 0` (pure spatial) in secure/password fields and for
  no-autocorrect text content types. [reasoned: consistent with platform behavior;
  not verified against a primary source]

---

## 3. Rapid same-key taps and multitouch edge cases

### 3.1 The UIKit facts underneath Aura's bug

- Apple's `isMultipleTouchEnabled` doc: "When set to false, the view receives
  **only the first touch event** in a multi-touch sequence that start within the
  view's bounds. The default value of this property is false." With it true, the
  view receives ALL touches starting in its bounds — a second `UITouch` on the
  same view IS delivered.
  [verified: https://developer.apple.com/documentation/uikit/uiview/ismultipletouchenabled]
- `UIControl.beginTracking` takes a single `UITouch` and gates `isTracking`; the
  tracking machinery is one-touch-per-control by design. Even with
  `isMultipleTouchEnabled = true`, a UIControl does not run two tracking
  sessions — the second same-control touch must be handled outside the tracking
  API. [verified: Apple UIControl docs; reasoned: implication for two sessions]
- Two near-simultaneous touches can arrive **in a single `touchesBegan` call as a
  set**, and one event can mix phases across touches — container-level code must
  iterate `for touch in touches` and treat each independently.
  [verified: tasty-imitation-keyboard ForwardingView.swift does exactly this]

### 3.2 How AOSP LatinIME (HeliBoard, FUTO) solves it — the reference mechanism

All from fetched source, lightly-modified AOSP: HeliBoard
`keyboard/PointerTracker.java` (1365 lines), `internal/PointerTrackerQueue.java`,
`internal/NonDistinctMultitouchHelper.java`; FUTO inherits all of it verbatim
(`futo-org/android-keyboard .../PointerTracker.java`). [verified: raw source]

- **One `PointerTracker` per pointer id** — two overlapping touches on the SAME
  key are two independent trackers on the same Key object → **two commits**.
  "ll" with overlapped thumbs works by construction. [verified: PointerTracker.java]
- Characters commit on UP, so ordering is enforced with a queue: every down does
  `sPointerTrackerQueue.add(this)`; on a touch's up,
  `releaseAllPointersOlderThan(this)` walks the queue in down-order and delivers
  `onPhantomUpEvent` (a synthetic up at the tracker's last coordinates, which
  COMMITS that key and cancels its real up) to every older non-modifier pointer.
  Net contract: **characters always commit in finger-down order; a new touch never
  loses the previous press.** Modifier keys are skipped so shift-chording works;
  a down on a modifier flushes all pointers first.
  [verified: PointerTracker.java onUpEventInternal ~1136, 1036-1053;
  PointerTrackerQueue.java 87-129]
- **"Commit previous key on next touch down" literally exists** in the
  non-distinct-multitouch fallback: on the 1→2 pointer transition,
  `NonDistinctMultitouchHelper` injects an artificial `ACTION_UP` for the held
  key — the first key commits the moment the second finger lands ("Send an up
  event for the last pointer, because we can't trust the coordinates of this
  multi-touch event"). [verified: NonDistinctMultitouchHelper.java 55-67]
- Fast-typing hardening in the same file, all targeting exactly Aura's regime:
  - Touch-panel bogus down-move-up events during "fast typing" are split back
    into up+down (`processProximateBogusDownMoveUpEventHack`).
    [verified: PointerTracker.java 857-874, 883-919]
  - "HACK: If there are currently multiple touches, register the key even if the
    finger slides off the key" — during ≥2-finger overlap, slide-off **commits**
    instead of cancels (defends against touch-panel noise on close touches).
    [verified: PointerTracker.java 900-912]
  - Per-pointer up→down debounce (`mTouchNoiseThresholdTime`/`Distance`) tuned so
    real double-taps survive. [verified: PointerTracker.java 654-666]
  - Key-change hysteresis distance, relaxed during fast typing.
    [verified: PointerTracker.java ~1225-1258]

### 3.3 What the open-source iOS keyboards do (and fail to do)

- **tasty-imitation-keyboard**: container `ForwardingView` with
  `isMultipleTouchEnabled = true`, `hitTest` returns self, manual
  `[UITouch: UIView]` map, nearest-key mapping (`findNearestView`), and manual
  re-dispatch of UIControl events. BUT its `ownView` enforces one-touch-per-view:
  a second touch-down on an already-held key **steals** the key, fires no
  `.touchDown`, and orphans the first touch — two overlapping taps on the same
  key produce exactly ONE character (commit is on `.touchUpInside`). It has the
  right architecture and the wrong invariant — "one touch per view" is precisely
  the invariant Aura needs to drop.
  [verified: ForwardingView.swift lines 13, 19, 34-41, 60-93, 129-149, 151-167;
  KeyboardViewController.swift 371-387]
- **KeyboardKit** (8.9.5, last fully-open tag): per-key SwiftUI
  `DragGesture(minimumDistance: 0)`; characters insert on release; no
  multi-pointer code anywhere in the gesture stack (verified absence) — it
  inherits the same same-key second-touch drop. Plus a self-admitted workaround
  for "an iOS bug, where buttons may not always receive a gesture end event."
  [verified: GestureButton.swift 148-162, 230-264, 266-284;
  KeyboardAction+Actions.swift 56-70]

### 3.4 Slide-off semantics

- **iOS system keyboard**: letters commit on touch-UP and slide-to-correct is
  documented: "If you touch the wrong key, you can slide your finger to the
  correct key. The letter isn't entered until you release your finger from the
  key." (iPhone User Guide.) [verified: iPhone Help "Enter text", mirror at
  iphone.skydocu.com] Preview popup follows the slide; sliding off the keyboard
  entirely cancels. [reasoned: observed folklore, no primary source]
- **iOS system keyboard multitouch**: hold one letter, tap another → the held
  letter commits when the second finger lands; overlapping same-key taps both
  register. **No citable primary source found** — treat as observed folklore and
  verify on-device (10-minute test). [reasoned]
- **AOSP**: slide-off a letter key normally cancels (sliding selection disabled
  for letters by default) — except the fast-typing/multi-touch hacks above,
  which commit. Modifiers support full slide (chording). [verified:
  PointerTracker.java 714-716, 913-918]
- **Aura today**: fires on touch-down, so slide-off cannot retarget; the
  commit-region logic only governs highlight and the (unused for letters)
  up-commit path. This matches Gboard-style commit-on-down, which simply ignores
  retargeting. [verified: KeyView.swift; reasoned: Gboard comparison]

### 3.5 The fix for Aura

Because Aura fires on touch-down, it does not need AOSP's phantom-up queue at
all — commit-on-down makes the same-key case trivial once every touch is
actually delivered:

1. Route touches at the container with `isMultipleTouchEnabled = true` and a
   `[UITouch: key]` map; iterate every touch in every phase callback. Keys become
   passive views (or keep KeyView for rendering only). [reasoned: architecture
   verified in tasty + AOSP; adaptation to Aura]
2. Do NOT enforce one-touch-per-key (tasty's mistake). N touches may map to one
   key; insert one character per touch-down. Two overlapping downs on "l" = "ll",
   in UIKit delivery order. [reasoned from verified sources]
3. Keep a per-key press **refcount** for highlight/sound: increment per touch
   down, decrement per up/cancel, unhighlight at zero — otherwise the first lift
   unhighlights a key the second finger still holds. [reasoned]
4. `touchesCancelled` clears map entries and refcounts without inserting
   (character already committed on down, so cancellation loses nothing).
   [reasoned]
5. Follow-ups from AOSP: per-touch up→down debounce only if device testing shows
   touch-panel noise (do NOT add speculatively — it risks eating real fast
   double-taps), and "≥2 active touches ⇒ slide-off commits" is moot under
   commit-on-down. [reasoned]

---

## 4. Dead zones

### 4.1 iOS system keyboard: gaps are paint, not geometry

- Apple's own patent for the shipped input model (US 8,232,973): "The hit region
  of a user interface object may be the same size as, or larger, or smaller,
  than the visible size of the user interface object"; "The portion of the hit
  region that is larger than the corresponding user interface object is called a
  hidden hit region"; "The total hit area, A_Total(i) is never less than the
  visible key area." Hidden hit regions of adjacent keys cover the space between
  keycaps; overlap resolves largest-region-wins. The visual gap is cosmetic by
  design. [verified: patent text]
- That tapping the gap between two keycaps always types a letter on the system
  keyboard is everyday observation, not documented; no accessibility-inspector
  dump of UIKeyboard element frames was found. [reasoned]

### 4.2 How AOSP tiles the surface (the fully-verified reference)

All verified from fetched source; AOSP LatinIME `KeyDetector.detectHitKey` is
byte-identical in OpenBoard, and HeliBoard differs only in package headers
(diff-checked).

- **Hitboxes tile the full key pitch.** The visual key is inset
  (`mX = x + mHorizontalGap/2; mWidth = width − horizontalGap;
  mHeight = rowHeight − mVerticalGap`) while
  `mHitBox.set(x, y, x + width + 1, y + height)` spans the full pitch including
  both half-gaps and the full row height — "Horizontal gap is divided equally to
  both sides of the key." [verified: OpenBoard Key.java 236-238, 312-314, 349-350]
- **Edge keys own the margins.** `markAsLeftEdge/RightEdge/TopEdge/BottomEdge`
  extend hitboxes to the surface padding; "If the key is attached to an edge, it
  will assume that all points between the key and the edge are considered to be
  on the key." [verified: Key.java 683-696, 1040-1049; KeyboardBuilder.java
  877-896]
- **Out-of-range clamp:** `// Avoid dead pixels at edges of the keyboard` —
  coordinates are clamped to `[0, occupied−1]` before lookup, so even
  out-of-surface touches resolve. [verified: Keyboard.java 238-243]
- **No tap-reject threshold exists.** `detectHitKey` requires hitbox containment
  (which tiling guarantees) and breaks overlap ties by squared distance to the
  **visible** cap (0 if inside it), then key code. `mKeyHysteresisDistanceSquared`
  (8 dp) is SLIDE hysteresis only — how far a tracked finger must move before
  the key changes — not a touch-reject radius. `ProximityInfo.SEARCH_DISTANCE =
  1.2f` key widths builds decoder candidate lists; it never rejects a touch.
  [verified: KeyDetector.java ~88-116; config.xml; ProximityInfo.java 40,
  247-249]
- A vertical correction hook (`getTouchY(y) { return y + mCorrectionY; }`)
  exists; the long-press popup panel ships `−26.4 dp` correction (touches
  treated ~26 dp higher than reported). [verified: dimens.xml
  config_more_keys_keyboard_vertical_correction_holo]

### 4.3 tasty-imitation-keyboard: nearest-view, no maximum distance

- `hitTest` returns the container for every in-bounds point; `findNearestView`
  picks minimum clamped-rect distance over all keys with **no maximum
  distance** — every point inside the container maps to a key; dead area exists
  only outside its bounds. It re-runs nearest-view on every move with no
  hysteresis; the author's comment concedes "there's a bit of 'stickiness' to
  Apple's implementation" that pure nearest-view lacks.
  [verified: ForwardingView.swift ~34-41, 59-92]

### 4.4 Edges, home indicator, and the suggestion-bar band

- Fitts: "the screen edge is, for all practical purposes, infinitely deep...
  Use that edge" (Tognazzini). On touch there is no cursor pinning, but the
  bezel stops the finger and edge-key touch distributions truncate outward —
  margin between the last key's hit area and the physical edge converts
  guaranteed-intent touches into dead taps. [verified: asktog.com; reasoned:
  touchscreen translation]
- Bottom edge: "the screen-edge gestures defined by the system take precedence
  over any gesture recognizers that you define" (Apple,
  `preferredScreenEdgesDeferringSystemGestures` — a view-controller affordance a
  keyboard extension cannot meaningfully use). Practical consequence: touches
  beginning in the last few points above the bezel can be delivered late or
  swallowed if they become swipes. The system keyboard keeps letter/space rows
  above the safe-area inset and leaves the home-indicator band as inert padding.
  Rule: no primary key in the band; extend the bottom row's hit rect down to the
  band's top. [verified: Apple doc + HIG; reasoned: consequence and rule]
- Suggestion-bar boundary: **no teardown or documentation found** pinning what
  the system keyboard does in the band above the top row, empty vs populated
  QuickType bar — explicitly unverified; worth a 2-minute on-device probe.
  What can be reasoned: the bar is a separate view with its own controls; taps
  in the bar go to the bar; the visible breathing room ABOVE Q..P but BELOW the
  bar's bottom edge should belong to the letters (patent's hidden-regions model
  permits upward extension). Policy recommendation: treat the bar's bottom edge
  as a hard partition that does NOT move with bar state — flipping the boundary
  when the bar empties would make the same physical tap type a letter one
  moment and do nothing the next. If the empty bar should be useful, have the
  bar itself forward taps to the nearest top-row key (implemented on the bar's
  side, key geometry unchanged). [reasoned]

### 4.5 Zero-dead-zone rules (synthesis)

1. One container owns all touches; keys/gaps never self-hit-test.
2. Hit areas tile the full pitch (half-gap each side, full row height); the
   visual gap is paint.
3. Edge keys extend to the surface edges; clamp out-of-bounds coordinates
   inward before lookup.
4. No tap-down reject threshold anywhere.
5. Resolve overlaps deterministically by distance-to-visible-cap (or
   probability-weighted region, Apple-style).
6. Hysteresis on movement (~8 dp) — not on entry.
7. Compensate offset by shifting the touch point (or effective centers), never
   by shrinking targets.
8. No primary key in the home-indicator band; bottom row's hit rect reaches the
   band's top.
9. Bar/keys partition is fixed at the bar's bottom edge regardless of bar
   content; empty-bar forwarding, if wanted, lives in the bar.

[all verified as mechanisms in AOSP/tasty/patent per above; assembly is
reasoned]

---

## 5. Touch-event delivery pitfalls in extensions

### 5.1 Main-thread stalls delay touches; they do not drop them

- Apple, WWDC21 "Understand and eliminate hangs from your app": "events are
  buffered and cannot be handled by the main thread during a hang. If I interact
  with an app during a hang, that event is not handled until the current hang
  first terminates." Low-level events queue in `backboardd` (a separate process)
  and drain through `UIApplication.sendEvent` when the run loop unblocks.
  [verified: https://nonstrict.eu/wwdcindex/wwdc2021/10258/;
  Apple Main Event Loop doc]
- Apple's responsiveness threshold: discrete-interaction main-thread work should
  stay under ~100 ms; beyond that it "starts to become noticeable and causes a
  hang." [verified: https://developer.apple.com/documentation/xcode/improving-app-responsiveness]
- Consequence for Aura (fires on touch-down): a 150 ms Core ML or layout stall does
  NOT eat the tap — `touchesBegan`/`touchesEnded` arrive late, back to back, and the
  key still fires. A *fully* unregistered key is therefore unlikely to be a plain
  main-thread stall, with two exceptions: (a) the stall gets the extension killed
  (watchdog/jetsam), or (b) the tap lands while the extension is still
  launching/resuming, before the view hierarchy exists — those touches go to
  nothing and are genuinely lost. [reasoned, from the verified buffering behavior]
- Extensions must launch "well under one second" or be terminated; extension
  launch jank is a documented failure mode (tasty-imitation-keyboard issue #1).
  [verified: App Extension Programming Guide]

### 5.2 Coalescing cannot delete a tap

- UIKit delivers touches at ~60 Hz (display-refresh aligned; up to 120 Hz on
  ProMotion); higher-rate digitizer samples are folded into
  `coalescedTouches(for:)`. [verified: Apple "Getting high-fidelity input with
  coalesced touches"; WWDC15 #233]
- Coalescing merges intermediate *moved* samples of a still-delivered touch;
  began/ended phase transitions are discrete queued events and are never
  documented as coalesced away. A fast tap during a busy main thread arrives
  later as began-then-ended in order — possibly separated by only 1–2 ms, which
  matters only to logic that assumes a minimum press duration. [reasoned]
- Human key taps are ~60–120 ms of contact, an order of magnitude above the
  16.7 ms scan interval of a 60 Hz digitizer — digitizer-level misses are
  effectively ruled out for typing. [reasoned]

### 5.3 Mechanisms that DO fully eat a touch-down (ranked by relevance to Aura)

1. **Single-touch swallowing / rollover.** `isMultipleTouchEnabled` defaults to
   `false`: "the view receives only the first touch event in a multi-touch
   sequence that start within the view's bounds."
   [verified: https://developer.apple.com/documentation/uikit/uiview/ismultipletouchenabled]
   Fast typists roll over — finger 2 lands before finger 1 lifts. Any view or
   recognizer in the path that handles one touch at a time silently ignores the
   second touch-down. This is the single most common cause of "keys don't
   register only during fast typing." [reasoned, from verified API behavior]
   In Aura this is exactly the known same-key drop, and it also means: if two
   rolled-over touches are ever routed to the *same* `KeyView` (which container
   arbitration makes more likely for double letters), the second is lost.
2. **Bottom-edge system-gesture gating.** UIKit installs
   `_UISystemGestureGateGestureRecognizer`s on the key window; in the bottom
   ~20 pt they gate touch delivery. Measured effect: began→ended delivered 1–2 ms
   apart after gating vs ~100 ms press spans elsewhere; "taps on the space bar
   didn't always work." `delaysTouchesBegan` semantics allow outright discard:
   "if the gesture recognizer subsequently recognizes its gesture, these touch
   objects are discarded."
   [verified: https://stackoverflow.com/questions/19799961;
   https://developer.apple.com/documentation/uikit/uigesturerecognizer/delaystouchesbegan]
   Whether a keyboard extension can effectively use
   `preferredScreenEdgesDeferringSystemGestures` is doubtful (the system UI owns
   the window) — verify on device. [reasoned]
3. **Hit-test null routing.** `hitTest` ignores views with `alpha < 0.01`,
   `isHidden`, or `isUserInteractionEnabled == false`, and never reports points
   outside a view's bounds even if a subview extends beyond them.
   tasty-imitation-keyboard issue #126 ("Sometimes keys is not pressed even
   though you press on it") was exactly this: an iOS update stopped delivering
   touches to a transparent forwarding view; the fix (PR #130) was giving the
   view a real background color.
   [verified: Apple hitTest doc; github.com/archagon/tasty-imitation-keyboard
   issues/126, pull/130]
4. **Jetsam kills.** Keyboard extension memory ceiling is low and version-varying
   (~30–60 MB reported; kills leave "no crash log, no signal, no exception").
   A kill mid-typing looks like a burst of dead keys, then the keyboard reloads.
   [verified: Apple forums 105815, react-native #31910, dev.to "three hard
   constraints of an iOS keyboard extension"] Core ML models are the classic
   budget-blower. [reasoned]
5. **`touchesCancelled`.** Sent on system interruption (app becomes inactive,
   view leaves window, system alert) or a recognizer with `cancelsTouchesInView`.
   Harmless to fire-on-down keys — unless the gate recognizer withheld the began
   and then cancelled, in which case the key never fired at all.
   [verified: Apple touchesCancelled doc]

### 5.4 Framework latency masquerading as loss

- KeyboardKit issue #1063 "Inconsistent Touch Down detection": pressed state
  rendered median ~95 ms (range 13–194 ms) after finger-down even though a raw
  `touchesBegan` probe on the same view fired immediately; maintainer confirms
  "the random delays are a long-running problem" (SwiftUI state + per-key gesture
  pipeline). Lesson: the OS delivered the touch instantly; the framework ate the
  latency. Aura's raw-UIKit path avoids this class, which is a reason to keep it.
  [verified: github.com/KeyboardKit/KeyboardKit/issues/1063]

### 5.5 Diagnostic checklist for Aura

Ranked by prior probability given "fires on touch-down, lost only at speed":

1. **Rollover swallowing** — hold one key, tap another; hold a key, tap the SAME
   key with a second finger. If the second down doesn't fire, this is it (the
   same-key case is Aura's known defect).
2. **Hit-test audit** — override `hitTest` at the root to `os_signpost` every
   touch point + resolved view. Lost presses resolving to nil/background = gap or
   alpha/bounds routing bug.
3. **Bottom-edge gating** — per-touch, log `UITouch.timestamp` (hardware time) vs
   `CACurrentMediaTime()` at `touchesBegan`, bucketed by key row. Bimodal
   bottom-row delivery latency (instant vs ~100 ms) or began→ended spans
   collapsing to 1–2 ms only in the bottom ~20 pt = the system gesture gate.
4. **Main-thread stalls / jetsam** — signpost interval touch-timestamp→key-fire
   (>100 ms = hang by Apple's definition); MetricKit `MXHangDiagnostic`; log
   `phys_footprint` and an "extension launched" marker — a lost-keys burst
   coinciding with a relaunch is a memory kill, not touch loss.
5. **Cancellation logging** — log every `touchesCancelled` with app state; ensure
   any wait-for-up path (space drag, shift, repeat) treats cancel as up.
6. **Ground truth** — 240 fps slow-mo of finger + screen, or Google's WALT
   latency rig, to separate "digitizer never saw it" from "app never acted on it."

---

## 6. Ranked recommendations for Aura

Ranked by expected impact on the founder's actual report — keys that *fully*
don't register at speed — then on misrouted (wrong-key) presses. Impact
estimates are [reasoned] unless sourced.

### R1. Container-owned multitouch delivery (fixes the same-key rollover drop)

**Mechanism.** Stop delivering touches through UIControl tracking. Give
`KeyboardView` `isMultipleTouchEnabled = true`, implement
`touchesBegan/Moved/Ended/Cancelled` iterating **every** touch in the set, keep
a `[UITouch: KeyView]` map, and resolve each touch through the existing
`TouchDecoder` arbitration. Do NOT enforce one-touch-per-key (tasty's `ownView`
mistake): N concurrent touches may map to one key; since Aura commits on
touch-down, each down inserts immediately — no AOSP phantom-up queue needed
(that machinery exists only because AOSP commits on up). Keep a per-key press
refcount for highlight/sound (unhighlight at zero). `KeyView` keeps rendering,
repeat timers, and space-drag, driven by the container. The globe key must keep
real UIControl delivery for `handleInputModeList(from:with:)` — exempt it from
container interception. [verified: mechanism in AOSP PointerTracker (one
tracker per pointer, two trackers on one Key = two commits) and Apple's
isMultipleTouchEnabled doc; reasoned: adaptation]

**Why first.** This is the only *verified-in-Aura* cause of a fully-lost press,
and it fires exactly at fast typing (rollover on "ll"/"ss"/"oo"). Every
reference implementation that gets this right (AOSP, FUTO) does it with
container/per-pointer routing; both iOS open-source keyboards that use per-view
delivery (tasty via ownership-steal, KeyboardKit via per-key SwiftUI gesture)
drop the same-key second touch. Also stay on raw UIKit: KeyboardKit's own issue
tracker shows its SwiftUI gesture pipeline adding a median ~95 ms (13–194 ms)
press-detection delay [verified: KeyboardKit #1063].

**Expected impact: eliminates the double-letter-at-speed loss class entirely;
also removes dependence on UIKit's arbitrary delivery when two touches land in
one `touchesBegan` set.**

### R2. Instrument before trusting: prove where the remaining losses come from

Per the diagnostic checklist in §5.5, in order: (1) two-finger same-key and
hold-one-tap-another device test (2 min — confirms R1's mechanism and Apple's
observed behavior, which has no citable source); (2) root-level hit-test
signpost audit — any touch resolving to nil/background is a routing hole;
(3) per-row `UITouch.timestamp` vs delivery-time logging to catch bottom-edge
system-gesture gating (bimodal latency or 1–2 ms down→up spans in the bottom
~20 pt); (4) MetricKit hang diagnostics + memory-footprint marker to rule out
watchdog/jetsam relaunches masquerading as dead keys. Main-thread stalls DELAY
but do not DROP touches [verified: WWDC21 hang session], so a fully-dead key at
normal load points at routing (R1/R3), gating, or a relaunch — not a hitch.

**Expected impact: converts the remaining "sometimes" reports into a named
mechanism instead of a vibe; near-zero cost.**

### R3. Close the two boundary holes (top band, bottom band)

- **Bar boundary:** `KeyboardView.hitTest` arbitration stops at its own top
  edge; the bar is a sibling. Verify there is no unrouted strip between bar
  content and the grid (a touch resolving to the bar's background view fires
  nothing — same failure signature as tasty's issue #126, where transparent
  container views silently stopped receiving touches [verified]). Policy per
  §4.4: partition fixed at the bar's bottom edge regardless of bar content;
  optionally have the bar's empty regions forward taps to the nearest top-row
  key (implemented in the bar, key geometry unchanged). The system keyboard's
  empty-vs-populated behavior is unverified — probe on device.
- **Bottom edge:** keep primary keys out of the home-indicator band (Aura
  already does via layout insets — verify), extend the bottom row's *touch*
  frames to the grid's bottom edge, and use R2's logging to measure how many
  space-bar touches the system gesture gate eats; that loss class is
  system-owned and can only be minimized by geometry. [verified: gate mechanism;
  reasoned: mitigation]

**Expected impact: removes fully-lost taps just above the top row and
quantifies the bottom-row loss that cannot be fully fixed.**

### R4. Per-row vertical offset in `TouchDecoder`

Shift each key's effective center DOWN before scoring (equivalently, shift the
touch up): **0% of key height (top row), +4% (home row), +9% (bottom row and
space row)**, horizontal 0. These are AOSP's shipped, measured calibration
values [verified: touch-position-correction.xml], directionally corroborated by
Henze's 47.8M-keystroke dataset and by Goodman's per-key fits (down and toward
keyboard center) [verified]. Keep `verticalTouchSlop` semantics for the
non-Bayesian fallback path. Expected effect based on the closest published
analogues: high-single-digit relative reduction in wrong-key presses (Henze's
global shift: −9% error; AOSP ships it as default-on) [verified: those numbers;
reasoned: transfer to Aura]. Flag: Android→iOS transplant unvalidated — make it
a single-variable device A/B like `useBayesianHitTesting` was.

### R5. Bounded language-model prior in hit arbitration

Add `w · log p_L(k | h)` to the TouchDecoder score with the **anchoring clip**
(each key's spatial density truncated to its slot expanded ~40% per side) so a
tap in any key's core strip returns that key under every LM state — Gunawardana
Prop. 1 [verified]. Start `w ≈ 0.3–0.5`, tune on replayed tap logs; `w = 0` in
secure fields. Aura already ships character bigrams (`bigram-en.txt`); an
upgrade toward 4–8-grams follows later. **Do not ship unanchored: unanchored
LM resizing measured 10% WORSE than static** [verified: Gunawardana IUI 2010].
Expected impact: the anchored-resizing literature's 6–17% relative keystroke
error reduction [verified: Gunawardana], on the misrouted-press axis (not the
lost-press axis). Lower priority than R1–R4 because the founder's report is
about losses, not misroutes — and per the UX-scope feedback this is judged
purely as typing quality.

### R6. Word-level scorer hardening (cheap, while in the area)

Add Gboard's substitution-cost clamp `min(d²/2σ², sub_cost)` to
`SpatialWordScorer` so one outlier tap can't kill a word candidate, and keep
the literal tap sequence as an always-alive hypothesis with a correction margin
and an extra cost for correcting an already-valid word [verified: mechanisms,
arXiv:1704.03987]. This is the decoder-side twin of R5's anchoring.

### R7. Per-user adaptive offsets (later)

Gboard-shaped: per-key (count, ΣΔx, ΣΔy) from committed non-autocorrected
words, ~7 rectangular clusters, ~800-tap rolling window, offsets only, never
visible (Findlater & Wobbrock: visually moving keys cancels the gain
[verified]). Expected impact at Gboard polish: fractions of a percent
[verified]; on a less-tuned decoder likely more [reasoned]. Do after R4 ships
and on-device data exists to fit against.

### Explicitly not recommended

- Speculative tap debouncing (AOSP's up→down noise filter) before device data
  shows touch-panel noise — it risks eating genuine fast double-taps, the exact
  input this work is protecting. [reasoned]
- Any distance threshold that rejects an in-bounds touch: no reference
  implementation has one, and Aura's arbitration already resolves every
  in-bounds point. [verified: AOSP/tasty absence]

---

## Source index

Primary sources read in full during this research: Apple patents US 8,232,973
and US 7,900,156 and US 7,694,231 (Google Patents); Ouyang/Rybach/Beaufays/
Riley arXiv:1704.03987; Sivek & Riley arXiv:2209.11311; Goodman et al. IUI '02
(Microsoft PDF); Gunawardana/Paek/Meek IUI 2010 (Microsoft PDF); Weir et al.
UIST 2012 (Glasgow PDF); Findlater & Wobbrock CHI 2012 (UW PDF); Henze CHI 2012
talk slides (nhenze.net); Google Research blog "The Machine Intelligence Behind
Gboard" 2017; AOSP LatinIME touch-position-correction.xml, KeyDetector.java,
Key.java, Keyboard.java, KeyboardBuilder.java, ProximityInfo.java (AOSP/
OpenBoard/HeliBoard, diff-checked); HeliBoard/FUTO PointerTracker.java,
PointerTrackerQueue.java, NonDistinctMultitouchHelper.java,
MainKeyboardView.java; tasty-imitation-keyboard ForwardingView.swift,
KeyboardViewController.swift, issues #126/#130; KeyboardKit 8.9.5
GestureButton.swift, KeyboardAction+Actions.swift, issue #1063; Apple docs
(isMultipleTouchEnabled, delaysTouchesBegan, touchesCancelled, hitTest,
preferredScreenEdgesDeferringSystemGestures, coalesced touches, app
responsiveness, HIG gestures); WWDC21 "Understand and eliminate hangs";
Tognazzini "A Quiz Designed to Give You Fitts"; iPhone User Guide "Enter text"
(mirror). Secondhand only: Azenkot & Zhai 2012 (paywalled; via Zhai's blog and
citing papers), Kocienda's *Creative Selection* (via excerpts/summaries), iOS
system-keyboard multitouch behavior (folklore — device-test it).
