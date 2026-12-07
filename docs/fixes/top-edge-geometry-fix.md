# The keyboard's top edge sits lower than usual (gh#261)

Founder report, third pass on the keyboard's geometry: most appearances the
visible top edge is where it should be, some appearances it is lower. Nobody can
name the trigger. Every previous height investigation (KNOWN-8, KNOWN-10,
KNOWN-12) was about the keyboard being too **tall**; this is the first
observation pointing down.

This document records what is now fixed, what is deliberately not, and what
would settle the rest.

## What the height actually is

One expression, written into the root view each layout pass
(`AuraKeyboardController.swift`, `updateContentDrivenHeightConstants`):

```
viewHeight = KeyboardBandHeight.contentHeight(bar:card:keyboard:)
           = band(bar, card) + keyboardView.preferredHeight(forWidth:)
```

| Term | Value | Source |
|---|---|---|
| `bar` | **21.7** expanded, **0** collapsed | `KeyboardBandHeight.suggestionBarExpanded` / `…Collapsed` |
| `card` | `preferredHeight + 16` while a nudge is up | `KeyboardBandHeight.cardMargins` |
| `keys` | `topInset + 4·rowHeight + 3·rowSpacing + bottomInset` | `KeyboardMetrics.totalHeight(rowCount:)` |

At 393 pt (iPhone 15 portrait) that is **220.73 + 21.7 = 242.43**, against
**242.33** measured on the device (`KeyboardChromePolicy.swift:27`,
`view=0.00,609.67 393.00x242.33`). Aura's view is content-sized and
bottom-docked, so its painted top edge is a fixed screen position — which means
the variance the founder sees is not in this sum.

Three mechanisms can move that edge, and they are distinguished by what else
moves with it:

| State | Condition | Amount | What the founder sees |
|---|---|---|---|
| Surplus exposed | container > content | unbounded (77 pt measured 2026-08-06) | opaque warm-grey slab above the keys; top edge **higher** |
| Shortfall clipped | container < content | up to the shortfall | top of Aura's view cut; top edge **lower**, and beyond 21.7 pt the top key row is clipped |
| Bar collapsed | `suggestionBar.isCollapsed` carried over | **21.7 pt** | the dark strip is missing; top edge **lower by 21.7 pt**, keys unmoved |

Only the third is entirely Aura's to fix, and only the third leaves the keys at
their normal size in their normal place.

## Fixed here — the collapse state is per field, and now decided per field

`isCollapsed` had exactly one writer: `updateSuggestions`, reached only through
`syncFromDocument`, which is a `DispatchQueue.main.async` hop fired by
`textDidChange` / `selectionDidChange` / key handlers. `resetForNewField()`
cleared the buffer, authorship, nudge, tap trace, cached correction, engine
field state, the bar's suggestions and the card — **and not `isCollapsed`**.
With a reused controller (which KNOWN-12 established is the normal case on
device), the previous field's collapse state survived into the next field until
the first keystroke.

The predicate is `!fieldTraits.permitsTextAssistance`: secure entry, `.phoneNumber`,
`.numeric`, `.oneTimeCode`, `.url`, `.emailAddress`, `.username`, `.personName`,
`.postalAddress`, `.dateOfBirth`, `.paymentCardNumber`, `.paymentCardSecurityCode`
(`SuppressionGates.swift:327-336`), **plus any host field with
`autocorrectionType == .no`** — which is invisible from outside, which is why no
user can name the trigger.

`readHostFieldTraits()` now decides it, next to the traits that decide it:

```swift
let collapsed = !fieldTraits.permitsTextAssistance
if suggestionBar?.isCollapsed != collapsed {
    suggestionBar?.isCollapsed = collapsed
    view.setNeedsLayout()
    if !Self.useContentDrivenHeightChain { installOrRefreshHeightConstraint() }
}
```

That removes the 21.7 pt surprise by construction: the first frame of a field now
agrees with the state its own traits imply. `updateSuggestions` remains the
authority once a sync runs.

## Fixed here — the tests could not see the flip

`SuggestionBarView.swift` claimed *"45 pt is the measured iOS 26 system
suggestion-bar height"* while returning **21.7** (`:214-225`). `KeyboardBandHeightTests`
pinned `bar = 45`, `keys = 214`, labelled "the shipped geometry", against a
shipping 220.73 at 393 pt. `KeyboardLayout.swift` claimed a grid total of 240.5
while the code computes 219.7 (240.5 is stock's whole container, including the
24.5 pt system dock strip drawn *below* the extension).

Consequence: **a 21.7 ↔ 0 flip was invisible to every test in the repository.**
This is now impossible:

- the two heights live in `KeyboardBandHeight` (pure Foundation, Linux-tested),
  and `SuggestionBarView.preferredHeight()` returns them;
- `KeyboardBandHeightTests` pins 21.7 / 0, the grid total at 393 pt (220.73),
  the whole band (242.43, within 0.2 of the measured 242.33), and asserts that
  expanding the bar changes the sum by exactly 21.7;
- the three stale comments are corrected.

## Deliberately NOT done

The issue proposed four parts; one landed. Parts 1, 2 and 3 are constraint
changes in `AuraKeyboardController.swift` — a file excluded from `Package.swift`
(`:139-175`), so nothing on this machine can compile them, and the only check
they receive is `scripts/swift_parse_check.sh` (syntax, no types). Changing
Auto Layout priorities blind is exactly how this codebase produced a latent type
error before (2026-09-09 session log). They are held for a Mac build:

1. **Satisfiable constraint graph** — `height == content` at `.required` plus a
   bottom pin at `.required` cannot both hold in a shorter superview; the engine
   then breaks something arbitrarily. A required inequality plus a 999 equality
   can never be unsatisfiable.
2. **Band yields before keys clip** — `barHeight == 21.7` at 250, `>= 0`
   required, so a short container squashes the strip instead of cutting a key
   row.
3. **Surplus absorption, capped at 24 pt** — reads `superview.bounds.height`
   and raises the band only for a small surplus. The cap is load-bearing: the
   2026-08-06 screenshot measured an **uncapped** absorption as 209 pt of dead
   colour below the keys, the exact pathology the clear background was
   introduced to kill. The cap is a judgement with no measurement behind it yet.

> **Follow-up, 2026-12-07:** `docs/fixes/height-diagnosis.md` re-derives every
> input to the height, shows that parts 1–2 cannot *add* height (a required
> height plus a bottom pin already resolves, and the host clips the overflow),
> and records the leading hypothesis: much of the "intermittent" variance is the
> **by-design** 21.7 pt collapse in no-assistance fields, which looks random
> because the list includes any host field with `autocorrectionType = .no`. It
> also separates the diagnostic signatures the screenshot pair must distinguish.

## What would settle the rest, cheapest first

1. **One screenshot pair** (same app, one "lower", one "normal", something
   visible above the keyboard). A flat warm-grey slab above the keys ⇒ surplus
   (nothing of ours to fix but the cap). Strip missing ⇒ the collapse fix above
   addresses it. Top key row clipped ⇒ shortfall, part 1 required.
2. **One instrumented capture.** `enableKnown12Diagnostics` is off, so the
   shipped build measures nothing. A read-only log at `viewDidLayoutSubviews`
   with constant strings only (PG008 forbids interpolation inside
   `app-host/keyboards/**`), recording `view.bounds.height`,
   `view.superview?.bounds.height`, `lastRequestedHeight`,
   `suggestionBar.isCollapsed`, `traitCollection.verticalSizeClass` and the
   width used for the metrics, separates 21.7 from 24.5 from 58 from "the
   container moved and none of our terms did".
3. Two of the founder's own screenshot pairs, sampled at 3× as was done for
   `IMG_0335-0338` in KNOWN-12, distinguish all five candidates without a build.

## Acceptance criteria (unchanged from the issue)

- Aura's painted top edge within 2 pt of the container's top on every appearance,
  **or** the surplus exceeds the cap and is documented as system-owned.
- No appearance clips any part of a key row.
- A prose field opened after a secure/numeric/URL/email field shows the
  **expanded** band on the first frame, not after the first keystroke.
  **This one is expected to hold now** — it is the part fixed here, and it needs
  a device pass to confirm.
- No Auto Layout constraint-breakage logged in any appearance.
- Band tests pin live constants (done).
- DoD §8.2: verified on a physical iPhone across at least two hosts and a
  dismiss/reopen burst.

## Risks

- The collapse declaration in `readHostFieldTraits()` runs at appearance time,
  before the first sync. If `suggestionBar` is nil there (it is created in
  `viewDidLoad`, so this holds after the first appearance) the call is a no-op
  and the old behaviour stands — no crash either way.
- Reading `fieldTraits` earlier does not change what it contains: the snapshot
  is taken by the same call, one line above.

## References

`AuraKeyboardController.swift` (`readHostFieldTraits`, `resetForNewField`,
`updateSuggestions`, `updateContentDrivenHeightConstants`) ·
`KeyboardBandHeight.swift` · `SuggestionBarView.swift:214-226` ·
`KeyboardLayout.swift:519-524, 552-634` · `KeyboardBandHeightTests.swift` ·
`KeyboardChromePolicy.swift:20-45` · `docs/KNOWN-ISSUES.md` KNOWN-8, KNOWN-10,
KNOWN-12 · `planning/16-keyboard-quality-plan.md:15-30` · gh#261, #219, #216.
