# Aura — Design System

**Scope:** type, spacing, colour, keyboard metrics, motion, and the orb/grid motif, specified as
values a SwiftUI or UIKit build can consume directly. Companions: `ux-flows.md` (what the screens
are), `content-and-voice.md` (what they say), `accessibility.md` (which of these values bend).

**Status:** proposal. §8's motif question and §4's brand-colour question are founder calls.

**A note on verification.** Numbers marked **[VERIFY]** are from a background research pass and/or
long-standing community measurement rather than a normative Apple document, and **could not be
compiled or measured in this environment** (Linux; no Xcode, no simulator). Every one of them needs a
five-minute check on a device before it is relied on. Numbers not so marked are either arithmetic,
sampled from `examplefromearlier.jpg`, or design decisions made here.

---

## 1. The governing decision

> **The keyboard is invisible design. The brand lives in the host app.**

Aura's keys should be indistinguishable from Apple's at a glance — same size, same colour, same
corner radius, same shift behaviour, same popup on long-press. This is not a lack of ambition. It is
the direct consequence of `00-v1-scope.md` §A-0 and of `product-critical-review.md` §5: a keyboard
whose typing experience is worse than stock gets uninstalled regardless of how good everything else
is, and *different-looking* is experienced as *worse* on a surface the user touches 2,000 times a day.

Aura's visual identity therefore lives in exactly three places:
1. the suggestion strip (one 20pt glyph, and only when there is something to say),
2. the host app,
3. the shield screen.

Everything in §5 below is "match the system." Everything in §7–§8 is Aura's.

---

## 2. Type

### 2.1 Faces

- **SF Pro** throughout, via `Font.system(...)`. No custom face in v1.
  A bundled face costs binary size in an extension with a hard memory ceiling
  (`02-architecture.md` C1) and buys nothing the product needs.
- **Rounded (`.rounded`) is not used.** It reads playful; `00-v1-scope.md` §G says "not playful."
- **Serif is not used.** It reads editorial/clinical.
- Numerals: `.monospacedDigit` on every countdown, timer, and count, so nothing jitters.

### 2.2 Scale

All host-app text uses Dynamic Type text styles. The point sizes below are the `.large` (default)
sizes; they scale.

| Token | Style | Default | Weight | Used for |
|---|---|---|---|---|
| `display` | `.largeTitle` | 34 | Regular | Onboarding headings (O2, O5) |
| `title` | `.title2` | 22 | Regular | Screen titles, shield title |
| `heading` | `.headline` | 17 | Semibold | Card titles, rule names |
| `body` | `.body` | 17 | Regular | Everything else |
| `bodyEmphasis` | `.body` | 17 | Medium | The rule sentence in A7 |
| `subhead` | `.subheadline` | 15 | Regular | Secondary lines, row detail |
| `caption` | `.caption` | 12 | Regular | Timestamps, counts |
| `mono` | `.body`, monospaced | 17 | Regular | The handshake token (O4) only |

**Weights above Semibold are not used anywhere.** Bold is a raised voice
(`content-and-voice.md` §2.3).

### 2.3 Keyboard type

Values below are KeyboardKit 9.9.1's replica of the system keyboard
([`KeyboardAction+ButtonFont.swift`](https://github.com/KeyboardKit/KeyboardKit/blob/9.9.1/Sources/KeyboardKit/Styling/KeyboardAction%2BButtonFont.swift)).
**Apple publishes no key-label type scale**, so these are community reverse-engineering, not
normative — but KeyboardKit is the most-used third-party keyboard framework on iOS and its values
are the best available.

| Token | Size | Weight | Notes |
|---|---|---|---|
| `key.letter` | **26** | Light | A lowercase letter that has an uppercase variant |
| `key.character` | **23** | Regular | Other character keys |
| `key.symbolImage` | **20** | Light | Keys rendered as an SF Symbol — shift, backspace, globe |
| `key.return` | **16** | Regular | Return / primary action |
| `key.space` | **16** | Regular | |
| `key.switch` | 15 / 16 / 14 | Regular | alphabetic / numeric / symbolic type-switch keys |
| `key.popup` | ≈ 32 | Regular | Long-press magnified label — **[VERIFY]** |
| `strip.suggestion` | 17 | Regular | Autocorrect candidates |
| `strip.nudge` | **15** | Medium | The nudge line. Deliberately one step below the suggestions it replaces — it should not shout. |

### 2.4 Line length and alignment

- Body text: max **34 em** measure. On a 393pt screen at 17pt that is the full content width, so in
  practice: 16pt side margins and no more.
- **Left-aligned everywhere in the host app.** Centred body text is harder to read and reads as
  ceremonial.
- **Exception: the rule sentence (`ux-flows.md` §4.1) is centred**, matching the reference image's
  panel and reinforcing that it is a sentence, not a form.
- Never justified. Never hyphenated.

---

## 3. Spacing

**4 pt base grid.** Every gap is a multiple.

| Token | pt | Used for |
|---|---|---|
| `space.xs` | 4 | Icon-to-label |
| `space.s` | 8 | Within a row |
| `space.m` | 12 | Between rows in a card |
| `space.l` | 16 | **Screen side margin. The single most-used value.** |
| `space.xl` | 24 | Between cards |
| `space.xxl` | 32 | Above a screen heading |
| `space.section` | 48 | Between major sections in onboarding |

| Token | pt | Used for |
|---|---|---|
| `radius.key` | **5** (pre-iOS 26) / **9** (iOS 26 Liquid Glass) | Match the system key exactly — see §5.2 |
| `radius.control` | 12 | Buttons, chips |
| `radius.card` | 20 | Host-app cards |
| `radius.panel` | 28 | The rule sentence panel — from the reference image |

**Minimum hit target: 44 × 44 pt, everywhere, including inside the keyboard strip.**
Apple, HIG › Buttons, verbatim:

> "As a general rule, a button needs a hit region of at least **44x44 pt** — in visionOS, 60x60 pt —
> to ensure that people can select it easily, whether they use a fingertip, a pointer, their eyes, or
> a remote."
> — [HIG › Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)

HIG › Accessibility gives iOS a **default control size of 44 × 44 pt and an absolute minimum of
28 × 28 pt**, plus a spacing rule: *"about 12 points of padding around elements that include a
bezel… about 24 points… for elements without a bezel."*
([HIG › Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility))

This is not negotiable for the `Not this one` control, which is the most-used control in the product
(`ux-flows.md` §7).

---

## 4. Colour

### 4.1 Principles

- **One accent.** A teal, taken from the reference image's horizon line and panel. It is used for the
  breath ring, active states, and links. Nothing else is coloured.
- **No semantic red or green.** Red means error and green means success; Aura has neither, because it
  never judges an outcome (`content-and-voice.md` §3.2). The only red in the product is the
  destructive `Turn everything off` row, which uses the system destructive colour.
- **No colour-coded severity, ever.** A three-colour scale is a clinical instrument
  (`claims-language.md` §4.4).
- Backgrounds are **warm** neutrals, not the cool greys iOS defaults to. The reference image's ground
  is `#221F20`, and warmth is the cheapest way to feel unclinical.

### 4.2 Tokens

| Token | Light | Dark | Notes |
|---|---|---|---|
| `ground` | `#F7F5F3` | `#1E1B1C` | Screen background |
| `groundRaised` | `#FFFFFF` | `#2A2627` | Cards, sheets |
| `surface` | `#E6EDEF` | `#1E3038` | The rule panel, the shield card — the one large area of colour |
| `stroke` | `#000000` @ 12% | `#FFFFFF` @ 14% | Hairlines, dividers, panel borders |
| `text` | `#1A1718` | `#F2EFEE` | |
| `textSubdued` | `#000000` @ 55% | `#FFFFFF` @ 55% | |
| `accent` | `#1F6B7A` | `#6FC3D2` | Breath ring, links, active |
| `mark` | `#1A1718` | `#FFFFFF` | The orb glyph |
| `gridLine` | `#000000` @ 5% | `#FFFFFF` @ 5% | Decorative only — see §8.3 |
| `destructive` | system red | system red | One row, one place |

### 4.3 Contrast, computed

WCAG 2.2 relative-luminance ratios, calculated from the hex values above.

| Pair | Ratio | AA normal (4.5) | AA large / UI (3.0) |
|---|---|---|---|
| `text` on `ground`, dark | **15.1 : 1** | pass | pass |
| `text` on `ground`, light | **16.6 : 1** | pass | pass |
| `textSubdued` on `ground`, dark | **≈ 6.2 : 1** | pass | pass |
| `accent` on `ground`, dark | **≈ 8.5 : 1** | pass | pass |
| `accent` on `ground`, light | **≈ 5.6 : 1** | pass | pass |
| `stroke` on `ground` | **≈ 1.2 : 1** | fail | fail — **decorative only, never load-bearing** |
| `gridLine` on `ground` | **≈ 1.1 : 1** | fail | fail — **decorative only** (`accessibility.md` §6) |

The two failures are intentional and are the reason `accessibility.md` §6 requires a
`Increase Contrast` variant in which the grid is removed entirely and `stroke` is raised to 30%.

### 4.4 Keyboard colour

**Do not use the tokens above.** The keyboard follows
`UITextDocumentProxy.keyboardAppearance` and matches the system keyboard's own palette in each mode.
`app-host/keyboards/ios/KeyboardTheme.swift` already encodes something close to this and should be
treated as the source of truth for keys, with two notes:

- Its `accentKeyBackground` `#007AFF` (light) / `#0A85FF` (dark) is the system blue for the
  return/send key. **Correct — keep it.** Aura's teal must not appear on a key.
- Its `cardAccent` `#297380` / `#73CCDB` is close to §4.2's `accent` but not equal. **Converge on
  §4.2's values** so the breath ring in the keyboard and the breath ring in the app are the same
  colour. **Done, 2026-08-06** — `KeyboardTheme.swift`'s `cardAccent` now uses `#1F6B7A`/`#6FC3D2`
  exactly.

---

## 5. Real iOS keyboard metrics

**This section drives every layout decision in `ux-flows.md` §5.**

> **Apple publishes no keyboard-height table anywhere.** Its only statement on the subject is:
> *"By default, iOS sizes custom keyboards to match the system keyboard according to screen size and
> device orientation. A custom keyboard's width is always set by the system, typically matching the
> screen width."*
> — [Configuring a custom keyboard interface](https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface)
>
> Every numeric height below is therefore **community-measured or community-maintained**, chiefly
> from [KeyboardKit 9.9.1](https://github.com/KeyboardKit/KeyboardKit/blob/9.9.1/Sources/KeyboardKit/Layout/KeyboardLayout%2BDeviceConfiguration.swift)
> and from device measurements on Stack Overflow
> ([1](https://stackoverflow.com/a/46680598), [2](https://stackoverflow.com/a/50830639)).
> **A device-measurement pass on an iPhone SE 3, an iPhone 16 and an iPhone 16 Pro Max is required
> before this section is frozen.** Items still unverified are listed in §5.4.

### 5.1 Vertical budget

| Device class | Width (pt) | Row height | 4-row QWERTY | + candidate bar | Approx. total |
|---|---|---|---|---|---|
| SE 2/3 (4.7″) | 375 | 54 | **216** | +44…48 | ≈ 260–264 |
| iPhone 13/14/15/16 (6.1″) | 390–393 | 54 | **216** | +44…48 | ≈ 260–264 |
| iPhone 16 Pro (6.3″) | 402 | 54 | **216** | +44…48 | ≈ 260–264 |
| Plus / Pro Max (6.7–6.9″) | 428–440 | 56 | **224** *(226 measured on 6 Plus — 2 pt discrepancy, unresolved)* | +44…48 | ≈ 268–272 |
| Any iPhone, landscape | — | 40 | **160–162** | +40 | ≈ 200 |
| **iOS 26 "Liquid Glass", standard iPhone portrait** | — | **56** | **224** | — | — |

**Plus, on Face ID devices, a system-drawn dock row below your view** containing the globe and
dictation keys. Apple: *"On some devices, the Emoji/Globe key and Dictation key automatically appear
beneath the keyboard, even when people are using custom keyboards. Your app can't affect these keys."*
([HIG › Virtual keyboards](https://developer.apple.com/design/human-interface-guidelines/virtual-keyboards))
**Its height is not published and is not obtainable from inside the extension** —
`view.safeAreaInsets.bottom` returns 0 in a `UIInputViewController`
([SO 68320673](https://stackoverflow.com/questions/68320673)). **Do not hard-code it.**

**Design consequences:**

1. **Design the key area to 216 pt and never assume more.** The smallest supported device sets the
   floor and is also the most memory-constrained.
2. **The candidate bar is 44–48 pt and is the collapsed nudge's entire budget** (`ux-flows.md` §5.3).
   One line of 15 pt text plus a 44 pt control fits; two lines do not. Aura should use **48 pt**,
   matching KeyboardKit's own toolbar minimum ("to ensure that callouts are not cut off").
3. **Landscape is ~25% shorter and the total app-visible area collapses.** The expanded nudge (+96 pt,
   §6) is **not offered in landscape**: tapping the strip in landscape performs the correction rather
   than expanding.
4. **You cannot measure the space below you.** Lay out to your own bounds and let the system place
   the dock row.

### 5.2 Key metrics

From KeyboardKit's `KeyboardLayout.DeviceConfiguration`. `rowHeight` is documented there as "the
total row height, **including insets**" — so the *visible* key box is `rowHeight − 2 × verticalInset`.

| Metric | Standard iPhone portrait | Large iPhone portrait | Landscape | iOS 26 Liquid Glass (std. portrait) |
|---|---|---|---|---|
| Row height (incl. insets) | **54** | **56** | **40** | **56** |
| Button inset, horizontal | **3** (→ 6 pt between keys) | 3 | 3 | 3 |
| Button inset, vertical | **5** (→ 10 pt between rows) | 5 | 4 | **4.5** |
| **Visible key height** | **44** | **46** | **32** | **47** |
| Key corner radius | **5** | 5 | 5 | **9** |
| Horizontal pitch, top row | screen width / 10 | ÷10 | ÷10 | ÷10 |
| **Visible key width** | 31.5 (SE) → 34.2 (16 Pro) | 36.8–38.0 | pitch − 6 | as portrait |
| Input toolbar height | 54 | 56 | 40 | 56 |

> **Note the coincidence worth designing around: 54 − 10 = 44 pt.** The system's own key box is
> exactly Apple's minimum tap target. There is no slack; do not shave the key height to buy space
> for anything of Aura's.

**Key corner radius, converged 2026-08-06:** `KeyboardView.swift`'s phone value is now **9pt**,
matching the iOS 26 Liquid Glass column. (The pad value, 7pt, is untouched — no iOS 26 iPad figure
exists in this table to converge it against.)

`app-host/keyboards/ios/KeyboardLayout.swift` currently uses `baseRowHeight 46`, `baseRowSpacing 11`,
`baseKeySpacing 6`, `baseHorizontalInset 3`. Reading `rowHeight = 46 + 11 = 57` against KeyboardKit's
54, and `keySpacing 6` against 2 × 3 = 6: **the horizontal model matches; the vertical model is
~3 pt tall per row, i.e. ~12 pt over four rows.** Recommend converging on 44 + 10 = 54. The file
should also carry a comment noting these are unverified against a device.

> **Contradicts §11's own table, which says these same four values "match the community figures in
> §5.2 and should be kept."** Both cannot be right. The likely reconciliation: §11's comparison reads
> `baseRowHeight`/`baseRowSpacing` against this table's *`Visible key height`* (44/46) and *twice the
> vertical button inset* (10) — a closer match — while this paragraph compares their **sum** (57)
> against *`Row height (incl. insets)`* (54) directly, a different pairing of the same numbers.
> Whichever reading is right, **do not resolve this by guessing.** A row-height change also interacts
> with the "no slack below the 44pt tap-target floor" warning above it, and this document's own
> figures for the correct floor disagree with each other by exactly the margin in question. **This
> needs either a device measurement or a decision from whoever wrote §11, not a code change made to
> satisfy one paragraph over the other.**

### 5.3 Hard constraints on the extension

| Constraint | Source | Effect on design |
|---|---|---|
| **Memory ceiling ≈ 60–70 MB hard, 30–40 MB safe** | [KeyboardKit — memory management](https://docs.keyboardkit.com/documentation/keyboardkit/developer-memory-management/); Apple states only *"that process has a limit… If your keyboard extension exceeds the memory limit the system terminates it."* **No Apple figure exists.** | No `Canvas` animation loops, no 3D, no bundled images above ~1 MB, no font files, no blur/vibrancy materials in the keyboard. §8.2. |
| **Globe key: conditional, not universal** | [Creating a custom keyboard](https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard): *"On iPhones with Face ID, iOS automatically shows the globe icon below your keyboard view and sets [`needsInputModeSwitchKey`] to `false`, indicating that you shouldn't show your button."* | On every modern iPhone the globe is **outside Aura's view entirely**. Aura cannot style it, move it, or observe its press. See `ux-flows.md` §5.5. |
| Wire it with `handleInputModeList(from:with:)`, not `advanceToNextInputMode()` | ibid. — the former gives the long-press picker for free | Where Aura *does* draw the key (SE-class, Touch ID devices), use the former. |
| **Cannot type into secure or phone-number fields** | [Configuring a custom keyboard interface](https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface): *"Secure text field entries always show the system keyboard… Text input fields configured with a keyboard type of `UIKeyboardType.phonePad` or `namePhonePad` show the system keyboard."* | The nudge can never fire there. Aura's coverage is not universal; marketing must not claim it is. |
| **Any app can disable third-party keyboards** | ibid. — `application(_:shouldAllowExtensionPointIdentifier:)` returning `false` for `com.apple.keyboard-service` | Same. |
| **App Group: reading works WITHOUT Full Access; writing does not** | [Configuring open access](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard): *"This sandbox's default configuration disallows access to the network and prevents writing to the containing app's shared group containers (**reading is permitted**)."* | **This is a significant finding and it changes the product.** The keyboard can read the user's rules with Full Access off. See `ux-flows.md` §3.4.0. |
| **No speaker or microphone without Full Access** | ibid. | Bears on `playInputClick()` — see §10. |
| **The keyboard must not launch other apps besides Settings** | Guideline 4.4.1, via `app-store-review-readiness.md` §1.1 | No "open Aura" affordance anywhere in the keyboard. |
| **Height is settable, via Auto Layout only** | *"To change a keyboard's height, adjust the height constraints on the `UIInputViewController`'s view."* ibid. | The expanded nudge relies on this. Set the constraint priority to **999**, not `.required`, or it collides with `UIView-Encapsulated-Layout-Height` ([SO 72758088](https://stackoverflow.com/questions/72758088)). **No documented min or max.** |
| **HIG: "Avoid displaying help content within the keyboard itself."** | [HIG › Virtual keyboards](https://developer.apple.com/design/human-interface-guidelines/virtual-keyboards) | ⚠️ **A direct review risk for the nudge card, and it is not flagged anywhere in the repo.** The mitigation is framing: the nudge is not help content or a tutorial, it is a user-configured function of the keyboard that the user switched on. This belongs in the App Review notes alongside RJ-1. Anything that *is* tutorial content — the "how to add Aura" walkthrough, the Full Access explanation — must live in the host app, which HIG says explicitly in the same section. |

### 5.4 Still unverified — do not treat as fact

1. Per-device total heights on iPhone 13/14/15/16-era devices with the candidate bar *and* home
   indicator. The one published table is paywalled.
2. The point height of the system globe/dictation dock row. Not published; not obtainable at runtime.
3. The candidate-bar height on iOS 18/26. The 44 pt figure is a pre-notch measurement; KeyboardKit
   uses 48 for its own bar.
4. Landscape width insets on Dynamic-Island phones.
5. Any documented min/max for the extension's own height constraint.
6. An Apple-sourced memory limit.
7. Whether `playInputClick()` works without Full Access (§10).

---

## 6. The nudge strip, specified

The collapsed nudge (`ux-flows.md` §5.3) occupies the candidate bar exactly.

```
│←16→│                                                    │←  44  →│
├─────┬──────────────────────────────────────────────────┬─────────┤
│ ◍   │  your rule text, single line, tail-truncated     │    ⊘    │  44 pt
└─────┴──────────────────────────────────────────────────┴─────────┘
  20pt                    15pt Medium, `text`                20pt glyph
```

| Property | Value |
|---|---|
| Height | equal to the candidate bar it replaces — **48 pt** (§5.1) |
| Background | `groundRaised`, opaque. **Never translucent.** |
| Top/bottom hairline | none — the strip already has the system's separator |
| Leading glyph | orb-mark, 20 pt, `mark` at 70% opacity, 16 pt leading inset, **not tappable-as-a-separate-target** (the whole left+centre region is one 44 pt-tall target that expands) |
| Text | `strip.nudge` (15 pt Medium), `text`, single line, `.truncationMode(.tail)`, `minimumScaleFactor` **not** used |
| Trailing control | `⊘` at 20 pt inside a 44 × 44 pt target, `textSubdued`; on touch-down, `text` |
| Expanded height | **+96 pt** below the strip (see arithmetic below) |

**The 44 pt trailing target is the reason the text truncates rather than wraps.** A wrapping nudge
needs a taller strip, a taller strip changes the keyboard height, and a keyboard-height change on a
false positive is exactly the cost `ux-flows.md` P2 forbids.

**Why +96 and not more.** The expanded band is `12 (pad) + 56 (ring) + 12 (pad) + 16 (gap)` = 96,
with the two text buttons laid out at 44 pt tall flanking the ring inside the same band rather than
stacked below it. Against §5.1's budget on a 393 × 852 device: 216 (keys) + 48 (strip) + 96 = 360 pt
of keyboard, leaving ~490 pt of the host app visible. In landscape the same arithmetic leaves under
100 pt, which is why §5.1 rule 3 forbids expansion there.

### 6.1 The breath ring

| Property | Value |
|---|---|
| Diameter | 56 pt |
| Stroke | 3 pt, `.round` cap |
| Track | `stroke` token |
| Progress | `accent` |
| Sweep | clockwise from 12 o'clock, **linear**, no easing |
| Centre label | integer seconds, `.monospacedDigit`, `subhead` |
| On completion | stroke completes; hold 800 ms; no flourish |

**Linear, not eased.** An eased timer misrepresents elapsed time, and the entire point of the ring is
that the user can trust how long is left. This is the one place where "calming easing" would be a lie.

---

## 7. Host-app surfaces

| Surface | Background | Radius | Stroke | Shadow |
|---|---|---|---|---|
| Screen | `ground` | — | — | — |
| Card | `groundRaised` | `radius.card` (20) | `stroke` hairline | **none** |
| Rule panel | `surface` | `radius.panel` (28) | `stroke` hairline | **none** |
| Sheet | `groundRaised` | system | — | system |
| Shield card | `surface` | system (fixed by `ShieldConfiguration`) | — | — |

**No shadows anywhere.** The reference image has none, elevation-by-shadow is a Material idiom, and
a shadow on a card in a keyboard is a rendering cost with no meaning. Depth is expressed by
background value and hairline stroke only.

**No blur, no vibrancy, no `.ultraThinMaterial`.** Materials sample what is behind them; behind
Aura's surfaces is either a flat ground or the user's own app, and neither is improved by being
partially visible.

---

## 8. The orb and the grid

Derived from `docs/onboarding-screen-visual-design.md`, which is a corrected description of
`examplefromearlier.jpg`. Read that first; the previous version of it was wrong about the geometry.

### 8.1 What the motif is

Three elements: a **planet glyph** (sphere + tilted ring), a **perspective grid floor** below a
horizon, and **four straight beams** from the glyph to the top corners of a flat panel. The glyph
sits *on* the horizon; the panel is screen-aligned and unrotated. There is no 3D, no glow, and no
lighting anywhere in the source.

### 8.2 The orb, in SwiftUI

Canonical size **24 pt** tall (sphere 16 pt, ring 24 × 8 pt, tilted 28°).

```swift
struct OrbMark: View {
    var size: CGFloat = 24
    var color: Color = .primary
    private var sphere: CGFloat { size * 0.667 }

    var body: some View {
        ZStack {
            // back half of the ring
            Ellipse()
                .trim(from: 0.5, to: 1.0)
                .stroke(color, style: .init(lineWidth: size * 0.0625, lineCap: .round))
                .frame(width: size, height: size * 0.333)
                .rotationEffect(.degrees(-28))
            Circle()
                .fill(RadialGradient(colors: [color.opacity(0.85), color.opacity(0.15)],
                                     center: .init(x: 0.35, y: 0.30),
                                     startRadius: 0, endRadius: sphere * 0.9))
                .frame(width: sphere, height: sphere)
            Circle()
                .stroke(color, lineWidth: size * 0.0625)
                .frame(width: sphere, height: sphere)
            // front half of the ring
            Ellipse()
                .trim(from: 0.0, to: 0.5)
                .stroke(color, style: .init(lineWidth: size * 0.0625, lineCap: .round))
                .frame(width: size, height: size * 0.333)
                .rotationEffect(.degrees(-28))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)   // it is decoration; see accessibility.md §2
    }
}
```

Sizes in use: **16 pt** (list badge), **20 pt** (keyboard strip), **24 pt** (default), **40 pt**
(onboarding), **64 pt** (O8 only).

**In the keyboard extension, do not use this view.** Render it once at build time to a PDF asset and
use `Image(...)` — a gradient plus four strokes re-evaluated on every strip update is unnecessary
work inside a process with a 30–40 MB practical budget (§5.3).

### 8.3 The grid, in SwiftUI

A single static `Canvas`. Two line families and a barrel term; no state, no timeline, no animation.

```
Given size (w, h) and horizon fraction f (default 0.25):
  yH  = h * f
  vp  = (w/2, yH)

  depth family (k = -N…N, N = 14, spacing s = w/8):
      from (w/2 + k*s*3, h) to vp, drawn only for y >= yH

  distance family (j = 1…J, J = 16, exponent p = 2.2):
      y_j = yH + (h - yH) * (j/J)^p
      a horizontal line at y_j across the full width

  barrel term applied to every plotted point:
      x' = x + (x - w/2) * c * ((y - yH) / (h - yH))^2 ,  c = 0.12

  stroke: gridLine token, lineWidth 0.5
  above the horizon: nothing. The band of apparent haze at the horizon is
  the natural convergence of the depth family — do not draw it separately.
```

Cost: ~45 strokes, drawn once. Wrap in `.drawingGroup()` or pre-render with `ImageRenderer` if it
appears on a scrolling screen.

**The grid is decoration and fails contrast by design (§4.3).** It must never carry information, and
`accessibility.md` §6 removes it entirely under Increase Contrast and Reduce Transparency. **It never
appears in the keyboard extension** (§5.3, memory).

### 8.4 The beams

Four `Path` lines, two per side, from the base of the orb to the panel's top corners, the pair
separated by 2.5°. `mark` at 18% opacity, 0.5 pt. Terminate at the corner radius; do not overlap the
panel.

Only ever drawn on a screen that has both an orb and a panel — i.e. O7 and A7. Everywhere else the
orb stands alone.

### 8.5 Where the motif appears — and the founder decision

> **Decision D-ORB.** How much of `examplefromearlier.jpg` becomes Aura?

**Option A — mark only.** The orb glyph as an app icon and a 20 pt badge. No grid, no beams, no
staging. Cheapest, most adult, most "a tool."
- *Cost:* the product has no visual identity beyond a typeface and a teal.

**Option B — motif on three screens (recommended).** The grid + orb + beams staging on **O2** (what
Aura is), **O7 / A7** (the rule sentence — the one screen where "the orb projects the panel" is
literally what is happening), and as a static, very low-contrast backdrop on **A2** (the
conversation). The orb glyph alone everywhere else. **Never in the keyboard.**
- *Why these three:* they are the three moments where Aura is speaking rather than working. The rule
  editor especially — the reference image's panel *is* a rule builder, and reusing its exact staging
  makes the metaphor earn its place instead of decorating.
- *Cost:* ~40% of those screens' height is decoration. Acceptable on three screens, not on twelve.

**Option C — motif throughout, with motion.** Rejected here but stated fairly: it would be beautiful,
it is what the reference image implies, and it would give Aura a genuinely distinctive look. It also
costs battery on a screen the user opens while upset, and it makes the app feel like an experience
rather than an instrument.

**Two sub-decisions, whichever option is chosen:**

- **The orb never appears in the nudge as a character.** A 20 pt mark in the strip is a wordmark; an
  animated orb that "speaks" is a character, and a character that is wrong 19 times out of 20 becomes
  someone the user resents. **Recommendation: mark only, static, 70% opacity.**
- **The orb never gets a face.** No eyes, no mouth, no expression, no blink. `00-v1-scope.md` §G says
  "not playful"; a face is also the shortest path to the anthropomorphism that
  `claims-language.md` §5 is trying to keep out of the product.
- **Is the glyph even Aura's?** `examplefromearlier.jpg` is a mockup for a *calendar app*
  (`onboarding-screen-visual-design.md` §1). If the orb belongs to that project, Aura needs its own
  mark. Also worth noting: "Aura" as a word suggests something diffuse and surrounding, and a planet
  with a ring is a reasonable literalisation of that — but so is a great deal else.

---

## 9. Motion

### 9.1 Principles

1. **No bounce. No overshoot. No spring with `dampingFraction < 1.0`.** A calming product that
   overshoots is telling the user, forty times a day, that it is excited. Use `.easeOut`,
   `.easeInOut`, or a critically damped `.spring(response: 0.5, dampingFraction: 1.0)`.
2. **Nothing the user did not touch may scale.** Entrances are opacity, optionally with a translation
   of ≤ 4 pt. Scale is for things under a finger.
3. **Nothing in the keyboard moves more than 4 pt** except the deliberate expansion, which is a
   height change, not a movement.
4. **Duration is a signal.** Faster is not better; it is more urgent.
5. **Continuous animation is reserved for the breath ring.** Nothing else loops. No pulsing orb, no
   shimmering grid, no breathing background. A product that never stops moving cannot be a place to
   put your attention down.

### 9.2 Durations

| Token | ms | Curve | Used for |
|---|---|---|---|
| `motion.micro` | 120 | `easeOut` | Touch-down/up states, checkbox, chip select |
| `motion.standard` | 260 | `easeOut` in / `easeInOut` out | **The nudge appearing (in) and leaving (out at 200)** |
| `motion.correct` | 180 | `easeInOut` | The correction cross-fade (`ux-flows.md` §7.2) |
| `motion.deliberate` | 320 | `easeInOut` | The nudge expanding and collapsing |
| `motion.screen` | 350 | system | Navigation push/present — use system defaults, do not customise |
| `motion.ambient` | ≥ 400 | `easeInOut` | Host-app card appearance |

**Worked example, so "a calming animation" is never a spec again.** The collapsed nudge appearing:

> Suggestion labels: `opacity 1 → 0` over **260 ms**, `easeOut`, starting at t=0.
> Nudge content: `opacity 0 → 1` over **260 ms**, `easeOut`, starting at t=0 (cross-fade, not
> sequential). **No scale change. No translation. No blur. No haptic. No sound.** Strip background
> and height are unchanged throughout. Total elapsed: 260 ms.

And leaving:

> Nudge content: `opacity 1 → 0` over **200 ms**, `easeInOut`.
> Suggestion labels: `opacity 0 → 1` over **200 ms**, `easeInOut`, same start.

### 9.3 Reduce Motion

Under `accessibilityReduceMotion` (`accessibility.md` §5):
- Every transition becomes a pure cross-fade at **0.6×** the duration above.
- The breath ring **stops sweeping** and becomes a numeric countdown only. It does not disappear —
  the information is still needed.
- The grid (§8.3) is already static; nothing changes.
- Screen transitions use `prefersCrossFadeTransitions` behaviour.

---

## 10. Icons, haptics, sound

- **SF Symbols only**, `.regular` weight, matched to the adjacent text style via
  `.imageScale(.medium)`. No custom icon set. The orb is the one custom glyph.
- Symbols in use: `xmark`, `checkmark`, `chevron.right`, `chevron.down`, `slash.circle` (the `⊘`
  correction control), `globe`, `delete.left`, `shift`, `mic`.
- **Haptics: keys only.** `UIImpactFeedbackGenerator(.light)` on key-down, with a user switch.
  **The nudge, the correction, the breath and the shield fire no haptics.** Delivering an
  unrequested interruption through someone's body during a bad moment is a category of rudeness the
  product cannot afford — and HIG agrees on the general principle: *"Avoid overusing haptics.
  Sometimes a haptic can feel just right when it happens occasionally, but become tiresome when it
  plays frequently."* / *"Make haptics optional."*
  ([HIG › Playing haptics](https://developer.apple.com/design/human-interface-guidelines/playing-haptics))
  **Apple documents no haptics restriction for keyboard extensions in either direction** — verify on
  device that `UIImpactFeedbackGenerator` fires without Full Access.
- **Sound: keys only**, via `UIDevice.current.playInputClick()`. Requires adopting
  `UIInputViewAudioFeedback` and returning `true` from `enableInputClicksWhenVisible`. Apple's
  documented preconditions: *"The user has enabled keyboard clicks in Settings > Sounds; the input
  view itself is enabled; the input view is visible."*
  ([playInputClick()](https://developer.apple.com/documentation/uikit/uidevice/playinputclick()))
  ⚠️ **Open question:** Apple documents "no access to microphone and speaker" without Full Access,
  but never links that to `playInputClick()`, and the HIG passage recommending the click sits under
  *custom input views* rather than *custom keyboards*. **If the click does not play without Full
  Access, the offline keyboard is silent and feels broken** — this is a real risk to `00-v1-scope.md`
  §A-0's "genuinely useful without Full Access." Test both states on device before shipping. Filed
  as an issue.
- Nothing else in Aura makes a sound.

---

## 11. Divergences from code already written

Reported, not changed — those files are owned by other agents.

| File | Observation |
|---|---|
| `app-host/keyboards/ios/KeyboardTheme.swift` | ~~`cardAccent` (`#297380` / `#73CCDB`) is close to but not equal to §4.2's `accent`. Converge.~~ **Done, 2026-08-06.** |
| `app-host/keyboards/ios/KeyboardView.swift` | ~~Key corner radius was 5pt on phone, matching iOS 13-era stock, not the 9pt iOS 26 Liquid Glass figure in §5.2.~~ **Done, 2026-08-06** — phone converged to 9pt; pad (7pt) untouched, no iOS 26 iPad figure to converge against. |
| `app-host/keyboards/ios/KeyboardLayout.swift` | `baseRowHeight 46 / baseRowSpacing 11 / baseKeySpacing 6 / baseHorizontalInset 3`. **This row and §5.2's own prose contradict each other** (§5.2, 2026-08-06 addendum) — this row says these values "match the community figures... and should be kept," §5.2's prose says they run ~12pt tall over four rows and recommends converging on 44+10=54. Not resolved here; needs a device measurement or a decision between the two readings, not a guess. |
| `app-host/keyboards/ios/ReflectCard.swift` | `ringDiameter 40`, `dismissSize 32`, `horizontalPadding 12`, `verticalPadding 10`. Two problems: **`dismissSize 32` is below the 44 pt minimum target** (§3), and it is the most-used control in the product (`ux-flows.md` §7). The ring at 40 pt belongs to a card sized for the collapsed strip, whereas §6.1 puts the 56 pt ring in the *expanded* state only. Recommend: collapsed strip has **no ring at all**; the ring exists only when expanded. |
| `app-host/keyboards/ios/ReflectCard.swift` | `preferredHeight(forWidth:)` grows the card with text height, which means a long rule string changes the keyboard height on a false positive. §6 forbids this — truncate instead. |
| `app-host/keyboards/ios/AuraKeyboardController.swift` | `AuraSignal.appBundleID` — see `ux-flows.md` §13.3. |
