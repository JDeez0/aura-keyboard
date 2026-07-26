# Aura — Accessibility

**Scope:** VoiceOver on a custom keyboard, announcement behaviour for the nudge, Dynamic Type inside
a fixed-height keyboard, reduced motion, contrast, Switch Control — and §8, cognitive load under
emotional distress, which is the one that actually determines whether this product works.

**Target:** **WCAG 2.2 Level AA**, plus Apple's HIG accessibility guidance where it is stricter.
WCAG 2.2 AA supersets WCAG 2.1 AA and therefore satisfies EN 301 549 v3.2.1 clause 11 (software,
which explicitly includes mobile applications).

**Nothing in this document could be tested in this environment** (Linux; no Xcode, no simulator, no
device). Everything marked ⚠️ is documented-as-unknown by Apple and must be resolved on a device.

---

## 0. Why this matters more here than in an average app

Two reasons specific to Aura:

1. **The keyboard is the most-used control surface on the phone.** An inaccessible keyboard is not a
   degraded feature; it is a device the person can no longer type on. The failure mode is total.
2. **Aura's user is, by design, upset.** Every published accessibility guideline is written for a
   calm user. `product-critical-review.md` §2a establishes that Aura's classifier fires *because* the
   message reads as escalating — so the moment Aura speaks is the moment the person has the least
   working memory, the least patience, and the most reactance. §8 treats that as an accessibility
   requirement rather than a UX nicety, because functionally it is one.

---

## 1. What is verified, what is not

Apple documents far less about accessibility in keyboard extensions than a spec of this kind needs.
The honest inventory:

| Question | Status |
|---|---|
| Does `UIAccessibilityTraits.keyboardKey` exist? | ✅ Documented, iOS 2.0+. SwiftUI `AccessibilityTraits.isKeyboardKey`, iOS 13.0+. |
| Does that trait change VoiceOver's touch-exploration behaviour (speak-on-touch, activate-on-lift)? | ⚠️ **Undocumented.** Apple's entire description is *"The accessibility element behaves like a keyboard key."* Not in the HIG, not in WWDC23/10036, not in WWDC26/220. **Community lore. Test it.** |
| Does VoiceOver's Typing Style (Standard / Touch / Direct Touch) apply to third-party keyboards? | ⚠️ **Undocumented.** Apple's user guide describes it for "the onscreen keyboard" and never addresses extensions. **Test it.** |
| Are there known Switch Control limitations with third-party keyboards? | ⚠️ **Zero Apple documentation exists**, either way. **Test it.** |
| Announcement priority API | ✅ `UIAccessibilityPriority`, iOS 17.0+ — **not** `UIAccessibilityAnnouncementPriority`, which does not exist. |
| `AccessibilityNotification.Announcement` | ✅ iOS 17.0+, in the **Accessibility** framework, not SwiftUI. |
| `UIAccessibility.isFullKeyboardAccessEnabled` on iOS | ❌ **Does not exist.** AppKit-only, on `NSApplication`. Do not branch on it. |
| `UIAccessibility.isDimFlashingLightsEnabled` | ❌ Does not exist. SwiftUI `EnvironmentValues.accessibilityDimFlashingLights` (iOS 17+) does. |
| Do haptics work in a keyboard extension without Full Access? | ⚠️ Undocumented either way. **Test it.** |
| Does `playInputClick()` work without Full Access? | ⚠️ Half-documented. "No access to microphone and speaker" without open access *is* documented; the link to `playInputClick()` is not. **Test it.** A silent offline keyboard would undermine `00-v1-scope.md` §A-0. |

**Every ⚠️ above is a one-hour device test. They should be run as a single session before the
keyboard's accessibility layer is written, not after.**

---

## 2. VoiceOver — the keys

### 2.1 Element structure

Every key is its own accessibility element. Nothing is grouped, nothing is a container.

```swift
key.isAccessibilityElement = true
key.accessibilityLabel     = <see 2.2>
key.accessibilityTraits    = [.keyboardKey]
// SwiftUI: .accessibilityAddTraits(.isKeyboardKey)
key.accessibilityRespondsToUserInteraction = true   // iOS 15+, required for Switch Control / Voice Control
```

**Reading order is set explicitly, per row**, via `accessibilityElements` on each row view. Without
it, VoiceOver reads leading→trailing in view order, which is correct for the letter rows and wrong
for the bottom row once `123`, space and return are laid out with different widths.

**The suggestion strip is a separate element group** placed *before* the key rows in reading order —
it is above them visually and it is where the nudge lives.

### 2.2 Labels

| Key | `accessibilityLabel` | Notes |
|---|---|---|
| Letters | `"a"`, `"b"` … | Lowercase. **Never** "letter a". |
| Letters, shift active | `"A"` | Case must be announced correctly, because it is the thing the user cannot see |
| Digits, punctuation | the character | `"."` announces as "period" via the system; do not override |
| Shift | `"shift"` / `"shift, on"` / `"caps lock, on"` | Use `accessibilityValue`, not three labels |
| Backspace | `"delete"` | Apple's own term |
| `123` / `ABC` | `"numbers"` / `"letters"` | Not "one two three" |
| Space | `"space"` | |
| Return | the field's own return-key type — `"return"`, `"send"`, `"search"`, `"go"`, `"done"` | Read `UIReturnKeyType` from the proxy. **Getting this wrong on "send" is a real harm in this product**, because sending is the irreversible act Aura exists around. |
| Globe (SE-class only) | `"next keyboard"` | Long-press hint: `"double tap and hold to choose a keyboard"` |
| Suggestion slot | the word | Trait `.button` |
| Orb-mark in strip | **`accessibilityHidden = true`** when idle | It is decoration until a nudge is showing |

**Hints are used for exactly two things**: the globe long-press, and the nudge's expand action
(§3.2). Everything else is self-evident and a hint is noise on a surface tapped 2,000 times a day.

### 2.3 Direct-touch typing

Apple's documented route to "type as if VoiceOver were off" is not `.keyboardKey` — it is
**`accessibilityDirectTouch(options:)`** with `.silentOnTouch` / `.requiresActivation`
(WWDC26 session 220: *"The direct touch API marks a region of the screen as a direct touch area…
touch events pass straight to the control, rather than being processed by VoiceOver"*).

**Recommendation:** ship `.keyboardKey` first, test whether VoiceOver's Touch Typing style works with
it, and hold `accessibilityDirectTouch` as the documented fallback if it does not. **Do not ship
direct touch by default** — it disables VoiceOver's own feedback, which is the opposite of helpful for
someone who has not opted into it.

---

## 3. VoiceOver — the nudge

**This is the hardest single accessibility problem in the product, because the nudge is an
uninvited, transient, mostly-wrong interruption on a surface where the user is mid-word.**

### 3.1 The rule

> **A nudge must never interrupt speech that the user's own typing caused.**

If VoiceOver is mid-way through speaking a character, a word, or a suggestion, Aura's announcement
must wait. A person typing with VoiceOver relies on that per-character feedback to know what they
have written; cutting it off to say "your rule fired" removes the thing they were using to type.

### 3.2 The implementation

```swift
var s = AttributedString("Your rule: pause when a message runs long")
s.accessibilitySpeechAnnouncementPriority = .low        // iOS 17+: queued, never interrupts
AccessibilityNotification.Announcement(s).post()
```

- **`.low` — always. Never `.default`, never `.high`.** Apple's own definitions:
  `.low` = *"the system queues and speaks after other speech utterances are complete"*;
  `.default` = *"interrupts existing speech"*; `.high` = *"interrupts other speech and isn't
  interruptible after it starts."* `.high` on a nudge that is wrong 19 times out of 20 is the single
  most hostile thing Aura could do to a VoiceOver user.
- Pre-iOS-17 fallback: `NSAttributedString.Key.accessibilitySpeechQueueAnnouncement = true`
  (iOS 11+). **The default is to interrupt**, so this key must be set explicitly.
- **The announcement is the nudge text only.** It does not say "Aura", does not say "alert", does not
  say "warning", and does not describe the control layout.
- **VoiceOver focus never moves.** No `.accessibilityFocused`, no `ScreenChanged`, no `LayoutChanged`
  notification. Moving focus out of the key the user's finger is on is a destructive interruption in
  the literal sense: it loses their place.

### 3.3 Reaching the controls

The nudge's two controls must be reachable but must not be in the way.

- The strip's elements are ordered: `[nudge text (expandable), "not this one" button, …suggestions]`.
- The nudge text element carries `.accessibilityHint = "double tap to open"` and a custom action
  `"Not this one"` via `accessibilityCustomActions`, so the correction is available from the text
  element without navigating to the button.
- **The `Not this one` button is 44 × 44 pt** (`design-system.md` §3) — it is already the most-used
  control in the product and it is the one a VoiceOver user needs most, because for them a false
  nudge costs a whole announcement rather than a glance.

### 3.4 Auto-dismiss vs Apple's cognitive guidance

Apple, HIG › Accessibility, Cognitive:

> "**Minimize use of time-boxed interface elements.** Views and controls that auto-dismiss on a timer
> can be problematic for people who need longer to process information, and for people who use
> assistive technologies that require more time to traverse the interface. **Prefer dismissing views
> with an explicit action.**"

`ux-flows.md` §5.3 auto-dismisses the nudge after 8 seconds. **That is a deliberate conflict and it
resolves in the user's favour, not the guideline's, in the default case** — the whole point of P2 is
that a wrong nudge must expire cheaply rather than demand an action. But under assistive technology
the guideline wins:

| Condition | Auto-dismiss |
|---|---|
| Default | **8 s**, or 25 further characters |
| `UIAccessibility.isVoiceOverRunning` | **Disabled.** Dismiss on explicit action, on send, or on field change only. |
| `UIAccessibility.isSwitchControlRunning` | **Disabled.** Same. |
| `AccessibilitySettings.isAssistiveAccessEnabled` (iOS 18+) | **The nudge does not fire at all.** See §8.5. |
| `accessibilityReduceMotion` | 8 s unchanged — this is about processing time, not motion |

**When auto-dismiss is disabled the nudge must not become a wall.** It still occupies only the
suggestion strip, it still never blocks a key, and pressing send still dismisses it and sends.

---

## 4. Dynamic Type in a fixed-height keyboard

### 4.1 The problem, quantified

Body text goes from **17 pt at `.large` to 53 pt at AX5 — 3.1×**
([HIG › Typography](https://developer.apple.com/design/human-interface-guidelines/typography)).
The key box is **44 pt tall with a 31–38 pt visible width** (`design-system.md` §5.2). A 53 pt glyph
does not fit in a 44 pt box, and there is no slack: 54 − 10 = 44 is already exactly Apple's minimum
tap target.

Meanwhile **WCAG 2.2 SC 1.4.4 Resize Text (AA)** requires text to resize to **200%** with no content
"clipped, truncated or obscured" — and Apple asks for the same: *"Ideally, give people the option to
enlarge text by at least 200 percent."* 200% of 17 pt is 34 pt, i.e. roughly **AX2 (33 pt)**.

**So: clamping at `.xxxLarge` (23 pt = 135%) fails both bars. Clamping at or above AX2 is defensible
against Apple's own stated target.**

### 4.2 The specification

| Element | Behaviour |
|---|---|
| **Key labels** | Scale with `UIFontMetrics(forTextStyle: .title2).scaledFont(for:)` from the §2.3 base sizes in `design-system.md`, **capped at AX2-equivalent**. |
| **Key box height** | **Grows.** When `traitCollection.preferredContentSizeCategory.isAccessibilityCategory`, row height goes 54 → **64 pt**, and the keyboard's total height grows accordingly via the height constraint (priority 999). A 4-row keyboard becomes 256 pt instead of 216. |
| **Beyond AX2** | Labels stop growing; the box does not. **Instead, enable the long-press magnified popup by default** and raise its size — the popup is not height-constrained, so it is where the extra legibility goes. Apple's own docs point this way: when clamping, *"consider if adding a large content view with `accessibilityShowsLargeContentViewer()` would be appropriate."* Apply it to every key. |
| **Nudge strip** | `strip.nudge` (15 pt Medium) scales fully to AX5 with **no cap**, and the strip's height grows with it. The nudge is one line of text with one control; it is the one part of the keyboard that can afford to be tall. It still truncates rather than wraps (`design-system.md` §6). |
| **Suggestions** | Scale to AX2, then drop from three slots to two, then to one. Never shrink the type to fit three. |
| **Host app** | **No cap anywhere.** Every screen must survive AX5, which means every fixed-height row, every side-by-side button pair, and the rule sentence (`ux-flows.md` §4.1) must reflow vertically. Test A7 and O5 at AX5 specifically; they are the densest screens. |
| **Never** | `minimumScaleFactor` on any label. It is a way of failing 1.4.4 while appearing to pass. |

### 4.3 Also required

- Apple's stated **minimum text size for iOS is 11 pt**. Nothing in Aura goes below 12 pt at `.large`
  (`design-system.md` §2.2's `caption`), leaving headroom.
- `@ScaledMetric` for every spacing value that sits between two pieces of text. Fixed 8 pt gaps
  between AX5 lines look broken.
- The keyboard must handle **width** changes too: *"All keyboards should support both compact and
  regular widths and allow for transitioning between the two"*
  ([Apple](https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard)). This
  compounds with height: a compact-width, AX5, landscape keyboard is the worst case and must be
  laid out, not clipped.

---

## 5. Motion

| Setting | API | Aura's response |
|---|---|---|
| Reduce Motion | `UIAccessibility.isReduceMotionEnabled` / `@Environment(\.accessibilityReduceMotion)` | All transitions become pure cross-fades at 0.6× duration (`design-system.md` §9.3). |
| Prefer Cross-Fade Transitions | `UIAccessibility.prefersCrossFadeTransitions` (iOS 14+) | Screen transitions cross-fade. |
| Reduce Transparency | `UIAccessibility.isReduceTransparencyEnabled` | No effect — Aura uses no translucency anywhere (`design-system.md` §7). Verified by inspection, not by a flag. |
| Dim Flashing Lights | `@Environment(\.accessibilityDimFlashingLights)` (iOS 17+) | No effect — nothing in Aura flashes. There is no UIKit equivalent of this flag; do not look for one. |

**The breath ring under Reduce Motion.** The sweep stops; the numeric countdown remains. The
information is still needed — the user asked for a timer — so it degrades to text rather than
disappearing. This follows Apple's own reduce-motion checklist: *"Replacing transitions in x-, y-,
and z-axes with fades to avoid motion."*

**Nothing in Aura pulses, breathes, bounces, or loops** (`design-system.md` §9.1), which means the
Reduce Motion delta is small by construction. That is the intent: a product that needs a large
reduced-motion variant was over-animated to begin with.

---

## 6. Contrast

### 6.1 The bars

| SC | Level | Requirement |
|---|---|---|
| **1.4.3** Contrast (Minimum) | AA | **4.5:1** normal text · **3:1** large text (≥ 18 pt, or ≥ 14 pt bold) |
| **1.4.6** Contrast (Enhanced) | AAA | 7:1 normal · 4.5:1 large |
| **1.4.11** Non-text Contrast | AA | **3:1** for UI components and graphical objects |

For a keyboard this maps as: **key glyphs are text** (4.5:1, or 3:1 for the 23–26 pt letter labels
which qualify as large); **key backgrounds, borders, and pressed/shifted/caps-locked state indicators
are UI components** (3:1 against what is adjacent to them).

**Aura claims WCAG, not Apple's table.** Apple's own guidance grants 3:1 to bold text *at any size*,
which is more permissive than 1.4.3's "≥ 14 pt bold". Where they differ, use WCAG.

### 6.2 Aura's measured ratios

`design-system.md` §4.3 computes them. Two deliberate failures:

| Element | Ratio | Disposition |
|---|---|---|
| `stroke` hairlines (dividers, card borders) | ≈ 1.2:1 | **Decorative.** No divider is the only signal for anything. Every grouping is also conveyed by spacing and by heading text. |
| `gridLine` (the §8 motif) | ≈ 1.1:1 | **Decorative.** Never carries information. |

Both are permitted under 1.4.11's exception for decoration, **provided they carry no meaning** — so
this is a standing constraint on future work, not a one-time measurement: *if a divider ever becomes
the only thing distinguishing two states, it stops being decorative and starts failing.*

### 6.3 Increase Contrast

Apple: *"If your app doesn't provide this minimum contrast by default, ensure it at least provides a
higher contrast color scheme when the system setting Increase Contrast is turned on."*

Under `UIAccessibilityContrast.high`:
- `stroke` → 30% opacity (from 12/14%)
- **the grid motif is not drawn at all**
- `textSubdued` → 75% (from 55%), taking it to ≈ 11:1 dark / ≈ 12:1 light
- key borders are drawn explicitly rather than relying on the fill difference
- Also honour **`AccessibilitySettings.showBordersEnabled`** (the "Button Shapes" setting) on every
  text button in the host app — `Keep typing`, `Not this one`, `End the pause` are all text-only
  today and become borderless-ambiguous without it.

### 6.4 On APCA

Apple names APCA alongside WCAG in the HIG, and it is a better perceptual model. **It is not
normative.** WCAG 3.0 remains a Working Draft (3 March 2026) which says of itself that *"it is
inappropriate to cite this document as other than a work in progress,"* and APCA is not carried
normatively in it. **Use APCA as an internal design heuristic; make conformance claims against
WCAG 2.2 only.**

### 6.5 On the European Accessibility Act

Directive (EU) 2019/882 has applied since **28 June 2025** (Art. 31). It is **scoped to listed
products and services (Art. 2), not to "all consumer mobile apps"** — a common and incorrect
simplification. A keyboard utility is reached through a covered service, most plausibly the
**e-commerce** limb (Art. 3(30): *"services provided at a distance, through websites and mobile
device-based services… with a view to concluding a consumer contract"*), which for Aura would bite
**if and when it sells a subscription**. `00-v1-scope.md` makes v1 free, so v1 is probably out of
scope — **but the paid tier brings it in, and the accessibility work is far cheaper now than
retrofitted.** Conformance route: Art. 15(1) presumption via harmonised standards; EN 301 549's
published version is **v3.2.1 (2021-03)**, whose clause 9.0 treats WCAG 2.1 AA conformance as
equivalent. *(v4.1.0 drafts exist, dated Nov 2025 and Jun 2026; their content and harmonisation
status could not be retrieved and should be checked before any conformance claim.)*

**Not legal advice.** This belongs in the counsel consult alongside `docs/claims-language.md` §9.

---

## 7. Switch Control, Voice Control, Full Keyboard Access

### 7.1 What is required

- Every key: `isAccessibilityElement`, an `accessibilityLabel`, and
  **`accessibilityRespondsToUserInteraction(true)`** — Apple's description of that modifier names
  Switch Control, Voice Control and Full Keyboard Access explicitly. It is the single most important
  line in this section.
- `accessibilityElements` per row, pinning scan order.
- A **rotor** for the non-obvious groups: the suggestion strip, the number row, the symbol page. In
  SwiftUI, `.accessibilityRotor(_:entries:)` (iOS 16+); in UIKit, `UIAccessibilityCustomRotor`.
  Without one, a Switch Control user scans 30+ elements linearly to reach the strip.
- **The nudge's `Not this one` must be reachable in ≤ 2 scan steps from the strip group.** Put it
  first in the group's element order, before the nudge text — the opposite of the visual order, and
  correct, because the correction is what a Switch Control user needs urgently and reading the text
  is what they need at leisure.

### 7.2 What cannot be relied on

- ⚠️ **Apple documents nothing about Switch Control inside a `UIInputViewController`** — not whether
  the extension's process participates in the system scan group, not point-scanning behaviour, not
  auto-scan timing. Anything anyone claims here is community lore. **Device-test with Switch Control
  in auto-scan and with an external switch before claiming support.**
- ❌ There is no `UIAccessibility.isFullKeyboardAccessEnabled` on iOS. Do not write code that branches
  on FKA state; support it unconditionally instead.
- `UIAccessibility.isSwitchControlRunning` **does** exist (iOS 8+) and is what §3.4's auto-dismiss
  rule keys off.

---

## 8. Cognitive load under emotional distress

The section the rest of the document exists to support.

### 8.1 The premise

Standard cognitive-accessibility guidance assumes a stable baseline. Aura's design point is a person
whose baseline has moved — by anger, by 1am, by a fight. Under high arousal, working memory narrows,
reading comprehension drops, and choices become harder, not easier. **That is not a disability claim
about the user; it is a description of the moment the product chose to operate in.** Designing for it
is the same work as designing for cognitive accessibility, and the same design serves both.

Apple's stated principles for cognitive accessibility map onto it almost directly:

> "Keep actions simple and intuitive… Prefer system gestures and behaviors people are already
> familiar with over creating custom gestures people must learn and retain."
> "Minimize use of time-boxed interface elements."
> "Be cautious with fast-moving and blinking animations."
> — [HIG › Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)

### 8.2 The rules that fall out

| # | Rule | Where it is enforced |
|---|---|---|
| C1 | **One decision per screen, and never more than three options.** The nudge offers two (`Keep typing` / `Not this one`). The rule review offers three. The panic sheet offers two. Nothing offers four. | `ux-flows.md` §5.4, §6.3, §10.3 |
| C2 | **No screen requires reading to be used correctly.** The nudge must be *recognisable* — glyph, position, one control in a fixed place — so that a user who reads none of it still knows what the tap does. This is why the nudge's layout never changes. | `ux-flows.md` §5.3 |
| C3 | **Never ask a question about the user's state.** Not "how are you feeling", not a mood scale, not "why did you dismiss this". Every such question is both a `claims-language.md` §4.4 problem and a demand for introspection at the moment introspection is least available. | `content-and-voice.md` §3.3 |
| C4 | **No irreversible action is one tap away, and no reversible action is more than one.** Sending is the user's own irreversible act and Aura never touches it. Ending a pause is reversible and is one tap plus a 60 s wait. Deleting all data is irreversible and takes a confirm. | `ux-flows.md` §8.6, §10.3 |
| C5 | **The exit is always in the same place and always visible.** `End the pause` is pinned, not in a menu, on every surface where a pause is active. A person who cannot find the exit will conclude there isn't one. | `ux-flows.md` §8.5 |
| C6 | **No time pressure that the user did not choose.** The breath timer is opt-in and skippable. The 60 s end-pause wait is the only imposed delay in the product and it has an unconditional override. | `ux-flows.md` §8.6 |
| C7 | **Nothing changes position.** The collapsed nudge causes zero layout movement. Under arousal, a moving target is a failed target. | `ux-flows.md` P2 |
| C8 | **Nothing punishes.** No streak to break, no score to lower, no "you've done this 5 times". A person who feels judged by a tool stops using the tool, and a person who feels judged by a tool *during a bad moment* feels judged by themselves. | `content-and-voice.md` §3.2 |
| C9 | **Consistency over cleverness.** No custom gestures anywhere. Tap and long-press only. Every Aura control behaves like the system control it resembles. | HIG, above |
| C10 | **The product's own error is stated plainly and often**, so that a confused user's first hypothesis is "it got this wrong" rather than "I did something wrong." | `ux-flows.md` P3, A1's `You said 2 of them weren't right` |

### 8.3 The reading-level target

- **Grade 6 or below** for every string in the keyboard, on the shield, and in a notification.
- **Grade 8 or below** everywhere else, including the Full Access explanation — which is the longest
  copy in the product and the one read under the most suspicion.
- No idiom, no metaphor, no wordplay, no irony. Apple's Inclusion guidance says the same for a
  different reason (translation and cultural distance), and the two constraints agree.
- `content-and-voice.md` §2.1's word limits do most of this work mechanically.

### 8.4 What to do when the user is clearly struggling

**Nothing that Aura decides on their behalf.** The temptation — detect confusion, offer help, soften
the tone — is exactly the assessment-of-a-person that `claims-language.md` forbids and that the
reactance literature says backfires. The product's response to a struggling user is structural, not
adaptive:

- the exits are already visible (C5),
- the budget already tightens on its own (`ux-flows.md` §5.2),
- rules already turn themselves off (`ux-flows.md` §6.2),
- and `Turn everything off` is always two taps away.

**Aura never says "you seem to be having trouble."**

### 8.5 Assistive Access

`AccessibilitySettings.isAssistiveAccessEnabled` (iOS 18+) reports when the device is in Assistive
Access — a mode a trusted supporter configures for someone with a cognitive disability.

**Aura's response: the keyboard types and nothing else.** No nudges, no strip glyph, no expansion.
The host app, if reachable at all, shows the rules list and `Turn everything off` and nothing more.

**Justification:** Aura in Assistive Access would be an app that interrupts a person with a cognitive
disability, based on a reading of their private messages, with a judgement that is wrong most of the
time — configured by someone else. `00-v1-scope.md` locks v1 at 18+ and adult self-configuration;
Assistive Access is the boundary of that assumption and the correct behaviour at a boundary is to
stop. Apple's own guidance for the mode agrees in kind: *"Identify the core functionality of your app
and consider removing noncritical workflows and UI elements."*

---

## 9. Accessibility Nutrition Labels

As of the iOS 26 cycle, App Store Connect requires **Accessibility Nutrition Labels** on product
pages — a declaration of which accessibility features an app supports
([Apple](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels),
WWDC25 session 224).

**This is a shipping dependency, not a nice-to-have**, and it interacts badly with §1's list of
unknowns: Aura cannot truthfully declare VoiceOver or Switch Control support for the keyboard until
the ⚠️ items are tested. **Declare only what has been verified on a device.** An overclaimed label is
both a review risk and, for the population it misleads, a real harm.

---

## 10. Test plan

Nothing below can be run in this environment. All of it needs a device.

### 10.1 The unknowns session (do this first — one hour, one device)

1. Full Access **off**: does `documentContextBeforeInput` return text? *(This is also
   `ux-flows.md` §3.4.0's P0 question — same session.)*
2. Full Access off: does `playInputClick()` produce a sound?
3. Full Access off: does `UIImpactFeedbackGenerator` fire?
4. VoiceOver on, Typing Style = Touch: does `.keyboardKey` give speak-on-touch / activate-on-lift in
   Aura's keyboard?
5. VoiceOver on: does the Typing Style setting appear to affect Aura at all?
6. Switch Control, auto-scan: does Aura's keyboard participate in the scan group? Can the strip be
   reached? How many steps?
7. Measure the actual candidate-bar height and dock-row height on SE 3, 16, and 16 Pro Max.

### 10.2 Standing checks

| Check | Method |
|---|---|
| Every screen at AX5, portrait and landscape, compact and regular width | Accessibility Inspector + device |
| Every screen with VoiceOver, no sighted assistance, cold | Screen Curtain on |
| Nudge announcement does not interrupt typing feedback | VoiceOver, type continuously, force a nudge |
| Contrast of every token pair | Automated, in CI, against the `design-system.md` §4.2 table |
| No divider or grid line is the sole carrier of meaning | Manual review of every new screen |
| Switch Control end-to-end: install → write a rule → dismiss a nudge → end a pause | Device with an external switch |
| Reduce Motion: no element moves more than a cross-fade | Device |
| Increase Contrast: grid absent, strokes at 30% | Device |
| Assistive Access: keyboard types, nothing else appears | Device, iOS 18+ |
