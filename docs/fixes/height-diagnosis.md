# The keyboard's top edge: what can actually move it (2026-12-07)

Follow-up to `top-edge-geometry-fix.md`. That document fixed the one mechanism
entirely inside Aura and recorded three parts it deliberately held for a Mac
build. This one does the part that needed no build: re-derive every input to
the height, check it against the code, and state which mechanisms are even
*Aura's to fix* — because the answer changes the plan.

## The arithmetic, checked

`viewHeight = KeyboardBandHeight.contentHeight(bar:card:keyboard:)`. At 393 pt
(scale 1.00769, heightScale 1.003846):

| Term | Recomputed | Device log |
|---|---|---|
| keys | 10.883 + 3.728 + 4×43.366 + 3×10.883 = **220.726** | — |
| bar | **21.7** | — |
| whole view | **242.426** | **242.33** (`KeyboardChromePolicy.swift:27`) |

Two tenths of a point, which is the scale rounding. The height model itself is
not where the founder's variance comes from, and the tests now pin these live
constants (`KeyboardBandHeightTests`). That part of the issue is settled.

## What can move the painted top edge, and what moves with it

The root view is bottom-pinned to its superview (`installRootViewPositionConstraintsIfNeeded`,
`:1230-1234`), has a required height equal to its content (`:1568-1574`), and the
key grid is bottom-anchored inside it (`:1554`). Therefore the keys' screen
position is fixed by the host's bottom edge — the top edge is the *free* end, and
it is the only thing a height change can move.

| Mechanism | Moves | Amount | Whose |
|---|---|---|---|
| Suggestion band collapsed | top edge | 21.7 | Aura's, **by design** per field |
| Container surplus (slab above) | top edge up / slab | unbounded (77 measured) | host's |
| Container shortfall | clips the band, then key rows | the shortfall | host's |
| System dock row appears/disappears | **whole stack, keys included** | ~24.5 | system's |
| Landscape profile / wide-width scale | keys squash, top edge | up to ~60 / ~25 | Aura's, but keys change too |

Two consequences that were not spelled out before, and they matter:

**A shortfall of 21.7 pt or less is geometrically indistinguishable from the
collapsed band.** In both, the keys sit exactly where they always do, the view
is 21.7 shorter than the usual appearance, and the strip is absent. Geometry
alone cannot separate "the host gave us less" from "we asked for less". What
separates them is *content*: in the collapse case the bar holds no suggestions
(it is a no-assistance field); in the shortfall case the bar still holds
suggestions and its top 21.7 pt — the first line of text — is cut off. A
screenshot shows the difference; a measurement of the painted top edge does
not.

**The dock row moves the keys too.** `planning/16` measured the system globe/mic
strip as drawn *below* the extension (24.5 pt), toggled by
`needsInputModeSwitchKey` / `hasDictationKey`. The code reads the former (for
layout) and never the latter, so if a host changes whether dictation is
available, the whole stack moves by 24.5 pt and Aura cannot know. A founder who
watches the top edge would describe this as "the keyboard sits lower", but the
keys are lower as well. `tools/screenshot_profile.py` distinguishes it in one
look: the distance from the bottom of the screen to the lowest key row changes.

## Why parts 1–3 of gh#261 cannot *add* height

The issue's own parts 1 and 2 make the constraint graph satisfiable and let the
band yield before a key row is clipped. They are worth having — an arbitrary
broken constraint is worse than a deterministic one — but they do not change
how tall the keyboard is. A required height plus a bottom pin already resolves
cleanly when the host's container is shorter: the view simply extends past the
top of the container and the host clips it. Adding `top >= superview.top`
required (part 1) does not gain a point of height; it converts the overflow
into a forced compression of the internal chain, which part 2 then spends on
the band and, past 21.7 pt, on the top key row regardless.

The only levers that change what the host grants are `inputView.allowsSelfSizing`
(`useInputViewAllowsSelfSizing`, `false`) and the offset trick
(`useSystemHeightOffsetTrick`, off). Both are single-variable on-device
experiments with mixed external evidence (Clip ships the first; LimeIME
measured a 772 pt show-time overshoot with it). Neither can be judged from
Linux, and neither is a constraint edit.

## The leading hypothesis is a design decision, not a defect

`isCollapsed` is `!fieldTraits.permitsTextAssistance`. That is true for secure
entry, `.phoneNumber`, `.numeric`, `.oneTimeCode`, `.url`, `.emailAddress`,
`.username`, `.personName`, `.postalAddress`, `.dateOfBirth`, the two payment
types — **and for any host field that sets `autocorrectionType = .no`, which is
invisible from outside** (`SuppressionGates.swift:325-336`).

So Aura deliberately asks for a 21.7 pt shorter keyboard in a name field, an
address form, a username, a URL bar, and every field a host has marked as
"don't correct me" — and a full-height one in a message, a note, or a search
field. That is exactly the shape of the report: the top edge is lower "at
various times, and it is not obvious which/when". The user is not seeing a bug;
they are seeing the keyboard match the field, per the 2026-08-12 decision
("the shorter keyboard, not a dead band").

Part 4 of the fix removed the *unexplained* part: a reused controller carrying
the previous field's collapse into the next field. What remains is the
deliberate difference between field types. Whether that difference is wanted is
a product call, not an engineering one:

- **Keep it.** Apple's keyboard also changes height for a field with no
  QuickType strip (by more than 21.7 pt). Aura's shorter keyboard is honest.
- **Freeze the height.** Keep the band's 21.7 pt in every field and leave it
  empty where assistance is off. One constant in `KeyboardBandHeight` plus a
  test; the cost is 21.7 pt of dead strip in the fields above, which is what
  the 2026-08-12 decision rejected — but it rejected it while the search field
  was wrongly being suppressed, so the premise has changed.

## Measurement protocol

Two screenshots settle which face is happening — same app, one appearance where
the top edge is low, one where it is normal, with something recognisable above
the keyboard:

```
python3 tools/screenshot_profile.py IMG --column-fraction 0.02
```

`tools/screenshot_profile.py` prints the vertical colour bands in points with
their distance from the bottom. Read three things:

1. the y where the keyboard background starts — the painted top edge;
2. the y of the lowest key row — did the keys move with it?
3. the height of the flat band above the keys — system slab, suggestion strip,
   or nothing.

| What the pair shows | Mechanism | Action |
|---|---|---|
| Top edge 21.7 lower, keys unchanged, no strip, **no clipped text** | collapsed band | product decision above |
| Top edge lower, keys unchanged, suggestion text **cut in half** | shortfall ≤ 21.7 | host sizing; `allowsSelfSizing` experiment |
| Top edge lower, **top key row clipped** | shortfall > 21.7 | host sizing; same experiment |
| Top edge and **keys** both lower by ~24.5 | dock row | document as system-owned; nothing to fix |
| Warm flat slab above the keys, taller than a strip | surplus | part 3 (capped absorption), only with evidence |

The tool was validated against the 2026-08-06 screenshot (`~/Pictures/aura1`):
it reproduces the known ~202 pt dead band of `(32,32,32)` above the keys that
the KNOWN-10/12 corpus measured by hand.

## Decisions and open items

**Decided, 2026-12-07 (founder): keep the per-field height.** The 21.7 pt
difference between a prose field and a no-assistance one stands; Aura matches
the system keyboard's behaviour rather than carrying a permanent empty strip.
This closes the product half of the question and means the only required work
left is evidence for the *other* mechanisms, if they occur at all.

**Decided, 2026-12-07 (founder): parts 1–2 are held until a build can compile
them.** They do not fix the reported symptom; landing uncompiled priority
changes in a 4,500-line file that no Linux compiler reads is the exact class of
error this repo has already shipped once (`@discardableResult` on an enum,
caught only by reading).

Open:

1. **The screenshot pair** — the founder is taking one. Read it with
   `tools/screenshot_profile.py` and use the table above. If it shows the
   collapsed band, the answer is "by design" and this issue can close once the
   part 4 fix is device-confirmed. If it shows a slab, clipped bar text, a
   clipped key row, or keys that moved with it, the corresponding item
   re-opens.
2. **Part 3 (24 pt surplus cap)** only if the pair shows a slab.
3. **`allowsSelfSizing` / offset-trick experiments** only if the pair shows a
   shortfall or a slab outside the cap; both need one variable at a time on a
   device.
