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


## 2026-12-07 — the cold-launch signature, and what it means

The founder supplied the trigger that no measurement had produced:

> The shorter height happens when an app is **just recently opened**. On the
> first time opening an app that was not open/loaded before, the keyboard can
> be opened and closed over and over and stays the wrong, short height. Swipe
> out to the home screen or another app and return, and the height is fixed and
> back to its taller position.

Two screenshots (`~/Desktop/correct.webp`, `~/Desktop/broken.webp`), both Aura,
same phone, same conversation app, measured:

| | correct | broken |
|---|---|---|
| panel's top edge | y = 630-636 px | y = 650-657 px |
| key row tops | 684, 750, 819, 879 px | **684, 750, 819, 879 px** |
| suggestion text's last row | 663 px | **663 px** |
| distance text -> first key row | 21 px | **21 px** |
| row pitch | 66 px | **66 px** |

So: the keys are pixel-identical, the key pitch is identical, and the
suggestion text sits at exactly the same offset above the keys. The only thing
that moved is the top edge, **down by 20.5 px ≈ 17 pt**, and the loss is
entirely above the bar's text. That is a **clip at the top of the band**, not a
collapse (the bar is present, with suggestions, and its content has not moved),
not a surplus (the edge moved down, nothing was exposed above), not the dock row
(the keys did not move), and not a layout-profile change (the pitch is
unchanged).

**Mechanism.** The keyboard's hosting container is sized by the host, not by
Aura — established directly in this file's own history: `KNOWN-12`'s
alternating-height experiment declared 300 pt and 700 pt on alternate
appearances and the rendered size never changed, and the 2026-08-09 note quotes
three shipping keyboards reporting that "iOS transiently remembers/reapplies a
keyboard's PRIOR appearance's height rather than always deriving fresh from
what's currently declared" (lime-ime, dictus#137: "inherits a stale inputView
size"). KNOWN-12's counted data says the same from inside the process: the
container matches *this* appearance's requested height on **0 of 984** samples.

The cold-launch behaviour fits that exactly. The host creates the input session
for a newly-launched app with a remembered/default height (≈225 pt on this
device, 17 pt short of Aura's 242.4). Aura's view is bottom-pinned with a
required content height, so it extends 17 pt above the container and the host
clips it. Dismissing and re-showing the keyboard *within* the app does not
create a new input session, so the container keeps the wrong height. Backgrounding
the app tears the remote keyboard session down; returning creates a fresh one,
and this time the host sizes it from the extension that has already been laid
out once — 242.4 — so the band stops being clipped.

This is a distinct mechanism from the per-field collapse decided in the same
session: that one is ours, by design, and shows an *empty* band. This one is the
host's, shows a *populated* band with its top clipped, and is triggered by app
lifecycle rather than by field traits.

### Measured on the device, 2026-12-08 — the host owns the number

A diagnostic build (no height lever) rendered the four numbers on screen; read
from screenshots on an iPhone 15 / iOS 27.0, Messages:

| state | extension view | superview (container) | window | requested |
|---|---|---|---|---|
| first session after cold launch | 242 | **216** | **216** | 242.4 |
| after app activation | 242 | **242** | **242** | 242.4 |

Aura's view is at its full content height in both states. The host's container
and window are 216 — Apple's default keyboard height — on the first session of
a freshly launched app, and 242 afterwards. The view is bottom-pinned, so the
top 26.4 pt is clipped: 21.7 of band plus 4.7 of the grid's top padding, which
is why the caps look intact and only the band loses its top.

**The host chooses the session height and does not re-measure inside a
session.** Installing the same constraint graph in `viewDidLoad` (lever E) does
not change it; `allowsSelfSizing` (A) and `preferredContentSize` (B) do not
change the first session either, although B's published value went sticky,
which is the evidence that the host *does* follow a size change made during a
session.

Every earlier account is now excluded by measurement: requested height, view
height, width and size class all agree with the design; the collapse is not
involved; the band's 21.7 pt is not the delta (26.4 is).

### The last lever, and the identity that closes it

Lever F constrained `inputView` — the object this file's comments described as a
separate, system-provided `UIInputView`. The overlay reported `i242v`: the input
view's height is 242 **and `self.inputView === self.view`**. On iOS 27 it is the
same object, so every lever aimed at "the input view" was aimed at the view the
height chain already constrains. The comment claiming otherwise is corrected in
the source.

**A caveat on the geometry.** The overlay reads the container at 216 while the
suggestion text is still visible in the cold screenshots. A 216 container that
truly clipped a 242 view at the top would hide the band entirely, so either the
on-screen reading was taken before the host settled, or the container does not
clip the way a bottom-pinned overflow would. What is not in doubt is the
user-visible behaviour and the pair of readings across states: the top edge is
lower on the first appearance and taller after app activation, the key grid is
pixel-identical in both, and none of the five mechanisms tried changes it.

### What 216 actually is, and why the design has been asking for too much

The stock keyboard measurements in `planning/16` decompose exactly:

```
container on screen        240.5 pt  (611.5 .. 852)
  keys area                216.0      (10.8 top gap + 4x43.2 caps + 3x10.8 gaps)
  system dock strip         24.5      (globe / dictation, drawn BELOW the extension)
```

**216.0 is the stock keyboard's whole key area** — the number the host gives a
keyboard extension on a cold launch to the point. Aura's design asks for
242.4 = 220.7 of grid + a 21.7 band, and its grid is 4.7 pt taller than stock's
because of its own padding. So on a cold launch the host hands out the *stock
keys-only* height, and Aura's request for a band on top of slightly-taller keys
does not fit in it.

That reframes "the host is wrong": the cold number is the platform's sane
default, and the warm 242 is the host honouring Aura's (larger) request. Which
means the band cannot be shown on a cold appearance *at Aura's current key
padding*, and the only correct thing to do with a 216 pt session is to fit into
it.


### The design that makes the band consistent anyway

The founder's constraint is that the suggestion bar should have the same height
every time. That is achievable without controlling the container, by letting the
GRID absorb the difference:

- the band is **always 21.7 pt** (or 0 in a no-assistance field, by design);
- the grid is fitted into `container − band`: padding first, then row spacing,
  **never a cap** — cap frames must stay stock-coincident for the host's
  forwarding map (#219);
- a warm session has room for the natural grid, so it is unchanged; a cold
  session tightens row spacing from 10.9 to ~6.9 and drops the paddings.

`KeyboardMetrics.fittedToHeight` is the rule (pure, six tests). The first
attempt at wiring it oscillated — it compared the container with the CURRENT
content height, which the fit had just reduced to the container, so the next
pass concluded no fit was needed and asked for 242 again. The rule now compares
the container with the NATURAL height, measured with any fit cleared, so a fit
cannot feed back into its own input.

### Why no Aura-side constraint can fix it

Already argued above and now confirmed by the trigger: the container is chosen
by the host. Aura can only (a) make the host derive the container from the input
view, (b) report a size earlier/again, or (c) ask for the same height in a way
the host re-reads. The constraint graph (parts 1-2) changes only what happens
*after* the host's choice.

### The levers, and the experiments

Ordered by how directly each addresses "the host remembered a default":

1. **`inputView.allowsSelfSizing = true`.** The property asks the host to size
   the container from the input view's fitting size. The flag
   (`useInputViewAllowsSelfSizing`) was **never wired** — it was dead code until
   2026-12-07, so any past experiment with it observed nothing. It is now
   applied in `viewWillAppear`, still off by default. One variable, one build.
2. **`preferredContentSize`.** Never set anywhere in the controller. A
   `UIViewController` property the hosting side may consult; worth one
   single-variable test (`CGSize(width: 0, height: contentHeight)` whenever the
   content height changes). No evidence either way — that is the point of
   testing it.
3. **Force a measure before the first host query.** `view.layoutIfNeeded()` in
   `viewIsAppearing` so the chain materialises its constants before the host's
   first sizing; this is the same neighbourhood as the offset trick
   (`useSystemHeightOffsetTrick`, off) and needs its own run.
4. **Offset trick** as recorded in the KNOWN-12 corpus.
5. Only then **parts 1-2** of gh#261, for graph sanity — not for height.

### The acceptance test this adds

A better repro than any previously recorded, and it is free:

> Cold-launch the host app from a terminated state, open the keyboard: the
> painted top edge must be within 2 pt of the edge seen after backgrounding and
> returning. Keyboard dismiss/reopen is **not** a reset; app activation is.

That single sentence belongs in the DoD for the height work, because it is the
one condition that reproduces the shortfall deterministically.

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

**Closed, 2026-12-08.** The screenshot pair, the device measurements and six
lever builds are all recorded above and on gh#276 (closed as host-owned). No
in-process API this file can reach changes the first session's height; the keys
are unaffected in every appearance; the band returns on the next session. The
Apple Feedback draft is at `docs/research/apple-feedback-cold-launch-height.md`.

If the difference is ever worth removing from the user's experience, the only
remaining option is a product one: size Aura's view to the container it is
actually given on a cold session, so nothing is clipped. Because 216 is below
the key grid's own height, that means a *bandless* keyboard on that first
appearance — trading the suggestions away to remove the cut. Not recommended
over today's behaviour, where the keys are whole and the band returns.
