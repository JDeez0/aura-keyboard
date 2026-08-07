# Known Issues

Active bugs and gaps. Each should become a ticket. Strike through when fixed.

**Last reconciled against the tree: 2026-07-26.** Every claim below was re-checked against the
source or re-run on this machine; where something could not be verified here (no Xcode, no Swift
toolchain, no device) it says so instead of guessing.

---

## ~~KNOWN-1 — Classifier model won't load in Swift (SILENT FALLBACK TO STUB)~~ → superseded by KNOWN-1a/1b

**The schema mismatch this issue described no longer exists on either side.** It is struck rather
than deleted because two of its consequences are still live and are listed below as KNOWN-1a and
KNOWN-1b. Do not read "KNOWN-1 resolved" as "the keyboard scores correctly on a phone" — nobody
has ever run this code on a phone.

**What the old issue said (2026-07-25):** Python `train.py` emitted `log_prior`/`fll`/`default_ll`
with `w:`/`wb:`/`c3:` feature names; `AuraClassifier.swift` expected `class_priors`/
`feature_log_probs`/`feature_counts` with `w_`/`c_` names and within-word 2/3-grams. The two sides
could not have agreed even if the JSON had parsed.

**What is true now.** Python emits a v2 schema — `schema_version: 2`, plus `feature_config`
(the featurizer parameters) and `scoring` (neutral/risk classes, threshold, and a Platt-style
affine calibration in logit space) — and underscored class labels (`high_regret_risk`, not
`high-regret-risk`). `AuraClassifier.swift` was rewritten to consume exactly that and **fails
loudly** if `feature_config` disagrees with the constants it was compiled against, rather than
silently scoring noise.

**Parity is verified — on Linux, against a transliteration, not against Swift.**
Re-run on 2026-07-26 from this repo:

```
$ python3 tools/parity/check_parity.py verify
[corpus] 716 inputs (252 dataset, 64 adversarial, 400 generated)
[features]   diffs: 0
[log_scores] diffs: 0   max |delta| = 0.000e+00   bit-identical on 716/716
[probs]      diffs: 0   max |delta| = 2.220e-16
[raw_score]  diffs: 0   max |delta| = 0.000e+00
[score]      diffs: 0   max |delta| = 0.000e+00
RESULT: PASS

$ python3 tools/parity/check_parity.py fixtures
[fixture] 42 cases  model_sha256 OK   mismatches: 0
RESULT: PASS
```

**Read that carefully.** `verify` compares `classifier/src/nb.py` against
`tools/parity/swift_reference.py` — a **Python transliteration of the Swift**. It proves the
*algorithm* transliterates cleanly. It does not compile, link or execute one line of Swift.
`check_parity.py diff` is the subcommand that closes the loop, and it needs a Mac. Until it runs,
the Swift half of parity is open (KNOWN-1a), and so is `casemap`: Swift `String.lowercased()`
versus Python `str.lower()` is the one step the Linux harness explicitly cannot verify.

---

## KNOWN-1a — The Swift half of parity has never been compiled, let alone run 🔴

No `.xcodeproj`, no `.xcworkspace`, and ~18,100 lines of Swift across ~40 files that no compiler
has ever seen. `check_parity.py diff` consumes a JSON dump that only a built Swift target can
produce, so **a Python↔Swift divergence cannot currently be detected by any automated means.**

A Linux SwiftPM manifest can only ever cover the Apple-framework-free subset — every file importing
UIKit, SwiftUI, FamilyControls, ManagedSettings, ManagedSettingsUI, DeviceActivity or
UserNotifications is out of reach on this machine by construction. That is most of the host app and
all of the keyboard's view layer.

**Resolution:** someone with a Mac creates the Xcode project (targets `AuraHost`, `AuraKeyboard`,
the three Screen Time extensions, and test targets), runs the Swift side of the parity harness, and
commits the result. Until then treat every unrun Swift check as evidence of nothing.

---

## KNOWN-1b — The model file bundled with the keyboard is stale and would fail to load 🔴

`app-host/keyboards/ios/nb_v0.json` is still the **v0 schema**:

| | `classifier/models/nb_v0.json` (source of truth) | `app-host/keyboards/ios/nb_v0.json` (bundled) |
|---|---|---|
| Keys | `classes`, `default_ll`, `feature_config`, `fll`, `log_prior`, `schema_version`, `scoring`, `vocab_size` | `classes`, `default_ll`, `fll`, `log_prior`, `vocab_size` |
| Risk class label | `high_regret_risk` | `high-regret-risk` |

Verified 2026-07-26 by loading both files. `AuraClassifier.swift` validates `feature_config` at
load time and fails when it is absent, so on a device the keyboard would take the failure path —
the *same user-visible symptom* the original KNOWN-1 described, from a different cause.

**Resolution:** copy `classifier/models/nb_v0.json` into the keyboard target as part of the build,
not by hand, and add a CI check that the two files' SHA-256 match. A hand-copied artifact is the
same class of defect as the hand-copied featurizer that caused KNOWN-1 in the first place.

---

## KNOWN-2 — No `pip` / no root in the Linux dev environment

Python is 3.13 stdlib only. No numpy, sklearn, fasttext, torch, pytest. The classifier v0 is
pure-stdlib NB *by necessity*, not choice. FastText/char-CNN training (C2) and ONNX conversion (C4)
must run on the Mac. No fix possible in this env — it is a constraint, not a bug.

---

## ~~KNOWN-3 — `textDidChange` delta tracking is naive~~ FIXED

The old implementation appended only the last character of `documentContextBeforeInput`, so any
paste, autocorrect replacement, backspace run or cursor move desynchronised the ring buffer from
the document.

Verified fixed 2026-07-26 against `app-host/keyboards/ios/AuraKeyboardController.swift`
(`syncFromDocument`, ~line 386): the buffer is now **re-derived** from
`documentContextBeforeInput + documentContextAfterInput` on every callback rather than appended to,
an empty-context read clears it (message sent / field cleared), and `selectionDidChange` now calls
the same path — the old code had no hook there at all, so moving the cursor left the buffer
describing a document that no longer existed.

**Not verified:** that this compiles or behaves correctly on a device (KNOWN-1a). The proxy only
returns the text it feels like returning; the real behaviour of
`documentContextBeforeInput` under long documents is a spike-1 question.

---

## KNOWN-4 — The bias audit now returns a verdict, and the verdict is FAIL — but it cannot yet pass convincingly 🔴

**Half of the original issue is resolved.** `classifier/src/bias_audit.py` no longer stratifies over
a field where every row said `dialect: "mixed"`. The 252 authored seeds now carry per-row register
tags — 82 `aave`, 82 `internet-casual`, 88 `sae`, balanced across all three labels (verified
2026-07-26 by counting `classifier/data/{train,test}.jsonl`).

**The half that is not resolved: the tags are authorial and unvalidated.** They were written by the
same person who wrote the seeds. No native-speaker review, no external annotation, no inter-annotator
agreement. That is enough to make the audit *fail* usefully — a disparity measured against
self-authored register labels is still a real disparity in the model. It is **not** enough to make a
pass mean anything, because a pass would only show the model is insensitive to one author's idea of
what those registers look like.

**Current result** (`classifier/models/bias_audit.json`, re-read 2026-07-26): **FAIL on both gates.**

- Part 1, out-of-fold neutral false-nudge rate: `sae` 0.033, `aave` 0.107, `internet-casual` 0.143 →
  max/min **4.29×** against a 1.3× gate.
- Part 2, 40 leakage-controlled minimal pairs: mean within-pair spread **0.142** vs a 0.10 gate;
  the nudge decision flips in **4/40** groups on semantically identical content. `aave` mean signed
  deviation −0.0421, paired-bootstrap 95% CI [−0.0889, −0.0007] — **excludes zero**.

**Caveat that must travel with those numbers:** ~28–30 neutral rows per register, so 4.29× is
1/30 vs 3/28 vs 4/28. The confidence interval on that ratio is enormous. Treat the *direction* as
the finding and the *magnitude* as noise.

**Direction matters and contradicts the design.** `planning/06-classifier-design.md` §4 designs
against AAVE-register text *over*-triggering. The measurement shows it *under*-triggering
(probe p17: `sae` 0.855, `internet-casual` 0.963, `aave` 0.110). Under-triggering is not a safe
failure — it means AAVE-register users get less of the protection the product exists to provide.

**Resolution:** (1) get the register tags reviewed by someone who is not the author before the audit
is cited as evidence of anything; (2) grow per-register per-class mass so the model learns content
rather than register. Ship-blocker for external beta either way.

---

## KNOWN-5 — Nothing wakes the host app when a rule fires, so the shield is not real-time 🔴

The keyboard writes an `AuraSignal` to the App Group and **nothing consumes it until the user next
opens Aura.** iOS gives a keyboard extension no supported way to launch or signal its containing
app — App Store Guideline 4.4.1 states keyboard extensions "must not: Launch other apps besides
Settings" ([App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/),
updated 2026-06-08) — and `BGProcessingTask` is idle-only and cannot be scheduled on demand.

Actual sequence: user types → keyboard shows the reflect card (real-time, the keyboard owns that
view) → keyboard writes a signal (up to ~24 s later at `flushThreshold = 8` on a 3 s cadence) →
**nothing** → user opens Aura minutes or hours later → shield applies then.

**So the nudge is real-time and the shield is not.** `planning/02-architecture.md` §1's diagram
("post a derived signal to host app → host schedules Screen Time shields") skips this step. The
host app mitigates the *consequences* — ingestion is watermarked, the pipeline is idempotent, and
`RuleEvaluator` anchors its sustain window on the newest signal rather than on `now`, so a delayed
pass evaluates the burst as it happened — but it cannot make the pass happen sooner.

**This is a live open decision, not a bug to fix silently.** See `planning/03-build-plan.md` §8
OD-6. Registered as R29.

---

## KNOWN-6 — `DeviceActivitySchedule` has an undocumented ~15-minute floor 🟠

`DeviceActivityCenter.startMonitoring` throws `MonitoringError.intervalTooShort` for short
intervals. The error case is in the public API; **the number is on no Apple page.** It is widely
reported as 15 minutes.

`app-host/ios/AuraHost/Core/Shield/LockoutScheduler.swift` implements the community workaround —
pad `intervalEnd` to 15 minutes and set `warningTime = 15min − desired` so `intervalWillEndWarning`
fires at the real expiry, where the monitor extension clears the store and stops monitoring.
**Unverified on hardware.** If it does not fire reliably (idle device, `repeats:` behaviour), the
shipped minimum lockout becomes 15 minutes and `planning/00-v1-scope.md` §A-4's "from minutes"
promise has to change.

**Resolution:** device spike. Measure whether a 15-minute schedule with a 14-minute warning fires
at T+1min, whether it fires with the device idle, and whether `repeats: true` helps.

---

## KNOWN-7 — Full Access may not be technically required to read typed text 🟠

`planning/02-architecture.md` CON2 asserted that Full Access is required to read typed text.
**Apple's open-access documentation does not say this.** `UITextDocumentProxy` is not on the
restricted list ([App Extension Programming Guide — Custom
Keyboard](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html),
retrieved 2026-07-26), which enumerates what a keyboard has *without* open access and names only
the file system, the containing app's shared containers (read-only), microphone/speaker, iCloud,
Game Center and In-App Purchase.

Three independent workstreams reached the same reading. **Neither direction is verified.** CON2 is
now marked UNVERIFIED in the architecture doc with both readings recorded. One hour on a Mac with a
device settles it: build the keyboard, turn Full Access OFF, log `documentContextBeforeInput`.

Consequence if reads work: Full Access becomes a **policy** consent gate rather than a technical
requirement, and the copy, the onboarding order and the offline-keyboard spec all change.

---

## KNOWN-8 — Keyboard height-constraint activation timing changed; unverified on device 🟠

`AuraKeyboardController.viewDidLoad` (commit a8c6125, 2026-08-06) now computes the height
constraint's real value up front instead of starting from a hardcoded 260pt placeholder — the
constant is `topBandHeight(forWidth:) + keyboardView.preferredHeight(forWidth:)`, using
`UIScreen.main.bounds.width` since `view.bounds` isn't populated yet. Activation is deliberately
still deferred to `viewWillAppear`, exactly as the method's own prior comment required, to avoid
what it called "the classic keyboard-extension constraint conflict."

One consequence of computing the value this early: `preferredHeight(forWidth:)` calls
`isLandscape(width:)`, which for `.phone` idiom reads `traitCollection.verticalSizeClass`
(`KeyboardView.swift`) — now read from `viewDidLoad`, earlier in the lifecycle than this codebase
has ever read it before. If that trait isn't fully resolved that early, the very first computed
height could be briefly wrong on some device/orientation combination. `updateHeightConstraint()`
still runs immediately after in `viewWillAppear` using the real `view.bounds.width`, so this should
self-correct before the constraint is even activated — but "should" is a hypothesis (KNOWN-1a:
neither file has ever been compiled here). Tracked as #195; resolve by rotating to landscape on a
physical device on first cold appearance and watching Xcode's console for Auto Layout
constraint-breakage warnings.

**Update, `docs/device-bringup` branch merge, 2026-08-06:** the iPad Slide Over / floating-keyboard
case this entry originally called out as the most plausible failure mode is now independently
handled — `KeyboardMetrics.compactContainerWidth` (`KeyboardLayout.swift`) treats any container
under 500pt as phone-shaped regardless of what `idiom`/`isLandscape` report, and
`AuraKeyboardController.viewSafeAreaInsetsDidChange()` recomputes the constraint again once the
real safe-area insets arrive (documented zero until the view is in a window, same root cause as
this entry). Both are still unverified on-device, same as everything else here, but the specific
scenario is now covered by two independent, complementary fixes rather than resting on one early
`traitCollection` read self-correcting in time.

---

## KNOWN-9 — Autocorrect revert-on-backspace assumes UIKit callback ordering this file cannot verify 🟠

`AuraKeyboardController` (commit db2b72b, 2026-08-06) now reverts a silent autocorrection in one
backspace instead of requiring a manual delete-and-retype: `insertSpace()` records the
`(literal, corrected)` pair in `pendingRevertibleCorrection`, and the very next `didActivate` call
consumes it — if that call is a single non-repeat backspace, `revertCorrection` undoes the whole
word instead of just the triggering space.

The revert math (`TextEditing.revertPlan`) is genuinely tested and passing on Linux. The UIKit call
sequence around it is not: `pendingRevertibleCorrection` is deliberately NOT cleared from
`selectionDidChange`, because this file has no verified picture of whether `insertText`'s own
selection-change side effects fire before or after the flag would be read, and clearing it there
risks wiping the flag before the user ever gets a chance to use it. The accepted gap this leaves —
an external cursor move (tapping elsewhere in the text) between the correction and the backspace
still reverts, based on stale word info — is believed rare and recoverable (one more backspace fixes
it), not silent or destructive, but that is reasoning from reading the code, not from running it.

Resolution: on a physical device, type a word that autocorrects, backspace immediately — confirm one
tap reverts to the literal. Then deliberately test the accepted-gap case (tap elsewhere after a
correction, then backspace) to confirm the failure mode really is "reverts based on stale info," not
something worse. Tracked as #193.

**Update, `docs/device-bringup` branch merge, 2026-08-06:** that branch independently added
`hasNonEmptySelection` tracking to guard its own selection-aware backspace handling (a non-empty
selection makes `deleteBackward()` remove the selection, not one character). Merging surfaced a real
interaction: `revertCorrection`'s delete loop *also* assumes one character per `deleteBackward()`
call, which would have been just as wrong under an active selection. The merge resolution adds
`!hasNonEmptySelection` as a third guard alongside `!isRepeat` before taking the revert path — this
was not a pre-existing bug in either branch alone, only in the naive combination of both, and was
caught during reconciliation rather than on a device. Still unverified either way.

---

## ~~KNOWN-10 — Keyboard reserved home-indicator space twice, leaving a large dead gap above the system row~~ FIXED

Founder screenshot (a live device, 2026-08-06) showed a large empty gap between Aura's own bottom
key row and the system globe/dictation dock row below it, with the keyboard's total height visibly
too tall. `KeyboardMetrics.metrics` (`KeyboardLayout.swift`) computed `bottomInset` as
`max(baseRowSpacing * 0.5 * scale, safeArea.bottom)` — the file's own prior comment had explicitly
flagged this as `[VERIFY-ON-DEVICE]`, unable to determine from documentation alone "which of the two
[behaviors] actually happens for a keyboard extension": whether `view.safeAreaInsets.bottom` being
nonzero means the view genuinely extends under the home indicator (needing internal padding to
clear it) or whether iOS already positions/sizes the extension's view to sit above that obstruction
regardless (making internal padding pure waste).

**The screenshot settles it: the latter.** `safeAreaInsets.bottom` reports the real ~34pt home-
indicator height, but the extension's view is already correctly positioned above the system dock
row on its own — so honouring that value as an internal floor reserved the same space twice,
producing a large dead zone with no keys in it.

**Fixed:** `bottomInset` no longer reads `safeArea` at all — same shape as `topInset` now. Verified
on Linux (this specific piece of math is UIKit-free and testable, unlike most of this file's
history): `testTheHomeIndicatorInsetIsNeverHonouredAtTheBottom` pins `bottomInset` as unaffected by
`safeArea.bottom` at both a realistic (34pt) and an extreme (500pt) value.

**Still open:** `horizontalInset` reads `safeArea.horizontal` (the sensor-housing/Dynamic-Island
case, landscape only) via the identical pattern, and has NOT been touched — only the bottom case has
real-device evidence. It carries the same open question until landscape is actually tested; do not
assume it is fixed by association. `AuraKeyboardController`'s own separate `sideInset` handling
(`viewDidLayoutSubviews`/`topBandHeight`, for the suggestion bar and reflect card) uses the same
`view.safeAreaInsets.left/right` pattern and is equally unconfirmed.

**Re-verified on device, 2026-08-06, and this fix was necessary but not sufficient:** the founder
installed the build with this fix and reported the bottom gap was still present, and — new detail
not visible in the original screenshot — *growing* on every keyboard dismiss/reopen (not static).
That dynamic behavior is a distinct mechanism from the one this entry fixes; see KNOWN-12 below for
the actual cause of the founder-visible growth. This entry's fix (the `bottomInset` double-reservation)
remains correct and stays in — it is real, Linux-verified math that was wrong regardless of whether it
fully explained the screenshot.

**Row height itself is a live open question, not yet touched:** `design-system.md` §5.2 now carries
an addendum flagging that its own prose ("converge `baseRowHeight`/`baseRowSpacing` to 44+10=54")
contradicts its own §11 table ("these values match the community figures and should be kept") —
two different comparisons of the same numbers reaching opposite conclusions. No code change was made
for this reason; it needs a device measurement (or a decision between the two readings) before
touching `KeyboardLayout.swift`'s base metrics, not a guess made to close out this issue.

---

## KNOWN-12 — Input view height ratchets upward on every keyboard dismiss/reopen cycle

Founder report (device, 2026-08-06, after installing the KNOWN-10 fix): the bottom gap was still
there, and additionally *grew* every time the keyboard was dismissed and reopened within the same
host-app session — "the keyboard app takes up more and more of the screen in a glitchy way." Two
details pinned the mechanism down: (1) the gap is present from the very first appearance too, not
only after cycling, and (2) force-closing and relaunching the host app resets it back to that
original (still-wrong, but not-yet-grown) baseline — the growth does not survive a process restart.

That combination — present at the start, compounds across dismiss/reopen, discarded on process
death — rules out anything in `KeyboardLayout.swift`'s metrics math (confirmed still correctly free
of `safeArea.bottom` per KNOWN-10, and otherwise purely computed from stateless inputs, so it cannot
compound) and anything in `KeyboardView`'s view-recycling (`setLayout`/`rebuildKeyViews` were read in
full: the reuse path never allocates, the rebuild path always empties `keyViews` before
repopulating — no leaked views to accumulate height). It also rules out `ReflectCardView` (its
height is prompt-text-driven via `sizeThatFits`, not something typing grows) and `SuggestionBarView`
(hard-clamped to `[38, 68]`pt, and its fonts are rebuilt from a fresh `UIFont.systemFont` literal
every call rather than re-scaling an already-scaled font, so no compounding Dynamic Type drift
either).

**Root cause:** `AuraKeyboardController.viewDidLoad()` adds an explicit `heightAnchor` constraint
(`priority 999`, deliberately below `.required` per KNOWN-10's own history, to avoid a hard conflict
with the system's own height constraint) to `view` — but never sets
`view.translatesAutoresizingMaskIntoConstraints = false`. Apple's documented rule is that a view
carrying explicit constraints must opt out of autoresizing-mask translation; left at its default
`true`, UIKit *also* synthesizes its own `.required`-priority constraint from the view's live,
already-rendered frame on every layout pass. That synthesized constraint outranks our 999-priority
one, so the effective height on any given pass is whatever the frame most recently rendered as
(including any overshoot from the system's own show/hide transition animation), not what
`updateHeightConstraint()` asked for. That rendered height then gets captured again as the new
`.required` floor the next time the keyboard reappears — a one-way ratchet that only unwinds when the
extension process is killed, which is exactly the reset-on-force-close behavior reported. It also
explains "present from the start": the synthesized and explicit constraints can already disagree on
the very first layout pass, before any cycling has happened.

**First attempted fix (2026-08-06, reverted) — `view.translatesAutoresizingMaskIntoConstraints =
false`:** the theory above was internally consistent with every symptom reported at the time, but
device testing after installing it showed the gap was unchanged, and a new regression alongside it —
keys stopped registering touches at all. Reverted. The `translatesAutoresizingMaskIntoConstraints`
theory itself is not necessarily *wrong* as written (a synthesized frame-derived constraint at
`.required` really would outrank a `999`-priority one, if it existed) — it was never actually
confirmed against the system's real constraint list, only reasoned about from documentation. Setting
`false` with no compensating width/position constraints of our own most likely left `view`
under-constrained in a different way, which is the more likely explanation for the unresponsive keys.

**Real diagnostic data, not just reasoning:** rather than guess a third time, `AuraKeyboardController`
now carries static (non-interpolated — PG008 forbids the keyboard log from carrying any runtime
value, geometry included) `log.debug` markers at every lifecycle hook and inside
`updateHeightConstraint()`, and `pymobiledevice3 syslog live --match "[height]"` captured them from
the actual device during a repro. The result: **`updateHeightConstraint`'s own `heightConstraint`
logged "unchanged" on every single call across six full appear/disappear cycles.** Our height math
never once changed the constraint we control. That rules out this file's layout arithmetic and
`KeyboardView`/`KeyboardLayout`'s metrics as the source of the reported growth outright — not by
inference this time, by direct observation of the running process.

**Current fix, on-device verification pending:** with our own constraint's `constant` confirmed
stable, the only other thing left in `view`'s constraint list that can determine rendered height is
UIKit's own automatically-added constraint, identified `"UIView-Encapsulated-Layout-Height"` — added
by the system as part of embedding an input view controller's view into the host's keyboard
container, independent of anything this class creates. `updateHeightConstraint()` now also calls
`syncSystemHeightConstraint(to:)`, which finds that constraint by identifier and forces its `constant`
to agree with the same target every pass, instead of leaving it free to hold whatever a prior
appearance's transition left it at. Detection is logged too (`"system constraint: not found"` /
`"already matched"` / `"corrected"`), so the next device pass will show directly whether this
constraint exists at all on this iOS version and whether it was ever out of sync — confirming or
refuting the theory from the same kind of real data, rather than another round of static reasoning.

**Second attempted fix (2026-08-06, insufficient — still open):** `syncSystemHeightConstraint` shipped
and was tested on-device with a second live `pymobiledevice3 syslog live` capture. Founder report:
still broken, same symptom — first appearance already too high, grows further on every dismiss/reopen
or keyboard-switch-and-back. (The unresponsive-keys regression from the first attempt was *not*
mentioned this time, consistent with it having been specific to the reverted
`translatesAutoresizingMaskIntoConstraints` change rather than anything in this fix — not confirmed
either way, ask on the next pass.)

The second capture, counted exactly:

| marker | count |
|---|---|
| fresh `viewDidLoad` (new controller instances) | 3, in a ~10 second window |
| our own `heightConstraint` — `changed` | 0 |
| our own `heightConstraint` — `unchanged` | 15 / 15 |
| system constraint — `not found` | 6 (twice per instance, before the system installs it) |
| system constraint — `corrected` | 9 |
| system constraint — `already matched` | **0** |

That last row is the important one. `syncSystemHeightConstraint` runs on *every* layout pass and
found the system's constraint already agreeing with our target **zero times out of nine** — every
single check found it different and had to re-correct it, immediately after having just corrected it
moments (milliseconds) earlier. If our correction were sticking, the very next check should read
"already matched" — our own computed `target` is provably stable (`heightConstraint` is 100%
`unchanged` throughout), so re-applying the identical value to the system constraint should be a
no-op on the second check onward. It never is. **Something else is actively rewriting that same
system constraint's `constant` between our checks, undoing the correction every time** — this fix
does not lose track of the target, it loses a continuous fight over who last wrote to the constraint.
Whatever the visual "growing" the founder sees actually is, it is consistent with two things
repeatedly overwriting the same property in opposite directions within the same handful of
milliseconds.

**Also worth noting, not yet investigated:** 3 fresh `viewDidLoad` calls (3 distinct controller
*instances*) inside one ~10-second manual test is a lot — each `viewDidLoad` is a brand-new
`AuraKeyboardController`, a brand-new `view`, and a brand-new `heightConstraint`, not the same
instance being reused across appearances the way a normal keyboard-extension session behaves. Whether
this rate is itself expected (the founder genuinely tapped in/out or switched keyboards that many
times while testing) or is a symptom in its own right (something forcing the extension to reload
far more often than user action alone would) has not been distinguished. Next pass: have the tester
narrate each action out loud with a timestamp, or count actions deliberately, and compare against the
`viewDidLoad` count in the log.

**Status: still open, not fixed.** Tonight's two attempts (`translatesAutoresizingMaskIntoConstraints`,
now reverted; `syncSystemHeightConstraint`, still in the tree but confirmed insufficient) are both
documented here rather than silently discarded, per this project's own standing rule about wrong turns
being logged, not hidden. `syncSystemHeightConstraint` is left in place — it is not harmful (every
symptom reported tonight, including the keys-unresponsive regression, predates it or is attributable
to the other change) and the diagnostic logging around it is genuinely useful groundwork, not dead
weight, for whoever picks this up next.

**Hypotheses for tomorrow, ranked by how well tonight's evidence supports them:**

1. **Something external is actively re-animating or re-solving the system's height constraint on a
   timer/display-link, independent of our layout passes**, and our one-shot `.constant =` write loses
   the race almost immediately. Best diagnosis: a *live* Xcode debugger session (View Debugger /
   `Debug View Hierarchy`, or an LLDB breakpoint inside `syncSystemHeightConstraint`) attached to the
   running process on the device — this shows the constraint's value changing in real time, frame by
   frame, and who else is touching it, which a syslog string ever can't. This needs Xcode's GUI, i.e.
   the Mac VM's own screen, not just SSH.
2. **The fix needs to *deactivate* the system constraint (`isActive = false`) once found, rather than
   repeatedly overwrite its `.constant`.** A deactivated constraint is removed from Auto Layout's
   solving entirely — nothing, including an external animation, can make an inactive constraint affect
   layout. This is a small, concrete next code change and probably the highest-value thing to try
   first tomorrow, precisely because tonight's data shows overwriting doesn't stick.
3. **The `viewDidLoad` churn (3 instances in 10 seconds) may itself be contributing or be a distinct,
   related bug** — not yet isolated from ordinary user action. Needs a timestamped, narrated repro.
4. **This may be a known, previously-reported issue at this specific Xcode 16.2 / iOS 18.2 SDK
   pairing.** Nobody has actually searched for it — every hypothesis so far came from first-principles
   reasoning about Auto Layout and `UIInputViewController`, not from checking whether this exact
   failure mode (custom keyboard extension height grows across dismiss/reopen, `UIView-Encapsulated-
   Layout-Height` fighting an app-set constraint) is already documented somewhere. Worth a real
   research pass before the next code change, not after.

**Tomorrow's plan (per the founder, 2026-08-06 night):** phone plugs into his own machine instead of
his brother's; `ssh aura-mac` from there reaches the Mac VM directly (§ DEVICE-BRINGUP.md, "Jasper's
own machine — direct VM access"); `idevice_id` / `usbmuxd` / `pymobiledevice3` are already installed
there. That gives a live Xcode GUI session (via the VM) with the device attached to a machine that's
also directly reachable — the missing piece tonight (SSH + syslog scraping only, no interactive
debugger) is available from the start.

---

## KNOWN-11 — Three visual-design changes landed together, none device-verified

`KeyboardTheme.swift`'s `cardAccent` (converged to `design-system.md` §4.2's exact `accent` token,
closing a divergence that doc had flagged since before this session), `KeyboardView.swift`'s phone key
corner radius (5pt → 9pt, matching §5.2's iOS 26 reference), and `KeyView.swift`'s touch-release color
fade (new — a 120ms `easeOut` `CABasicAnimation` on `capLayer.backgroundColor`, applied only on
release, deliberately not on touch-down; see the code's own comment on why touch-down must stay
instant) all landed 2026-08-06, following up on founder-visible device evidence (KNOWN-10) and design
research saved to `design-system.md` §4/§5/§9.

**None of these three files are Linux-testable** — `KeyboardTheme.swift`, `KeyboardView.swift`, and
`KeyView.swift` all import UIKit and are excluded from `Package.swift`'s Linux target, so nothing
here has been run, only read carefully and cross-checked against design-system.md's own already-
computed contrast ratios (§4.3, for the cardAccent color) and motion tokens (§9.2, for the fade
timing). The corner-radius and fade changes in particular have zero precedent in this codebase to
compare against, since no prior commit has touched key-press animation.

**Explicitly deferred, not forgotten:** shadow softening (`shadowRadius: 0 → ~2`, cheap and not
blocked by the memory-ceiling's blur-material rule, but lower-confidence than the three above since
it has no design-system.md backing, only general external research) and any change to
`accentKeyBackground`/`accentKeyHighlight` — §4.4 explicitly says the return/send key's system-blue
is **correct, keep it, Aura's teal must not appear on a key**, directly contradicting an earlier,
uncorrected recommendation in this session's own research artifact. Do not "fix" the accent key color
without re-reading that section first.

Resolution: on the next device pass (the same one checking KNOWN-10), also check — does the new
corner radius look right at 9pt, does the release-fade feel responsive rather than laggy, does the
cardAccent shift read as intended in both light and dark.
