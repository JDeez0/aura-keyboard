# Keyboard visual design — research

**Date:** 2026-08-06
**Status:** Research complete. The actionable, well-evidenced subset has been implemented — see
"What actually changed" below. `design-system.md` §4/§5/§9 is the living source of truth for the
decided values; this document is the research record behind them and should not drift out of sync
with what's actually in code (if it does, `design-system.md` wins).
**Trigger:** a founder screenshot of the live keyboard plus a request to research modern keyboard
visual design "from every possible angle," across two live web-research passes.

---

## 1. Four eras of iOS's own keyboard design

iOS's stock keyboard has gone through four visually distinct languages since 2007 [1]:

- **iOS 6 and earlier — skeuomorphic.** Beveled keycaps, drop shadows, faux-leather textures.
- **iOS 7 (2013) — early flat design.** Textures, gradients and shadows stripped almost entirely.
- **iOS 18 — refined flat.** Still minimal, but with deliberate spacing, contrast and color work
  applied on top of flatness rather than flatness as the whole idea.
- **iOS 26 (current) — "Liquid Glass."** A dynamic glass-like material with fluid morphing,
  rounder/concentric forms, and an explicit Apple recommendation to *reduce custom backgrounds* so
  custom controls don't fight the system material [2].

Two things carry forward into a memory-constrained third-party keyboard regardless of assets: dynamic
semantic colors that auto-adapt light/dark (4.5:1 minimum contrast, 7:1 recommended for small text
[5]), and Apple's base/elevated dark-mode depth system (dimmer recedes, brighter advances). Neither
needs an asset, a font file, or a blur material.

## 2. Gboard vs. SwiftKey

**Gboard** bets on system integration — Material You extracts colors from the user's wallpaper/system
theme at runtime, no stored theme assets at all [9]. **SwiftKey** bets on customization depth — 100+
themes, custom photo backgrounds (default 45% brightness, JPG/PNG only), adjustable borders/height
[11]. Photo theming carries real memory and persistence cost (doesn't sync with backup, deleted on
uninstall) — directly the kind of asset weight Aura's memory ceiling rules out. Gboard's
*programmatic* color generation, no stored assets, is the model that actually fits a 30-40MB safe
budget.

**Pattern across both:** distinctiveness comes from refinement, not radical departure from the
QWERTY grid. Neither reinvents the layout; both polish spacing, contrast and color consistency
around it.

## 3. The Unicode "fancy text" trick

"Font keyboard" apps (bold/italic/script/Fraktur text) don't bundle fonts — they map ASCII to
pre-existing styled Unicode code points, mainly the Mathematical Alphanumeric Symbols block
(`U+1D400–U+1D7FF`, 996 characters across 14 styled alphabets) [1b]. Genuinely free of any asset
cost. **Recommended against for Aura specifically**, not as generic caution:

- VoiceOver announces these by their literal Unicode character names ("MATHEMATICAL BOLD CAPITAL H…"),
  not the intended word — directly undermines the hand-written accessibility labels already on every
  key in `KeyView.swift`/`KeyboardLayout.swift`.
- Breaks search/matching — different code points than plain ASCII, and NFKC/NFKD normalization that
  could reverse this isn't applied by default in most search contexts [2b].
- Plane-1 (astral) code points aren't guaranteed complete coverage in SF Pro; some styles risk
  rendering as tofu in some contexts.

**Status: not implemented, and not recommended.** No code changed for this section.

## 4. Color and shape psychology for wellness apps

**Corners:** sharp corners measurably trigger threat-detection processing; rounded ones read as safe
— a documented perceptual effect ("contour bias"), not a style preference [5b]. Converged range for
primary interactive elements: 8-12pt.

**Color, by case study** [6][7]:
- **Headspace** — de-saturated tangerine-orange + rounded blob shapes; 2023 rebrand deepened the
  orange and added atmospheric blur.
- **Calm** — deep teal-to-midnight-blue, drawing on circadian-lighting research; this hue range has
  measured physiological calming effects (lowered heart/breathing rate in controlled studies), not
  just an aesthetic guess. Traces back to Kurt Goldstein's 1942 finding that red measurably raises
  blood pressure/heart rate, blue the reverse.
- **2022-2024's lavender moment** — borrowed sleep-aid pharmaceutical-packaging associations.
- **The counter-evidence that reinforces the pattern:** Gen Z-oriented wellness apps that tried
  bold/saturated jewel tones in 2026 report user feedback of *increased* felt stress — muted palettes
  are functional for this category, not merely conventional.

## 5. What actually changed, and what didn't

**Important correction to this research's own first draft:** the initial synthesis (published as a
chat artifact before this document existed) recommended extending the reflect card's teal into the
keyboard's own accent key. `design-system.md` §4.4 already explicitly forbids exactly this — *"Its
`accentKeyBackground` #007AFF... is the system blue for the return/send key. Correct — keep it.
Aura's teal must not appear on a key."* That section wasn't read before the first draft was written.
**The correction stands: the accent key's system blue is intentional and must not change.** The
keyboard's own philosophy is to look like an unremarkable, trustworthy system keyboard; Aura's
distinct visual identity is deliberately confined to the reflect card and host app.

| Recommendation | Status | Why |
|---|---|---|
| Converge `cardAccent` on `design-system.md` §4.2's exact `accent` token | **Done** | Explicitly specified as a to-do in §4.4 and §11 already; not a new idea, just finally executed. |
| Raise phone key corner radius 5pt → 9pt | **Done** | Doubly confirmed: this research (8-12pt range) and `design-system.md` §5.2's own iOS 26 reference figure (9pt), independently. |
| Extend teal into `accentKeyBackground` | **Retracted** | Directly contradicts §4.4. Do not revisit without a founder decision to change that section first. |
| Discrete touch-release color fade, 120ms `easeOut` | **Done, release only** | Matches §9.2's `motion.micro` token exactly. Deliberately NOT applied to touch-down — that's the one moment latency is perceptible, and the file's own prior comment already learned that lesson once. |
| Soften key shadow (`shadowRadius` 0 → ~2) | **Deferred** | Cheap and not blocked by the memory ceiling (that rule is about blur *materials*, `UIVisualEffectView`, not ordinary `CALayer` shadow blur) — but has no `design-system.md` backing, only this research. Lower confidence than the four above; left for a future pass. |
| Row height/spacing convergence (`baseRowHeight`/`baseRowSpacing`) | **Not touched — open contradiction found** | `design-system.md` §5.2's own prose and its own §11 table disagree about whether these values are already correct. See KNOWN-ISSUES.md KNOWN-11 and the addendum in §5.2. Needs a device measurement or an explicit decision, not a guess made to close this out. |
| Unicode fancy-text feature | **Not recommended** | See §3 above — real technique, wrong product, on Aura's own accessibility terms specifically. |
| Photo/image theming (SwiftKey-style) | **Not recommended** | Flat non-starter against the memory ceiling. |

None of the three implemented code changes (`KeyboardTheme.swift`, `KeyboardView.swift`,
`KeyView.swift`) are Linux-testable — all three import UIKit. See `docs/KNOWN-ISSUES.md` KNOWN-11 for
what specifically needs a device pass.

---

## Sources

1. "The Evolution of iOS Design" (photo essay). <https://volatileinputs.com/projects/the-evolution-of-ios-design-photos/>
2. Apple. "Adopting Liquid Glass." <https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass>
3. Apple. "Configuring a custom keyboard interface." <https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface>
4. KeyboardKit. "Developer memory management." <https://docs.keyboardkit.com/documentation/keyboardkit/developer-memory-management>
5. Apple HIG. "Dark Mode." <https://developer.apple.com/design/human-interface-guidelines/dark-mode>
6. CALayer reference (incl. `shadowPath`). <https://developer.apple.com/documentation/quartzcore/calayer>
7. "iOS UI Design History: Skeuomorphism, Flat Design, and the Rise of Liquid Glass (2007-iOS 26)" (video).
8. "I Replaced Gboard With SwiftKey." Android Police, Aug 2025. <https://www.androidpolice.com/replaced-gboard-with-swiftkey/>
9. "SwiftKey vs Gboard: Battle of Android Keyboard Giants." Jul 2026. <https://bestappsforandroid.com/swiftkey-vs-gboard-battle-of-android-keyboard-giants/>
10. Microsoft. "How to use Photo themes in SwiftKey." <https://support.microsoft.com/en-us/swiftkey-keyboard/how-to-use-photo-themes-in-microsoft-swiftkey-keyboard>
1b. Wikipedia. "Mathematical Alphanumeric Symbols." <https://en.wikipedia.org/wiki/Mathematical_Alphanumeric_Symbols>
2b. Unicode Technical Report #25, "Unicode Support for Mathematics." <https://www.unicode.org/reports/tr25/tr25-6.html>
5b. "Why Do Rounded Corners Make Apps Feel Safer to Use." <https://weareaffective.com/learning-centre/why-do-rounded-corners-make-apps-feel-safer-to-use>
6. "Wellness Apps' Color Psychology: How Calm, Headspace Engineered Tranquility." Jun 2026. <https://colorsift.com/articles/wellness-apps-color-psychology-calm-headspace>
7. Eriksen, M. "Leveraging the Psychology of Color in UX Design for Health and Wellness Apps." UXmatters, Jul 2024. <https://www.uxmatters.com/mt/archives/2024/07/leveraging-the-psychology-of-color-in-ux-design-for-health-and-wellness-apps.php>

Full synthesis (including CALayer implementation technique detail not reproduced here) was also
published as a standalone artifact during the research session; this document is the durable,
in-repo record and should be treated as authoritative if the two ever disagree.
