# Session review, 2026-12-07/08 — what was real, what was not

Written at the founder's request after he judged the session's work
substantially wasted. That judgement is correct about the height problem and I
want the record to say so in the same words it will be judged by, not softened.

## The honest summary

**One real bug was found and fixed, and it had been blocking everything else:
the keyboard target had not compiled since 2026-09-09.** Three months of merged
work — contractions, accepted corrections, tap-trace alignment, the mid-word
caret guard — went into a tree that could not build. Linux could not see it
(controller excluded from `Package.swift`; the parse check is syntax-only). The
first cloud archive found it in one run.

**Everything inside the process is now measurable.** Codemagic can be triggered
and its artifact downloaded and installed from this Linux host with no Mac VM,
and a diagnostic build can render values on screen (PG005/PG008 forbid logging
them). That loop did not exist at the start of the session and is worth more
than any individual patch.

**The height problem is not solved and cannot be solved from inside the
extension.** That is a result, not an excuse, but it was reached after seven
builds instead of one, and the founder is right that the intervening work did
not change the product's behaviour in any way a user would feel.

## What the height problem actually is

Measured on the device, not inferred (diagnostic build, iPhone 15 / iOS 27.0):

| state | extension view | container | window | requested |
|---|---|---|---|---|
| first appearance after cold app launch | 242 | **216** | **216** | 242.4 |
| after backgrounding and returning | 242 | **242** | **242** | 242.4 |

216.0 is the stock keyboard's own keys-only area: `planning/16` decomposes
stock's 240.5 pt container into 216.0 of keys and a 24.5 pt system dock strip.
So the host is not short-changing us; it is handing out the stock height for a
"no suggestion bar" keyboard, and it does not re-measure inside a session.

Attempted, each a single-variable device build, all rejected:

| # | lever | result |
|---|---|---|
| A | `inputView.allowsSelfSizing` | no height change; emptied the bar |
| B | `preferredContentSize` | no height change; broke the warm recovery |
| C | `invalidateIntrinsicContentSize` | built, never tested (process failure) |
| D | `reloadInputViews()` | no height change; bar behaviour changed |
| E | chain installed in `viewDidLoad` | no height change |
| F | constrain `inputView` itself | no-op: on iOS 27 `inputView === view` |
| G | conform to 216, then grow | no growth |

## What I got wrong

1. **Measurement came sixth.** The on-screen overlay produced more in one build
   than four levers did. It should have been the first artifact of the session.
2. **Same idea, different API.** A–E were all "ask the host to re-measure after
   it sized the window". Once the overlay showed the host does not re-measure,
   the rest were already dead and I kept producing them.
3. **Two self-inflicted regressions.** The first fitting rule compared the
   container against a height it had itself just changed, so it oscillated
   (cold clipped, warm fitted, flickering). The second passed the band-to-keys
   gap with the wrong sign and pushed the band down into the top key row.
4. **Lever C was built and never installed.** Time spent, evidence lost.
5. **I framed a control build as a candidate fix.** The baseline binary could
   never have changed the height; it existed to prove the bug still reproduced.

## What is on `main` and worth keeping

- `fix(keyboard): the contraction suggestion is on Lexicon, not the engine`
  (#279) — **the tree compiles.**
- `docs(build)` — the Codemagic build/install loop documented in
  `docs/DEVICE-BRINGUP.md` §4.3a.
- The caret family from earlier in the session, now with two device findings
  folded in: `#281` (bar refills after a field reset) and `#284` (the commit
  trust check moved before candidate selection — device test showed a fragment
  of a known word still let the retro step rewrite the previous word).
- `docs/fixes/caret-commit-trust.md`, `docs/fixes/height-diagnosis.md`,
  `docs/research/apple-feedback-cold-launch-height.md`.

## What is not on `main`

The height work sits on `fix/276-simple` (compact 216 design, band 21.7, band
lifted by the surplus on taller windows, six delayed startup syncs). It fixes
clipping — nothing is cut on a cold launch any more — but it permanently
shortens the caps by 2.9% and the row pitch by 5 pt, and the founder has not
yet seen the current build. It stays off `main` until he does.

## Where this leaves the problem

Unresolved, and honestly so: on the first appearance after a cold app launch
the keyboard is 216 pt tall and later it is 242. No API inside the extension
changes the first number. The two honest options, neither of which makes the
difference disappear:

1. **Design to the smaller number** (`fix/276-simple`): never clip, never
   reflow; the keyboard is the same object in both states and the extra 26 pt
   on later appearances is used to lift the band. Cost: smaller caps always.
2. **Design to the larger number** (what `main` does today): later appearances
   are exactly as designed; the first appearance after a cold launch clips the
   top 26 pt, so the band is partly or wholly missing.

There is no third option. The Feedback draft exists so the platform half can be
reported with the numbers attached; submitting it needs the developer account.
