# Keyboard craft — industry-leading practices (2026-08-11)

Research for the keyboard fit-and-finish track
(`planning/13-conversational-onboarding-vision.md`). Tags: VERIFIED = primary source
read (KeyboardKit [KK] claims verified against tag 9.9.1 via GitHub API unless noted) ·
REPORTED = secondary · INFERENCE. Judged on typing quality alone, per standing guidance.

## Angle 1 — Touch accuracy (the single biggest lever)

**Canonical architecture: noisy-channel decoding.** Serious keyboards score taps, not
box them: `argmax_w SpatialModel(w|taps) + LanguageModel(w|context)`.

- **Goodman et al., IUI 2002** (VERIFIED, microsoft.com research PDF): bivariate Gaussian
  per key + letter 6-gram LM; **1.67–1.87× fewer errors** vs visual-boundary hit-testing.
  Mean tap position is NOT key center — shifted **down and toward keyboard center**.
- **Gboard production decoder** (Sivek & Riley, MobileHCI 2022; VERIFIED, arxiv 2209.11311):
  spatial score = `min{(Δx²+Δy²)/(2σ²), substitution_cost}`, Δ **normalized by key
  width/height**, clamped so one wild tap can't kill a hypothesis. **σ = 0.55 key-widths
  baseline; per-language 0.4–0.5.** Full covariance tested and dropped (no win).
  Personalization: per-key offsets from an **800-tap rolling history pooled into ~7 key
  clusters**.
- **VelociTap, CHI 2015** (VERIFIED, pokristensson.com PDF): 2D Gaussian variance = key
  size × global scale; log-linear with char 12-gram + word 4-gram; **backspace
  deterministic nearest-key, never probabilistic**; use the **first** touch sample.
  **1.8% CER vs 5.2% for Google Keyboard** at ~42 WPM; revising only the **last 5
  characters** captures nearly all gains.
- **Bi & Zhai** (VERIFIED, FFitts PDF + BTC PDF): finger imprecision σ ≈ 0.94 mm (1D) /
  1.5 mm (2D); land-on vs take-off vs centroid commit are statistically
  indistinguishable (**touch-up commit costs no accuracy, buys slide-to-adjust**);
  Bayesian Touch Criterion constants αx=0.0075, σax²=1.68mm², αy=0.0108, σay²=1.33mm²;
  **5.9% error vs 19.6% visual-boundary** (70% reduction). iOS port:
  fe9lix/BayesianTouchCriterion (REPORTED).
- **Yin et al., CHI 2013** (VERIFIED): posture flips offset signs; naive pooled per-key
  adaptation HURT accuracy; adapt only with posture/user context, back off when data is
  thin (~55 taps/key).
- **Key-target resizing**: Gunawardana IUI 2010 "anchored key targets" — an anchor zone
  around each key's center always registers regardless of LM (else rare words become
  untypeable). Apple ships invisible hit-region resizing on the system keyboard (granted
  patent; hit radius of likely-next letters silently enlarged; Kocienda account —
  REPORTED).
- Frontier (context): capacitive heatmaps −21% CER (not available to iOS extensions);
  azooKey **Zenzai** proves on-device neural decoding ships inside an iOS keyboard
  extension (VERIFIED, llama.cpp-backed).

**Geometry & hit-zones (all VERIFIED against named source):**
- iOS system key dims (ACKeyboard/ios-keyboards recreations): 320pt-class portrait letter
  key **26×39 pt**, 6pt gaps, 5.0mm pitch; 375pt-class ≈ 31.5pt; landscape 52×33pt;
  keyboard 216pt portrait / 162pt landscape.
- Research floor (Parhi et al., MSR): ≥**9.2mm** discrete / **9.6mm** serial targets for
  low error — real keys are ~4–5mm, HALF the "safe" size, which is exactly why
  probabilistic decoding carries the experience, not key size.
- AOSP/HeliBoard shipped constants: hitboxes **tile the full surface** (visual key inset,
  `mHitBox` spans the whole cell — no dead zones); **edge keys extend to screen edges**;
  vertical offset comp (`touch-position-correction.xml`) ≈ **0 / +3.8% / +8.8% of key
  height downward** for rows 1/2/3; sweet-spot radius **0.15× key diagonal**; proximity
  radius 1.2× key width; noise filter discards a down **<40ms and <12.6dp** from previous
  up.
- FlorisBoard: re-target slop **10% key width horizontal / 35% key height vertical**;
  commit on up; **new finger down force-commits the previous held key** (rollover).
- AOSP `PointerTracker`: full multi-touch queue with "phantom up" — held pointers commit
  in press order when a newer releases. Getting this wrong = dropped/reordered letters in
  fast two-thumb typing.
- Commit: iOS commits letters on **touch-up**, callout on touch-down, slide-to-neighbor
  types the key under the finger at lift.

## Angle 2 — Key visuals, iOS 26 era

- iOS 26 keyboard = **floating rounded panel** (rounded top corners, app bg beneath),
  translucent Liquid Glass; iOS-26-SDK apps get the new look, older apps legacy render
  (VERIFIED forum 801060). Keys more rounded (REPORTED). **Character preview balloon now
  OFF by default** (Settings toggle), iPhone-only (REPORTED). Return "return"→**⏎
  glyph**; word "space" **removed from spacebar**; contextual labels (Search/Go/Done)
  stay words (VERIFIED daringfireball). 26.1 added Clear/Tinted toggle (respect it +
  Reduce Transparency). 26.0–26.3 wrong-character bug fixed in **26.4** (REPORTED).
- KK 9.9.1 already encodes Liquid Glass tweaks (VERIFIED my read): **corner radius 5→9**,
  phone-portrait rowHeight +2, **shadows disabled**, pressed = idle color at **0.6
  opacity**, dedicated `keyboardButtonBackgroundLiquid` color.
- Classic spec (KK 9.9.1 asset catalogs — VERIFIED): letter key #FFFFFF light / #6B6B6B
  dark; special #ABB1BA / #474747; keyboard bg #D5D6DD / #2C2C2C; shadow black@30%/70%
  1pt. Corner radius 5pt iPhone; row height 54pt portrait (56 large phones) / 40
  landscape; insets 3pt h / 5pt v; iPad 64/86. Fonts (SF Pro): letters 26pt light, other
  inputs 23pt, space/return 16pt, "ABC" 15, "123" 16, symbolic 14. Pressed: letters
  don't change color (the balloon is the feedback); system keys invert; return blue/white;
  0.5 opacity during space-drag. Lowercase keycaps track shift (iOS 9+); honor "Show
  Lowercase Keys". Secondary number labels on letters = iPad-only.
- Callout spec (KK Callouts — VERIFIED): input callout radius 10, connecting curve 8×15pt
  Bézier, min height 55pt, iPhone-only, **instant (no animation)**. Long-press accent
  callout: **0.5s delay**, items ≤50×50pt (1.4× key width single, min 60), blue capsule,
  drag-to-select, slide-off cancels. **A third-party keyboard cannot draw above its own
  primary view** — top-row balloons clip; design to fit inside bounds (VERIFIED Apple
  archive).

## Angle 3 — Haptics & sound

- **System sound IDs**: **1104** key_press_click (letters), **1155** key_press_delete,
  **1156** key_press_modifier (shift/return/space). KK hard-codes these via
  `AudioServicesPlaySystemSound`, never `playInputClick` (VERIFIED my read +
  swift-system-sound table).
- **`playInputClick` requirements (all must hold):** (1) **Full Access** (Apple archive
  ExtensibilityPG lists keyboard clicks under `RequestsOpenAccess=YES`); (2) the **input
  view** (UIView/UIInputView subclass, NOT the VC, NOT SwiftUI) conforms to
  `UIInputViewAudioFeedback` with `enableInputClicksWhenVisible == true`; (3) that view is
  installed and visible; (4) Settings > Keyboard Feedback > **Sound** on, not silenced;
  (5) main thread, touch-down; (6) physical device only. Without Full Access it can hang
  for seconds. **This is almost certainly the project's silent-clicks bug — the
  conforming input view was never actually mounted (see KNOWN-ISSUES key-click history).**
- **The industry fix**: `AudioServicesPlaySystemSound(1104/1155/1156)` on touch-down —
  **no Full Access, no audio session, respects the silent switch** (REPORTED dev.to 2026 +
  logcg). Does NOT consult the user's Keyboard-Feedback Sound toggle — replicate that
  respect via our own setting. Never AVAudioPlayer.
- **Haptics in extensions**: `UIImpactFeedbackGenerator` callable but historically **inert
  without Full Access** (forum 63493; KK #335). One Aug-2026 article claims this changed —
  **conflict, verify on-device.** System keyboard haptic toggle does NOT reach third
  parties — implement our own setting.
- **KK defaults** (VERIFIED my read): long-lived generators + `prepare()`; per-keypress =
  **`UISelectionFeedbackGenerator.selectionChanged()`** (lighter than .light) on press and
  release and each repeat tick; `.mediumImpact` on long-press. Fire audio/haptics from the
  action handler **on the press gesture** — moved there because triggering elsewhere felt
  "noticeably delayed" (KK #594). iOS 17.5+ prefers `UIImpactFeedbackGenerator(style:view:)`.
- **Latency**: ≤~50ms unnoticeable, ~100ms upper bound, <30ms ideal; haptic within ~40ms
  of audio; fire on touch-down, synchronous, prepared generators (REPORTED).

## Angle 4 — Emoji support

- **Versions**: Emoji 16.0 glyphs shipped iOS 18.4; Emoji 17.0 shipped **iOS 26.4** (Mar
  2026). Today: iOS 26.4+ renders E17; 26.0–26.3 tops at E16 (VERIFIED Emojipedia +
  MacRumors + EmojiKit). Full table (EmojiKit): E15.1→17.4, E15.0→16.4, E14→15.4.
- **Data source**: build-time table from CLDR `emoji-test.txt` (fully-qualified rows,
  skip Component) or emojibase (already at E17/CLDR48); 9 groups, merge
  Smileys+People like Apple (VERIFIED; azooKey does exactly this).
- **OS filtering**: every shipping impl uses a **static version table + `#available`
  ladder**, NOT runtime glyph probing (azooKey 3 TSVs; KK EmojiVersion; ElegantEmojiPicker
  per-emoji JSON). Runtime `CTFontCopyCharacterSet` misses ZWJ/flags.
- **Memory is the killer**: ~60MB extension jetsam; CoreText caches ~65KB per rendered
  emoji glyph (NSCache purged only on memory warnings) — a fast scroll of ~1,800 emoji
  retained ~120MB → jetsam (SwiftKey postmortem; KK #179). Rules: **plain text glyphs
  (Apple Color Emoji) at final display size** (~28–33pt font in ~38–44pt cells, 5 rows
  portrait), UICollectionView recycling, lazy per-category loading, never pre-render
  images.
- **UX**: recents-first (frecency, not pure MRU); long-press skin-tone popover with
  per-emoji persistence (tone scalar in place of FE0F / before first ZWJ / else appended —
  ElegantEmojiPicker algorithm); search field (iOS 14+); bottom bar = ABC left + category
  tabs + delete right.
- **Globe rule**: if `needsInputModeSwitchKey` show a next-keyboard key calling
  `advanceToNextInputMode` (App Review requirement); on home-indicator devices it returns
  false and the system draws the globe. Emoji key convention: bottom row left.

## Angle 5 — Fit-and-finish behaviors (standard → source)

| Behavior | Standard | Source |
|---|---|---|
| Delete repeat | **500ms initial delay, 100ms interval**; word-at-a-time (~350ms/word) after ~2.5–3s | blinksh/blink#1466 measured; KK; HeliBoard |
| Space cursor drag | Long-press (~0.5s) → trackpad, keys dim 0.5; KK **5pt/step**, vtol 50pt; `adjustTextPosition`; UTF-16/emoji offset care; **no selection API in extensions** | KK; Apple archive; forums |
| Double-space period | Delete trailing space(s), insert ". "; window AOSP **1100ms** / KK 3.0s; prev char must be letter/digit/close-quote/bracket/%/+ — never whitespace/punctuation | HeliBoard InputLogic; KK |
| Shift state machine | 3 states; tap=one-shot, double-tap (**0.5s** window) = caps lock, shift-slide types one capital, auto-shift per `autocapitalizationType`; caps lock wins; "i"→"I" is autocorrect | KK Keyboard+Case |
| Callouts | Preview on touch-down instant; accent at 0.5s long-press, drag-select, slide-off cancels | KK Callouts |
| Launch budget | No official #; treat >~400ms first-frame as a defect; per-keystroke ≤ **16.7ms (1 frame) p95**; fresh VC per host app — defer model loads off first frame | dev.to; Globant; Apple archive |
| Height/rotation | 216/162pt + row 54/40; set height via constraint **after first draw**; Face ID 34pt bottom safe area | KK; Apple archive |
| Return key | Label from `returnKeyType`; **blue when actionable**; dim when `enablesReturnKeyAutomatically && !hasText` | Apple docs |

## Prioritized gap checklist for top-tier feel

**P0 — decides whether typing feels accurate (biggest lever):**
1. Tile the full surface with touch cells; split gaps; edge keys to screen edges; bottom
   row to screen bottom. No dead zones.
2. Probabilistic key scoring: clamped normalized Gaussian (σ≈0.45–0.55 key-widths) ×
   char/word LM; keep an **anchor zone** so central taps always type the literal key.
3. Shift effective key centers **downward** on lower rows (start +3.8%/+8.8% key height,
   sweet-spot 0.15× diagonal); backspace deterministic nearest-key.
4. Commit on touch-up using the touch-**down** coordinate; slide-adjust with asymmetric
   slop (~10%W/35%H); multi-touch rollover with phantom-up ordering; noise filter
   (<40ms & ~2mm from last up).
5. Per-keystroke ≤16.7ms p95; feedback on touch-down <50ms.

**P1 — silent-clicks fix + feedback parity:**
6. Sound: `AudioServicesPlaySystemSound` 1104/1155/1156 per key class, touch-down, main
   thread; own sound toggle. Keep `playInputClick` only as the Full-Access path with a
   mounted `UIInputViewAudioFeedback` input view.
7. Haptics: long-lived prepared generators, `selectionChanged` per keypress, `.medium` on
   long-press, tick per delete; verify Full-Access requirement on-device; own toggle.

**P2 — expected behaviors:** 8. Delete 500/100ms + word-chunk. 9. Double-space period
(AOSP conditions, ~1.1s). 10. Full shift/caps machine (0.5s double-tap lock, shift-slide,
sentence auto-shift). 11. Space long-press cursor drag (5pt/step, dimming). 12. Return
key type/tint/auto-disable.

**P3 — iOS 26 visuals:** 13. Floating rounded panel, ~9pt keys, shadowless, translucent
w/ opaque fallback (colors above); pressed = invert (specials) / 0.6-opacity; ⏎ glyph,
blank spacebar, lowercase keycaps; respect Clear/Tinted + Reduce Transparency. 14. Balloon
off by default with a "Character Preview" toggle, instant, inside bounds; 0.5s accents.

**P4 — emoji plane:** 15. Build-time CLDR table + `#available` ladder; text-glyph render
at final size; recycled cells; <50MB; recents (frecency); skin-tone popovers
(FE0F/ZWJ-aware); ABC-left/delete-right/tabs bottom; globe when `needsInputModeSwitchKey`.

**Open conflicts to resolve on-device:** (a) haptics-without-Full-Access (2026 claim vs
historical record); (b) exact iOS double-space window (1.1s best proxy); (c) system
haptic touch-down timing (inference).
