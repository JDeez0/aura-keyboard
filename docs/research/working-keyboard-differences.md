# What working keyboards do differently — comparative research (iOS 26 gap-touch loss)

**Date:** 2026-08-13
**Mission:** determine, concretely, how keyboards that register every touch (stock, Gboard-2022,
KeyboardKit-based, Fleksy) structure their input view, height, and hosting — versus Aura — so Aura
can reach the bar "no matter how lightly you press, anywhere, a key registers, no exceptions."
**Predecessors:** `hosted-touch-consumption.md` (evidence ledger L1–L8), `sdk-gated-keyboard-touch.md`
(SDK-linkage theory; appex `UIDesignRequiresCompatibility` since ruled out on-device),
`touch-delivery-loss.md`, `apple-feedback-known12.md`.
**Method:** direct source reads of KeyboardKit 9.9.0 (last fully open tag; 10.x is a closed binary
target — [verified: `Package.swift` in the 10.7.3 repo declares `binaryTarget` KeyboardKit.zip]),
tasty-imitation-keyboard, the Fleksy SDK sample monorepo mirror; Apple docs JSON fetches; Apple
Developer Forums; one pi-research pass (its synthesis paragraphs overreached citations and are
discounted — §6). Tags: [verified] / [reasoned].

---

## 1. Q1 — Input-view structure of working keyboards

### 1.1 KeyboardKit: subviews on `controller.view`, NO `inputView`, NO height code at all

Read directly from tag 9.9.0 (github.com/KeyboardKit/KeyboardKit), all [verified]:

- `KeyboardInputViewController` subclasses `UIInputViewController` and never touches
  `self.inputView`, `UIInputView`, `allowsSelfSizing`, `heightAnchor`, or any
  `NSLayoutConstraint` on the root view. A repo-wide grep for
  `allowsSelfSizing|heightAnchor|heightConstraint|inputView =` over `Sources/` returns zero hits.
  [verified: KeyboardKit's Sources/KeyboardKit/_Keyboard/KeyboardInputViewController.swift (404 lines, read in full)]
- View installation is a plain child-VC subview of `controller.view`, pinned to all four edges:
  `KeyboardHostingController.add(to:)` — `controller.view.addSubview(view)` +
  leading/trailing/top/bottom anchors, `translatesAutoresizingMaskIntoConstraints = false` on the
  *hosted* view only (the root `view` keeps its default TAMIC).
  [verified: KeyboardKit's Sources/KeyboardKit/_Keyboard/KeyboardHostingController.swift lines 18–28;
  installed via `setupControllerView` in `KeyboardInputViewController+Setup.swift` lines 23–31]
- The only geometry KeyboardKit sets is width, once:
  `view.frame.size.width = UIScreen.main.bounds.width` in `viewDidLoad` ("Set up an initial width
  to avoid SwiftUI layout bugs"). [verified: `KeyboardInputViewController+Setup.swift` lines 40–47,
  called from `KeyboardInputViewController.swift` line 45]
- Height therefore comes purely from the Auto Layout **fitting size** of the root view: the
  SwiftUI hosting view's intrinsic/ideal size propagates through the four edge pins, and the
  system sizes the keyboard to it. [reasoned from the verified absence of any height code; this is
  Apple's documented contract — "the system automatically handles sizing… height via Auto Layout
  constraints", developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface]
- Granted-vs-requested for KeyboardKit: KeyboardKit's own tracker documents that at launch the
  hosted keyboard "initially appears at a reduced height, then **expands to fill the screen**, and
  finally resizes to match the custom keyboard view's **intrinsic height**", causing host redraws;
  maintainers attribute it to Apple's implementation and note Grammarly appears to have mitigated
  it. [verified: KeyboardKit/KeyboardKit#1041] So for a KeyboardKit keyboard the granted window is
  transiently wrong but **settles to visual height**. Aura is the outlier in never settling.

### 1.2 tasty-imitation-keyboard: explicit `.required` height constraint on `self.view`

- `setHeight(_:)` installs a single `NSLayoutConstraint(item: self.view, attribute: .height,
  constant: height)` at **priority 1000** and thereafter only updates `.constant`.
  [verified: tasty-imitation-keyboard's Keyboard/KeyboardViewController.swift lines 446–461 (github.com/archagon/tasty-imitation-keyboard)]
- It also ships the famous zero-size hidden "kludge" subview pinned to the view's corner —
  "without this here kludge, the height constraint for the keyboard does not work for some reason"
  — i.e., the root view needs at least one internal constraint chain before the system honors an
  explicit height. [verified: same file, lines 133–148]
- No `inputView`, no `UIInputView`, no `allowsSelfSizing` anywhere. [verified: grep]

### 1.3 Fleksy SDK: closed `FKKeyboardViewController`; height via config numbers

- The published integration subclasses `FleksyKeyboardSDK.FKKeyboardViewController` and configures
  geometry only through `KeyboardConfiguration` values (`PanelConfiguration().heightTopBar = 50`;
  a deprecated init took `heightCustom: 46`) — the SDK installs whatever constraints it uses
  internally; the framework binary is not in the mirror and Fleksy (Thingthing Ltd) is defunct, so
  internals are uninspectable. [verified: sample at
  the fleksysdk mirror's keyboardsdk-integrations/keyboard-ios/FleksyKeyboardSDKApp/keyboard/KeyboardViewController.swift
  in github.com/albodelu-ardock/fleksysdk; docs.fleksy.com DNS is dead]

### 1.4 Gboard iOS internals: nothing public

No teardown, class dump, blog, or patent describing Gboard's iOS input-view/touch stack was found —
fourth negative pass across this investigation. Google's keyboard engineering publications are
Android-only. [verified absence as of 2026-08-13]

### 1.5 The documented `inputView` pattern, and what `.keyboard` style actually provides

- Apple's contract: "To create a custom keyboard, first subclass the UIInputViewController class,
  **then add your keyboard's user interface to the inputView property** of your subclass." The
  property doc adds that in a keyboard extension `inputView` holds a `UIInputView` that is
  "initially empty" and you "add controls and views to the inputView property".
  [verified: UIInputViewController docs JSON, fetched 2026-08-13]
- `UIInputView.Style.keyboard` is documented as **visual only**: "Apply both blur and tinting
  effects to the view to mimic the keyboard background… makes the input view match the keyboard
  appearance and can be used to replace or extend the keyboard." No touch, hosting, or sizing
  behaviors are enumerated anywhere in the class or enum docs. The premise that `.keyboard`
  provides standard keyboard "behaviors" beyond appearance is **not supported by Apple's
  documentation**. [verified: UIInputView + Style.keyboard docs JSON, fetched 2026-08-13]
- `allowsSelfSizing`: docs say only "whether the input view is responsible for its own size".
  Field evidence is negative-to-mixed: a developer on iOS 17/18/26.2 reports `allowsSelfSizing`,
  `intrinsicContentSize` overrides on a custom `UIInputView`, `preferredContentSize`, and
  frame/bounds overrides **all fail** to control granted height (see §2.2); LimeIME found it
  actively harmful; rileytestut/Clip ships it without issue (accessory-style use).
  [verified: forums thread 813579; LimeIME/Clip per `AuraKeyboardController.swift` lines 873–891]

**Bottom line for Q1:** no working keyboard we can read installs `UIInputView(frame:inputViewStyle:)`
as `self.inputView`. The two readable ones use exactly Aura's superstructure — subviews of
`controller.view` — and differ from Aura only in that their **root view stretches to the granted
window and the granted window settles to the content's fitting height**. [verified]

---

## 2. Q2 — Declared-vs-visual size and host-side touch routing

### 2.1 What "the bounds of the keyboard" is

WWDC23 10281 says the iOS 17+ system keyboard process "will await any touch events that occur
within the bounds of the keyboard and convert them into text insertions" — but never defines the
region, and no public source resolves whether it is the hosted window, the inputView frame, or a
system-computed band. [verified quote via `hosted-touch-consumption.md`; verified absence of any
definition — this pass again found nothing]

### 2.2 Everyone's window is transiently oversized; only Aura's stays oversized

- Apple forums 813579 ("How to set custom height for keyboard extension without resize flicker?",
  iOS 17/18/26.2, unanswered): keyboard launches 0×0 → **440×956 (full screen)** → 440×452 →
  settles 440×268 (the requested height). Every height-control API the poster tried failed to
  pre-empt the sequence; "Other third-party keyboards like Grammarly and SwiftKey appear to have
  solved this problem. Their keyboards appear at the correct height without any visible flicker."
  [verified: thread fetched 2026-08-13]
- KeyboardKit#1041 documents the same expand-then-settle for KeyboardKit keyboards. [verified]
- Forums 799003 (via KNOWN-12 research): a poster's transient system
  `UIView-Encapsulated-Layout-Height` settled at a device-dependent offset **~228 pt above their
  real target** — numerically identical to Aura's 486−258=228 strip. On iOS 26, release note
  157208725 documents removal of `UIView-Encapsulated-Layout-Width/Height` internal constraints
  for new-SDK builds. [verified: `AuraKeyboardController.swift` lines 1139–1150;
  `sdk-gated-keyboard-touch.md` §4]
- So: the settle step — granted window collapsing to the content fitting height — is the normal
  end state for every observable working keyboard; Grammarly/SwiftKey even suppress the transient.
  Aura, uniquely, lives permanently in the pre-settle state (486 pt window, 258 pt content,
  bottom-anchored via `useRootViewPositionFix`). [verified: Aura instrumentation + above sources]

### 2.3 Does an oversized/transparent hosted region drop touches?

- No public report, doc, or teardown ties a hosted-window/visual mismatch to touch loss, and no
  report of transparent input-view regions either passing or eating touches in the iOS 17+ hosting
  path exists. [verified absence — this pass plus three predecessors]
- What we CAN say mechanically [reasoned]: whatever "bounds of the keyboard" means, the host
  derives it from geometry the hosting layer knows — the hosted window/container frame — not from
  the extension's view tree (hit-test metadata never crosses the process boundary,
  `hosted-touch-consumption.md` §5d). Aura is the only keyboard whose declared geometry disagrees
  with its visual geometry by 228 pt, and Aura is the only keyboard measurably losing in-bounds
  touches host-side. The correlation is unproven but it is the single remaining structural
  difference after the appex-flag rule-out — and it is testable in one build (§7, Action 1).

---

## 3. Q3 — Open-source keyboards' touch reliability and gap handling

- **KeyboardKit tracker: still zero positional-loss reports** (fifth sweep). The issues the
  research pass offered as "touch anomalies" do not survive reading: #416 is a preview-keyboard
  height feature request; #324 is an iOS 15 height-constraint regression; #1041 is launch height
  flicker. None mention missed touches. [verified: all three fetched 2026-08-13]
- **How KeyboardKit fills gaps (file/line):** every key item renders as
  `ZStack { Color.clearInteractable; content }` sized to the **full layout-item tile**, with the
  visual cap inset via `item.edgeInsets` *inside* the interactable area:
  - `Color.clearInteractable = Color.white.opacity(0.001)` — "can be used instead of `clear` to
    make it register touches & gestures" [verified: `Sources/KeyboardKit/Styling/Color+Keyboard.swift`
    lines 15–17]
  - `KeyboardViewItem.body` [verified: KeyboardKit's Sources/KeyboardKit/_Keyboard/KeyboardViewItem.swift
    lines 86–98]; "The `edgeInsets` can be used to add intrinsic insets within the interactable
    button area" [verified: `Sources/KeyboardKit/Layout/View+KeyboardLayoutItemSize.swift` line 15]
  - Release-outside tolerance even *expands* the active rect beyond the tile:
    `.insetBy(dx: -size.width * tolerance, …)` [verified:
    `Sources/KeyboardKit/_Keyboard/Views/Keyboard+ButtonGestures.swift` lines 381–391]
  So KeyboardKit's answer to gaps is the AOSP/Gboard pattern: **full-pitch interactive tiles,
  painted gaps**. Users never aim at a non-interactive pixel. [verified]
- Aura already tiles 100% in-process (L6) and still loses gap presses upstream — so in-process
  gap-tiling is necessary but demonstrably not sufficient on Aura's current hosting geometry.
  [verified: `hosted-touch-consumption.md` L1–L6]
- tasty-imitation-keyboard and its forks: perf complaints, no burst/positional loss reports
  (prior pass; unchanged). No OSS iOS keyboard documents "we extended targets over gaps AND
  verified every touch arrives" — nobody instruments at sendEvent level but us. [verified absence]

---

## 4. Q4 — Light-touch delivery to extension windows

- No primary source documents UIKit/BackBoardServices delivering small-`majorRadius`/light touches
  differently to `_UIHostedWindow`-hosted extension windows vs app windows, and no majorRadius
  threshold for delivery exists in public docs. [verified absence — this pass + predecessors]
- Aura's own evidence says the observed loss is **positional, not force-based**: hard, slow,
  large-patch presses die in gaps (L3) while caps deliver at 100% (L2), and the stock keyboard on
  the same panel registers everything (L4). Chasing a force/radius mechanism is not supported by
  any evidence we hold. [verified: `hosted-touch-consumption.md` §1]
- Gboard iOS historical materials on touch handling: none public (§1.4). [verified absence]

---

## 5. Answers to the mission's specific premises

| Premise in the tasking | Verdict |
|---|---|
| "Working keyboards install `UIInputView(.keyboard)` as `self.inputView`" | **Refuted** for every inspectable keyboard: KeyboardKit and tasty never touch `inputView`; Fleksy internals closed; Gboard unknown. [verified] |
| "`.keyboard` style provides standard keyboard *behaviors*" | Docs enumerate **appearance only** (blur + tint to mimic keyboard background). No behaviors listed. [verified] |
| "They set height via heightAnchor / allowsSelfSizing" | KeyboardKit: neither — pure fitting-size. tasty: explicit `.required` (1000) height constraint on `self.view`. `allowsSelfSizing`: fails/harmful in field reports. [verified] |
| "Granted window matches requested for them" | After launch transients, yes — the window **settles to the content height** (813579, #1041). Aura's never settles. [verified] |
| "Transparent oversized window confuses host-side touch routing" | No public evidence either way; it is the last standing structural difference and is cheaply testable. [verified absence / reasoned] |

---

## 6. Discounted material (do not re-ingest as fact)

The pi-research synthesis (run 2026-08-13, scratchpad `pi_wkd_report.md`) asserted: (a) `inputView`
gets "optimized routing" while subviews get "less reliable hit-testing"; (b) the hosting layer
performs "intermediate validation" of pressure/contact-area before forwarding; (c) its cited
KeyboardKit issues evidence regional touch failures; (d) a thesisfriday.com article documents
key-boundary validation before forwarding. All four were checked against the cited sources and
**none is supported**: (a) has no source at all; (b)/(d) — the thesisfriday article is a forensics
piece about unified-log artifacts, no validation mechanism; (c) — the issues are height/feature
threads (§3). Same overreach failure mode as the 2026-08-13 ecosystem pass. [verified]

---

## 7. Ranked action list

### Action 1 — RANK 1: make granted == visual, the working-keyboard invariant (one build + device batch)

Every working keyboard converges on the same end state: **root view stretched to the hosted window,
window settled to the content's Auto Layout fitting height, zero excess**. Aura alone holds a
permanent 228 pt declared-vs-visual delta, and the host's touch-interception band can only be
derived from declared geometry (§2.3). Kill the delta, then re-run the gap-press protocol.

Concretely, one arm per device round, in this order:

1. **KeyboardKit-baseline arm ("do less"):** flip `useRootViewPositionFix = false`
   (`AuraKeyboardController.swift:915`) so the root view reverts to default TAMIC (stretching to
   the granted window, as KeyboardKit's root view does — `KeyboardHostingController.swift:18–28`
   pins only the *content*, never repositions the root). Keep exactly one height source: the
   internal content chain (`useContentDrivenHeightChain`) OR the explicit `aura.heightConstraint`
   — not both.
2. **tasty arm:** explicit height constraint at **`.required` (1000)**, not 999
   (`AuraKeyboardController.swift:850`) — tasty ships 1000
   (`tasty-imitation-keyboard/Keyboard/KeyboardViewController.swift:446–461`); the historical
   reason to stay below required (colliding with `UIView-Encapsulated-Layout-Height`) is
   documented as removed for new-SDK builds on iOS 26 (release note 157208725). Include tasty's
   zero-size corner "kludge" subview if the constraint is ignored (its documented purpose is
   exactly "height constraint does not work without it").
3. **Measure, don't assume:** `frameMonitor` verifies whether the hosted window now settles at
   ~258 pt. Whatever the height outcome, run the gap-press protocol in the same session — the
   decisive readout is whether dead gaps correlate with window height, which also subsumes the
   §5a height-shift probe from `hosted-touch-consumption.md`.

Honest caveat [verified]: KNOWN-12 instrumentation showed 0/984 correlation between requested
height and rendered size under the *old* structure. Arms 1–2 change the structure (root-view
TAMIC + single height source), which is precisely what was never tested in the working-keyboard
configuration; and Grammarly/SwiftKey demonstrably achieve correct granted height on the same OS
(813579), so a conforming end state exists.

### Action 2 — RANK 2: old-SDK build discriminator (Gboard's remaining difference)

With the appex `UIDesignRequiresCompatibility` arm ruled out, the only verified difference left
between Aura and the one third-party keyboard proven immune (Gboard) besides window geometry is
**SDK linkage** (2022 binary). Build Aura locally with the iOS 18 SDK (deployment target
unchanged), same device, same gap-press protocol. Not shippable (iOS 26 SDK mandate), but it
tests the entire linked-on-or-after theory in one build and, either way, upgrades the Feedback
Assistant filing (`hosted-touch-consumption.md` §6) with its strongest possible discriminator:
clean → smoking-gun regression bisect for Apple; still-drops → geometry (Action 1) is the whole
story and the SDK theory is finally dead. [reasoned; mechanism precedent verified in
`sdk-gated-keyboard-touch.md` §4]

### Action 3 — RANK 3: `self.inputView` variant arm + ship the hairline-gap alignment regardless

- **Variant arm (cheap, last untested structural option):** move Aura's content into the
  system-provided `self.inputView` (Apple's literal documented pattern — "add your keyboard's
  user interface to the inputView property") instead of `self.view`, `.keyboard` style. Ranked
  last on evidence: docs say the style is visual-only, no working keyboard is verified to do
  this, and KNOWN-12 logged that merely *reading* `self.inputView` in `viewDidLoad` worsened
  height behavior — so run it as a single-variable arm in the same batch, expect nothing, and
  keep it only if it moves either the settle behavior or the dead gaps. [verified premises; the
  arm itself is exploratory]
- **Ship regardless:** keep caps stock-frame-aligned and take visual gaps to hairlines
  (`hosted-touch-consumption.md` §5b), matching the KeyboardKit/Gboard full-pitch-tile pattern
  (§3) — every *aimed* press then lands inside a delivered region even if Apple never fixes seam
  forwarding. This is the only extension-side mitigation that survives every branch above.

---

## 8. Sources

Primary, fetched/read this pass:
- KeyboardKit 9.9.0 source (git tag): `KeyboardInputViewController.swift`,
  `KeyboardInputViewController+Setup.swift`, `KeyboardHostingController.swift`,
  `KeyboardViewItem.swift`, `View+KeyboardLayoutItemSize.swift`, `Color+Keyboard.swift`,
  `Keyboard+ButtonGestures.swift`; 10.7.3 `Package.swift` (binaryTarget).
- tasty-imitation-keyboard's Keyboard/KeyboardViewController.swift (setHeight, kludge).
- Fleksy SDK mirror: github.com/albodelu-ardock/fleksysdk sample `KeyboardViewController.swift`.
- Apple docs JSON: UIInputViewController (+`inputView`), UIInputView (+`Style.keyboard`,
  `allowsSelfSizing`).
- Apple Developer Forums: 813579 (height-sequence + Grammarly/SwiftKey datapoint), 801685
  (iOS 26 keyboard-frame misreporting, adjacent).
- KeyboardKit issues #1041, #416, #324 (fetched; contents verified against claims).
- WWDC23 10281 quotes via `hosted-touch-consumption.md` (fetched in prior pass).
- Aura: `AuraKeyboardController.swift` (lever table lines 808–1255,
  `installRootViewPositionConstraintsIfNeeded` 1105–1137, height constraint 1368–1372),
  `KeyboardView.swift`, prior research docs cited inline.

Secondary:
- pi-research run 2026-08-13 (`pi_wkd_report.md`, scratchpad) — links used, synthesis discounted (§6).
