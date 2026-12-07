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

**Update, 2026-12-07 — the accepted gap is closed, without depending on callback ordering.**
`pendingRevertibleCorrection` now carries `prefixBeforeWord`: the text before the corrected
word at the moment the revert was armed. `TextEditing.revertPlan(precedingText:literal:corrected:
prefixBeforeWord:)` refuses unless the document still has exactly that prefix, and
`syncFromDocument` drops the affordance when the prefix is gone. A caret move therefore cannot
revert a different occurrence of the same word, and the flag is still never cleared on
`selectionDidChange`, so the ordering question this entry recorded no longer has to be answered.
Not compiled on a Mac and not device-verified; see `docs/fixes/caret-commit-trust.md`.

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

**Status as of 2026-08-09: CORRECTION — not usable. Retracted within the hour of being written.** The
root-view position fix (below) makes the *keyboard itself* render correctly sized and flush to the screen
bottom, and that part is real and confirmed. But the founder's next report showed the actual severity was
never about the internal gap being ugly: **left running across ~3 dismiss/reopen cycles, the private window's
excess growth is unbounded and cumulative enough that the gray area covers the entire screen, at which point
the keyboard cannot be closed or minimized at all — the founder has to force-close the host app or switch to
the system keyboard to recover.** That is a hard lockup, not a cosmetic imperfection, and it fully supersedes
the "practical usability ceiling met, same tier as Gboard's sliver" conclusion two entries below — that
conclusion is wrong and left in place only as a record of the reasoning error, not as current status.

**Update, same day, after executing the research plan against a real repro: root cause now has direct
evidence, not just architecture theory, and it is confirmed unreachable from this codebase.** A live syslog
capture through an actual lockup repro caught UIKitCore logging the exact same native `_UIHostedWindow`/
`_UIViewServiceViewControllerOperator` object addresses across four separate dismiss/reopen sessions in one
burst — the hosting window is never recreated between reopens, only a lightweight per-appearance session
wrapper is, and this held even though Aura's own Swift-level controller instance *was* freshly created each
time (3/3 `viewDidLoad`, no leak on this codebase's side). Whatever accumulates lives entirely inside that
persistent, private, host-owned object — see "the finding" in the final entry of this section for the full
evidence chain. Two concrete next actions follow: file Apple Feedback with this evidence, and revisit the
deferred safety-valve decision now that "keep looking for a code fix" is known to be racing against evidence
that no such fix may exist to find.

**CORRECTION, same day, later: the "same object persists" claim above is very likely wrong — a second,
methodologically stronger repro directly contradicts it.** See the "four parallel investigations, then a
second on-device repro" entry at the end of this section for the full account. Short version: a fresh capture,
taken specifically to test this claim with an ARC weak-reference (immune to the exact failure mode being
tested for), shows a brand-new `_UIViewServiceViewControllerOperator`/`_UIHostedWindow` pair created and torn
down on **every single appearance**, no exception, matched by UIKitCore's own "Received request to create
view controller" / "Initiating deallocation for operator" log lines bracketing each one. The earlier
same-address-across-sessions evidence was very likely the memory allocator handing back the same freed address
for a new object each time — exactly the risk this investigation's own earlier adversarial-review round warned
about, now caught with a concrete, matched example (window address `0x120110400` reused for two *provably
different* objects, back to back). The "persistent object accumulates state" model is retracted. What isn't
retracted: the container is still wrong (oversized from the very first appearance of a fresh process) and the
lockup is still real and still unsolved — only the *mechanism* changes, to something that produces a
consistently-wrong value from fresh objects rather than one object growing. Root cause is still open.

Earlier framing, superseded but kept for the history: root cause is a private, host-mediated XPC layer that
sizes the hosting window independently of anything the extension declares (see the 2026-08-07/08 architecture
research and the 2026-08-09 direct-visual and alternating-height-request confirmations below) — that will not
change without Apple. What changed with the root-view fix: `view` no longer stretches to match the oversized
window (`installRootViewPositionConstraintsIfNeeded()`, bottom/leading/trailing-anchored, no top pin), so the
keyboard itself now renders at its correct size, flush against the screen's bottom edge, on every dismiss/
reopen tested today — confirmed on-device, keys working, no fallback to the system keyboard. The window's own
excess still exists and still shows, as a cosmetic strip in the system's own default color above the keyboard
— pixel-level analysis of the founder's screenshots confirms this color belongs to the private hosting layer,
not to anything Aura paints (see the final two
entries in this section) — the same class of imperfection this file already confirmed Gboard has on this
identical device. Two real, separate bugs were found and fixed along the way (a crash, an instance leak);
neither was the cause. Full narrative below; this box is a scannable index into it, not a replacement for the
detail.**

### Fixed — genuine bugs, confirmed resolved

| Bug | Evidence it's fixed |
|---|---|
| **`documentIdentifier` crash** — `UITextDocumentProxy.documentIdentifier` force-bridges a sometimes-nil `NSUUID` to non-optional `UUID`, trapping (`EXC_BREAKPOINT`/`SIGTRAP`) on every `viewWillAppear` and every `textDidChange`. 24 real crash reports, 2026-08-02 through 2026-08-07, one identical stack trace. Fixed via `safeDocumentIdentifier()` (KVC read, conditional bridge path). | `pymobiledevice3 crash ls`: zero new reports after the fix, across a real on-device test. |
| **Leaked controller instances** — `viewDidLoad` outnumbering `deinit`, a distinct instance-lifecycle bug (plausibly the crash preventing clean teardown; not confirmed as the sole cause). | Post-crash-fix capture: `viewDidLoad`/`deinit` counts equal (3/3) for the first time all session. |

### Ruled out — tried on-device or reasoned from solid evidence, disproven

| Approach / theory | Result |
|---|---|
| `translatesAutoresizingMaskIntoConstraints = false` on root `view` (2026-08-06) | No fix; caused a separate regression (keys stopped registering touches). Reverted. |
| Overwrite the system's `UIView-Encapsulated-Layout-Height` constraint's `.constant` every pass | 0/9 checks found it "already matched" — something rewrites it faster than we can observe. |
| Deactivate that same system constraint (`isActive = false`) | Reactivated 5+ times within 150ms of a single appearance. |
| Fresh `.required`-priority constraint installed once per appearance (the documented Apple Developer Forums thread-738465 fix) | Insufficient alone. |
| Create the height constraint exactly once, reactivate (never recreate) on later appearances | No change. |
| Zero custom height constraints installed at all, pure system default sizing | Still diverged to "extreme" — proves the system's own negotiation is unstable independent of anything we do. |
| Hardcoded, unchanging `400pt` reference value (rules out our *computed value* being the problem) | Still diverged to "extreme" — not a value-correctness bug. |
| Deferred (one run-loop turn after first layout), strip-by-attribute, 999-priority, reactive self-healing reinstall (the most sophisticated constraint strategy tried) | 0/218 matches despite 23 self-healing reinstalls in one capture. |
| `keyboardView` given real Auto Layout constraints instead of a manually-assigned frame ("TAMIC fix"), attempt 1 | Made things worse: keyboard switched back to the system keyboard within ~0.5s. (Later shown to likely be confounded by the still-present crash, not this change alone — see attempt 2.) |
| Same TAMIC fix, attempt 2, retried on a confirmed crash-free baseline | Made things worse in a **different** way: Aura didn't render at all, system keyboard showed in its place, then switched back. Confirmed via `crash ls` this was NOT a new crash. **This specific change is independently harmful, twice, under two different conditions — not attempting a third variant without real debugger visibility.** |
| Accessibility Zoom | Confirmed off in both Settings locations; not the cause. |
| Safari/WebKit-specific rendering quirk | Reproduces identically in Notes and Messages. |
| Device reboot | No change. |
| Full app uninstall + reinstall | No change (tried twice). |
| Blanket "iOS 26 broke third-party keyboards" | Ruled out — Gboard on the same device shows only a tiny, harmless cosmetic sliver, not this bug. |
| Leaked-instance accumulation as the primary driver of the growth | Ruled out by its own logic — a brand-new process's very first appearance (zero possible accumulation yet) is already wrong from the first sample. |
| `allowsSelfSizing` / proper `UIInputView`/`inputView` wiring | Not tried in this codebase (real, unused `AuraInputView` class sits idle) — multiple external reports say it's unreliable for extensions specifically, but that's not the same as confirmed-inapplicable here. Still an open, untested lead, deliberately not attempted given the last two live-constraint attempts both backfired. |

### Blocked, not for lack of trying

| What | Status |
|---|---|
| Live LLDB/Xcode View Debugger attach | **2026-08-09: the tunnel itself is FIXED** — see full writeup below. `pymobiledevice3 lockdown remotepairing --pair` was the missing step (bootstraps a RemotePairing record over already-trusted USB lockdown, no Xcode needed); real RemoteXPC tunnels now establish successfully. Full interactive LLDB specifically still hangs at `process connect` (both open-source and Apple's own Xcode-16.2 lldb hang identically — a deeper, separate issue, likely the Xcode 16.2/iOS 26.5 SDK gap stalling DeviceSupport negotiation), but every other `developer`/`core-device` command now works over the real tunnel. |
| Real-device unattended input injection (`core-device universal-hid-service tap`) | Cleanly blocked: `"Remote control requires iOS 27.0 or later on this device"` — a genuine platform version gate, device is on iOS 26.x. Not revisitable without an OS update. |
| `NSISEngine.enableEngineTrace`/`setTraceFileSuffix:` (a real, confirmed trace-to-file API for Foundation's constraint solver) | Identified via research as a legitimate, previously-untried diagnostic lever. Not yet attempted on-device. |
| Simulator-based automated exercise loop, actually switching to the Aura keyboard mid-run | Pipeline confirmed working (build, install, Settings automation, a full 60-iteration unattended dismiss/reopen loop). The keyboard-switch step specifically remains flaky — see the detailed writeup below for the exact recommended next step. |

---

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

**2026-08-07 elimination pass — every one of these was tested on-device and ruled out, not assumed:**

- **Not a `CALayer` transform or in-flight animation.** `frameMonitor` (a 0.1s-repeating timer added
  to `AuraKeyboardController`, logging static, bucketed — never interpolated, per PG008 — divergence
  categories) checked `view.layer.transform` (always identity) and `view.layer.presentation()` vs the
  model layer (always matched) throughout multiple reproductions, including while real divergence was
  simultaneously being measured. No mid-animation artifact anywhere in the chain.
- **Not a superview/host-container size mismatch.** Same timer: `view.superview?.bounds.height` matched
  `view.bounds.height` on every single sample. Whatever is inflating `view.bounds.height` is inflating
  its container in lockstep, not the reverse.
- **Not dependent on the requested height *value*.** `diagnosticFixedHeight`, a static override that
  pins the computed target to a literal `400pt` with no arithmetic at all, still diverged into the
  "extreme" (>800pt real vs 400pt requested) bucket. Whatever is growing is not reacting to what we ask
  for.
- **Not accessibility Zoom** (confirmed off, both Settings locations), **not Safari/WebKit-specific**
  (reproduces identically in Notes and Messages), **not fixed by a device reboot**, **not fixed by a
  full app uninstall + reinstall** (tried twice).
- **Not a blanket "iOS 26 broke third-party keyboards" issue.** Gboard, installed on the same device for
  direct comparison, does *not* exhibit this bug — only a tiny, self-limiting ~0.5cm cosmetic sliver of
  the system keyboard's curved top peeking through during the show transition. Aura's bug remains
  keyboard-unusable; Gboard's is a known, minor, harmless imperfection. This rules out a device- or
  iOS-version-wide root cause and confirms something specific to Aura's extension.

**Infrastructure bug discovered and fixed — casts doubt on some earlier "negative" results:** while
preparing the next experiment, `strings` on the actual compiled `AuraKeyboard.debug.dylib` (not the
thin executable stub — the real code lives in the `.debug.dylib`) showed it still contained only the
*previous* diagnostic build's log strings, despite Xcode printing "BUILD SUCCEEDED", the source file
being confirmed byte-identical between the local repo and the build VM, and the `.o` file's mtime
appearing newer than the source's. **Xcode's incremental build had silently not recompiled the changed
file.** Fixed by deleting the entire derived-data directory and doing a full clean rebuild, then
re-verifying the fresh `.debug.dylib` with `strings` before installing. Going forward, every diagnostic
build in this investigation is verified this way *before* trusting a device test result — a build that
merely "succeeds" is not sufficient evidence that the code under test actually changed. This means at
least one earlier device test tonight (the first `installCustomHeightConstraint = false` attempt) was
unknowingly run against stale code; its "still broken" result is discarded, not counted as evidence
either way.

**Decisive new finding (2026-08-07, verified build, `installCustomHeightConstraint = false`):** with
`AuraKeyboardController` installing **zero** custom height constraints of its own — confirmed via 10/10
`"[height] installHeightConstraint: skipped (diagnostic)"` log lines in the capture, and via `strings`
on the installed binary before the test — and `diagnosticFixedHeight` still pinned to a literal `400pt`
(so the comparison reference never varies with content, card state, or arithmetic), a fresh
`pymobiledevice3 syslog live` capture across 10 appearances (2 extension process instances, pids 742 and
767) showed:

| `frameMonitor` bucket (`view.bounds.height` vs. fixed `400pt` reference) | count |
|---|---|
| matches (±1pt) | 0 |
| diverged, small (1–50pt) | 112 |
| diverged, medium (50–150pt) | 0 |
| diverged, large (150–400pt) | 777 |
| diverged, extreme (>400pt) | 141 |

89% of all samples (918 / 1030) were 150pt+ over a fixed, unchanging reference — with `transform`
identity, `presentation` matching model, and `superview` matching self on **100%** of samples throughout.
Critically, per-appearance the bucket is close to **flat, not ramping**: within a single appearance the
divergence lands in essentially the same bucket from the first 100ms sample to the last (e.g. one
appearance sits in "extreme" for its full ~9-second duration; the next, immediately after, sits in
"small" for its full ~6-second duration; the one after that sits in "large"). The buckets do not
progress in a fixed order across appearances either (extreme → small → large → extreme → small → large →
extreme → large[new process, held ~40s straight] — no monotonic pattern).

**What this rules out, directly:** since we install no constraint at all in this configuration, this is
not our `heightAnchor` constraint, not our priority choice, not `syncSystemHeightConstraint`, not
`topBandHeight`/`ReflectCardView`/`SuggestionBarView` height math (the reference value is a hardcoded
literal, immune to all of it), and not a `CALayer`/animation artifact (checked directly, same capture).

**What this points to:** the real, on-screen container height that iOS itself assigns to this
extension's input view is landing on substantially different values across separate appearances of the
*same* keyboard extension — sometimes close to a sane keyboard height, sometimes 150–400+pt taller —
with **no custom sizing code of ours in the loop at all**. Whatever picks that height is upstream of
anything `AuraKeyboardController` touches: most likely the system's own automatic height negotiation for
`UIInputViewController` (the `"UIView-Encapsulated-Layout-Height"` constraint families investigated
earlier), behaving inconsistently across repeated presentations of this specific extension in a way that
Apple's own keyboard and Gboard do not exhibit. A live research pass (`pi-research`, 2026-08-07) was
started against this exact, now much narrower question — see the next device-testing session for
results and next steps informed by it.

**Status: still open, not fixed — but the search space has narrowed enormously.** Every hypothesis
inside this extension's own layout code (constraint priority, autoresizing mask, system-constraint
overwrite/deactivate, computed-value correctness, card/suggestion-bar height math, animation/transform
artifacts) has now been directly tested and eliminated with on-device evidence, not reasoned away. The
remaining candidates are all upstream of our code: how the extension declares its sizing intent to the
system (`Info.plist` keys, `UIInputViewController` API usage patterns Gboard may use differently), or a
genuine iOS 26 bug in automatic keyboard-extension height negotiation triggered by something specific to
how Aura's view hierarchy is structured.

**2026-08-07, real research pass (`pi-research`, sources cited) — this is a known, widely-reported bug,
not something specific to this codebase:**

`KeyboardKit/KeyboardKit#1041` (opened June 2026) — KeyboardKit is a widely-used third-party Swift
keyboard framework, used by many production apps unrelated to Aura — documents the same symptom
independent of any of our code: a "three-phase height transition" where a custom keyboard extension
launches at a short default height, expands to full-screen height, then settles at the keyboard's real
intrinsic height, causing visible jumping/stuttering. Reported as reproducing across UIKit, SwiftUI, and
KeyboardKit itself, i.e. **structural to how `UIInputViewController` negotiates height with the system**,
not specific to one app's implementation. This lines up exactly with 2026-08-07's on-device finding above
(system-assigned height varying across appearances with zero custom constraints installed).

Apple Developer Forums thread 738465 (Sept–Dec 2023) documents the iPad-specific version — "the OS
provides a rectangle that starts slightly higher each time" — with a community-posted fix (Dec 2023):
remove any existing height constraint in `viewWillAppear` and add a fresh, required-priority one each
time. **We already tried this exact fix tonight and it was insufficient alone** (see above, "NOT fixed by
the Apple Developer Forums' documented fix"). A second Stack Overflow thread (cited by the same research
pass) documents a different, not-yet-tried angle: rather than overwriting the system's own
`UIView-Encapsulated-Layout-Height` constraint's *value* (tried, lost the race) or deactivating it (tried,
got reactivated 5+ times within 150ms), **lower its `priority` to something below `.required` — e.g.
`250` — while leaving it active**. This is a structurally different move: Auto Layout's solver picks the
winner by priority at solve-time, not by whoever last wrote a value, so a same-instance priority change
should not be racing anything the way the earlier two attempts were. Not yet tried on-device.

Why Gboard doesn't show this: per the same research, system keyboards are believed to bypass the public
`UIInputViewController` constraint-negotiation path entirely via privileged internal APIs unavailable to
third-party extensions — third parties are stuck negotiating through the same public Auto Layout
mechanism that has this instability. The same source notes Grammarly's keyboard reportedly does not
exhibit the flicker either, implying some third parties have found undocumented workarounds — not
confirmed further.

**2026-08-07, final synthesis — seven independent research passes plus a fresh code audit, converged on a
fix, implemented and awaiting its first on-device test.** The founder explicitly asked for maximum
breadth before touching the phone again — including whether this has ever been reported by anyone else,
and whether an equivalent bug exists on Android — so this was worked as a full research sweep, not another
single-variable guess. Full list: (1) exact bug-report cross-check, (2) Apple's official height-management
architecture, (3) Android `InputMethodService` comparison, (4) a fresh independent code audit of this file,
(5) KeyboardKit's actual resolution for its own matching issue, (6) an iOS-26-regression check, (7)
production-keyboard (Grammarly/SwiftKey/Fleksy) case studies. A note on method, since it matters for how
much to trust what follows: **two separate agents, using different verification methods, independently
caught `WebFetch` fabricating detailed, plausible-sounding content for Apple Developer Forums pages that
are actually bot-gated** — both proved this with a raw `curl` showing nothing but a security-verification
page behind the exact URL `WebFetch` had just "summarized." Any claim below sourced only from an Apple
Developer Forums fetch is flagged as unverified for that reason; everything else was independently
confirmed via `gh api` (GitHub's real API, not scraped) or the Stack Exchange API.

**Verified, trustworthy findings:**

- **This is a known, longstanding (iOS 17/18/26, not an iOS-26 regression), Apple-side class of bug.**
  KeyboardKit's own maintainer, in his own words on his own tracker (`KeyboardKit/KeyboardKit#1041`,
  GitHub-API-verified): "The native `UIInputViewController` launches with an incorrect height before
  arriving at the custom view's intrinsic height... this is not a KeyboardKit-related bug." He shipped a
  mitigation (fewer SwiftUI re-renders during launch, KeyboardKit 10.6) explicitly described as "we think,"
  not a fix, with a standing invitation to reopen the issue.
- **Even Grammarly and SwiftKey are not actually immune** — a separate, verified KeyboardKit issue (#971)
  has the maintainer directly testing both and finding they also report volatile intermediate heights via
  `keyboardWillShowNotification`. The "Grammarly doesn't have this" claim repeated across multiple threads
  traces back to the one unverifiable/possibly-fabricated forum source above; the verified evidence instead
  suggests production keyboards experience the same platform instability and simply don't visibly break
  because of how they render through it, not because they've disabled it.
- **A real, merged, on-device-tested fix exists** (`getdictus/dictus-ios`, PR #139, GitHub-verified): iOS
  installs its own `"UIView-Encapsulated-Layout-Height"` constraint at **`.required` (priority 1000)**
  during the show transition — a constraint at any lower priority installed synchronously in
  `viewDidLoad`/`viewWillAppear` loses that race outright, which is likely why every 2026-08-06 attempt at
  `.required`/`999` still failed: they all installed *before* the transient constraint existed to compete
  with, then had nothing further to do once it appeared underneath. Their fix defers the real install by
  one run-loop turn past the extension's first layout pass.
- **The single most important negative result, from an agent that verified rather than assumed:** every
  independently-verified public report of this bug class describes a **transient**, self-correcting
  flicker (wrong height for well under a second, then settles) — not a height that sticks wrong for an
  entire appearance and varies unpredictably session to session, which is what this project's own
  on-device captures show. Nobody else has a matching public report of the sticking/compounding variant.
  That gap is the strongest evidence that Aura's code contains its own amplifying mechanism on top of the
  common platform hiccup, not just an unusually severe case of the common hiccup itself.
- **The fresh code audit found that amplifying mechanism, independently of the external research, and it
  explains the negative result above.** `keyboardView`/`suggestionBar` are added with the UIKit default
  `translatesAutoresizingMaskIntoConstraints = true`, and their `.frame`s are written manually from
  `view.bounds.height` on every layout pass. Because TAMIC is on, UIKit synthesizes required-priority
  constraints from those *already-rendered* frames back into `view`'s own constraint system — so the next
  time the system (or our own code) asks "how tall should this view be," it is querying a constraint set
  partly derived from its own most recent answer. That is a **latch, not a ratchet**: self-consistent
  within one appearance (matching the "flat per appearance" frameMonitor data), but able to jump to any
  value the next appearance depending on whatever transient frame got captured (matching the non-monotonic
  small→large→extreme pattern nothing else explained), wrong from the very first appearance (the first
  layout pass can run during the system's own transient window), and reset by a full process kill (fresh
  views start at `.zero`). The same audit also flagged that `keyboardView` stretches to fill
  `view.bounds.height` **unconditionally** rather than clamping to its own preferred height — the
  plausible reason Aura's version of the common platform hiccup reads as "unusable, covers the screen"
  while Gboard's reads as "a tiny harmless sliver": Gboard likely just doesn't amplify a momentarily-wrong
  container height into stretched key geometry the way this code did.
- `allowsSelfSizing`/a dedicated `UIInputView` (the codebase has an unused `AuraInputView` class built for
  exactly this, with a comment claiming it's installed as `inputView` — it never actually is) is real,
  documented API, but multiple independent developer reports say it does not reliably function for a
  keyboard **extension's** view (as opposed to an in-app custom `inputView` like Signal's sticker picker,
  where `signalapp/Signal-iOS`'s real shipped code — GitHub-verified — shows the correct atomic pattern:
  always toggle `allowsSelfSizing` and the height constraint's active state together, never independently).
  Given the uncertain payoff and the larger surface area a full `inputView` rewiring would touch (including
  the currently-broken keyboard-click audio feedback that depends on the same unused class — worth its own
  follow-up regardless of the height bug), this was treated as a secondary experiment, not the primary fix.
- **Android structurally cannot hit this bug class.** `InputMethodService.onCreateInputView()` does one
  direct `measure`/`layout` pass on a view hierarchy it fully owns; there is no bidirectional
  constraint-negotiation round-trip with the host the way `UIInputViewController` has. The Android bugs
  that do exist (`AnySoftKeyboard#4383`, `florisboard#939`) are simpler mistimed-measurement races, a
  narrower failure mode than iOS's.

**The fix, implemented 2026-08-07 in `AuraKeyboardController.swift`, combining the best-evidenced pieces —
not yet tested on-device:**

1. **Deferred, attribute-based strip-and-reinstall**, replacing the old create-once/reuse and
   overwrite/deactivate approaches. `installOrRefreshHeightConstraint()` now removes *every*
   `.height`-attribute constraint on `view` (catching the system's own, not just an identifier-matched
   instance of ours) and installs exactly one fresh constraint at priority **999** — never mutates an
   existing constraint's `.constant` in place, which is what lost the race in both 2026-08-06 attempts.
   The first install of each appearance is deferred one run-loop turn past the first real
   `viewDidLayoutSubviews` pass (`DispatchQueue.main.async`), so it lands after iOS's own transient
   `.required` constraint rather than racing it. `viewWillLayoutSubviews` no longer touches the height
   constraint on every single pass — real, content-driven changes (reflect card show/hide, safe-area
   change) call the same unified function from the specific places content actually changes.
2. **Self-healing check, not continuous polling.** Every `viewDidLayoutSubviews` pass after the first
   checks whether more than one height-attribute constraint is present (meaning the system re-added its
   own); if so, it re-runs the strip-and-reinstall. This targets the exact behavior the deactivate-attempt's
   log data showed (the system's constraint reactivating 5+ times within 150ms) without going back to
   unconditionally rewriting a value on every frame.
3. **`keyboardView` is now clamped to its own `preferredHeight(forWidth:)` and bottom-anchored**, instead
   of stretched to fill `view.bounds.height` unconditionally. If the system still hands this extension a
   momentarily-wrong container height, the failure mode is now a gap between the top band and the key grid
   — cosmetically imperfect, fully usable — rather than the key grid itself stretching and covering the
   screen.
4. **`teardownForDismissal()` now zeroes `keyboardView`/`suggestionBar`'s frames.** On-device evidence
   (viewDidLoad counts far below appearance counts in the same capture) shows this controller instance is
   frequently reused across appearances rather than recreated; a reused instance now always starts its next
   appearance from a clean frame instead of one left over from the previous appearance's transition.
5. **Instance-leak instrumentation added, cost-free.** `deinit` now logs a static marker. The getdictus
   research also surfaced a structurally-matching bug in a *different* real app — never-deallocated
   controller instances each independently fighting over the same constraint — that was not yet ruled out
   for this codebase. Comparing `viewDidLoad` vs. `deinit` counts in the next capture answers it directly.

**Deliberately not done in this pass:** the full `translatesAutoresizingMaskIntoConstraints = false` +
explicit-Auto-Layout-constraints conversion for `keyboardView`/`suggestionBar` (the root of the
latch-not-ratchet mechanism in the code audit above) was not attempted. It's the more structurally
complete fix, but converting today's dynamic, manually-computed frame layout to Auto Layout mid-patch is a
larger, riskier change than the rest of this fix, and the 2026-08-06 attempt at a related change (TAMIC on
the root `view`, not the same thing, but in the same family) is what caused the unresponsive-keys
regression. Item 4 above (reset frames on teardown) is a smaller, lower-risk partial mitigation of the same
underlying mechanism. If the next test still shows the bug, this is the top candidate for the following
attempt, done in isolation so any new regression is easy to attribute.

**2026-08-07, first on-device test of the fix — partial success, and a decisive new result.** Founder
screenshots: the key grid itself now stays correctly sized and anchored to the bottom of the screen — the
clamp-and-bottom-anchor fix (item 3 above) is confirmed working, and visually the keyboard no longer
distorts or grows to cover the screen. **But the container (`view` itself) is still visibly inflating**,
now showing up as a growing gray gap between the top band and the key grid instead of stretched keys.

The capture is the most decisive evidence gathered on this bug to date. `frameMonitor` recorded **0
matches out of 218 samples** across the whole capture — the real, system-assigned container height never
once agreed with what this extension asked for — *despite* the new self-healing logic (item 2 above)
correctly detecting the system fighting back and reinstalling a fresh constraint **23 separate times**
during the same capture. Put together with the morning's earlier test (zero custom constraints installed
at all, still grew to "extreme"), this project has now tried the full spectrum of Auto-Layout-based
strategies against this — none, install-once, fresh-every-appearance, and now reactive-fresh-on-detected-
interference — and **all four produced the same outcome**. That convergence is strong evidence the
container's real height is not influenceable from inside the extension via the public Auto Layout API,
in either direction, matching the "no known fix, file a radar" theme from the verified external research
above.

The same capture also directly confirmed a real, distinct finding: a leaked controller instance (same
process ID, a second `viewDidLoad` firing without the previous instance ever logging `deinit`, a ~2 minute
gap where two live instances coexisted). Checked against the code: all three delegate properties
(`KeyboardView`, `SuggestionBarView`, `ReflectCardView`) are correctly `weak`, and both `Timer`s already
capture `self` weakly — this is not an ordinary Swift retain cycle in this codebase. It lines up instead
with `getdictus/dictus-ios#128`'s finding that iOS itself keeps a keyboard extension's previous
view-controller instance alive briefly for fast reattach, a reference this extension's own code has no way
to release. Likely expected platform behavior, not a bug introduced here — kept as instrumentation rather
than something to "fix," since there is nothing in this file to change to prevent it.

**Where this leaves the fix:** the part of it aimed at *our own content* (clamp-and-bottom-anchor) is a
confirmed, real improvement — keys no longer distort or cover the screen. The part aimed at *winning
control of the container's height* (deferred install, strip-by-attribute, 999 priority, reactive
self-healing) has now been tried in every variant this project has evidence for, including the two most
promising ones surfaced by 2026-08-07's research, and none moved the needle. The pragmatic next step,
given the weight of evidence that the container itself may be genuinely outside this extension's control,
is likely to stop trying to *eliminate* the gap and instead make it cosmetically absorbed — extend the
keyboard's own background/theme fill to cover it so it reads as an intentional design choice the way
Gboard's own known imperfection does — while separately confirming whether the keyboard is now actually
typable and usable despite the visible gap, which is the real functional bar, independent of the cosmetic
question.

**Status: partially fixed and on-device tested.** Key-grid distortion — the part of KNOWN-12 that made the
keyboard literally unusable — is very likely resolved (pending founder confirmation typing itself works).
Container-height instability itself remains open, now with strong, convergent evidence across four
different mitigation strategies that it is not fixable via any Auto Layout mechanism available to a
third-party keyboard extension. Next step: confirm typability, then pursue a cosmetic absorption fix
rather than another constraint-strategy variant.

**2026-08-07, ground-up architecture research — the real mechanism, with cited primary-source evidence.**
The founder asked for this to be investigated "from the ground up." Two research passes plus direct
on-device work (not just reading) converged on a much sharper picture than anything above:

*Why there's never been an Auto Layout conflict warning.* Every capture across this whole investigation —
over 15,000 lines of live syslog by this point — has never once contained iOS's automatic "Unable to
simultaneously satisfy constraints" message, the one UIKit prints with zero configuration whenever two
active `.required` constraints genuinely can't be reconciled. Its total absence, even during windows when
this extension's own required-ish height constraint and the system's own should have coexisted, means this
was never actually an Auto Layout priority fight at all.

*What it actually is, instead.* A research pass into `_UIRemoteViewController`/`_UIViewServiceViewControllerOperator`
internals (the mechanism this project's own syslog captures already showed keyboard extensions are hosted
through — visible via the exact log lines `"Starting connection listener with name
com.jasperdeen.aura.keyboard.viewservice"` and `"Received request to create view controller: ...
AuraKeyboard.AuraKeyboardController"`) found a real, reverse-engineered header
(https://github.com/ole/RemoteViewControllers/blob/master/RemoteViewControllers/_UIRemoteViewController/_UIRemoteViewController.h)
describing a dedicated size-negotiation channel entirely separate from Auto Layout: a private method,
`__viewServicePopoverDidChangeContentSize:animated:fenceSendRight:withReplyHandler:`, pushing a `CGSize`
across a Mach-fence-synchronized XPC message into a host-side `_UISizeTrackingView`. That fence primitive
is the same one CoreAnimation uses to make a frame commit on one side atomic with a state change on the
other — i.e. the host applies whatever size arrives over this channel directly, architecturally outside
anything the extension's own Auto Layout engine ever gets asked to solve. That is exactly consistent with
never seeing a conflict warning: UIKit's conflict logger only fires for disputes *within* its own solve,
and this channel never enters it.

*What this means for the fix already shipped.* Every one of the four Auto-Layout-based strategies tried
(none, install-once, fresh-every-appearance, reactive-fresh-on-detected-interference) was fighting a
battle that was never winnable through that API — the container's applied size is plausibly coming from
whatever last got pushed over this private XPC channel (host-cached, stale, or otherwise), not from
resolving competing constraints. This reframes "container height is not fixable via Auto Layout" (already
concluded above) from a strong empirical pattern into an architecturally-explained one.

*A confirmed, previously-untried diagnostic lever, not yet exploited.* The same research surfaced a real
(not guessed) tracing API on `NSISEngine` — Foundation's actual constraint solver, shared by Auto Layout —
exposed via reverse-engineered private methods `enableEngineTrace`/`setEnableEngineTrace:` and
`setTraceFileSuffix:`/`traceFileSuffix`
(https://github.com/nst/iOS-Runtime-Headers/blob/master/Frameworks/Foundation.framework/NSISEngine.h),
which write a trace **file** to disk rather than syslog. The eleven `NSConstraintBasedLayout*`/
`_UIConstraintBasedLayout*` UserDefaults keys this project's own syslog captures showed UIKit checking at
startup (`_UIConstraintBasedLayoutEngageNonLazily`, `NSConstraintBasedLayoutDebug`,
`NSConstraintBasedLayoutAriadneTracepoints`, and eight others) could **not** be confirmed to do anything
useful after real search effort across two independent passes — treat their presence in
`CFPrefsSearchListSource` lookups as UIKit's own internal scaffolding, not a working diagnostic technique,
unless someone actually tries setting one and finds output. Not yet attempted on-device: calling
`NSISEngine.enableEngineTrace`/`setTraceFileSuffix:` via runtime introspection from inside the extension
and checking the container's sandbox for the resulting trace file.

*Live debugging infrastructure — a real breakthrough, mid-progress.* The RemoteXPC tunnel that failed
earlier this session (`"No tunnel services discovered"`, `"No devices were found during bonjour browse"`)
was confirmed, via the `pymobiledevice3` maintainer's own closed issues
(https://github.com/doronz88/pymobiledevice3/issues/930, /872, /566), to be a **by-design** limitation of
running the tunnel command from the macOS VM while the phone is physically attached to the Linux host —
RemoteXPC/Bonjour discovery needs the device's USB CDC-NCM network interface to exist locally on whichever
machine runs the tunnel, and a proxied `usbmuxd` connection doesn't forward that. Running the same commands
**directly on the Linux host** (where the phone actually lives) works: `pymobiledevice3 amfi
enable-developer-mode` was already `true`; `pymobiledevice3 mounter auto-mount` succeeded
("DeveloperDiskImage mounted successfully"); `pymobiledevice3 developer dvt sysmon process single` located
the live `AuraKeyboard` extension's real PID directly. `pymobiledevice3 developer debugserver
start-server --local-port 12345` also starts cleanly and a raw TCP connection reaches it (confirmed with a
plain Python socket, no VM involved) — but the on-device debugserver session itself closes the connection
during the initial LLDB handshake, for a reason not yet root-caused (tried: fresh forwarder process,
immediate connection with no intervening test connections, disk image freshly (re-)mounted — all the same
result). `pymobiledevice3 developer dvt applist` fails with the standard "enable developer mode / mount
the disk image / pass --rsd" error text even with both prerequisites satisfied, which may be the same
underlying issue.  **Not yet fixed — next step is root-causing why the debugserver protocol handshake
specifically fails when every other DVT-based service (`sysmon`, and by extension `xcuitest`, `screenshot`,
`oslog`, `graphics`, `ls` — see the DVT command list) works over the exact same tunnel.**

*Unattended testing — real progress toward the founder's question about running without supervision.*
Confirmed: `pymobiledevice3 developer dvt` exposes a genuine `xcuitest` subcommand that drives a real
`XCUITest` runner bundle already installed on the device, over the same working Linux-host tunnel — no
Xcode GUI, no cable-in-hand human required once it's set up. A new XCUITest target, `AuraHostUITests`
(`app-host/ios/AuraHostUITests/AuraKeyboardExerciseUITests.swift`), was added to `project.yml` for this:
`testEnableAuraKeyboard` adds Aura + grants Full Access via Settings navigation (idempotent, safe to
re-run), `testExerciseKeyboardRepeatedly` opens a text field and loops dismissing/reopening the keyboard
many times unattended, logging each iteration. The app also builds and installs cleanly in the iOS
Simulator (no code-signing needed there at all) — with one real wrinkle, worth knowing for any future
Simulator work on this project: the *full* app bundle fails Simulator install because
`AuraShieldConfiguration`'s `NSExtensionPointIdentifier`
(`com.apple.ManagedSettingsUI.shield-app-configuration-service`) isn't a recognized extension point in the
Simulator runtime at all (Screen Time/Family Controls is a real, hardware-only Apple limitation, not a bug
in this project) — a copy of the built `.app` with `AuraShieldConfiguration.appex`/`AuraShieldAction.appex`/
`AuraDeviceActivityMonitor.appex` removed from `PlugIns/` installs fine. This was done by hand-stripping the
derived-data build product before each install rather than changing `project.yml`'s dependency graph, since
altering what ships in the real app for a testing convenience would be a bigger, riskier, out-of-scope
change than the diagnostic value justified.

**2026-08-07, Simulator automation status: pipeline proven, one step still flaky.** Confirmed working, each
independently: (1) a full, real 60-iteration unattended run of `testExerciseKeyboardRepeatedly` completed
with zero failures end-to-end (dismiss/reopen cycling itself is robust); (2) `testEnableAuraKeyboard`
successfully navigated Settings and added Aura to the system's enabled-keyboards list (confirmed via
screenshot: "Keyboards 2 >"). **Not yet reliable: actually switching the active keyboard from the system
default to Aura within the same automated run.** Three real bugs were found and fixed in the test code
along the way (all still present in the file, useful context for whoever picks this up next): the original
"stop cycling once any keys exist" check matched the *system* keyboard's own keys and exited before ever
tapping the next-keyboard control; Reminders' first-launch "Welcome to Reminders" onboarding screen needed
an explicit dismiss; and this Simulator/iOS 18.3 combination fails `element.tap()`'s automatic AX
"scroll-to-visible" step (`kAXErrorCannotComplete`) even for fully on-screen elements across multiple
unrelated apps, fixed by switching to coordinate-based taps everywhere. Screenshots taken mid-run after all
three fixes still showed the plain system keyboard (predictive-text bar, standard QWERTY, emoji key instead
of a globe/next-keyboard key) — meaning either the next-keyboard control's accessible label still doesn't
match the broad `label CONTAINS 'keyboard'` predicate used, or (more likely, based on one investigation
mid-session) each `xcrun simctl uninstall com.jasperdeen.aura` run before every rebuild — needed to
re-strip the Screen Time extensions from a freshly regenerated build product — silently also wipes Aura
back out of the system's enabled-keyboards list, undoing `testEnableAuraKeyboard`'s effect from any earlier
run. Re-running `testEnableAuraKeyboard` immediately before `testExerciseKeyboardRepeatedly`, with no
uninstall in between, was tried once and still failed (a `TextField` never appeared at all that time) —
possibly ordinary Simulator-state flakiness, possibly a real remaining bug; not yet distinguished.

**Recommended next step for whoever continues this, rather than re-guessing from scratch:** don't uninstall
the app between the enable-keyboard and exercise-keyboard runs at all (script both to run back-to-back in
one `xcodebuild test-without-building` invocation via `-only-testing:` for both test methods, in that
order, in a single process) and add a real assertion — `XCTAssertTrue(nextKeyboard.exists)` — right after
the next-keyboard tap, instead of the current print-and-continue style, so a failed keyboard-switch fails
the test loudly instead of silently completing 60 cycles against the wrong keyboard the way the first full
run did. The `AuraKeyboardExerciseUITests.swift` file itself, and this write-up, are the best starting
point — this is real, working infrastructure with one specific, bounded bug left in it, not a dead end.

**2026-08-07, real device reconnected, two more findings, one negative and definitive:**

**Real-device unattended input injection is not available on this device — confirmed cleanly, not worth
revisiting without an iOS update.** `pymobiledevice3 developer core-device universal-hid-service tap`
(a real, documented touch-injection primitive found during automated-testing research) fails immediately
with `CoreDeviceError: ... 'NSLocalizedDescription': 'Remote control requires iOS 27.0 or later on this
device.'` — a clean, unambiguous platform version gate, not a bug in our approach or tooling. Upgrading
`pymobiledevice3` to the latest git-HEAD dev build (`10.3.2.dev36`) did not change this, nor did it unblock
the still-unresolved `debugserver`/LLDB attach failure from earlier — both are gated behind the same kind
of device-side capability this iOS version doesn't expose. `core-device get-display-info` and `dvt
screenshot` (read-only) both work fine over the same tunnel, confirming the tunnel itself is healthy; it's
specifically the write/control-plane services that need iOS 27+.

**A fresh capture from the founder's own natural test cycle (not automated, not a stress test) confirms
every finding above, with zero ambiguity.** `frameMonitor`: 133/133 samples diverged (69 extreme, 64
large) — **0 matches**, even with the self-healing logic actively detecting and re-fighting the system's
own constraint 19 separate times in this one session. This is now the third independent confirmation
(zero constraints installed, aggressive automated fighting, and now ordinary real usage) all showing the
identical result: the container's real height is not influenceable from inside this extension, full stop.
The same capture also reconfirms the leaked-instance pattern from earlier: 4 `viewDidLoad` calls, only 1
`deinit`, in a single ordinary session.

**Status, most current: key-grid distortion (the part that made the keyboard literally untappable) is
fixed and re-confirmed via live screenshots and this capture. Container-height instability is confirmed,
three ways over, to be outside this extension's control via any approach available to it.** The founder's
own read on whether the keyboard is *typable* despite the visible gap — the real remaining functional
question, separate from the now-exhausted question of whether the gap itself can be eliminated — is still
pending as of this write-up.

**2026-08-07, corrected framing and the TAMIC fix finally attempted, not yet on-device tested.** Founder
pushback, verbatim reason it matters: the container-still-too-high/still-shifting symptom the founder
actually experiences was not fixed by anything above — only a consequence of it (key distortion) was. That
correction stands. Self-critique of the process up to this point: a large amount of effort went into
generating *more confirmation* of a diagnosis (container height is uncontrollable via Auto Layout) that was
already conclusively established, rather than into *acting on* what that diagnosis implied — specifically,
the TAMIC feedback-loop fix (§ above, "the one theory that explains why this project's bug sticks and
doesn't self-correct while every other public report is a sub-second flicker") was identified as the
best-diagnosed untested lead and then explicitly deferred as "too risky for tonight," never actually tried.
That was the wrong call, corrected now: `keyboardView` is no longer positioned with a manually-assigned
`.frame` computed from `view.bounds.height` while carrying the UIKit-default
`translatesAutoresizingMaskIntoConstraints = true` (the exact combination that lets UIKit synthesize a
required-priority constraint from an already-rendered frame back into `view`'s own constraint system, the
mechanism this whole section is about). It is now pinned with real, explicit Auto Layout constraints
(leading/trailing/bottom to `view`, explicit height) installed once in `viewDidLoad`, with only the height
constraint's `.constant` ever updated afterward, in `viewDidLayoutSubviews` — closing that specific loop
directly rather than fighting its downstream symptom. `suggestionBar`/`reflectCard` were deliberately left
on manual frames for this pass — converting everything at once, in the same file that already has one
touch-input regression in its history from a related-but-different TAMIC change, is more risk than this one
attempt needs to carry. Clean-rebuilt, `strings`-verified on both sides of the device transfer (per this
session's own stale-build lesson), installed.

**Result, on-device: made things categorically worse — reverted immediately.** Founder report: the keyboard
still started in the same wrong position as before, and additionally now visibly switched back to the
system keyboard within roughly half a second of appearing — severely enough that nothing could be typed on
Aura at all. Worse than the pre-fix state (usable, cosmetically imperfect) in a real, functional way, not
just cosmetically. Reverted immediately rather than leaving a broken build installed — `keyboardView` is
back to a manually-assigned `.frame` in `viewDidLayoutSubviews`, exactly as before this attempt.

**Leading theory for why it failed, not yet confirmed:** making `keyboardView`'s constraints real and
*participating* in Auto Layout (rather than invisible-to-the-solver manually-assigned frames) may have
given the system's own automatic height-fitting computation for `view` a genuinely new signal to chase.
Once `keyboardView` carries a real, live constraint chain to `view` (leading/trailing/bottom/height), a
call to `view.systemLayoutSizeFitting(...)` — which is very plausibly part of how the system decides what
height to request for the whole container in the first place — now has real subview constraints to derive
an answer from, and that answer partly depends on `keyboardView`'s height constraint, which this file's own
`viewDidLayoutSubviews` sets *from* `view.bounds.height`. That's a closed loop between our own reactive
code and the system's own fitting-size machinery that did not exist when the frame was invisible to Auto
Layout (a manually-assigned frame contributes nothing to `systemLayoutSizeFitting`). If that's right, the
loop's instability was severe enough to trip whatever responsiveness watchdog governs extension processes —
iOS silently falls back to the system keyboard when an extension stops responding in time, which matches
the reported "switches back within half a second" symptom precisely.

**What this means for the fix, not just this attempt:** the TAMIC theory itself is not disproven — the
*mechanism* (a required constraint synthesized from an already-rendered frame, feeding back into what gets
asked for next) remains the best explanation found for why this bug sticks instead of self-correcting. What
failed was making the *whole subview chain real* in one step, which this same on-device result suggests
opened a second, more severe coupling to the system's own sizing machinery. A safer next attempt would
prove the feedback-loop theory with read-only instrumentation first (e.g., log whenever
`view.systemLayoutSizeFitting` is actually invoked, if that's observable, or compare `view.bounds.height`
values immediately before and after `keyboardView`'s constraints go live) before changing the live
constraint graph again — not repeat the same one-shot "convert it and see" attempt a second time.

**2026-08-07, likely the actual root cause, found by checking something nobody had checked all session: real
on-device crash reports.** Founder pushed back a second time — the height fight was still fully present
after the TAMIC revert, and asked to actually figure out why rather than try another blind fix. Restarting
from scratch surfaced something nobody had looked at in five days of intermittent work on this exact bug:
`pymobiledevice3 crash ls` / `crash pull` against the device. **24 real crash reports for `AuraKeyboard`,
spanning 2026-08-02 through the day this was found**, every single one with the *identical* stack:

```
static UUID._unconditionallyBridgeFromObjectiveC(_:)
AuraKeyboardController.syncFieldIdentity()          [or directly from viewWillAppear]
AuraKeyboardController.syncFromDocument()
AuraKeyboardController.textDidChange(_:)
```

`EXC_BREAKPOINT` / `SIGTRAP` — a genuine Swift runtime trap, not a hang or memory issue. Root cause:
`UITextDocumentProxy.documentIdentifier` is declared as a non-optional `UUID` in Swift's UIKit overlay, but
the underlying Objective-C `NSUUID` can genuinely be nil, and reading it through the compiler-synthesized
accessor force-bridges it, trapping when it's nil. Verified via real research (not assumed): this is a
known *class* of Swift/Objective-C bridging defect — the identical trap function has previously hit `UUID`
itself at a different call site (still open 8+ years later, swift-corelibs-foundation#4404 / SR-6143),
`IndexPath` (fixed Xcode 8, swift#44711 / SR-2103), and `Data` (fixed Swift 4.0) — with a Swift engineer's
own diagnosis of the root cause (swift-corelibs-foundation#3889 / SR-3888): the bridging glue codegen force-
unwraps instead of handling nil gracefully. Apple's own historical fix for `Data` was to make the *bridge
function* nil-tolerant, not to add caller-side guards — this is a framework-level defect, not misuse. This
exact crash, on this exact property, in a keyboard extension, does not appear anywhere publicly — a novel
instance of an old, known bug class, not a previously-documented issue with a copy-paste fix available.

**Why this is very plausibly the real root cause of the entire investigation, not just an unrelated crash:**
it fires on `viewWillAppear` (every single appearance) and on `textDidChange` (every keystroke) — squarely
inside the exact critical early window this whole investigation has been focused on. Every crash forces the
extension to restart mid-appearance, before whatever height negotiation was in flight has any chance to
settle. This would explain essentially everything documented above under one mechanism: why the process
restarts so often (assumed all along to be "normal PlugInKit behavior" — it may instead have been crash-
induced the entire time), why the container's size never reaches the "settles at custom height" phase that
other apps' reports describe (the process doesn't survive long enough to get there), why fighting via
constraints from any angle never worked (the process crashes and restarts regardless of what the constraint
graph looks like), and why it's flat-per-appearance-but-varies-between-appearances (each restart re-enters
the provisional-initial-size phase fresh, latching whatever transient value was live at the moment of that
particular crash-and-relaunch).

**Fix:** `safeDocumentIdentifier()`, a new private method reading the same property through Key-Value Coding
(`(textDocumentProxy as? NSObject)?.value(forKey: "documentIdentifier") as? UUID`) instead of the direct
Swift accessor — KVC routes through the *conditional* bridge path, which returns nil instead of trapping.
Not a documented Apple-sanctioned fix (none exists publicly for this exact property) — reasoned from how
Swift's bridging codegen works, the same mechanism Apple's own fix for `Data` relied on. Both call sites
(`viewWillAppear`, `syncFieldIdentity()`) updated. Clean-rebuilt; verified via `strings` on both sides of
the transfer (the standard `nm` symbol-table check gave a false negative post-transfer despite an identical
MD5 — Linux's `nm` doesn't parse Mach-O binaries reliably, a tooling quirk worth remembering, not a real
transfer failure). Installed, fresh capture running.

**Result: the crash is genuinely fixed; the container bug is not, and the two are independent.** Founder
report after testing: no more switch-back-to-system-keyboard, keyboard fully typable, but the container
still starts wrong and grows exactly as before. Confirmed decisively, not just by report:
`pymobiledevice3 crash ls` showed **zero new crash reports** across the test (still the same 24, all dated
before this build), and the fresh capture showed `viewDidLoad`/`deinit` counts equal for the first time all
session (3/3 — no leaked instances either, plausibly because a crash mid-appearance was preventing clean
teardown, a second real bug this fix incidentally also resolved). `frameMonitor`, meanwhile: 124/124 samples
still diverged (106 extreme, 18 large), 0 matches — identical severity to every pre-fix capture. **This
proves the crash and the container-height bug are two separate, independent problems** — fixing the crash
did not touch the height issue at all. Good news inside the bad news: two real, confirmed bugs (the crash,
the instance leak) are genuinely gone.

**The TAMIC fix retried on this now-crash-free baseline — and disproven a second time, more decisively.**
Founder confirmed no switch-back was happening on this crash-fixed baseline before the retry. The
`keyboardView`-to-real-Auto-Layout-constraints change (§ above) was reinstalled on top of the crash fix,
specifically to test whether the earlier "made it worse" result had actually just been the crash confounding
the measurement. It was not a confound: on-device, this produced a **different and worse** failure — the
Aura keyboard didn't render at all, the system keyboard showed in its place (raised too high), then a real
switch-back to the system keyboard followed. `crash ls` showed zero new crash reports for this test too,
ruling out the crash-confound theory cleanly a second time under a different failure mode. **This change is
now confirmed, twice, under two different confounding conditions, to be independently harmful** — not a
fluke, not explained by the crash. Reverted again; not attempting a third variant of "give `keyboardView`
real Auto Layout participation" without first getting actual visibility into why via Xcode's View Debugger
or LLDB (both blocked so far this session by device/tooling access issues, not by lack of trying — see the
live-debugging section above) rather than continuing to infer the mechanism from symptoms alone. The
underlying TAMIC *theory* (a required constraint synthesized from an already-rendered frame, feeding back
into what gets asked for next) is not disproven by this — what's disproven twice over is that converting
`keyboardView`'s whole subview chain to participate in Auto Layout is a safe way to test it. A real debugger
session, or much narrower read-only instrumentation proving or disproving the specific feedback path before
touching the live constraint graph again, is the only responsible next step for this particular lead.

**2026-08-08, the "why did the third-party comparison work when ours didn't" question, answered by
re-reading both attempts side by side.** The external `lime-ime/limeime` research above (see "external
research" entry) gives something the two TAMIC attempts didn't have at the time: a real, shipping example of
`keyboardView` participating fully in Auto Layout *without* triggering this feedback loop. Lining up
LimeIME's `applyHeight()` against exactly what Aura's two reverted attempts did (both attempts' code is
described in detail just above, even though the diffs themselves are gone) surfaces the one load-bearing
difference plainly:

- **LimeIME's declared height for `keyboardView` is computed purely from content** — `keysHeight =
  keyboardView.preferredHeight` (a sum of real per-row heights), never from anything about `view`'s own
  frame or bounds. Height flows one direction only: rows → `keyboardView`'s height constant → (a
  top/height/bottom constraint chain) → `view`'s height, which is *derived*, never independently read back
  into the computation.
- **Aura's two reverted attempts kept the pre-existing clamp-to-available-space logic** — per this file's
  own account above, "only the height constraint's `.constant` ever updated afterward, in
  `viewDidLayoutSubviews`," and `viewDidLayoutSubviews`'s surrounding code (still live today, since
  `keyboardView` is back on manual frames) computes that constant as
  `min(view.bounds.height - top, keyboardView.preferredHeight(forWidth:))` — i.e. it reads `view.bounds.height`
  as an input to the very value it's about to feed back into a now-constraint-participating `keyboardView`,
  which (per the "leading theory" above) is what gives `view`'s own `systemLayoutSizeFitting` computation a
  live signal to chase in a circle. LimeIME's equivalent computation never has a `view.bounds`/`available`
  term in it at all — this is a structural difference between "safely convert to Auto Layout" and "convert
  to Auto Layout while leaving a self-referential term in the height formula," not a difference between
  "TAMIC is safe" and "TAMIC is unsafe" in general.

This reframes the earlier "not attempting a third variant without real debugger visibility" caution: it's
still the right caution for a *repeat* of either previous attempt, but a third attempt that specifically (a)
removes the `view.bounds.height`/`available` clamp from `keyboardView`'s target-height computation — using
only `keyboardView.preferredHeight(forWidth:)` and letting `view` derive its height from the constraint
chain, exactly as LimeIME does — while (b) still getting real device verification with `crash ls` and the
existing `[height]`/oscillation diagnostics checked after the change, is a materially different, better-
targeted experiment than either of the first two, not a blind third repeat. This is now the top structural
candidate, ranked below the two cheap single-variable experiments (constraint priority to `.required`;
lowering the *system's* `UIView-Encapsulated-Layout-Height` constraint's priority to `250` instead of
touching ours, from the 2026-08-07 research pass, still not yet tried on-device) precisely because it's the
most invasive of the three and the one with a real track record of failing for reasons that took this long
to actually pin down.

**Status: back to the confirmed-stable baseline (crash-free, leak-free, typable, container-height bug fully
present).** Two real bugs fixed tonight (the crash, the instance leak) did not, on their own or combined,
fix KNOWN-12's core symptom. The container-height mechanism itself remains unexplained and unfixed, now
with an even longer list of ruled-out approaches: five-plus Auto-Layout-constraint strategies from earlier,
plus two attempts (now clearly independent of the crash) at giving `keyboardView` real constraint
participation. Every remaining idea in this file that doesn't require a live debugger or an architecture
change bigger than either of tonight's two crash-adjacent fixes has now been tried.

**2026-08-07/08, precise root-cause of the `debugserver` LLDB failure, and why it's not fixable from this
codebase or a quick config tweak.** Founder asked, before going to sleep, for the most rigorous possible
investigation and for the session to keep working autonomously overnight. Real-device dynamic testing isn't
possible without a human physically tapping the phone (`core-device universal-hid-service tap`, the one
real input-injection primitive found, is blocked by the iOS 27+ version gate documented above) — so this
window of unattended time went into finally root-causing the `debugserver`/LLDB attach failure that's
blocked live debugging all session, since it doesn't need a live phone interaction to investigate.

Found and confirmed, precisely: this device (iPhone15,4, iOS 26.5, build 23F77) exposes the debug-attach
service under the modern name `com.apple.coredevice.debugserverproxy` (port 52027, requiring entitlement
`com.apple.private.CoreDevice.canDebugApplicationsOnDevice`) — confirmed directly from the device's own real
RSD service catalog via `pymobiledevice3 remote rsd-info`, which lists all ~83 services this device actually
advertises. **The installed `pymobiledevice3` version's `debugserver` CLI command is still hardcoded to the
legacy service name `com.apple.debugserver.DVTSecureSocketProxy`**, which doesn't exist in this device's
catalog — a real, confirmable version-compatibility gap for this recent an iOS build, not user error.

Bypassing the CLI's hardcoded name, a small standalone script (using `pymobiledevice3`'s own library
directly — `RemoteServiceDiscoveryService.start_service(name)`, which opens any named service without
assuming which one, plus `CoreDeviceService`'s generic `invoke(feature_identifier, input)` — the same
pattern every *working* `core-device` command already uses internally) connected to the **correct** modern
service name directly. **Same failure anyway**: the connection reaches the device, but the RemoteXPC
handshake itself times out waiting for the server's initial settings frame — the debugserverproxy daemon
accepts the TCP-level connection and then never completes the protocol handshake. This is decisive: it rules
out "wrong service name" as the cause outright, since the correct name was used and failed identically.

Chased one level deeper and found the real, most plausible explanation: `avahi-browse -a -t` on this Linux
host shows **zero** mDNS/Bonjour advertisements from the iPhone at all, despite a real, up, correctly-driver-
bound USB network interface for the device existing (`enx0edbea4a2cc0`, `cdc_ncm`/`cdc_ether`/`usbnet`/
`ipheth` kernel modules all loaded, a real IPv6 link-local address assigned) — Avahi itself is installed,
running, and unconfigured to exclude any interface; the device simply isn't being seen advertising over it.
This independently explains and is consistent with two things found earlier the same session: (1) the fully-
privileged `remote start-tunnel`/`remote browse` path returning empty results / "Device is not connected" on
this exact host, and (2) why the lighter-weight "userspace" no-root tunnel (which every *other* successful
command tonight uses) works at all — per its own source comments, it deliberately bypasses standard
networking and mDNS entirely, talking directly to the raw USB endpoint with its own pure-Python network
stack, which is presumably also why it can't provide whatever level of peer trust/pairing the elevated
`canDebugApplicationsOnDevice` entitlement demands. The working theory, well-evidenced but not provable
further without either fixing mDNS discovery on this specific host/interface or trying from a machine where
it works: `debugserverproxy`'s unusually sensitive entitlement gates it behind the *properly mDNS-paired*
RemoteXPC tunnel specifically, which is unreachable here, while every other developer service tonight
tolerates the lighter unpaired workaround tunnel just fine.

**Not fixed tonight, and probably not fixable without infrastructure changes bigger than this codebase**:
either get mDNS/Bonjour discovery of the device actually working on this Linux host over the USB interface
(unclear why it currently doesn't — Avahi looks correctly configured; may need `avahi-daemon` reload,
interface-specific config, or investigating whether the device only advertises this service over Wi-Fi
rather than USB), or attempt from a machine/network where discovery does work, or wait for a
`pymobiledevice3` release that adds a real `core-device debugserverproxy` CLI command with the correct
XPC request payload for that feature (not attempted here — got as far as confirming the connection accepts
then hangs the handshake, not the request schema itself, since the handshake never got that far).

**2026-08-07/08, `NSISEngine` existence check added, built, and shipped to the device — not yet exercised.**
With LLDB genuinely blocked (above) and no input-injection primitive available to drive the phone's screen
unattended, the last safe overnight lever was checking whether `NSISEngine` (Foundation's private constraint
solver, source: github.com/nst/iOS-Runtime-Headers) and its reverse-engineered trace-to-file selectors
(`enableEngineTrace`, `setEnableEngineTrace:`, `setTraceFileSuffix:`) even exist on this iOS 26.5 build — a
prerequisite for ever trying that lever for real. `logNSISEngineTraceAvailability()` in
`AuraKeyboardController.swift` (called once per `viewDidLoad`) does **only** `NSClassFromString` /
`responds(to:)` / `instancesRespond(to:)` introspection — it cannot crash, since nothing is actually invoked.
Deliberately did **not** go further and call the trace methods themselves: they're undocumented private
selectors with guessed argument types, wrong-signature `perform`-style dispatch can hard-crash past Swift's
error handling, and the founder was asleep and unable to help recover the device from a bad state. That
remains a same-day, founder-supervised follow-up, not an unattended one.

Shipped end to end and verified the honest way (per this file's own standing rule — `BUILD SUCCEEDED` alone
is not trusted): `rm -rf /tmp/aura-device`, full clean rebuild, then `strings` on the actual installed
`AuraKeyboard.debug.dylib` confirmed all six of the new log lines are really in the binary (not a stale
incremental build). Installed on the iPhone via `pymobiledevice3 apps install`. **Not yet observed firing**
— that needs the keyboard to actually open once, which needs a human touching the screen. A background
`pymobiledevice3 syslog live --process-name AuraKeyboard` capture was left running on the Linux host
specifically so the very next time the keyboard opens — whenever the founder picks this back up — its output
(both this check and all the existing `[height]` diagnostics) is captured automatically, without needing a
session actively watching. See the morning handoff section below for the capture file path.

---

### Morning handoff (2026-08-08) — read this first

**Where this stands:** KNOWN-12 (the container-height bug) is still open. Two real, unrelated bugs got fixed
and confirmed along the way (the `documentIdentifier` crash, the resulting instance leak) — both kept, both
genuine wins, neither is the container bug. Precise diagnostic data now shows the height doesn't grow
monotonically as it first looked — it oscillates in large swings across appearances, never settling on the
right value. Every constraint-based fix strategy this file lists has now been tried and ruled out on-device,
including two independent attempts at giving `keyboardView` real Auto Layout participation (TAMIC), both of
which made things categorically worse in different ways. The remaining real leads all need either live
debugger visibility (blocked, root-caused above, likely needs an mDNS/network-level fix outside this
codebase) or a human physically exercising the keyboard on the device.

**Two things are ready and waiting for the founder, not for another Claude session to redo:**
1. A background syslog capture is running on the Linux host (`pymobiledevice3 syslog live --process-name
   AuraKeyboard`), writing to a timestamped file under
   `/tmp/claude-1000/-home-jasper/c89b7a32-6687-4fb9-9c5d-d28dfb547544/scratchpad/overnight_syslog_*.log`
   (the exact path is also in the sibling `overnight_syslog_path.txt` in that same directory). It will capture
   everything — the existing `[height]` lifecycle/oscillation diagnostics and the new `[nsisengine]`
   existence-check output — the moment the keyboard is next opened on the phone, with zero setup needed. Read
   that file first, before starting any new diagnostic pass, to see whether `NSISEngine` (and which of its
   trace selectors) actually exist on iOS 26.5 — that answer decides whether the trace-to-file lever is even
   worth attempting today.
2. The device already has the latest build installed (clean-rebuilt and `strings`-verified tonight, not
   trusted on "BUILD SUCCEEDED" alone) — no rebuild is needed just to read that first capture. If a rebuild
   *is* needed for a next step, the pipeline that worked tonight end-to-end is: edit → `rsync` the changed
   file(s) to `aura-mac:~/aura-keyboard/...` → `rm -rf /tmp/aura-device` on the VM → trigger
   `~/build.sh`/`~/build.command` via `open` (never a bare SSH build — see §4.2 of DEVICE-BRINGUP.md) → poll
   `/tmp/aura-build.log` for `BUILD_SCRIPT_EXIT_CODE` → verify with `strings` on the real
   `.debug.dylib`, not `nm` (Linux's `nm` gave a false negative on a correct transfer earlier this session) →
   `tar` (not `scp`/`rsync`) the `.app` back to Linux → `pymobiledevice3 apps install`.

**If the founder wants to try the `NSISEngine` trace invocation for real today** (the actual next step, once
supervised): first read the overnight capture to confirm the class/selectors exist on this build. If they do,
add real (not introspection-only) calls — most likely via `perform(Selector, with:)` since these are private
selectors Swift can't call directly, guarded by everything the existence check already confirmed — behind a
debug-only flag, and watch `crash ls` closely after the very first test, since a wrong selector signature can
crash immediately and silently on this call pattern.

**If that doesn't pan out**, the two remaining leads neither disproven nor attempted are: (a) getting real
LLDB visibility by fixing mDNS/Bonjour discovery on this Linux host's USB interface (or trying from a
different host/network where it isn't broken) — this is an infrastructure problem, not a code one; (b) a
proper `UIInputView`/`allowsSelfSizing` rewrite using the codebase's existing but unused `AuraInputView`
class, which is architecturally the "correct" way iOS keyboards are supposed to report their own height
(distinct from, and more invasive than, either TAMIC attempt already ruled out) — genuinely untried this
entire investigation, and worth scoping as its own dedicated session rather than a quick diagnostic pass.

**2026-08-08, external research: one open-source keyboard has solved almost exactly this bug class, and
its solution differs from ours in three specific, testable ways.** Founder asked for a search of open-source
iOS keyboard projects to compare against. Most results on GitHub are small hobby keyboards not worth
comparing (searched `gh search repos`/`code` for "ios keyboard extension", "keyboard extension height",
`UIView-Encapsulated-Layout-Height`, `allowsSelfSizing`). Three real data points came out of it:

1. **KeyboardKit** (the most-used third-party Swift keyboard framework) confirms this is a known,
   Apple-side platform bug, not something any of us are doing wrong: closed GitHub issue
   [#1041](https://github.com/KeyboardKit/KeyboardKit/issues/1041) — *"The native `UIInputViewController`
   launches with an incorrect height before arriving at the custom view's intrinsic height... This is not a
   KeyboardKit-related bug, and can be observed by creating a new iOS project with a custom sized keyboard
   extension."* Their own maintainer's fix (shipped 10.6, 2026-06-16) was reducing unnecessary
   observable-context re-renders during launch — a timing/re-render angle we have not tried, distinct from
   every constraint-priority strategy this file lists. The referenced [Apple Developer Forums thread
   813579](https://developer.apple.com/forums/thread/813579) has a developer's frame-by-frame measurement of
   the exact same launch flicker (0×0 → full-screen → correct, in under 400ms) and confirms **every**
   standard mitigation fails identically to ours: height constraint (flickers), custom `UIInputView` +
   `intrinsicContentSize` (iOS ignores it, returns random heights), `allowsSelfSizing` (ignored),
   `preferredContentSize` (ignored), constraint in `viewDidAppear` (still flickers), overriding frame/bounds
   setters (bypassed), forcing height in `layoutSubviews` (overridden). Unresolved there too. Good
   corroboration that we haven't missed an obvious fix — nobody has one for the *launch* flicker specifically.
   (KeyboardKit itself is no longer inspectable — as of `Package.swift` on `main` it ships as a closed-source
   `.binaryTarget` XCFramework; there is no source to read anymore, only the issue tracker.)

2. **[`DimaVartanian/keyboard-extension-height-bug`](https://github.com/DimaVartanian/keyboard-extension-height-bug)**
   is a 2016, iOS-10-specific repro (auto-sizing height collapses to 0 when a view is anchored to a sibling
   instead of the superview) — a different, long-dead bug. Low relevance, noted for completeness only.

3. **[`lime-ime/limeime`](https://github.com/lime-ime/limeime)** (130 stars, actively maintained, a real
   shipping IME with a UIKit iOS keyboard extension target) is the standout find — its `docs/` folder
   contains an extraordinarily thorough, dated investigation (LimeIME's docs/IOS_KB_HEIGHT.md,
   `docs/#139_ISSUE.md`) into what is functionally the same class of bug: the host's/iOS's notion of the
   keyboard's frame going stale relative to what the extension actually declares, across live geometry
   changes. Their real, on-device, probe-verified findings (not theory):
   - **iOS keeps its own "memory" of the keyboard's last-known height and uses that, not the extension's
     live declared height, when attaching/re-showing a keyboard** — confirmed by system-log analysis
     comparing a working Gboard switch-in against a failing one: *"iOS sizes the attaching view from its
     own memory of the keyboard's height (enc goes straight to the remembered value regardless of the
     declared constraint) and pins it once the attach transaction settles."* This is a very plausible
     mechanism for the oscillation this file already measured (baseline → increased-large → decreased-large,
     never settling) — if our own multi-fire "self-healing reinstall" pattern (`installOrRefreshHeightConstraint`,
     which can run more than once per single appearance) changes the declared height mid-transaction, each of
     those transient values is a candidate for what iOS "remembers" and carries into the *next* appearance's
     interpolation, not just the current one. This was never previously considered — every earlier theory in
     this file treated each appearance as independent.
   - Their `applyHeight()` differs from our `installOrRefreshHeightConstraint()` in three concrete,
     independently-testable ways, and their explanation for each directly names the failure mode we've been
     chasing:
     | | Aura (current, shipped) | LimeIME (probe-verified, shipping) |
     |---|---|---|
     | Constraint target | `view.heightAnchor` directly | `keyboardView.heightAnchor`; `view`'s height is *derived* from a top/height/bottom constraint chain (candidate-bar top → keyboardView top → keyboardView bottom == view bottom) — content-driven, no explicit constant on `view` itself |
     | Priority | `999` (deliberately, to lose a transient tie against iOS's own `.required` constraint) | `.required` (1000) — their comment: *"during rotation iOS's own required `UIView-Encapsulated-Layout-Height` pins the view at the OLD height until after the last keyboard-frame notification fires, so a 999-priority height loses the race... at required priority the view snaps to the final height the moment `applyHeight` runs, before the notification"* |
     | Update mechanism | strip-by-attribute + reinstall a fresh constraint object, every time (deliberately, per this file's 2026-08-07 rewrite, because mutating `.constant` in place "lost the overwrite race on 2026-08-06") | mutate the *same* constraint object's `.constant` in place, created exactly once; never deactivated or recreated |
     Both projects arrived at opposite answers to the same two design questions (999-vs-required,
     recreate-vs-mutate) from real on-device evidence — which means at least one of the two codebases is
     drawing the wrong conclusion from a *different* underlying bug, or (more likely) the correct answer is
     entrained with the specific constraint *target* (`view` vs. content-driven-via-`keyboardView`), which
     is the one variable neither of Aura's own two on-device TAMIC attempts is confirmed to have isolated —
     both attempts' code is gone (reverted), and this file's notes don't record which target they used.
   - LimeIME's own account of *why* they moved off a `view.heightAnchor` constant is the single most directly
     relevant sentence found all session: *"With the explicit view-height constant, iOS latched a stale
     keyboard frame during rotation and reported it to notification-based hosts with no way to correct it —
     peers without that constraint don't reproduce. Content-driven height is the structural difference."*
     That is Aura's exact current architecture (`view.heightAnchor.constraint(equalToConstant:)` in
     `installOrRefreshHeightConstraint`), described by another team as the specific thing they had to move
     away from.
   - `allowsSelfSizing = true` independently confirmed dead on their side too, with a concrete failure
     number: *"no effect on rotation, and it added a show-time height overshoot (keyboard momentarily
     reported 772 pt)"* — consistent with this file's own `allowsSelfSizing` entry and with Apple DTS's
     statement (also independently found in this pass) that the property is documented for input
     *accessory* views, not keyboards.
   - A technique never tried here: **"attach overshoot"** — deliberately requesting a height a fixed amount
     *above* the target at `viewDidAppear` (while iOS's attach transaction is still open), then dropping
     back to the true target on the next layout pass. LimeIME's reasoning: iOS only re-derives/corrects a
     keyboard's reported frame in response to a *post-attach resize edge* of the keyboard's own view — Gboard
     naturally produces one and gets corrected, a keyboard that arrives already-settled at its final height
     produces no edge and never gets corrected. This fixed a *different* symptom for them (silent keyboard-
     switch, not dismiss/reopen), so it is not a direct fix for KNOWN-12, but it is a genuinely novel lever
     neither this investigation nor any Apple Developer Forums thread found independently.

   **2026-08-08, statistical broadening — `gh search code` across every public repo with a `UIInputViewController`
   + `heightAnchor` + `priority` combination (not just the handful of keyboards found by name), and the best
   single technique found all night.** ~20 real, independent iOS keyboard-extension codebases surfaced.
   Tallying their choice of priority for their own height constraint: a clear majority (`getdictus/dictus-ios`,
   `zetic-ai/ZETIC_Melange_apps`, `tmoreton/yaprflow`, `SNMac/SYKeyboard`, `xingbofeng/VoxFlow`) use `999`,
   several (`keymanapp/keyman`, `voquill/voquill`, `stanlsv/sayboard`, `0niel/yandex-keyboard-desktop`,
   `The-PatientZero/yank`) use `.defaultHigh` (750, even more conservative), and only two
   (`Cantoboard/Cantoboard`, `felixfu824/HushType`) use `.required` outright. **This means LimeIME's
   `.required` choice is the outlier among real shipping keyboards, not the majority-validated answer** —
   worth knowing before treating experiment 1 below as a near-certain win.

   The most interesting single result, though, is `rileytestut/Clip` (Riley Testut — Delta, AltStore; a real,
   widely-used shipping app, high-credibility source) — Clip's ClipBoard/KeyboardViewController.swift. It resolves
   the exact "our `.required` constraint ties with the system's `.required` constraint, and Auto Layout breaks
   the tie arbitrarily" problem that LimeIME's own writeup names as the reason a naive `.required` constraint
   doesn't just work — not by picking a priority number at all, but by **demoting every other constraint
   first, then installing its own at (implicitly) `.required`, so there is never a tie to break**:
   ```swift
   override func updateViewConstraints() {
       super.updateViewConstraints()
       if self.heightConstraint == nil {
           for constraint in self.view.constraintsAffectingLayout(for: .vertical) {
               // UIKit embeds height constraint, even if allowsSelfSizing is true.
               // Must set to non-required priority, or else it will conflict with
               // our own self-sizing constraint (annoyingly).
               constraint.priority = .defaultHigh
           }
           self.heightConstraint = self.view.heightAnchor.constraint(equalToConstant: UIScreen.main.bounds.height / 2)
           self.heightConstraint.isActive = true
       }
   }
   ```
   Two things stand out: (1) this **combines** the "lower the system constraint's priority" idea (2026-08-07
   research, `250`, not yet tried) with "install ours at `.required`" (LimeIME) in the one order that avoids
   both known failure modes — no tie (unlike a same-priority `.required` fight) and no race against a value
   that gets restored later (unlike overwriting/deactivating the system constraint outright, both already
   ruled out). (2) It does this inside **`updateViewConstraints()`**, not `viewDidLoad`/`viewWillAppear`/
   `viewDidLayoutSubviews` — the Auto-Layout-specific lifecycle hook Apple designed for exactly this purpose,
   which none of Aura's, LimeIME's, or getdictus's implementations use. `allowsSelfSizing = true` is also set
   (in `viewDidLoad`), used *in combination* with the constraint approach rather than as a replacement for it
   — a middle ground between "useless, ignored" (every source that tried it alone) and "the whole answer,"
   not previously considered.

   **Recommended next experiments, ranked, single-variable at a time (not all at once — that's what made the
   two already-failed TAMIC attempts hard to learn from), lowest-risk first:**

   1. **`rileytestut/Clip`'s combined technique: demote every existing vertical constraint on `view`
      (`constraintsAffectingLayout(for: .vertical)`, including the system's own) to `.defaultHigh`, then
      install ours at `.required` — done inside `updateViewConstraints()`, triggered by
      `setNeedsUpdateConstraints()`, rather than in a `viewDidLoad`/`viewWillAppear`/`viewDidLayoutSubviews`
      override.** Ranked first because it's the only technique found tonight that structurally avoids *both*
      known failure modes at once (the tie a plain `.required` constraint hits per LimeIME's data, and the
      restore-after-write race that killed the two already-ruled-out system-constraint-overwrite attempts) —
      not a guess between two priority numbers, a mechanism that removes the ambiguity outright. Still a
      real on-device test, not a certainty: this is the newest finding of the night, from one (credible,
      shipping) source, and changing *which lifecycle method* installs the constraint is itself a small
      variable worth being aware of when reading the result.
   2. **Flip the existing `view.heightAnchor` constraint's priority from `999` to `.required`, with no other
      change.** No structural change — `view` stays frame-based, `keyboardView` stays on manual frames, do
      not repeat TAMIC, don't touch the system constraint. Implemented tonight as a one-line, named,
      documented toggle: `AuraKeyboardController.heightConstraintPriority` (currently `999`, the shipped
      default) — flip to `.required` for exactly one on-device test, revert if inconclusive or worse. Note
      the broader survey above found `.required` alone is a minority choice among real shipping keyboards
      (2 of ~11 that specify a priority) — treat this as the cheapest single-variable test of LimeIME's claim
      in isolation, not the most-likely-to-win option; #1 is the mechanically stronger version of the same
      idea.
   3. **Lower the *system's own* `UIView-Encapsulated-Layout-Height` constraint's priority to `250`, leaving
      it active, on its own** (the original 2026-08-07 finding, before tonight's Clip discovery folded the
      same idea into #1's combined technique) — worth keeping as a distinct, narrower fallback if #1's
      broader `constraintsAffectingLayout` sweep turns out to have side effects on other constraints in the
      view (e.g. width/position ones) that a single targeted `UIView-Encapsulated-Layout-Height` lookup would
      avoid. A third, independent source found tonight corroborates the specific number: Stack Overflow
      26569476 (iOS 8, same constraint family) documents both "set priority to 990 or 999" and, separately,
      "disable `translatesAutoresizingMaskIntoConstraints` with manual constraint setup in `viewWillAppear`"
      as accepted answers — a fourth distinct lifecycle timing (`viewWillAppear`, vs. Clip's
      `updateViewConstraints`, LimeIME's `viewDidLoad`/`applyHeight`, and this file's deferred
      `viewDidLayoutSubviews`) for the TAMIC-conversion family of fixes, noted here for completeness rather
      than pursued separately — experiment 4 below already covers that family.
   4. **Only if all of the above are inconclusive:** a third, properly-designed TAMIC attempt for
      `keyboardView` — but not a repeat of either previous one. Per the synthesis directly above, both prior
      attempts kept a `view.bounds.height`-derived clamp (`min(available, keyboardView.preferredHeight(...))`)
      feeding into a now-constraint-participating `keyboardView`, which is very plausibly what closed the
      feedback loop that broke both of them. A correctly-designed third attempt removes that self-referential
      term entirely — `keyboardView`'s target height comes *only* from `keyboardView.preferredHeight(forWidth:)`,
      with `view`'s own height left to be derived from the constraint chain, matching LimeIME's structure
      exactly, not a variation on it. This is the most invasive of the four experiments and the one with a
      real track record of failing for reasons that took this long to pin down — get real device verification
      with `crash ls` and the existing `[height]`/oscillation diagnostics checked immediately after, and do not
      attempt it blind a third time without at least that.

   **Follow-up broader web pass (same night, wider search engine): the 999-vs-`.required` question is not
   unanimous — treat it as a real experiment, not a known answer.** A second, broader research pass turned up
   [`RANGER-ALT823650/qwen3asrOnIpad`](https://github.com/RANGER-ALT823650/qwen3asrOnIpad) (`codex/qwen-ipad`
   branch), a small third-party keyboard extension whose `KeyboardViewController.swift` uses **the exact same
   combination Aura ships today** — `view.heightAnchor.constraint(equalToConstant:)` at priority `999` — read
   directly from source to confirm (`installNormalKeyboardHeight()`, line ~129). It also surfaced
   [KeyboardKit issue #324](https://github.com/KeyboardKit/KeyboardKit/issues/324) (Sept 2021): an iOS 14→15
   regression that made keyboard extensions "height-constrained" in a way that worked one release and broke
   the next, with no public technical postmortem — one more data point that this whole problem area has a
   history of shifting under iOS version changes, not just being a fixed rulebook to read once and apply.
   Weighing the two `999`-vs-`.required` data points honestly: the qwen3asr repo is small, uses a flat
   device/orientation height table (no dynamic content-driven recompute within an appearance), and nothing in
   it indicates rotation or dismiss/reopen cycling was ever tested against — it likely just never exercises
   the code path where the two priorities disagree. LimeIME's `.required` conclusion, by contrast, is backed
   by an explicit on-device probe log showing `999` losing a specific measured race. That asymmetry in
   evidence quality is why the priority-flip is still listed above as the first experiment to run, not
   dismissed — but go in expecting a real test, not a confirmed fix.

   **2026-08-08, experiments 1 and 2 implemented in code and staged, but NOT build-verified — a new,
   separate blocker.** `AuraKeyboardController.swift` now has both levers as named, documented, mutually-
   exclusive static toggles (`heightConstraintPriority` for experiment 2, `useDemoteThenInstallTechnique` for
   experiment 1 — `demoteThenInstallHeightConstraintIfNeeded()`/`updateDemoteThenInstallHeightConstraint()`/
   an `updateViewConstraints()` override), both defaulting to today's shipped behavior (off). Flipping either
   to run its experiment is a one-line change. **This code has been hand-reviewed carefully but never
   compiled**: the macOS VM (`aura-mac`) is sitting at its login screen (`who` reports no logged-in user,
   `loginwindow.app` running in `console` mode) rather than in the GUI session `codesign` requires (see
   DEVICE-BRINGUP.md §4.2) — a `~/build.command` launch attempt failed with
   `RBSRequestErrorDomain Code=5 "Launch failed."` for exactly this reason. This is a new, independent
   blocker from anything else in this file — the VM most plausibly rebooted or was logged out during the
   window it was unreachable earlier tonight (`ssh aura-mac` intermittently refused connections). **Needs a
   human to log back into the VM's GUI session (physically, or via Screen Sharing/VNC if configured) before
   any further build/install/test cycle is possible.** Both files (`AuraKeyboardController.swift`,
   this doc) are already synced to `~/aura-keyboard` on the VM — a build is the very next step once the
   session is back, no further sync needed first.

   **2026-08-09, experiment 1 (`useDemoteThenInstallTechnique`, the `rileytestut/Clip` demote-then-install
   technique) tested on-device — the code compiled clean on the first try, and the technique made no
   measurable difference.** VM GUI session was back; clean-rebuilt, `strings`-verified the compiled
   `.debug.dylib` contains the new code (`demoteThenInstall: installed`/`demoteThenInstall: constant
   updated`), installed. Founder cycled the keyboard (type, dismiss, reopen) several times; report: **"no
   difference that I can see."** The capture confirms this precisely rather than just anecdotally:

   - **`frameMonitor`: 0 matches out of 368 samples** across 10 appearances — the live `view.bounds.height`
     never once equaled what this technique requested (`lastRequestedHeight`, kept in sync by
     `demoteThenInstallHeightConstraintIfNeeded`/`updateDemoteThenInstallHeightConstraint`, confirmed correct
     by re-reading both). This measurement is a direct, callback-independent poll of the real view bounds
     against what was actually requested, not something that could be an artifact of the new code path — the
     comparison mechanism itself didn't change, only what feeds `lastRequestedHeight` did.
   - `demoteThenInstall: installed` fired exactly 10 times — once per appearance, matching `viewDidLoad`'s
     count (also 10) exactly, confirming (as expected, and as this file has documented before) that a fresh
     controller instance is created on nearly every appearance, so "install once per instance" in practice
     behaves as "install once per appearance." No `constant updated` events fired within any appearance —
     Aura's own requested value never moved once installed, that part is exactly as designed.
   - Appearance-to-appearance oscillation is unchanged: unchanged ×2, increased-large ×2, decreased-small
     ×2, decreased-large ×2, increased-small ×1, first-appearance ×1 — still not monotonic, still the same
     shape as every prior capture.
   - **No regression**: `crash ls` showed the same 25 reports as the pre-test baseline (zero new), and the
     founder's report ("no difference," not "worse" or "broken") confirms this didn't repeat either TAMIC
     attempt's failure modes.
   - One honest caveat, not a finding: this capture's severity mix (30 extreme / 203 large / 135 medium,
     ~8% extreme) looks milder than some earlier captures (e.g. 106/218 ≈ 48% extreme). Worth noting, but
     weak evidence on its own — different capture lengths and typing sessions aren't a controlled comparison,
     and 0/368 matches either way means "still fully broken" regardless of which bucket it's broken into.

   **What this result means, beyond "one more failed experiment":** this is now the **sixth** structurally
   distinct Auto-Layout-based strategy to produce the same 0-match outcome — zero custom constraints at all,
   install-once, fresh-every-appearance, self-healing reinstall at `999`, two TAMIC/`keyboardView`-
   participation attempts, and now a constraint that provably never ties or races anything (this one). The
   common thread across all six is the one thing none of them changed: the actual, on-screen container size
   is set by something entirely outside the public Auto Layout constraint graph on `view` — reinforcing the
   original `_UIRemoteViewController`/`_UISizeTrackingView`/Mach-fenced-XPC finding from earlier in this
   investigation (a private sizing path that sits architecturally outside Auto Layout altogether). **Experiment
   2 (the plain `999`→`.required` priority flip) is very likely redundant now, not just next in line** — this
   experiment already tests a `.required` constraint with the tie eliminated entirely (the strictly harder,
   more thorough version of experiment 2's claim) and it still didn't move the needle, so a plain priority
   flip with no tie-elimination is unlikely to do better. Not recommending it be tested separately unless
   experiment 1 is reverted first and the founder specifically wants the isolated data point.

   Reverted `useDemoteThenInstallTechnique` back to `false` (the shipped default) per this file's own standing
   rule — don't leave an experiment shipped without a positive result.

   **Bonus finding from the same capture, closing off a separate lead for free:** the `NSISEngine` existence
   check (KNOWN-12's overnight diagnostic) reports the class itself exists on this iOS 26.5 build, but **none**
   of the four reverse-engineered trace selectors do (`enableEngineTrace`, `setEnableEngineTrace:`,
   `setTraceFileSuffix:`, `traceFileSuffix`, and the `sharedEngine` class accessor — all "not found", 10/10
   appearances). That 2017-era private API is gone on this OS version. The NSISEngine trace-to-file lever is
   dead — not worth attempting invocation even with supervision; remove it from future consideration rather
   than revisiting it.

   **Where this leaves KNOWN-12:** the Auto Layout / view-constraint branch of investigation is about as
   exhausted as it can be without a fundamentally different lever. The two candidates that remain real: (a)
   get actual LLDB/View Debugger visibility (blocked by the mDNS/mobiledevice discovery issue documented
   above — an infrastructure fix, not a code one) to see what's actually driving the container size instead
   of continuing to infer it from six rounds of "tried a constraint strategy, still broken"; (b) the
   `allowsSelfSizing`/dedicated `UIInputView` path via the codebase's existing-but-unused `AuraInputView`
   class — genuinely different in kind from anything tried so far (a different API surface entirely, not
   another constraint arrangement on the same `view`), still untested this entire investigation despite being
   flagged as a candidate multiple times, and the most promising remaining lever that doesn't require fixing
   the LLDB blocker first.

   **2026-08-09, (a) re-confirmed genuinely blocked, (b)'s premise corrected by research, then a real,
   measured regression found and reverted.**

   **(a):** with the founder's authorization, `sudo pymobiledevice3 remote start-tunnel` was actually run
   (interactively, via `!` in the session, not by sharing the password in chat). Identical failure to every
   prior attempt: "No tunnel services discovered, trying again" ×2, then "Device is not connected." This
   rules out "needs root" as the missing piece — confirms the earlier root-cause diagnosis (mDNS/Bonjour
   discovery not working on this Linux host's USB interface) is the real, sole blocker, not a privilege gap.
   Also re-checked `avahi-browse`/interface state fresh: the USB interface now carries a real IPv4
   (172.20.10.3/28, an Apple Personal-Hotspot-style subnet, different from the link-local-only state
   documented previously) — a genuinely different network condition from before, but `remote browse` and
   `avahi-browse` are still empty either way. Not fixed; not going to keep re-attempting this same check
   without a structurally new angle.

   **2026-08-09, a real, genuine bug found and fixed in the host's own network configuration — the interface
   itself was never actually being brought up with an IP address at all, independent of mDNS — but the core
   discovery blocker survived the fix anyway, now with much stronger negative evidence.** Checking
   `enx0edbea4a2cc0`'s live state directly (`ip addr show`) found it carrying **no address of any kind, not
   even a link-local IPv6 one** — unusual, since the kernel normally self-assigns `fe80::...` the instant an
   interface is up, independent of DHCP. Root cause, found via `nmcli -f all device show`: NetworkManager
   correctly detects the device (`GENERAL.DRIVER: ipheth`, `GENERAL.PRODUCT: iPhone 5/5C/5S/6/SE/7/8/X/XR`)
   but had **`GENERAL.AUTOCONNECT: no`** and no connection profile at all — it brought the link layer up
   (carrier detected) but never actually configured any IP, leaving the interface in a state where avahi (or
   anything else) had no functioning network layer to run mDNS over in the first place. Fixed, with the
   founder's help via `!`: `nmcli connection add type ethernet ifname enx0edbea4a2cc0 con-name iphone-usb
   ipv6.method auto ipv4.method auto connection.autoconnect yes`, then `nmcli connection up iphone-usb`.
   Confirmed working: the interface now shows a real IPv4 (`172.20.10.3/28`, DHCP-assigned by the device
   itself, Personal-Hotspot-style) and a real IPv6 link-local address, with `nmcli device status` reporting
   `connected` via the new profile — a genuine, real fix to a genuine, real bug in the host's own network
   setup, independent of anything Apple-side.

   **The core blocker did not go away.** `sudo pymobiledevice3 remote start-tunnel` immediately afterward
   failed identically: "No tunnel services discovered" ×2, then "Device is not connected." `avahi-browse -a -t`
   still shows zero advertisements from the interface. To rule out "maybe avahi specifically has a stale-state
   bug and just needs to notice the now-valid interface," installed Python's `zeroconf` library (into the
   existing `pymobiledevice3` venv, `pip install zeroconf` — no root needed) as a **second, fully independent**
   mDNS client implementation, sharing no code with avahi. Browsing generically
   (`_services._dns-sd._udp.local.`) over the interface's new IPv4 address: nothing. Browsing the specific,
   named Apple remote-pairing service types directly (`_remotepairing._tcp`, `_apple-mobdev2._tcp`,
   `_companion-link._tcp`, `_rpmac._tcp`) across *all* interfaces, bypassing meta-discovery entirely: still
   nothing, from any of the four.

   **Updated conclusion:** two independent mDNS client implementations, querying both generically and via the
   exact named service types, over an interface now confirmed to have a fully valid, working IP configuration
   on both IPv4 and IPv6, both find *zero* evidence the device is advertising anything at all on this link.
   This rules out "the Linux host's mDNS tooling is broken/misconfigured" as the explanation — it wasn't,
   avahi's config was always fine, and the one real host-side bug found (missing IP) is now fixed and
   confirmed not to have been the (sole) cause either. What remains is either: the device genuinely does not
   advertise these services over USB at all on this iOS version (Wi-Fi-only, as speculated previously, now on
   firmer footing given how thoroughly USB has now been tested) or advertises them in a way that isn't
   standard multicast DNS (e.g., some other framing over the same physical link that neither avahi nor
   `zeroconf` would recognize). Next genuinely new step, if this is worth further overnight-scale effort: try
   from a network where the device's Wi-Fi is on the same LAN as a host machine, sidestepping USB entirely, or
   pull the actual mDNS packets seen on the wire (needs `tcpdump`/root, not yet attempted) to settle definitively
   whether the device is silent or just speaking something unrecognized.

   **2026-08-09, the tunnel blocker is genuinely fixed — found via exactly that packet capture.** With the
   founder's direct help running privileged commands via `!`, installed `tcpdump` and captured the interface
   during a real `sudo pymobiledevice3 remote start-tunnel` attempt. The capture showed the host correctly
   sending the right mDNS query — `PTR? _remoted._tcp.local.` — on both IPv4 (`224.0.0.251`) and IPv6
   (`ff02::fb`) multicast, three times, exactly matching the CLI's "trying again ×2, then fail" log pattern —
   and confirmed the host's own mDNS stack works fine in general (the same capture shows it successfully
   querying unrelated services like `_ipp`/`_smb` moments earlier). **Zero response from the phone, ever.**
   This definitively closed off every remaining "the Linux host's mDNS tooling is broken" theory — it wasn't,
   and a real, separate host-side bug (the USB interface carrying no IP address at all, root-caused via
   `nmcli` to `AUTOCONNECT: no` and no connection profile, fixed with a proper `nmcli connection add`) had
   already been found and fixed earlier the same night without changing this specific symptom.

   The real fix: `pymobiledevice3 lockdown remotepairing --pair`. Per its own `--help` text: *"performs
   RemotePairing pair-setup when the device is not already paired... runs over the already-trusted lockdownd
   (USB) transport, pairing is promptless — no Trust dialog is shown — and it writes the RemotePairing pair
   record used by `pymobiledevice3 remote start-tunnel`, letting you bootstrap that record over USB without
   any on-device interaction."* This is the CLI-native equivalent of the step Xcode's "Devices and Simulators"
   window normally performs (silently, the first time it sees a device) — and since this project's entire iOS
   pipeline has never once opened a real Xcode Devices window against this phone (every device interaction all
   week has gone through `pymobiledevice3` directly), that pairing record had simply never been created. Ran
   it once; it returned a full, real device handshake (confirmed `DeveloperModeStatus: 1`, real hardware
   info). Immediately afterward, `pymobiledevice3 remote browse` — which had returned `{"usb": [], "wifi": []}`
   every single time for five-plus days — returned five real, reachable addresses for the device. `sudo
   pymobiledevice3 remote start-tunnel --connection-type wifi` (the phone answers the RemotePairing protocol
   over the *Wi-Fi* address `10.0.0.126`, not USB — consistent with the standing "maybe it's Wi-Fi-only"
   suspicion from earlier in this file) then produced, for the first time in this entire investigation, a real
   working RemoteXPC tunnel: `Interface: tun0`, a real RSD address and port, immediately confirmed live via
   `pymobiledevice3 developer dvt sysmon process single --rsd ... -f name=AuraKeyboard`, which returned real,
   current process stats for the live `AuraKeyboard` process (pid 3930, 18MB resident — nowhere near any
   jetsam threshold, consistent with earlier findings).

   **What this unlocks, confirmed working:** `developer dvt` process/display introspection (tested:
   `sysmon process single`, `core-device get-display-info`, both returned real live data), and almost
   certainly the rest of the `developer`/`core-device` command family this file has referenced as blocked all
   week. **What remains blocked, and is now a separate, narrower problem:** full interactive LLDB. The
   `debugserver start-server`/`lldb` handshake itself works at the raw protocol level — a minimal hand-rolled
   Python `qSupported` query over a raw socket got a real, correct response from the device's actual
   debugserver — but `lldb`'s own `process connect`/`gdb-remote` commands hang indefinitely past that point,
   **identically for both the open-source `lldb-19` (installed locally via apt) and Apple's own Xcode-16.2
   `lldb`** (reached by SSH-reverse-forwarding the tunnel's port to the VM, `ssh -R
   "PORT:[RSD-ADDR]:PORT" aura-mac`, then invoking `/Applications/Xcode-16.2.0.app/.../lldb` there directly).
   Ruling out "which lldb build" as the variable narrows it to something in the platform/DeviceSupport
   negotiation itself — `platform select remote-ios` reports `SDK Path: error: unable to locate SDK` even on
   the real Xcode install, and the most likely explanation is the same Xcode-16.2/iOS-26.5 SDK gap already
   documented elsewhere in this file: `lldb` normally wants to locate cached "DeviceSupport" files matching
   the connected device's exact OS build before completing a full symboled attach, and Xcode 16.2 (iOS 18.2
   SDK) predates iOS 26 entirely, so no such files exist locally to find. Not resolved tonight — but now a
   much narrower, better-characterized problem than "the whole tunnel is unreachable," and one with a real,
   working raw-protocol fallback already demonstrated if a custom minimal debug client is ever worth building.

   **Also confirmed, cleanly, while this tunnel was live:** the real-input-injection primitive
   (`developer core-device universal-hid-service tap`) is blocked by a genuine, hard iOS-version gate —
   `CoreDeviceError: "Remote control requires iOS 27.0 or later on this device"` — not by pairing/tunnel
   quality, closing off any remaining hope that better pairing would also unlock automated on-device testing.

   **2026-08-09, DeviceSupport hunt closed out — no download exists, and it doesn't matter.** Chased whether a
   community mirror could supply the missing iOS 26.5 DeviceSupport files (see above — Xcode 16.2 has no
   `~/Library/Developer/Xcode/iOS DeviceSupport/` directory at all, 8 major versions behind). `iGhibli/iOS-
   DeviceSupport` is stale (`pushedAt: 2023-06-09`, no iOS 26). `daydreamboy/iOS-DeviceSupport` looked
   promising (pushed 2026-07-20, its README's version table lists a `26.5.1 (23F81) arm64e` entry — close to
   but not an exact match for this device's real build, `23F77`), but checking the actual repo contents
   (`gh api repos/daydreamboy/iOS-DeviceSupport/contents/`) shows only two directories: `dsc_extractor` and
   `dyld` — no releases (`gh api .../releases` → `[]`), no Git LFS (`.gitattributes` → 404). The README's table
   is a personal log of builds the author has extracted for their own use, not a file listing — this repo is
   the *extraction tool*, not a source of pre-built DeviceSupport folders. The only way to get real DeviceSupport
   for iOS 26.5 is to run that tool against this device's own `dyld_shared_cache`, which is itself a whole
   separate side-project (pull the multi-GB shared cache off the device, run `dsc_extractor` against it, hand-
   assemble the versioned folder Xcode expects) — not attempted, since it's a lot of new work in service of a
   secondary goal (full LLDB) when the primary goal (KNOWN-12's root cause) is already solidly answered.
   Dropping this thread here rather than sinking more of tonight into it.

   **Correction on reflection: this is not actually a fresh angle.** `developer dvt oslog` (DVT/RemoteXPC-based)
   was briefly considered as a next step, but this file's own history (search `pymobiledevice3 syslog live`
   above) shows a *different*, simpler, non-DVT syslog relay has already been used exhaustively across this
   entire investigation — 15,000+ lines in one capture alone (2026-08-07 entry above), plus the large number of
   named captures already sitting in scratch (`urgent_syslog_*` at 211 MB, `superview_syslog_*`,
   `transparent_syslog_*`, `alternating_syslog_*`, `syskb_syslog_*`, and others) from experiments run earlier
   today and on prior days. That existing work is exactly what already surfaced the two concrete log lines
   naming the hosting mechanism (`"Starting connection listener with name
   com.jasperdeen.aura.keyboard.viewservice"`, `"Received request to create view controller: ...
   AuraKeyboard.AuraKeyboardController"`) and, combined with reverse-engineered headers, named the actual
   private method moving the size across the process boundary:
   `__viewServicePopoverDidChangeContentSize:animated:fenceSendRight:withReplyHandler:`, into a host-side
   `_UISizeTrackingView`. Root cause is not just theorized here — it's named, down to the selector, and
   independently confirmed by direct screenshot evidence (see the entry directly above this one). A fresh
   `oslog` capture over the new DVT tunnel would very likely just re-observe the same mechanism by a
   differently-plumbed path, not add new causal information — this file already has that. Not worth spending
   more of the now-working tunnel's novelty on for KNOWN-12's root cause specifically; it stays a good tool
   to have banked for whatever comes after this bug.

   **(b):** before writing any code, re-verified the actual `view`/`inputView` relationship for a keyboard
   *extension* specifically (as opposed to an app's own custom `inputView` on a text field, a different API
   use-case entirely) against real source, not assumption — `apsun/Stickerboard` (a real, shipping keyboard
   extension) never touches `self.inputView` at all, builds everything on `self.view`. `rileytestut/Clip`
   touches `self.inputView` defensively (`?`-optional-chained) but its *height* mechanism still lives on
   `self.view`. This corrects last night's framing: `AuraInputView` being "unused" was never simply a TODO
   left unfinished — the pattern it assumed (manually construct and install a custom `UIInputView`) isn't
   what real extensions actually do. Downgraded confidence accordingly before testing anything.

   Two small, independent, low-risk changes were made instead of the originally-planned bigger swing:
   1. **The separate, real key-click-audio bug** (`README.md`'s known-gaps table — clicks wired but silent).
      Root cause found precisely: `AuraInputView` (a `UIInputView` subclass adopting
      `UIInputViewAudioFeedback`) was never installed anywhere, so its conformance had zero effect — dead
      code. First fix attempt put the conformance on `AuraKeyboardController` itself (compiled fine). Further
      research surfaced real counter-evidence before shipping it: `lime-ime/limeime`'s own `KeyboardView` (a
      plain `UIView` *subview*, structurally identical to Aura's own `KeyboardView`) adopts
      `UIInputViewAudioFeedback` directly, not its controller — a real, shipped keyboard doing it differently
      from the first attempt. Moved the conformance to Aura's `KeyboardView` to match. **Tested on-device:
      still silent** — haptics now fire (`UIImpactFeedbackGenerator`/`UISelectionFeedbackGenerator`, a
      separate code path from `UIInputViewAudioFeedback`, unaffected by this change either way — the founder
      noticing haptics "for the first time" is most likely just the Settings toggle being enabled for the
      first time, not anything this pass changed), but `UIDevice.playInputClick()` still produces no audible
      sound. **Still unresolved** — neither of the two real-world patterns found produced sound for this
      codebase; deprioritized below KNOWN-12 itself, worth a dedicated look later rather than more guessing
      now.
   2. **A read-only diagnostic logging whether `self.inputView` is non-nil in this codebase's actual runtime**
      (gated no-op otherwise; `useInputViewAllowsSelfSizing` stayed `false`, so nothing was ever set on it).
      **This alone measurably made KNOWN-12 worse, confirmed by data, not just impression.** Founder's report
      after testing: no switch-back/disappearing (no regression of *that* kind), key-click sound still
      silent, but "the height on the second keyboard opening is higher than it was previously... almost all
      the way to the top of the screen." The capture confirms this precisely: **2902 extreme + 1241 large
      `frameMonitor` divergence samples, zero medium, zero small, zero matches** — every single sample this
      severe, versus the same morning's earlier baseline test where only ~8% of samples were "extreme." The
      self-healing "system re-added its own constraint" counter fired **87 times across only 8 appearances**
      — roughly 4x any rate seen in this entire investigation. **Reverted immediately.** Leading theory, not
      yet proven: merely *reading* `self.inputView` this early (`viewDidLoad`) may force iOS to lazily attach
      its own internal input-view machinery earlier than it otherwise would — ahead of, and interfering with,
      this file's carefully-timed deferred height-constraint install (`installOrRefreshHeightConstraint`'s
      whole design depends on precise ordering relative to iOS's own transient constraint). This is now a
      documented, real hazard for any future attempt at this lever, not a neutral "just check first" step —
      **even read-only access to `self.inputView` is not safe to assume is free.** Re-verified clean-rebuilt,
      `strings`-confirmed absent from the binary, reinstalled — device is back on the confirmed-stable
      baseline as of this revert.

   **Net effect of tonight's (b) attempt:** genuinely tested, genuinely reverted, and produced one real
   finding worth keeping (`self.inputView` access itself is hazardous, not just `allowsSelfSizing`) even
   though it didn't fix anything. The `allowsSelfSizing` half of the original plan was never actually tested
   — the regression from the read-only check alone was reason enough to stop and revert before reaching it.
   If this lever is revisited, the read/write split needs to be tested in far greater isolation than this
   attempt — e.g. reading `self.inputView` for the first time only inside the same deferred run-loop turn
   `installOrRefreshHeightConstraint` already uses, not unconditionally in `viewDidLoad`.

**2026-08-09, the single most decisive diagnostic result of the entire investigation: the container is not
fighting a losing constraint battle — it is correctly, faithfully filling a window that is itself the wrong
size.** Two real, well-evidenced fixes landed and tested negative first (see the two entries above this one):
active-instance gating (modeled on `getdictus/dictus-ios`'s actual confirmed fix for an outwardly identical
symptom — real, concurrent leaked instances were found and reproduced in this codebase's own capture data,
gating implemented and confirmed working via its own log line firing, `[height] installHeightConstraint:
skipped (stale instance)` — but the core symptom was unchanged); and moving `frameMonitor`'s start point from
`viewDidAppear` to `viewWillAppear` (per an adversarial re-read of this whole investigation's methodology,
which correctly identified that starting the monitor after the presentation transition completes could
structurally miss the sub-second "wrong-then-settles" window every external source describes — even sampling
every 100ms from the earliest possible point, `matches` never fired once, ruling that specific theory out
too).

With both of those genuinely tested and ruled out, `frameMonitor`'s bucket resolution was sharpened from 6
coarse buckets to 25pt-wide ones (0–500+), plus four targeted hypothesis checks logging (as static strings,
PG008-compliant) whether the actual rendered height matches something specific and nameable: full screen
height, 2× the requested height, screen-minus-requested, or **the extension's own hosting window's height**.

The very next capture, triggered by the founder reporting the keyboard reverting to iOS almost instantly (a
false alarm this specific time — investigated via crash `ls`, an unfiltered 276k-line syslog sweep showing
zero `AuraKeyboard` activity at all for that one attempt, and confirming Aura was still enabled in Settings;
most likely a transient extension-registration hiccup after the night's many rapid reinstalls, not a code
regression — a retest immediately after produced normal launch and logging again), gave a completely
unambiguous result: **`frameMonitor: +500 or more` and `hypothesis: matches own window height` fired together
on 100% of samples, every single one, for the whole appearance** — not intermittently, not alongside other
buckets, every sample simultaneously in the most extreme bucket and matching the window-height hypothesis.

**What this actually establishes:** `view` is not losing a priority fight against a competing constraint on
itself. It is correctly, unremarkably doing exactly what a plain `UIView` with the default
`translatesAutoresizingMaskIntoConstraints = true` does — tracking the size of whatever it's placed inside.
`superview: matches us` (present in every capture since that diagnostic was added) already hinted at this;
`hypothesis: matches own window height` confirms it precisely, one level further up the chain than "superview"
alone could. The actual defect is not inside `AuraKeyboardController`'s constraint graph at all — it's that
the **window** the extension's view has been placed into is itself given the wrong size by the host/private
XPC layer, and everything below that window (superview, `view`, and by extension anything `view` stretches to
fill) faithfully, correctly propagates that wrong size downward. This is the cleanest confirmation yet of the
2026-08-07 "private XPC channel, architecturally outside Auto Layout" theory — not just consistent with it,
but pointing at the exact layer (the window) where the bad value first enters this process's view hierarchy.

**Why every constraint-based strategy tried (six-plus, now including tonight's two) was doomed by
construction, not by an implementation mistake in any one of them:** every one of them changed something on
`view` or a subview of `view`. None of them could have mattered, because `view`'s effective height was never
actually being decided by anything in that graph — TAMIC on the root view means an autoresizing-mask-derived
constraint (which behaves like a very-high-priority, invisible-to-`view.constraints`-introspection height
tie to the superview) is very plausibly winning against our explicit constraint on `view` unconditionally,
regardless of what priority we pick, because it's not competing with our constraint on equal terms the way
two ordinary `NSLayoutConstraint`s do — and even if it were removed, the superview and the window above it
are still the wrong size regardless of anything at or below `view`.

**The one lever this newly and precisely implicates, not yet tried on the root `view` specifically:**
`view.translatesAutoresizingMaskIntoConstraints = false`, paired with a *complete* replacement constraint set
(top, leading, trailing — not just height) installed once. This is meaningfully different from every previous
TAMIC attempt in this file: the 2026-08-06 attempt that touched `view`'s TAMIC removed the autoresizing mask
but never replaced it with leading/trailing/top constraints, leaving `view` under-positioned — very plausibly
why it broke touch-input registration, not because disabling TAMIC on the root view is inherently unsafe. Both
2026-08-07 TAMIC attempts touched only the *inner* `keyboardView`, never the root `view` itself. No attempt
this entire investigation has combined "root view, TAMIC off, complete constraint set" — and tonight's window-
height finding is the first evidence that specifically implicates the root view's autoresizing-mask behavior,
not just its constraint priority, as the mechanism worth targeting next. Still expect this to only change
whether `view` is *forced* to match its oversized superview/window — it will not by itself fix the window
being the wrong size in the first place, which remains outside this process's control. The realistic best
case is that `view` stops slaving to the window and instead holds at its own explicitly-requested height
regardless of what the window does — cosmetically the "gap above the keys, not keys covering the screen"
outcome already shipped for `keyboardView`, one layer further out. The realistic risk, given this file's own
history, is a third distinct failure mode neither of the first two TAMIC attempts hit — approach with the same
caution: single-variable, `crash ls` and the full diagnostic set checked immediately after, not combined with
any other pending experiment.

**2026-08-09, the decisive experiment: the window's height is not influenced by anything this extension
declares — confirmed directly, not inferred.** Before touching the root `view`'s Auto Layout at all, a
read-only diagnostic (`logSuperviewTiming`, gated to only ever read, never write) found precisely when
`view.superview` becomes available: **absent at `viewDidLoad`, present by `viewWillAppear`, every single time
(3/3, then 7/7 in a second capture)** — meaning any future attempt to pin `view` to its superview must do so
in `viewWillAppear` or later, never `viewDidLoad`. This one fact very plausibly explains why the 2026-08-06
attempt at exactly this broke touch input: it set `translatesAutoresizingMaskIntoConstraints = false` in
`viewDidLoad`, before any superview existed to pin to, leaving `view` with no valid position at all.

With that groundwork laid, a much sharper test was run first, before spending the risk budget on a third TAMIC
attempt: `useAlternatingHeightTest`, a toggle that requests two wildly different fixed heights (300pt and
700pt) on alternating appearances, instead of the normal content-derived value — turning "0% match, cause
unknown" into a directly falsifiable question. Founder's own report after testing: **"it looks the same to me
as it always has before... I don't see any screen where it is 'too short', it's always too tall."** The
capture confirms this precisely: across 984 samples,

- **`matches PREVIOUS appearance's requested height`: 0.** Rules out "iOS remembers and reapplies the prior
  request" (the leading external-research hypothesis going into this test, drawn from `lime-ime/limeime`,
  `getdictus/dictus-ios#137`, and `yuryu/ipa-keyboard-ios#203`) as the mechanism here.
- **`matches THIS appearance's requested height`: 0.** Rules out any residual "just losing a priority fight but
  still influenced by the value" reading.
- **`matches own window height`: 1003/1003 — every single sample.** Unchanged from the two prior captures that
  found this before the alternating-request variable was introduced.
- The `frameMonitor` bucket distribution itself flipped in exactly the way this predicts: mostly "shorter than
  requested" this run (545 far-shorter + 433 shorter), the *opposite* of every previous capture's "too tall"
  pattern — because half the appearances requested 700pt, an unusually large number the real window plainly
  never grew to match.

**What this establishes, stated as plainly as the evidence supports:** the window's height is computed
independently of anything `AuraKeyboardController` declares — not weighted by it, not averaged with it, not
occasionally overridden by it. Whatever decides the number is entirely upstream, in the host-mediated private
XPC layer already implicated by the 2026-08-07 architecture research. The value is **not** static across
appearances either — `vs previous appearance: increased/decreased, large` still fired in this same capture —
so it isn't a single fixed constant being reapplied; it fluctuates on its own, for reasons this process cannot
observe or influence, consistent with genuine timing/negotiation nondeterminism in that private channel rather
than a discoverable cache of any specific value (this app's own, or a stale one from an earlier build).

**Practical implication for what's left to try:** every remaining constraint-based lever in this file —
including the still-untried, now-safely-timed root-`view` TAMIC attempt described just above — can only ever
change whether `view` chooses to *follow* the window's (wrong, externally-determined) size or *hold firm*
against it. None of them can fix the window's size itself, which this experiment now shows conclusively is out
of reach from inside this process. The root-`view` TAMIC attempt is therefore still worth trying — "holds firm
instead of stretching" would very plausibly turn "keys covering the screen" into "a gap below the keys,"
mirroring what the `keyboardView` clamp already achieved one layer in — but it should be understood going in as
a mitigation for the visual symptom, not a fix for the underlying cause. A second, independent mitigation angle
this finding opens up, not yet explored: if `view` cannot be made the right *size*, its excess area could be
made visually inert instead — e.g. transparent above/around the actual key content rather than painted with
the keyboard's background color — so an oversized window reads as "a bit of extra space" rather than "a big
gray box is broken." Neither has been attempted; both are recorded here as the concrete next candidates.

Reverted `useAlternatingHeightTest` to `false` immediately after this result, per this file's own standing
rule; rebuilt, re-verified the revert took effect from source (not just trusting `strings`, which — noted for
whoever reads this next — did not show the toggle's own dead-branch string literals on this occasion, unlike
every previous toggle revert in this file; the source-level check confirmed the revert regardless), reinstalled.
Device is back on normal content-driven height behavior.

**2026-08-09, further diagnostics ruled out one settings-based lead and turned up nothing new; a real
mitigation shipped instead of another root-cause attempt.**

A device/system-settings checklist (Display Zoom, One-Handed Keyboard, Text Size, Reachability,
AssistiveTouch — none previously checked this whole investigation) found exactly one anomaly: **Reachability
enabled**, everything else standard/off. Founder tested with it disabled — **no change, bug identical.**
Reachability ruled out. Separate research into Reachability's actual mechanism (before the founder's own
on/off test came back negative) independently concluded it was mechanistically unlikely to matter regardless:
Reachability applies a transform to the *host app's own* window, a structurally separate object from the
keyboard extension's own hosting window (per this investigation's own `_UIRemoteViewController` research) —
consistent with the negative on-device result.

A new hypothesis check compared the actual rendered height against real, device-specific system-keyboard
height constants (sourced from `signalapp/Signal-iOS`'s own shipped, on-device-measured values — 335pt for
this device's class) — shipped, not yet independently confirmed to have fired or not on a fresh capture at
time of writing.

The founder also described the visible transition precisely for the first time: **"appears in its previous
state for about a quarter to half a second before instantly jumping upwards."** Checked against already-
captured data (a single appearance held continuously open for 108 seconds, zero bucket change the entire
time): the wrong value is present from the very first poll (~120ms after `viewWillAppear`) and never changes
again for the rest of that appearance. The most parsimonious read, not provable further without a debugger:
the window is very likely already committed to its (wrong) final size before the visible presentation
animation even starts, and what reads as "looks right, then jumps" is most likely the perceptual experience of
watching a standard ~250ms system slide-up-reveal complete and expose an already-wrong resting state — not a
genuine two-stage, mid-appearance resize. Consistent with, not contradicted by, every measurement taken so far.

A further broad sweep (window level/z-order/entitlement misconfiguration, Family Controls' potential
influence on sibling extensions, window/view recycling across unrelated extension types) found nothing new:
Aura's own `AuraKeyboard-Info.plist`/entitlements are minimal and standard (nothing to misconfigure), Family
Controls entitlements are enforced per-signed-binary and structurally cannot leak to a sibling extension's
process, and cross-extension-type window recycling remains genuinely unconfirmed either way — Apple's own
official documentation set (separately checked directly, not scraped) does not address any of these for
`UIInputViewController` specifically, which is itself informative: these are not answered anywhere in Apple's
public developer documentation, consistent with this bug living outside any publicly documented surface.

**What did ship: a real visual mitigation, not a root-cause fix, since the root cause is now proven (see the
alternating-height experiment above) to be outside this process's reach.** `AuraKeyboardController.view`'s
background changed from an opaque `theme.keyboardBackground` to `.clear`. `KeyboardView` and `SuggestionBarView`
previously relied entirely on `view`'s background showing through them (both were themselves `.clear`) — both
now paint their own real content area opaque directly, in `init` and in their `setTheme`/`applyTheme` methods
(`ReflectCardView` already had its own independent background, unaffected). The net effect: when the window is
oversized, the gap between the top band and the key grid is now genuinely transparent instead of a visible
colored box — the same "cosmetically imperfect but not obviously broken" outcome already shipped for
`keyboardView`'s own clamp-and-bottom-anchor fix, one layer further out, using only ordinary, safe,
non-private UIKit background-color mechanics.

**Deliberately not done in this same pass:** a `hitTest(_:with:)` override to make the now-transparent gap
region non-interactive. This would require subclassing `UIView` and assigning it via `loadView()` (`view` is
currently the plain default `UIView` `UIViewController` provides) — the same category of change
(`translatesAutoresizingMaskIntoConstraints`/root-`view`-replacement) that has already caused one real
regression in this file's history when done without full care. Reasoned to very likely be low-risk even
unaddressed — the transparent gap has no gesture recognizers attached, so a stray touch there most likely does
nothing today — but kept as an explicit, separate, single-variable follow-up rather than bundled into this
change, consistent with this file's established practice.

**2026-08-09, the transparent-background mitigation tested on-device — the first *direct visual* confirmation
this investigation has of where the wrong pixels actually come from, via two real screenshots (Safari, 2:03
and 2:08, five minutes apart, same session) rather than inferred from log data.**

Confirmed visually, not just in diagnostics: the container is genuinely taller in the second screenshot than
the first — Safari's own address bar had to shift up near the top of the screen to make room, versus sitting
comfortably below it minutes earlier. The suggestion bar (`SuggestionBarView`, showing the Full-Access-off
upsell text) stayed a fixed height in both, and the key rows (`KeyboardView`) stayed pinned to the same
absolute position at the screen's bottom in both — both consistent with their existing clamps. The *only*
thing that visibly changed between the two shots was the gap between them growing taller, which mathematically
can only mean one thing changed: `view.bounds.height` itself, growing between appearances, exactly as every
diagnostic capture all night has shown — now confirmed with the founder's own eyes on the founder's own device,
not just a log line.

**The transparency mitigation did not achieve its visual goal, and precisely how it failed is itself decisive
new evidence.** The gap in both screenshots is still a flat, fully opaque, neutral gray — after `view`'s own
background was set to `.clear` and nothing else in Aura's code paints that region. Critically, that gray is a
visibly *different, lighter* shade than `suggestionBar`'s own dark background strip directly above it, and it
shows no hint of Safari's own pink/white/purple diagonal wallpaper pattern, which is clearly visible elsewhere
on the same screen (above the keyboard extension's area entirely) and would be expected to continue seamlessly
through a genuinely transparent gap if `view.backgroundColor = .clear` reached all the way through to Safari's
own content.

**Conclusion: there is a separate, opaque, system-owned view rendering behind/around Aura's own content, which
this process cannot reach, recolor, or make transparent from inside the extension.** This is almost certainly
`_UISizeTrackingView` itself (the private, host-side class from the `_UIRemoteViewController`/ViewService
hosting mechanism already identified via reverse-engineered headers earlier in this investigation) — the
actual container the private XPC channel resizes, sitting one layer further out than anything `view.clear`
can touch, with its own default backdrop fill showing through whenever the extension's own content doesn't
fill the whole tracked area. This is the first time this investigation has *seen* rather than *inferred* the
boundary between what Aura's process draws and what the host/system draws — direct confirmation, not another
layer of theory, that the six-plus already-failed constraint strategies were never going to work, for the same
underlying reason the transparency mitigation didn't fully work either: none of them can reach past this
boundary.

**Left in place regardless** — the transparency change is harmless even though it didn't achieve full
invisibility (it's still strictly better than an opaque, unmistakably-Aura-colored box, since the gap now at
least renders as a neutral system gray rather than something visibly styled by the app) and cost nothing to
keep.

**2026-08-09, the founder was clear: this has to actually be fixed, the keyboard is unusable on iOS as-is —
implemented the one lever the window-height finding precisely implicates, not yet on-device tested.**

Root cause (the window's size, decided by the host-mediated private XPC layer) is confirmed out of this
process's reach — that part is not going to change. But "fixed" doesn't have to mean "the window is the right
size"; it can mean "the keyboard is fully usable regardless of what the window does," which is a real,
reachable target: if `view` can be made to hold its own correct height instead of stretching to match the
oversized window, the practical result is the same class of outcome Gboard already demonstrates on this exact
device (see the ruled-out table: "Gboard on the same device shows only a tiny, harmless cosmetic sliver, not
this bug") — a keyboard that works, with at most a harmless gap that belongs to the system, not to Aura.

Implemented `installRootViewPositionConstraintsIfNeeded()` in `AuraKeyboardController.swift`, gated by a new
`useRootViewPositionFix` toggle (shipped `true`). This is the lever the 2026-08-09 window-height finding
above named directly and precisely, and — checked carefully against this file's entire history before writing
it — genuinely the one thing never actually tried: every prior constraint experiment (six-plus strategies,
across three days) touched `view`'s or a subview's *height*; none touched `view`'s own
`translatesAutoresizingMaskIntoConstraints`, which is the actual mechanism tying `view` to its superview's
size in the first place (an autoresizing-mask-derived constraint, invisible to `view.constraints`
introspection, that behaves like a very-high-priority tie no ordinary `NSLayoutConstraint` on our side was
ever really competing with on equal terms). The fix: disable TAMIC on `view`, replace it with an explicit
top+leading+trailing pin to `view.superview` — **deliberately no bottom pin**, since that would just
reintroduce the stretch-to-fill this exists to remove — leaving `view`'s height decided solely by the
existing `heightConstraint`. Correct timing this time, unlike the 2026-08-06 attempt at a related-but-
incomplete version of this (which is the leading suspect for why that one broke touch-input registration —
it removed the autoresizing mask without any replacement position constraints, and did it in `viewDidLoad`,
before `logSuperviewTiming` had proven a superview even exists yet): this installs in `viewWillAppear`
(confirmed by that same diagnostic, 10/10 across two captures, to be the first point `view.superview` is
reliably non-nil), with an idempotent, superview-identity-checked backstop call in `viewDidLayoutSubviews` in
case that timing is ever wrong for some appearance this file hasn't seen yet.

Expected best case: `view` stops slaving to the window's height and holds at its own requested size — keys
and suggestion bar render at the correct height every time, and whatever excess the window still has (the
private layer is still free to oversize it) ends up *outside* `view` entirely, in the superview's own space
below it, which the transparency-mitigation research above already established renders as a neutral system
backdrop rather than anything this process paints. That would be a real, complete fix for usability — not for
the window's size, which stays outside this process's reach permanently, but that was never actually the
founder's requirement; "usable" is.

**Shipped through this file's full verification pipeline, not trusted on `BUILD SUCCEEDED` alone:** `rm -rf
/tmp/aura-device` on the VM, triggered `~/build.command` via `open` (never a bare SSH build), polled
`/tmp/aura-build.log` for `BUILD SUCCEEDED`, then `strings` on the actual freshly-built
`AuraKeyboard.debug.dylib` confirmed both new log lines (`rootViewPosition: skipped (no superview yet)`,
`rootViewPosition: installed`) are really present in this binary — not a stale incremental build reporting
success without the change. `tar`'d the `.app` back to Linux (not `scp`/`rsync`, per this file's own standing
note on why), installed via `pymobiledevice3 apps install`. A background `pymobiledevice3 syslog live
--process-name AuraKeyboard` capture is running, timestamped path in this session's scratch directory
(`rootviewfix_syslog_path.txt`), and `crash ls` was checked immediately before install as this test's crash
baseline (all pre-existing reports, nothing from today yet).

**Not yet observed on-device** — needs a human physically opening the keyboard, since real touch/input
injection remains blocked by the hard iOS 27+ gate documented earlier in this file, and simulated taps aren't
available. **What to check, in this order, given this specific change's real history of breaking things a
less careful version of it already broke once:** (1) does every key on the keyboard still register touches at
all — the single highest-priority check, given exactly this category of change broke exactly that on
2026-08-06; (2) does the container still render and stay on screen through several dismiss/reopen cycles,
rather than falling back to the system keyboard; (3) is the growing internal gap between the suggestion bar
and the key grid gone; (4) if the window is still oversized, does the excess now show up as space below/around
the keyboard rather than as a gap the keys are stretched across. `useRootViewPositionFix = false` reverts
instantly to the previous (fully-TAMIC, stretch-to-fill) behavior if anything here regresses — this file's
established practice for every KNOWN-12 lever, not a one-way door.

**2026-08-09, on-device result #1: real progress, one anchor-edge mistake, corrected and reshipped.** Founder
tested. **Genuinely new, good result:** every key registers touches, and the keyboard stayed on Aura through
several dismiss/reopen cycles without falling back to the system keyboard — the fix's core mechanism (holding
`view`'s own height instead of stretching to the window) works, and did not repeat the 2026-08-06 regression.

**But wrong edge, confirmed by two founder screenshots (Safari, both light and dark), analyzed directly:** the
keyboard (suggestion bar + key rows, correctly sized) now renders near the *top* of the oversized window
instead of the bottom, with a large solid gray dead zone below it running all the way to the physical bottom
of the screen — visible past the rounded display corners in both shots. Root cause of this specific mistake:
`installRootViewPositionConstraintsIfNeeded()` pinned `view` to `superview.topAnchor`. This file's own
screenshot evidence from earlier the same day (the "direct visual confirmation" entry above) had already
established the window grows by extending its *top* edge upward while its *bottom* edge stays fixed at the
screen's own bottom — so a top-pinned `view` floats wherever the window's (moved-up) top edge happens to be,
nowhere near the screen bottom, which is exactly the founder-reported symptom.

**Fixed and reshipped, same session:** changed the anchor from `superview.topAnchor` to
`superview.bottomAnchor` (leading/trailing unchanged, still no opposing top pin — same reasoning as before,
now applied to the correct edge). This also brings `view`'s own positioning in line with `keyboardView`'s
existing internal bottom-anchoring (`viewDidLayoutSubviews`, 2026-08-07) instead of contradicting it — the two
were fighting for opposite edges before this correction. Any window excess should now land *above* `view`
(between the host app's content and the top of the correctly-positioned keyboard) rather than below it.
Rebuilt clean (`rm -rf /tmp/aura-device` after the source edit, `open ~/build.command`, `BUILD SUCCEEDED`),
`strings`-reverified the same two `rootViewPosition` log lines are present in the freshly-compiled
`.debug.dylib` (this specific edit doesn't change any log string, only the anchor call, so string presence
alone doesn't distinguish old from new build here — the clean `rm -rf` rebuild after the source was already
updated is what actually guarantees this), reinstalled via `pymobiledevice3 apps install`. **Not yet
on-device tested with the corrected edge** — same checklist as before, plus explicitly: does the keyboard now
sit flush against the screen's bottom edge again, with any excess space (if the window is still oversized)
appearing above it instead of below.

**2026-08-09, on-device result #2: the bottom-anchor correction works exactly as predicted — the keyboard is
now genuinely usable, and pixel-level analysis of the founder's own screenshots gives the clearest evidence
yet for the private-view theory.** Founder tested (two more screenshots, Safari, light theme with the pink/
white/purple wallpaper): keyboard flush against the screen's bottom edge, "Turn on Full Access" bar staying
attached directly above the keys with no internal gap, every key working, no fallback across cycles. The
window's remaining excess (still there — this process still cannot touch the window's actual size) now shows
entirely as a solid block *above* the keyboard, between the host app's own content and the top of Aura's
now-correctly-sized `view`.

The founder made a sharp observation from the screenshots alone, unprompted: that gray gap "looks identical"
to the dead zone from the previous (top-anchored) test, suggesting it is Apple's own container color, not
anything Aura paints. **Checked rigorously, not just by eye** — sampled real pixel values from all four
founder screenshots today (`PIL.Image.getpixel`, `/home/jasper/opt/pmd3-venv`'s already-installed Pillow):

- The gap's color in the previous test's dead-zone-*below*-the-keyboard (`IMG_0336`) and this test's gap-
  *above*-the-keyboard (`IMG_0338`) — same wallpaper/lighting context in both — sampled to **RGB (74, 67, 70)**
  and **RGB (75, 67, 70)** respectively: a 1-unit difference, well inside PNG/compression noise, at dozens of
  sample points spanning each region. Same color, different side of `view`, exactly as the founder suspected.
- Cross-checked against every color `KeyboardTheme.swift`'s dark theme actually defines
  (`keyboardBackground: UIColor(white: 0.13)` → (33,33,33), confirmed by direct pixel match on the suggestion-
  bar/key rows in the same screenshots; `primaryKeyBackground: UIColor(white: 0.42)` → (107,107,107), also
  confirmed on the key caps) — **every color this codebase defines is a neutral `white:` value or the blue
  accent; none has the gap's distinct warm/mauve tint** (R noticeably above G, B slightly above G). The gap
  color is not, and cannot be, anything Aura's own theme system produces. Combined with `view.backgroundColor
  = .clear` and the fact that this region sits outside `view`'s own frame entirely under the corrected
  anchor, this is about as close to direct proof as this investigation has had that the fill is coming from
  the private hosting layer's own default, not from this codebase in any form.
- One data point complicates a fully "flat, fixed color" reading, worth recording rather than smoothing over:
  the very first test's dead zone (`IMG_0335`, captured against a plain black Safari background with no
  wallpaper visible) sampled to a neutral **RGB (43, 43, 43)** — not the same warm-toned value. A plausible,
  not-yet-confirmed explanation: if this private backdrop is a translucent/vibrancy material rather than a
  flat opaque fill, it would legitimately render differently depending on what's compositing behind it (a
  pure black backdrop vs. the pink/white/purple wallpaper) while still being the exact same system layer —
  which would explain both the close IMG_0336/IMG_0338 match (same wallpaper behind both) and IMG_0335's
  different value (different backdrop) simultaneously. Recorded as a real, evidence-supported hypothesis, not
  a confirmed mechanism — nothing in this investigation has directly inspected the layer itself to confirm
  translucency one way or the other.

**Where this leaves KNOWN-12, plainly:** the founder's original bar — "the keyboard is unusable, it has to be
usable" — is met. Root cause (a private, host-mediated window-sizing layer, outside this process's reach) has
not changed and will not change without Apple; what changed is that Aura's own content now holds its correct
size and position regardless of what that layer does, so the failure mode has moved from "keys stretched
across a broken-looking, unusably-tall container" to "a cosmetic strip in the system's own default color
above a fully correct keyboard" — the same category of imperfection this file already confirmed Gboard has on
this identical device (see the ruled-out table, "Gboard on the same device shows only a tiny, harmless
cosmetic sliver"). Not yet checked: whether the gap region is interactive (does tapping it do anything
unexpected — it belongs to the superview, outside this process's view hierarchy and thus outside anything
this codebase can hitTest-override even if it wanted to), and whether the gap's size stays bounded or keeps
growing across many more than the two-or-three dismiss/reopen cycles tested so far today. Both worth a founder
check when convenient; neither blocks calling the usability bar met.

**RETRACTED — see the correction at the top of this section.** The founder's next report: left running across
about three dismiss/reopen cycles, the gray area is not bounded — it grows to cover the *entire screen*, at
which point the keyboard cannot be closed or minimized through any normal interaction; recovery requires
force-closing the host app or switching to the system keyboard. This is a hard lockup that makes the keyboard
non-functional, not a cosmetic residue. Everything above about the root-view fix being correct and working
still stands (keys register, correct size, flush to the bottom) — it was the *scope* of the remaining problem
that was underestimated, not the fix itself.

**2026-08-09, comprehensive root-cause research plan — assembled from everything this investigation has
established, for the specific question this file has not yet actually answered: why does the window's excess
*accumulate* across repeated reopens within one live session, rather than landing on an independent value each
time, and why does nothing ever reset it short of killing the connection?**

*Why this is a sharper, different question than "why is the window ever the wrong size,"* which this file has
already answered precisely (a private, host-mediated XPC layer, architecturally outside this process — see
above). This section's own title has said **"ratchets upward"** since it was first opened, before any of the
oscillation data, the alternating-height experiment, or the TAMIC research existed — the founder's new report
is the sharpest, cleanest confirmation yet of that original, simplest framing: a monotonic climb within a
burst of same-session reopens, reset only by a full teardown (app switch or process kill), not the
noisier "lands on an unpredictable value each time" reading that several intermediate diagnostics (the
large/extreme bucket oscillation data) seemed to complicate. Both can be true at once — noisy at the scale of
hours-long captures spanning many app switches, monotonic within one unbroken burst — and the plan below is
written against the burst behavior specifically, since that is what the founder can now reproduce on demand
in about three actions.

**Working hypotheses, ranked by how directly this codebase can test each one:**

- **H1 — Aura's own "self-healing" reinstall loop sends more than one resize request per appearance, and the
  host treats repeated requests as additive rather than as replacing the previous one.**
  `viewDidLayoutSubviews`'s self-healing branch (`"[height] installHeightConstraint: system re-added,
  reinstalled"`) already exists specifically because the system was observed re-adding its own height
  constraint mid-appearance, and current code responds by stripping and reinstalling *again* — every one of
  those reinstalls very plausibly sends a fresh `fenceSendRight`-mediated size message across the private XPC
  channel (per the 2026-08-07 `_UIRemoteViewController`/`__viewServicePopoverDidChangeContentSize:` research).
  If the host's own accounting for "how tall does this extension want to be" is a high-water-mark rather than
  a last-write-wins value — a real, ordinary design choice for a keyboard that's allowed to grow while typing
  but conventionally shouldn't visibly shrink mid-interaction — then a burst of same-appearance resends, each
  one racing a transient value, would ratchet the mark up every appearance and never bring it back down within
  the same live connection. This is the single most directly testable hypothesis with code already in hand: no
  new instrumentation needed, only a single-variable toggle to disable the self-healing branch and see whether
  the 3-reopen lockup still reproduces.
- **H2 — a residual, not-fully-torn-down instance or connection compounds across appearances.** Partially
  addressed already by `activeControllerToken` (guards this codebase's own height-mutation call sites against
  a stale instance acting), but that guard only covers calls *this class* makes — it does not prove the
  underlying `UIInputViewController`/ViewService connection itself is fully torn down between appearances
  rather than reused-and-reconnected, and this file's own research (`getdictus/dictus-ios` #129/#130, cited
  above) found a real, shipping keyboard whose matching symptom traced to exactly this: leaked connections each
  independently contributing to the host's view of the extension's size.
- **H3 — a sub-100ms transient this codebase has never actually observed is what gets latched.** The
  2026-08-09 diagnostics established the wrong value is present from the very first `frameMonitor` poll
  (~120ms after `viewWillAppear`) and never changes for the rest of that appearance — but `frameMonitorTimer`
  is only created in `viewWillAppear` itself, so anything that happens *before* that first poll fires is
  invisible to every measurement this file has ever taken. KeyboardKit's own maintainer (cited above) describes
  a real, widely-reported "three-phase height transition... launches at a short default height, expands to
  full-screen height, then settles" — this project's own polling has never been fast enough to rule out that
  the "expands to full-screen" phase is real here too, momentarily, on every single appearance (even the ones
  that end up looking fine), and that repeated exposure to that transient peak is what a host-side high-water-
  mark (H1's mechanism, different trigger) would be latching against.
- **H4 (lower-confidence, included for completeness) — a genuine, if unlikely, per-process accumulator in
  Aura's own state.** `lastRequestedHeight`/`Self.lastRequestedHeightStatic`/`Self.lastAppearanceSettledHeight`
  are all real `static` mutable state, process-lifetime, by design (documented reasoning above — instance
  churn needs cross-appearance memory to compare against). None of them are ever *added to* in the source as
  currently written — they are always overwritten, never accumulated — so a fresh code read found no
  candidate mechanism here. Listed for completeness and because "the fix was a static variable never being
  reset" is a genuinely common bug class, not because anything found supports it yet.

**Staged plan, cheapest and most-informative first:**

1. **Live syslog capture spanning a full failure repro, no new code.** `pymobiledevice3 syslog live
   --process-name AuraKeyboard` (already proven working this session) during exactly the founder's repro: open
   the keyboard, dismiss, reopen, repeat until the screen is fully gray. Read the capture for what's already
   instrumented and never been read against *this specific failure mode*: the `[height] hypothesis: matches 2x
   requested height` check (already live in `frameMonitorTimer`) is the single highest-value existing signal —
   if it fires consistently as the gray grows, that is close to direct proof of a doubling/compounding
   mechanism, not just "somehow bigger." Also read: `[height] installHeightConstraint: system re-added,
   reinstalled` frequency per appearance (does it fire more than once per appearance, and does the *count*
   grow appearance over appearance — direct evidence for or against H1); `[height] lifecycle: viewDidLoad`
   vs. `deinit` counts across the burst (recheck the leaked-instance hypothesis, H2, with the new root-view fix
   in place — it hasn't been rechecked since this code path changed); `[height] rootViewPosition: installed`
   frequency (does it fire once per appearance as expected, or does `superview` identity change mid-appearance,
   which would itself be new information).
2. **System-wide `developer dvt oslog`, not process-filtered — the one place tonight's tunnel breakthrough
   is actually the right tool, not a redundant one.** Earlier in this file, live `oslog` over the DVT tunnel
   was considered and set aside as *not* a fresh angle for identifying root cause — correctly, since
   `syslog live` had already surfaced the mechanism down to the private selector name. This is a genuinely
   different question: not "what is the mechanism" (answered) but "why does repeated resizing compound
   instead of resetting" (open), and `syslog live --process-name AuraKeyboard` is scoped to Aura's own process
   only — it cannot show whatever the host-side daemon actually managing the ViewService connection
   (SpringBoard, or a dedicated viewServiced-style process) logs about accepting, queuing, or accumulating
   resize requests. An unfiltered system-wide capture, run across the same repro, is the one avenue that could
   show the host's own side of this exchange rather than inferring it from Aura's outbound requests alone.
3. **Single-variable code experiment directly testing H1.** Add a toggle (matching this file's established
   pattern) to disable the self-healing reinstall branch in `viewDidLayoutSubviews` — accept that the system
   may re-add its own height constraint mid-appearance and simply leave it, rather than stripping and
   reinstalling every time it's detected. If the 3-reopen lockup stops reproducing with this alone disabled,
   H1 is confirmed and the fix is precise: reinstall at most once per appearance, never react to the system's
   own re-additions after that.
4. **If 1–3 don't converge on an answer, extend `frameMonitorTimer`'s resolution for H3.** Start a
   high-frequency (`CADisplayLink`, one-frame resolution, not the current 100ms `Timer`) probe for roughly the
   first second of *every* appearance, not just the ones that already look wrong, to directly check for a
   sub-120ms full-screen transient this file's current instrumentation is provably too slow to see.

**Recommended immediate, parallel action — a safety valve, not a root-cause fix, but the severity now
justifies shipping it while research continues rather than after:** `UIInputViewController.advanceToNextInputMode()`
is a real, public, documented API a keyboard extension can call on itself to switch away to the next enabled
keyboard programmatically. A defensive check in `frameMonitorTimer` — if `view.superview`'s height exceeds
some sane multiple of a real keyboard height (e.g. 2–3×) for more than a couple of consecutive polls — calling
this would let Aura extract the founder from the lockup automatically instead of requiring a force-close, with
zero dependency on ever finding root cause. Not yet implemented; flagged here because a user who can get
physically trapped without recourse is a materially worse failure mode than anything else in this file, and is
worth a decision independent of how the research above goes.

**2026-08-09, Stage 1 executed against a real failure repro — direct, non-inferred evidence of where the
compounding actually lives, and it is not reachable from this codebase in any form.**

Two captures were run through an actual reproduction of the lockup (founder repeatedly dismissed/reopened the
keyboard until the screen went fully gray): the proven-reliable `pymobiledevice3 syslog live
--process-name AuraKeyboard` (17 minutes, clean, no gaps), and — the one place this session's tunnel
breakthrough is a genuinely different tool for a genuinely different question, not a redundant one — a
system-wide (unfiltered) `developer dvt oslog` over the same tunnel. The system-wide capture is worth
recording honestly as a partial failure: it crashed 7 minutes in with a real bug in pymobiledevice3's own
message decoder (`AttributeError: 'message' object has no attribute 'name'`, `dvt/__init__.py:564`), matching
the tool's own "not very stable" warning, and missed the back half of the repro entirely. Switched to the
already-proven `syslog live`, unfiltered by process name instead of `--process-name AuraKeyboard`, to get the
same system-wide visibility through the channel that has actually held up all investigation — this is what
produced the result below.

**The finding:** across four separate dismiss/reopen sessions in the failing burst (session UUIDs
`EEDE286B…`, `352C8A3B…`, `03787106…`, `EA729434…`, roughly 5–9 seconds apart), UIKitCore's own `NOTICE`-level
logging shows every single one attaching to the **exact same native object** — `_UIHostedWindow: 0x105908000`
and `_UIViewServiceViewControllerOperator: 0x112254000`, identical addresses, all four times, confirmed via
`grep -oP` deduplication across the whole capture (only one distinct address of each ever appears). Only the
lightweight `_UIViewServiceSessionActivityRecord` wrapper gets a fresh UUID per appearance — the actual hosting
window and its ViewService operator are never deallocated or recreated across the burst. This is `UIKitCore`'s
own private class (`_UIHostedWindow` — a different, more specific name than the `_UISizeTrackingView`/
`_UIRemoteViewController` labels used earlier in this file's architecture research, but the same family of
private ViewService-hosting machinery), logged directly by the system, not inferred from Aura's own
measurements.

**Why this matters more than another hypothesis confirmed:** this capture's own `[height] lifecycle` counts
show **3 fresh `viewDidLoad` calls** in the same window — genuinely new Swift-level `UIInputViewController`
instances each time, not a reused one (`activeControllerToken`'s guard was doing its job; no leaked instance on
Aura's side this run). And it made no difference: the native window was reused regardless of whether Aura's
own object was fresh or not. **This settles H2 in its literal form** (a leaked Swift instance) **while
strongly confirming its underlying spirit** — the persistence lives one level below anything this codebase
constructs, in host-owned, private UIKitCore machinery that Aura's own instance lifecycle has no visibility
into and no influence over, decided before `viewDidLoad` ever runs. Whatever mechanism inside `_UIHostedWindow`
decides to grow rather than reset on each reattach — a high-water-mark that only clears on a full connection
teardown (matching exactly why only an app-switch or force-close has ever been observed to reset this bug, and
a plain dismiss/reopen never does) is the most parsimonious read consistent with every piece of evidence in
this file, but remains this file's best inference, not a confirmed internal mechanism — is Apple's own,
undocumented, and (barring a `strings`/disassembly pass against `UIKitCore` itself, not attempted) not
directly inspectable from here. The raw content-size values themselves are never logged at this level (private
data, consistent with everything else this investigation has found redacted) — only the object identities,
which is exactly what answered the question that mattered.

**What this changes about where to spend further effort:** every remaining hypothesis in this file that
assumed the fix might live inside `AuraKeyboardController.swift` (H1's self-healing-loop theory included — the
same capture logged **zero** self-healing-reinstall events during this run, ruling H1 out directly for this
specific repro) is now working against evidence that the compounding object is outside this process's
compilation unit entirely, persists across whatever Aura's own instances do, and is unreachable by any public
API this investigation has found. This is no longer "we haven't found the lever yet" — it is "the lever, if
one exists, is not in this codebase." Two concrete, non-speculative next actions follow directly from that,
independent of each other:

1. **File Apple Feedback (Feedback Assistant).** This is now a genuine, well-evidenced, reproducible platform
   bug report, not a guess: a third-party keyboard extension's `_UIHostedWindow` fails to reset its content
   size across repeated same-session appearances, growing monotonically until the container consumes the
   entire screen and the extension becomes unrecoverable without a host-app force-close. The exact repro steps
   (dismiss/reopen ~3–4 times in the same text field, same app) and this file's own evidence chain are enough
   to write a credible report; worth attaching the two founder screenshots and this section's summary.
2. **Revisit the safety-valve decision.** It was deferred earlier today specifically to focus on root-causing
   first — that tradeoff was reasonable before this evidence existed. With the compounding object now confirmed
   to live entirely outside this codebase's reach, "keep researching a code fix" and "ship the
   `advanceToNextInputMode()` circuit breaker" are no longer competing uses of the same time; the former may
   have no code-level answer to find at all. Worth asking the founder again with this new information in hand,
   not deciding unilaterally either way.

**Founder's response: not yet on either — keep researching first.** Deferred filing Apple Feedback and
implementing the safety valve; continuing the code-level investigation with that framing explicit going in
(this may genuinely have no answer inside this codebase — proceeding anyway per the founder's own call, not
because the evidence above was wrong).

**2026-08-09, real reverse-engineered headers for the actual classes involved — found via direct lookup, not
inference, and precise enough to add a new, safely-grounded on-device diagnostic.** Dispatched `pi-research`
first (knowledge store, then live research) on `_UIHostedWindow` and `_UIViewServiceViewControllerOperator`
by name — it surfaced a real, promising lead (a dedicated system process, "TextInputHost," that renders
extension keyboards — per `qingralf/iOS26-Runtime-Headers`'s own deepwiki documentation) but could not fetch
the classes' own headers directly (the source it found, limneos.net, hit SSL errors during the scrape).
Followed up with a direct `gh api` lookup against that same repository (`qingralf/iOS26-Runtime-Headers`,
real, "iOS26 runtime headers... generated using RuntimeBrowser for iPhone" against, per its own README, real
device introspection) and found the actual files, not through its truncated `git/trees` listing (56,294
entries returned and still marked `"truncated": true` — GitHub's recursive-tree API cap) but via direct
`contents/<exact-path>` fetches once the right directory (`PrivateFrameworks/UIKitCore.framework/`) was known.

**What the real headers show, each fetched and read in full:**

- **`_UIHostedWindow.h`** — a plain `UIWindow` subclass. No `contentSize`, no cache, no size-tracking property
  of any kind on the class itself — only host-identity/tint/trait-propagation state (`_hostBundleIdentifier`,
  `_hostTintColor`, `_hostTraitCollection`, etc.) and one property that matters: `hostingHandle`, of type
  `_UIHostedWindowHostingHandle *`, `readonly`.
- **`_UIHostedWindowHostingHandle.h`** — `NSObject <NSSecureCoding>`, holding exactly `contextID` (`unsigned
  int`), `pid` (`int`), `rootLayerFrame` (`CGRect`, readonly), `rootLayerTransform` (`CGAffineTransform`,
  readonly). `rootLayerFrame` is the closest thing found in this entire investigation to "the actual number
  Apple thinks this window's frame is" — a real, declared, readable property, not a guess.
- **`_UIViewServiceViewControllerOperator.h`** (16.7 KB, the full class) — confirms the persistence finding
  architecturally, not just from log-address inference: `_hostedWindow` (`_UIHostedWindow *`) is a plain ivar
  on the operator, alongside `_session` (`_UIViewServiceLegacyClientSession *`), `_sessionActivityRecord`
  (`_UIViewServiceSessionActivityRecord *`), and `_sessionIdentifier` (`NSUUID *`) — exactly the objects this
  file's live capture already showed getting fresh UUIDs every reopen while `_hostedWindow` itself never
  changed address. Also present: `__setContentSize:boundingPath:` and `__setContentSize:boundingPath
  :withFence:` (two real, private setter methods — a plausible, more specific candidate for the actual
  size-push path than the more general `__viewServicePopoverDidChangeContentSize:` name found in this file's
  earlier research), and `__hostViewDidMoveToScreenWithFBSDisplayIdentity:newHostingHandleReplyHandler:` — a
  callback whose name implies a *new* `hostingHandle` genuinely can be issued, but only in response to a
  screen/display move, not anything a keyboard extension can trigger through any public API.
- **`_UIViewServiceDummyPopoverController.h`** — a real `UIPopoverController` subclass, confirming where the
  `__viewServicePopoverDidChangeContentSize:` selector name from this file's earlier research actually comes
  from: content-size changes are routed through a compatibility shim built on the old iPad-popover content-size
  API (`setPopoverContentSize:animated:`), not a purpose-built mechanism — legacy plumbing being reused for
  view-service hosting generally, keyboards included.
- **`_UIViewServiceSessionActivityRecord.h`** — holds `_associatedHostedWindows` (an `NSHashTable *`, plural)
  alongside a single `_primaryHostedWindow` — confirming the architecture can in principle track more than one
  hosted window per session but treats one as primary, matching the system log's own
  `primaryHostedWindow: <_UIHostedWindow: 0x105908000>` field naming exactly.

**None of this proves the internal growth mechanism** (method bodies aren't in a header dump), but it gives
this file something it has never had before: a real, safe way to read the host's own authoritative frame value
directly from Aura's own process, without LLDB, without guessing selector names. `view.superview` is already
confirmed (by address, in the live capture) to be a `_UIHostedWindow` instance — its `hostingHandle` property is
real and `readonly`, and `rootLayerFrame`'s `CGRect` is KVC-readable safely because both selectors are
confirmed to exist by the header, not assumed. Implemented `logHostingHandleFrame()` in
`AuraKeyboardController.swift`, called once per real dismissal from `viewWillDisappear` (same call site and
same reasoning as the existing `lastAppearanceSettledHeight` comparison): reads `superview.hostingHandle
.rootLayerFrame.height` via `responds(to:)`-guarded KVC (belt-and-braces on top of an already-real header,
matching this file's established caution for any private-API read), logs it bucketed (PG008-compliant, same
25pt-style buckets as `frameMonitor`), and compares it against the previous appearance's reading the same way
`lastAppearanceSettledHeight` already does for `view.bounds.height`. This is the one comparison this file has
never had: not this process's own inference about the window, but Apple's own declared value for it, tracked
appearance over appearance. Built clean, `strings`-verified all nine new `hostingHandle`-related log lines are
present in the freshly-compiled `.debug.dylib`, installed. **Not yet observed on-device** — needs one more
repro through the lockup, same as before.

**2026-08-09, adversarial self-review of this file's own "the window persists" conclusion — found and closed
one real gap, flagged one honest caveat, before trusting it further.** Asked to continue "ultra critically,"
not just further, so before adding more research on top of the persistent-window finding, re-examined how
that finding was actually established.

**The gap:** "the same window persists across reopens" was concluded from a printed hex address
(`_UIHostedWindow: 0x105908000`) appearing identically across four log lines in one capture. That is real
evidence, but not airtight on its own — a memory allocator can hand the exact same freed address back to a
*different*, newly-allocated object of the same size, and a printed pointer alone cannot tell "the same object,
still alive" apart from "coincidentally the same address, different object." This file had not actually ruled
that out; it read the address match as settled fact. **Fixed, not just noted:** added
`logSuperviewIdentityAcrossAppearances()`, which holds a `static weak` Swift reference to the previous
appearance's `view.superview` and compares it against the current one with `===`. This is dangling-pointer-
proof in a way the address comparison never was — ARC is guaranteed to zero a weak reference the instant its
referent actually deallocates, *before* the freed memory can be handed to anything else, so "weak ref survived
and `===` matches" is real, structural proof of persistence, not an inference from a printed number. Logs one
of four outcomes every appearance: first-ever (no baseline), same object (weak ref survived), different object
(both alive — an edge case worth seeing if it ever fires), or previous object deallocated (would directly
contradict this file's persistence conclusion, and matters more than any of the other three).

**The second gap, same review:** `logHostingHandleFrame()` (previous entry) assumes `view.superview` actually
*is* a `_UIHostedWindow` instance — this file had only ever inferred that from a separate log line in the same
capture, never confirmed it in code at the point where it matters. Added `logSuperviewClassName()`, a direct,
PG008-compliant class-name check at the same call site. Low risk either way (`logHostingHandleFrame`'s own
`responds(to:)` guards already fail safely into a logged branch if this assumption is wrong), but worth knowing
for certain rather than assumed, since a wrong assumption here would make every `hostingHandle` reading
silently meaningless without this making it visible why.

**One honest caveat, not yet resolved either way:** the root-view position fix and this deeper investigation
into the window's own persistence happened in the same session, back to back — there is no "before this fix"
`hostingHandle`/weak-reference data to compare against, only "after." Nothing found so far gives a concrete
reason to think anchoring `view` to the superview's bottom edge would change how the *host* negotiates or
retains its own window, since the private XPC layer was already shown (2026-08-09, alternating-height
experiment) to be decoupled from what this process requests — but "nothing found" is not the same as "ruled
out," and it's recorded here rather than silently assumed away.

Both additions are read-only, add no new behavior, and were built through the same verification pipeline as
every prior change tonight (clean `rm -rf` rebuild, `strings`-confirmed all eight new log lines present,
installed). **Not yet observed on-device** — same as the `hostingHandle` diagnostic above, needs one more
repro through the lockup to produce anything.

**2026-08-09, that repro came back immediately, and it caught a real bug in the diagnostic itself — the
adversarial review process working exactly as intended, one round later than expected.** Founder reproduced
the lockup again. Result: `[height] hostedWindow class: other, not _UIHostedWindow` on all three appearances
captured, and `[height] hostedWindow identity vs previous appearance: previous object was deallocated` fired
once — the weak-reference check, working exactly as designed, caught its own target being wrong.

**What actually happened:** `view.superview` is not the `_UIHostedWindow` — there is a real intermediate view
between Aura's `view` and the actual hosting window, and that intermediate object genuinely does get
deallocated and recreated between appearances (consistent with being the "lightweight per-appearance session
wrapper" already described above, one level closer to Aura's own code than assumed). The fix wasn't "add more
instrumentation and hope" — it was reusing a pattern already sitting in this same file:
`frameMonitorTimer`'s older "matches own window height" hypothesis check has always used `view.window`, which
UIKit resolves by walking up however many superviews it actually takes to reach the real containing `UIWindow`
— not `view.superview`, which only ever goes exactly one level up and silently assumes there's nothing in
between. The new diagnostics should have used `.window` from the start; they didn't, and the very next repro
caught it. Renamed and fixed: `logSuperviewClassName`/`logSuperviewIdentityAcrossAppearances` are now
`logHostedWindowClassName`/`logHostedWindowIdentityAcrossAppearances`, both reading `view.window`;
`logHostingHandleFrame` now reads `view.window` too. Rebuilt, `strings`-verified the renamed log lines are
present in the fresh binary, reinstalled.

**Why this is a good result, not a wasted round:** the whole point of building the weak-reference check instead
of trusting a printed address was to make wrong assumptions fail loudly and specifically rather than silently.
It did exactly that, immediately, with a clear and correct diagnosis available directly from the log output —
no guessing required. The underlying "does the true `_UIHostedWindow` persist across reopens" question from the
previous UIKitCore-log-address evidence is untouched by this — that evidence never went through
`view.superview`/`view.window` at all, it came from a separate system log line naming the object directly. This
round only found and fixed a bug in *this codebase's own new diagnostic*, not a flaw in the earlier finding.
**Not yet re-tested with the corrected `.window`-based version** — needs one more repro.

**2026-08-09, four parallel investigations (full ledger synthesis, fresh external research, a
codebase-wide "what is the tray/card" audit, and a full app/system interaction map), then an
adversarial audit of all four.** Run at the founder's explicit request to "investigate everything" —
how Swift/UIKit hosting actually works, what the visually-reported "tray/card above the keyboard" is,
and every remaining surface in Aura's own code that touches this machinery.

**Architecture context, explicitly unconfirmed for `_UIHostedWindow` specifically:** a real (non-Apple)
technical writeup on the general Remote-View/ViewService architecture ("Distant, Yet Present: Remote
View Architecture on iOS & macOS," nsantoine.dev) describes pixel content crossing the extension/host
process boundary as an `IOSurface` framebuffer, tagged with a 64-bit Context ID, received by a
`CAHostLayer` the **host app's process** owns — with `IOSurface` objects themselves kernel-managed, not
managed by either process directly. This is a plausible structural explanation for two things already
proven empirically here (the extension's declared height has zero effect on rendered size; only a full
connection teardown resets the growth) — if geometry reconciliation only happens once, at Context-ID
registration, nothing during a live session would ever re-trigger it. **The writeup never once names
`_UIHostedWindow`, `hostingHandle`, or `rootLayerFrame`** — this is inference from general architecture,
not a confirmation, and is recorded as such. One concrete new lead for if/when real disassembly access
is ever available: a LiveContainer research gist references a private function
`_UISVisibilityEnvironmentForUIHostedWindowContextID`, confirming `_UIHostedWindow` instances are
tracked in a system-level table keyed by that same Context ID — the most plausible place a persistent
"never shrinks" value would actually live. The gist itself provides no working code to inspect that
table; this is a pointer for future work, not a result.

**New external corroboration, none of it naming the private classes involved:** Stack Overflow 71809342
independently reports this project's exact symptom family. Apple Developer Forums 813579 (iOS
17/18/**26.2**, still open, latest reply mid-2026) exhaustively lists every standard public-API
workaround as ineffective for a related but distinct symptom (startup flicker, not the ratchet). Apple
Developer Forums 798087 reports the *system* keyboard's own reported height getting stuck at a stale
value after an `inputView` toggle on iOS 26 — a different object, same theme of iOS 26 host-side
keyboard-frame-state bugs. None of these — nor anything else found in this pass — name
`_UIHostedWindow` or `_UIViewServiceViewControllerOperator`, and no WWDC session, official doc, or
public source describes a deliberate extension-side way to force a fresh ViewService connection without
killing the whole process. Both of those remain genuinely open gaps, not just unexplored ones.

**The "tray/card" question, answered with reasonable confidence, not certainty:** a full view-hierarchy
audit found Aura's own stack is `[ReflectCard or SuggestionBar] → [gap, if the window is oversized] →
[key grid]` — geometrically exactly "above the keyboard, below the text field." `SuggestionBarView` is
hard-clamped 38–68pt. `ReflectCardView` is the only thing in this codebase actually named/styled as a
card (rounded corners, fill, ring timer), is content-bounded (max 3 lines), and is duplication-guarded
(`guard reflectCard == nil`, `AuraKeyboardController.swift:2046`, confirmed by direct read). No system-
injected bar exists — zero references anywhere in this target to `inputAccessoryView`/
`inputAssistantItem`/`leadingBarButtonGroups`. Best-evidenced read: the founder is very likely describing
the already-root-caused private hosting-window gap, seen visually adjacent to (and easily conflated
with) Aura's own top band — not a distinct, separate Aura-owned bug.

**Two real code-surface loose ends found, then critically downgraded on direct verification against
source (not taken at face value):**
1. `suggestionBarDidTapFullAccessUpsell` (`AuraKeyboardController.swift:2351-2362`) schedules an
   un-guarded `DispatchQueue.main.asyncAfter(+4s)` that calls `bar?.clearSuggestions()` — unlike the
   analogous deferred height-install closure a few hundred lines earlier, it carries no
   `appearanceGeneration` check, so a fast dismiss/reopen within that 4-second window could clear a
   *later* appearance's real suggestions. **Verified this does not touch `installOrRefreshHeightConstraint()`
   or the controller's own `viewDidLayoutSubviews()` at all** — `SuggestionBarView` is manually framed, and
   `clearSuggestions()` only calls the bar's own `setNeedsLayout()`. Real, minor, independent UX bug — not a
   KNOWN-12 candidate. Left unfixed for now (out of this issue's scope); noted here so it isn't lost.
2. `presentReflectCard()`/`hideReflectCard()` (`AuraKeyboardController.swift:2074-2100`) independently call
   `installOrRefreshHeightConstraint()` inside their show/hide animations — a second entry point into the
   height machinery, entirely separate from the appearance-lifecycle path every capture so far has
   instrumented. Confirmed it already routes through the existing `isActiveController` guard. Given the
   `useAlternatingHeightTest` result already proved this file's *requested* height has zero effect on the
   window's actual rendered size, and this call only ever computes a fresh, bounded value from content —
   never an accumulator — this is very unlikely to be the ratchet's cause. But it had never been
   distinguished from the lifecycle-driven calls in a capture, so a repro that happens to trigger a nudge
   mid-session couldn't previously tell the two apart. **Added one log line at each call site** —
   `"[height] installHeightConstraint: triggered by reflect card show"` / `"...hide"` — read-only, no
   behavior change, PG008-compliant. Rebuilt, `strings`-verified present in the fresh binary, reinstalled.
   Closes this gap for free on whichever repro happens next, without costing a dedicated device cycle.

**Net effect of this round:** no new root-cause claim — the standing conclusion (a private, host-owned
`_UIHostedWindow`/ViewService object persists across reopens and its growth is unreachable from any
public API) is unchanged and, if anything, better contextualized architecturally. What changed: two
previously-uncatalogued code paths are now ruled in/out with actual evidence instead of being unexamined
gaps, external research has a small amount of new (if not conclusive) corroboration to cite in a future
Feedback report, and the pending `.window`-based repro (still the single highest-value next data point,
unchanged from the prior entry) will now also report whether the reflect-card path was involved, at no
extra cost.

**2026-08-09, four parallel investigations, then a second on-device repro that overturns this section's own
central conclusion.** The founder reproduced the lockup again with the `.window`-corrected diagnostics
installed, described what they saw ("it's like the keyboard is getting added to the background container
that's bugging rather than replacing it, and the background container looks similar to the iOS keyboards"),
and asked for an ultra-thorough, meticulous investigation of the whole hosting architecture, including why the
system keyboard never has this problem. Before chasing new theories, the fresh capture (already running) was
pulled and read line-by-line first — and it directly falsifies a claim every recent entry in this section has
been built on.

**What the capture shows, precisely.** Across the 5 real appearances captured (plus one very short-lived
"priming" appearance at process launch that never actually shows — `viewDidLoad` then `deinit` in under 2s,
no `viewWillAppear` at all, previously unremarked): every single one produced its own `_UIViewServiceViewControllerOperator: 0x...` and `_UIHostedWindow: 0x...` object, born from a
`"Received request to create view controller"` line and ended with an `"Initiating deallocation for
operator"` line, with **zero exceptions**. This is UIKitCore's own log output, not an inference — and it is
corroborated exactly by the file's own `logHostedWindowIdentityAcrossAppearances()` weak-reference check,
which fired `"previous object was deallocated"` on every appearance after the first. Critically, the *address*
`_UIHostedWindow: 0x120110400` is reused for two consecutive appearances (appearance 1 and appearance 2) —
and the weak-reference check, reading at the exact moment appearance 2 begins, proves these are two different
objects, not one persisting. That is a concrete, matched, in-context demonstration of the exact failure mode
this investigation's own earlier adversarial-review round (the `.superview`-vs-`.window` correction, above)
warned was possible but hadn't caught directly: **a memory allocator handing an identical freed address back
to a genuinely new object.** The earlier "same object across four sessions" finding almost certainly fell into
this trap — it never had a weak-reference check at the time, only a printed address compared by eye.

**What replaces it.** Apple's own authoritative value (`hostingHandle.rootLayerFrame.height`, read fresh from
each of the five distinct window objects) came back in the same 600–900pt bucket on every single one, with a
same-bucket, <1pt delta ("unchanged") between every consecutive pair — including between appearance 1 (a
brand-new process's very first appearance ever, "no baseline") and every appearance after it. That is: wrong
from the start, consistently, across genuinely fresh objects — not one object's number climbing. The working
model changes from "one persistent object accumulates" to "something *outside* any single window/operator
object's own lifecycle consistently seeds a wrong value into every fresh one it creates" — which, notably,
better fits `lime-ime/limeime`'s own externally-cited claim ("iOS sizes the attaching view from its own
memory... regardless of the declared constraint") than the persistent-object theory did: a *remembered* prior
size, reapplied fresh each time, rather than *one thing that never resets*. Where that memory would live is
now the open question — a candidate raised by this round's research is the system-level table keyed by
Context ID that `_UISVisibilityEnvironmentForUIHostedWindowContextID` (found via a LiveContainer research
gist) proves exists, tracking hosted windows independent of any single window object's identity — plausible,
not confirmed; no way to inspect that table without real disassembly access, which this investigation still
doesn't have.

**A structural instrumentation gap, found and closed in the same round.** `logHostingHandleFrame()` — the one
diagnostic that reads Apple's authoritative value — only ever runs from `viewWillDisappear`. Every dismissal in
this fresh capture was clean (the session ended in an ordinary, successful teardown sequence, not a lockup),
which means this capture, despite running the corrected diagnostics through an entire repro session, still
never actually reached the reported full-screen-lockup state — and structurally *couldn't* have reported it
even if it had, because a keyboard that truly cannot be dismissed can, by definition, never fire
`viewWillDisappear`. Fixed by extracting the KVC read into `readHostingHandleHeight()` and sampling it from
inside the already-running, dismissal-independent `frameMonitorTimer` (100ms cadence) as well — including an
explicit `"at or above full screen height"` check — so a future capture that does catch the lockup will have
Apple's own number continuously, right up through the terminal state, not just on clean exits. Read-only, no
behavior change. Rebuilt, `strings`-verified the new log lines are present in the fresh binary, reinstalled,
fresh capture running.

**On the founder's "added to, not replacing" description:** re-asked directly, the founder clarified this was
their own attempt to describe long-standing, already-known visual behavior in more useful terms for research
direction, not a report of something newly seen — so it is not being treated as new visual evidence. It
remains a reasonable framing worth keeping in mind given the now-confirmed "fresh object, consistently wrong
value" model: a value that doesn't grow within any single object's lifecycle but still visually reads as
growing over a session could point toward compositing/stale-content causes as easily as a remembered-size
cause, and both are being researched (see below) rather than one being assumed over the other.

**Two research passes launched off this correction, results pending:** (1) whether Apple's own system
keyboard is hosted through this same ViewService/`_UIHostedWindow` path at all, or a separate privileged path
— the direct answer to "why doesn't iOS's own keyboard have this problem"; (2) whether iOS has any documented
mechanism for caching/snapshotting a hosted extension's previously-rendered content for fast reattach, and
whether a failure to clear such a snapshot could produce visually-accumulating content without any single
window's frame value actually growing. Neither has returned yet; this entry will be followed up once they do.

**2026-08-09, research pass 2 of 2 back: real, current-iOS corroboration for a "ghost content" failure mode
in Apple's own keyboard-hosting code, but no source ties the pieces together into one confirmed mechanism.**
Findings, marked by confidence:

- **Confirmed, corrects prior terminology:** the actual cross-process content-hosting primitive is
  `CALayerHost` (not "CAHostLayer," a misremembered name from the earlier architecture research pass) —
  displays a `CAContext`'s content from another process, addressed by `contextID`. `_UIHostedWindow` has a
  `contextID` property and `_UIRemoteView` (→ `_UILayerHostView` → `CALayerHost`) exposes
  `+viewWithRemoteContextID:` — confirming content lookup really is context-ID-keyed, independent of any
  window object's own identity. This is consistent with (not proof of) this section's new working model: a
  wrong value could be seeded by whatever's keyed to that context ID, surviving individual window objects
  being created and destroyed around it.
- **Confirmed, real and current: Apple's own iOS 26 floating-keyboard code exhibits literal "ghost keyboard"
  behavior**, per Apple Developer Forums thread 798582 (FB19951605) — "Ghost keyboard can remain visible even
  after backgrounding the app," and swipe-dismissing it can make it "bounce back up, again with ghost keyboard
  appearing." Different feature (Apple's floating keyboard, not third-party ViewService extension hosting),
  but real, current-generation evidence that Apple's own keyboard-hosting code is not immune to a
  content-not-clearing failure class — undercuts any assumption that "first-party keyboards structurally can't
  have this problem."
- **Confirmed, structurally close analogy, different platform:** a macOS WKWebView bug (manaflow-ai/cmux#3085)
  describes the founder's exact hypothesized mechanism almost word for word — an `IOSurface`-backed remote
  layer that "can stay visible until the windowserver next composites the area underneath" when the hosting
  view is detached without properly tearing down the hosted layer, because "the remote layer ignores `isHidden`
  in some cases." Same general Apple architecture family (out-of-process `IOSurface`/`CALayer` hosting) as
  ViewService/`_UIHostedWindow`, real bug, real citation — not proof this is what's happening to Aura, but a
  concrete existence proof that this failure class is real in Apple's own stack, not speculative.
- **Not found:** no source anywhere connects "ghost content," progressive keyboard-extension growth
  (`Apple Developer Forums 738465`, already known), and third-party ViewService extension hosting into one
  documented mechanism. This is a genuine gap, not a dead end.
- **`_UIPortalView`/`_geometryFrozen` (an earlier candidate lead) downgraded, not eliminated.** Full header
  confirmed real, but every source describing it in practice (Live Activities, Dynamic Island, Control Center)
  places it in *live-mirroring* contexts, explicitly not snapshot/cache contexts — a portal tracks its source
  live rather than freezing rendered pixels, which cuts against (though doesn't rule out) it being the
  mechanism here. No source places it anywhere in the extension-hosting path at all.
- **Most concrete next step named by the research, not yet attempted:** if a future device session can attach
  Xcode's View Debugger or run `recursiveDescription` against the *host app* (Notes/Messages/Safari, whichever
  Aura is typing into) while the bug is actively growing, that would directly identify the actual class backing
  the growing gray area — `_UIRemoteView`/`CALayerHost` vs. something else — instead of continuing to infer it.

**2026-08-09, the founder reproduced the lockup again ("the problem continues exactly unchanged"), and this is
the first capture with the continuous `frameMonitor` hostingHandle sampling — it caught the terminal state
directly, live, for the first time in this entire investigation.**

**The data, read straight off the device:** the very first `frameMonitor` sample of the very first appearance
of this fresh process — 127ms after `viewWillAppear`, before any dismiss/reopen cycle at all — already read
`600-900` *and* `"at or above full screen height"` (the explicit `>= screenHeight - 5` check added this round).
Every one of the 400+ samples logged since, across the rest of the capture, read the same. The three earlier
appearances in this capture each ended in a clean, ordinary teardown (`viewWillAppear` → ... → `deinit`,
matching UIKitCore's own disconnect sequence exactly as in the prior capture). The **fourth** appearance
(`viewWillAppear` at 19:16:21.893) did not — no `deinit` followed it for the rest of the capture, which as of
this writing has continued sampling every 100ms, unbroken, for over 90 seconds past that point, still reading
`600-900` / `"at or above full screen height"` on every single sample, with no sign of it ever resolving on its
own. That is a live, continuous, Apple-authoritative recording of the exact undismissable state the founder has
described from the start — not inferred from a screenshot or a single reading at dismissal, but sampled
end-to-end by the process itself while it was actually happening.

**What this changes about the model:** the container isn't reaching full-screen height gradually across ~3
reopen cycles in every session — in this capture it was already there from the very first sample of the very
first appearance. The "~3 cycles" pattern documented earlier in this section may describe a *typical* case
rather than a fixed threshold; this capture shows the same terminal value can be hit immediately. Combined with
the fresh-object-every-appearance finding above, the picture is now: whatever seeds the wrong value does so
consistently and can, at least sometimes, seed it already at (or past) the worst possible value on the very
first negotiation of a session — not something that ratchets up step by step in a way that could be caught and
interrupted partway.

**Research pass 1 of 2 also back: a direct, credible answer to "why doesn't iOS's own keyboard have this
problem," and independent confirmation this bug class is not Aura-specific.**

- **Confirmed (Apple's own Platform Security Guide + WWDC23 session 10281, "Keep up with the keyboard"):**
  third-party keyboard extensions have run fully out-of-process, sandboxed, since App Extensions launched in
  iOS 8 — the ViewService/`_UIHostedWindow` path this section has been reverse-engineering. Apple's *own*
  system keyboard, by contrast, ran **in-process**, inside the focused host app, prior to iOS 17 — a
  fundamentally different architecture, not a variant of the same one. In iOS 17 the system keyboard *did* move
  out-of-process too, but explicitly to *"its own process, running almost completely outside your app,"* with
  Apple's stated rationale being *"there's now only one keyboard, instead of multiple instances running in
  multiple apps"* — i.e. one **persistent**, system-wide instance, the opposite of the fresh-object-every-
  appearance pattern this investigation just confirmed for third-party extensions.
- **Confirmed:** `UIRemoteKeyboardWindow`, the pre-iOS-17 private class historically associated with the system
  keyboard, was never a supported API and was deprecated with no replacement given (Apple DTS engineer, forum
  713723). Circumstantial console evidence (log tags `RTIInputSystemClient`, `KeyboardUIClient`, `RTILog`,
  cited across multiple developer forum threads) points to a dedicated, purpose-built "Remote Text Input"
  subsystem as its likely iOS 17+ successor — session-ID-based, structurally distinct from the generic
  ViewService primitive that third-party extensions, the photo picker, the contacts picker, and the share sheet
  all share. Not confirmed in detail (no class-dump exists for it yet, unlike `_UIHostedWindow`), but a credible
  and specific next lead if this is ever pursued further.
- **Confirmed, independently, across four forum threads spanning iOS 10 through iOS 26 (10, 17, and two current
  reports):** the wrong-initial-frame bug class for third-party ViewService-hosted keyboard extensions is
  long-standing, cross-version, and has never been publicly explained or fixed by Apple — only ever worked
  around client-side by individual developers, exactly as this codebase has been doing. This directly confirms
  Aura is up against a real platform-level limitation shared by third-party keyboards generally (matching this
  section's own long-standing Gboard-sliver theory), not something specific to Aura's own code.
- **Best-supported answer to "why doesn't iOS's keyboard have this problem," clearly labeled as inference, not
  an Apple statement:** a purpose-built, narrowly-scoped, first-party text-input protocol, co-developed by the
  same team on both ends and (post-iOS 17) backed by one persistent process instead of a fresh negotiation every
  appearance, is architecturally far less likely to hit an unresolved initial-sizing race than the generic,
  decades-old, one-size-fits-all ViewService mechanism third-party extensions are required to use for every
  keyboard extension, photo picker, and share sheet alike. No Apple source states this explanation outright.

**Net effect of this round:** the single most direct piece of evidence this investigation has produced —
continuous, Apple-authoritative confirmation of the exact undismissable state, captured live — plus a credible,
specific architectural answer for why this is a third-party-only problem. Root cause (the specific mechanism
that seeds the wrong value) is still not confirmed at the implementation level — that would need the
`RTIInputSystemClient`/`KeyboardUIClient` class-dump lead, or real LLDB/disassembly access, neither available
yet. The evidence base for a Feedback report is now substantially stronger than at the last time filing was
considered and deferred.

**2026-08-09, founder decision: the safety valve is permanently off the table, not just deferred.** Asked to
choose among safety valve / file Feedback / keep chasing a code fix / hold, the founder rejected the safety
valve outright: *"A will never be a good answer so forget about ever building that 'safety valve'. we need the
keyboard to work."* Do not propose it again for this issue. Instead: an exhaustive, three-pronged research
sweep of every documented way anyone has dealt with this bug class (open-source keyboards, Apple Developer
Forums/Stack Overflow/Radar, commercial engineering writeups, and adjacent ViewService-hosted extension types),
to find the best remaining code-level route.

**Headline finding, agreed independently by all three research passes: no one, anywhere, has documented Aura's
specific worst-case symptom — pinned at or above full-screen height from the first appearance, or permanently
undismissable without a force-quit — being solved by any technique.** Every real match found (several open-
source keyboards, a well-resourced framework maintainer who tried multiple approaches) describes a *milder*
variant that self-heals on its own (a one-time launch flicker, or a size that's wrong but always eventually
settles) — not Aura's confirmed permanent lockup. That gap is itself a real, load-bearing finding, not an
absence of effort: this specific severity level appears to be genuinely rare or undocumented in the wider
ecosystem.

**The single most valuable new item: an Apple DTS engineer on record, independently confirming the exact
architecture this investigation reverse-engineered, with no fix offered.** Apple Developer Forums thread
799003 ("Custom Keyboard help," Sept 2025) — Ziqiao Chen (Apple Worldwide Developer Relations) writes: *"The
system uses an internal mechanism to render the keyboard with the hosting iOS app. As a result, the extension
can only change the height of the keyboard AFTER its primary view initially draws on screen. There is no way to
avoid the flash by adjusting the height of the keyboard before it appears on screen."* He recommended filing
Feedback and offered nothing else. This is a named Apple engineer confirming, for a milder variant of the same
underlying bug, that the extension has no pre-draw influence over its own container's size — directly
corroborating this section's own `useAlternatingHeightTest` result (0/984 correlation) with an authoritative
source. Directly quotable in a Feedback submission.

**Two concrete, previously-untried techniques, both cheap and worth an isolated single-variable test — neither
expected to fix the worst case, both real enough to be worth ruling in or out properly:**

1. **The "offset trick"** (community fix, same thread 799003, poster `nii_shopmy`): the system's private
   `UIView-Encapsulated-Layout-Height` constraint settles at a device-dependent ~228pt offset above target.
   Read that constraint's live value in `viewIsAppearing`, set Aura's own constraint to `target − offset`, then
   correct to the true `target` in `viewDidAppear` — so the *first rendered frame* already matches target
   instead of visibly resizing into it. Mechanical, testable, low-risk. Given this section's own harder evidence
   that declared height has zero measurable correlation with final rendered size (`useAlternatingHeightTest`),
   this is expected to help only the milder flicker case, not the confirmed-unbounded worst case — but it's
   cheap enough to test in isolation and worth documenting either way.
2. **The `vkehfdl1/ios-moaki` fix** (GitHub PR #4, merged, reported fixed with no regressions since) — the
   *closest reported symptom match* found in the entire sweep ("keyboard got super large after switching app to
   background and revisit to foreground"). Their fix: re-assert the height constraint's `.constant` and
   `isActive` on **every** appearance, not just the first; remove a competing manual `.frame` assignment that
   was fighting Auto Layout; add `.ignoresSafeArea(.all)` to the SwiftUI root. **Important caveat, not to be
   skipped:** none of their diagnosis went through anything close to this investigation's rigor (no ARC
   weak-reference identity check, no reading of `hostingHandle.rootLayerFrame`, no alternating-height falsifier)
   — it is very plausible their actual bug was a self-inflicted, code-level issue that merely *looked like* the
   platform bug, of exactly the kind this codebase already found and fixed in itself (the TAMIC-related
   `keyboardView`/`suggestionBar` issues). Aura's own `viewDidLayoutSubviews` still manually assigns
   `.frame` on `keyboardView`/`suggestionBar`/`reflectCard` rather than using Auto Layout for them — the same
   shape of "competing manual frame assignment" their fix removed, though on children, not the root `view`
   their fix targeted. Worth a cheap, isolated test of "reassert the height constraint unconditionally on every
   appearance" specifically (subtly different from the existing self-healing reinstall, which only reacts to
   detecting the system re-adding its own constraint) — but should not be expected to fix the confirmed-unbounded
   case given the alternating-height falsifier already ran and failed on this exact class of fix.

**A real safety finding, checked and confirmed clear:** `lime-ime/limeime`'s own research (their issue #139)
found that writing iOS's private `UIView-Encapsulated-Layout-Height` constraint's `.constant` directly **crashes
the extension via a layout-watchdog kill**. Aura had exactly this kind of function (`syncSystemHeightConstraint`)
earlier in this investigation — checked directly against the current source: **it no longer exists in the file
at all**, only doc-comment mentions of the constraint's name remain. No live crash risk. Documented here so this
doesn't need re-checking later.

**Confirmed dead ends, checked exhaustively and worth not re-attempting:** no public API or documented technique
lets the extension force iOS to tear down and recreate the ViewService connection without the user leaving the
host app (`dismissKeyboard()`, `primaryLanguage` reassignment, and `reloadInputViews()` were all specifically
checked — none of them do this); no one has published `advanceToNextInputMode()` used as a permanent
retry/recovery pattern (moot now regardless, per the founder's decision above); the same host-controlled-sizing
limitation is confirmed architectural across every other ViewService-hosted extension type checked (share
extensions, action extensions, Today widgets) — Apple engineers on two separate forum threads confirm the host
has total, unappealable control with no escape hatch for share extensions specifically, and no other extension
type's workaround transfers to a keyboard's different sizing contract.

**Where this leaves the founder's actual question — what's the best route:** given that (a) no one anywhere has
solved Aura's specific severity level, (b) a well-resourced open-source framework's own maintainers tried
multiple real approaches and remain stuck, (c) an Apple engineer has already told another developer, in writing,
that there is no fix and to file feedback, and (d) this section's own reverse-engineering has independently
converged on the same architectural conclusion with more rigor than anything found elsewhere — the honest
assessment is that a code-level fix for the worst-case severity may not exist to find. The two experiments above
are worth running (cheap, might improve the milder cases, closes real gaps either way), but Apple Feedback,
carrying this investigation's full evidence chain plus the DTS quote above, is the highest-confidence remaining
lever. Not filed yet — the founder's call, not made unilaterally.

**2026-08-09, "let's continue all available attempts to fix this and find the answer before we file a bug
report."** Both experiments named above are now implemented, single-variable, one active at a time per this
file's established practice:

1. **`useSystemHeightOffsetTrick` — shipped `true`, live now.** Implements the Apple Developer Forums 799003
   community fix directly: a new `viewIsAppearing(_:)` override (iOS 17+; this file's deployment target is
   already 17.0, no availability guard needed) reads the system's transient
   `"UIView-Encapsulated-Layout-Height"` constraint's live value *before* installing/refreshing Aura's own
   (installation strips it), then presets Aura's constraint to `target − systemOffset`; `viewDidAppear`
   corrects it back to the true `target` once the presentation transition completes. New helper
   `readSystemHeightConstraintConstant()` matches "not ours" by identifier rather than guessing Apple's private
   identifier string, which this file has never confirmed directly.
2. **`useUnconditionalReassertOnAppear` — implemented, shipped `false`, held in reserve.** Modeled on
   `vkehfdl1/ios-moaki`'s reported-fixed PR: unconditionally reassert `heightConstraint.constant`/`.isActive`
   in `viewDidAppear` on every appearance, not just when self-healing detects a second constraint. Confirmed via
   `strings` on the compiled binary that this experiment's log lines compile out entirely while its toggle is
   `false` — the disabled path costs nothing, ready to flip the moment the offset trick has a result.

**Both are honestly expected to fail against the confirmed-unbounded worst case** — this file's own
`useAlternatingHeightTest` result (0/984 correlation between any requested height and the actual rendered size)
already demonstrates the rendered size doesn't respond to what this class declares, at all, by a much larger
margin than either experiment tests. They're being run anyway because the founder asked to exhaust every
available attempt before filing, and a documented negative result from each is real evidence for that filing,
not wasted effort. Rebuilt, `strings`-verified, installed, fresh capture running. **Not yet observed on-device**
— needs one repro.

**2026-08-09, offset trick repro came back — void result, plus a real self-caught regression.** The founder
reproduced, reporting it "might be moving up faster each reopen" but wasn't sure. The capture itself: all 5
appearances read `600-900` / `"at or above full screen height"` on literally every sample, from the very first
sample of the very first appearance through the last, completely flat — matching every prior capture exactly,
no escalation visible in the authoritative data, and no lockup was actually hit this round (all 5 dismissed
cleanly). `readSystemHeightConstraintConstant()` logged `"system constraint not found before install"` on
5/5 appearances — the offset trick's precondition never held, so it never actually engaged; only the harmless
`viewDidAppear` correction-to-target fired each time.

**The real finding: implementing the read-the-system-constraint-first step introduced a genuine regression.**
The first version force-installed `heightConstraint` in `viewIsAppearing` if it didn't already exist
(`if heightConstraint == nil { installOrRefreshHeightConstraint() }`), so there'd be something to read the
system offset against. That directly contradicts this file's own hard-won, already-proven-necessary finding —
installing before iOS's first real layout pass loses a priority race against iOS's own `.required` transient
constraint, which is exactly why every other call site defers by one run-loop turn. Since `heightConstraint` is
never yet installed this early under the established deferred timing, this fired on every single appearance,
5/5, silently reintroducing a known-bad early install for zero test value (the offset step still never found a
system constraint to subtract either way). This is a plausible explanation for the founder's "moving up faster"
perception — not the offset trick itself, but this accidental timing regression sitting alongside it. Fixed:
`viewIsAppearing` no longer force-installs; if no constraint exists yet, the trick is simply skipped for that
appearance.

**Deeper structural finding, not just a bug fix:** with the force-install removed, the offset trick has *no*
constraint to read against at `viewIsAppearing` on any appearance, ever — because Aura's own established timing
never installs one that early. The technique from thread 799003 is **structurally incompatible with this
codebase's own deferred-install architecture**; testing it properly would require undoing the 2026-08-07 fix
that made deferred installation necessary in the first place, which is a worse trade than the technique is
worth given it was already expected to fail (see the toggle's own doc comment). `useSystemHeightOffsetTrick`
reverted to `false` — void result, not a negative one, but closed cleanly rather than left ambiguous.

**Moved to the second experiment**, per this file's single-variable practice: `useUnconditionalReassertOnAppear`
flipped to `true` (the `ios-moaki`-modeled unconditional reassert on `viewDidAppear`, described above) — this
one only touches `viewDidAppear`, well after the established deferred install always already ran, so it carries
none of the offset trick's timing risk. Rebuilt, `strings`-verified only the reassert log line is present (the
disabled offset-trick path compiled out entirely, confirming the toggle actually took), installed, fresh capture
running. **Not yet observed on-device** — needs one repro.

**2026-08-09, unconditional-reassert repro back: clean negative result, both cheap experiments now closed.**
Founder: "yep its the same as before." Capture confirms: the reassert fired correctly on 3/3 appearances this
time (no timing precondition to fail on, unlike the offset trick), and made no measurable difference — all 208
continuous samples across all 3 appearances read `600-900` / `"at or above full screen height"`, identical to
every capture before it, including the very first sample of the very first appearance. Reverted
`useUnconditionalReassertOnAppear` to `false`. Rebuilt, `strings`-verified both experiment toggles now compile
out entirely (clean baseline restored, matching the shipped root-view-position-fix state), installed.

**Both of the two cheap, previously-untried code-level techniques found by the "let's continue all available
attempts" research pass have now been tried, single-variable, on real hardware, and neither moved the number by
even one point.** Combined with everything already established in this section — the alternating-height
falsifier (0/984 correlation with anything Aura ever declares), the fresh-object-every-appearance proof, the
Apple DTS engineer's own on-record confirmation that the extension has no pre-draw influence over its
container's size, and the exhaustive research sweep that found no one else has solved this severity level
either — the code-level search space is now about as exhausted as it can be without access this investigation
doesn't have (real LLDB/disassembly against UIKitCore, or Apple's own source). See the founder's direct
"why can't we diagnose this" question and this file's response to it for the fuller explanation of what "closed"
does and doesn't mean here.

**2026-08-09, "think about how every different custom/non-Apple keyboard is built... everything about
everything" — a genuinely different research angle, and the most structurally significant finding of the whole
investigation.** Prior research asked "who else hit this bug and how did they fix it." This round asked a
broader question: how is the whole third-party keyboard ecosystem architected, independent of who's hit this
specific symptom — in case a fundamentally different design, not a small tweak, sidesteps the problem.

**Source-level study of `KeyboardKit`** (the dominant open-source keyboard framework; checked out at the last
fully open-source tag, `9.9.1` — `main` moved to a closed-source binary target at 10.0, with nothing in the
public 10.x release notes suggesting a sizing-architecture change) found it does something Aura has never
tried: **it never installs a competing height constraint on its root view at all.** `KeyboardHostingController
.add(to:)` pins all four edges (leading/trailing/top/bottom) of its SwiftUI content to the container at
required priority — the container's height simply wins, always, by construction, because no competing claim is
ever made. Its SwiftUI content is separately shaped to a hand-tuned target height, but that's descriptive, not
authoritative — when the OS gives it the wrong size (KeyboardKit's own maintainers confirm, in issue #945, this
is the same underlying platform behavior everyone hits), the result is clipped rows or blank space, not a
lockup, because nothing in KeyboardKit's code depends on *winning* control of the height anchor to stay
interactive. Aura's architecture is the opposite: it actively installs its own height constraint and times it
specifically to out-race iOS's transient one — an adversarial design where both sides claim the same anchor.

**A broader ecosystem survey (~150 sampled `UIInputViewController` subclasses) adds an important, honest
complication, not a clean confirmation.** Most *other* hand-rolled keyboards (giellakbd-ios, tasty-imitation-
keyboard, azooKey, keytao-app, murmur-ios-dictation) use Aura's own pattern — an explicit height constraint on
`self.view`, deferred install, ~999 priority — and do *not* report Aura's specific worst-case severity either,
only milder cosmetic issues. One especially detailed comparison (`getdictus/dictus-ios`'s own internal
investigation) found the *opposite* of what you'd hope: assigning `self.inputView` separately (the "more
correct-by-the-book" approach, needed to unlock `allowsSelfSizing`) actually made things worse — it caused iOS
to impose an additional high-priority system constraint during the entrance animation that plain `self.view`
never gets. `preferredContentSize` and intrinsic-size-only sizing were independently tried and abandoned as
dead ends by multiple unrelated projects. **So the ecosystem has broadly converged on Aura's own pattern as the
least-bad option among those that compete for the anchor at all** — meaning pattern choice alone doesn't fully
explain why Aura specifically reaches a full lockup where others using the identical pattern only see a
transient flash. That's a real, unresolved gap, honestly recorded rather than glossed over.

**Given both of the above, the experiment run is well-motivated but not a guaranteed fix — it removes an
entire category of failure regardless of whether it was the actual cause.** Implemented as
`useCooperativeContainerFill` (shipped `true`): `installRootViewPositionConstraintsIfNeeded()` now pins all
four edges (adding the top pin the original bottom-anchor fix deliberately omitted) instead of three, and
`installOrRefreshHeightConstraint()` never installs a competing constraint on `view` at all when this is on —
`view.bounds.height` becomes entirely derived from its superview, matching KeyboardKit's structural choice
exactly. This should not change the *visible* result versus the currently-shipped fix — `keyboardView`/
`suggestionBar`/`reflectCard` are already clamped and bottom-anchored with a transparent gap above, so an
oversized `view` should look identical to today's oversized-superview-with-correctly-sized-`view`-inside-it.
What it actually tests is narrower: does removing Aura's own claim on the height anchor change whether the
keyboard ever becomes *functionally* stuck, independent of whether the container's reported size itself
changes (not expected to — that remains host-controlled either way). Rebuilt, `strings`-verified, installed,
fresh capture running. **Not yet observed on-device** — needs one repro, ideally taken through enough
dismiss/reopen cycles to reach the actual lockup, since that's the specific failure mode this experiment
targets — a repro that only shows the (already-expected-unchanged) cosmetic gap won't distinguish anything.

**The third, lower-priority research thread (commercial keyboards via indirect evidence) closed with mostly
dead ends, plus one new lead worth recording.** No teardown/class-dump of Gboard/SwiftKey/Grammarly's keyboard
extension exists publicly; Fleksy's current SDK docs site was unreachable; patent and TouchPal/Swype searches
came back empty. The one real finding: `KeyboardKit/KeyboardKit#419` documents the framework hitting a
*different* host-connection-timing bug (`needsInputModeSwitchKey` called before the extension's connection to
the host is established) serious enough to block a release — further, independent evidence that even a mature,
widely-used framework keeps colliding with this general class of platform timing issue. Incidentally surfaced:
Apple's own `UIInputViewController` has two private methods, `_systemLayoutSizeFittingSize` and
`_shouldForwardSystemLayoutFittingSizeChanges` (visible in an iOS 8.4 UIKit header dump), never investigated in
this codebase — a candidate for a future reverse-engineering pass if the current experiment doesn't resolve
things, not pursued further tonight.

**2026-08-09, "research more in the most effective ways possible" — a direct reverse-engineering follow-up on
the `RTIInputSystemClient`/`KeyboardUIClient` lead that earlier research could only see as circumstantial
console log tags. This is, by a wide margin, the most concrete architectural finding of the entire
investigation.**

Fetched real headers (same method as `_UIHostedWindow`'s: `qingralf/iOS26-Runtime-Headers`,
`PrivateFrameworks/UIKitCore.framework/`, via `gh api`/raw GitHub content — RuntimeBrowser-generated against a
real device, not guessed). Directory listing alone surfaced dozens of real `RTI*`/`UIKeyboardUI*` classes never
previously known to exist by name. Full headers pulled for the most relevant ones:

- **`UIKeyboardUISnapshot : NSObject <NSSecureCoding>`** — trivially small: just a `CGSize size` and an
  `unsigned int slotID`. A real, named, first-class "cached keyboard snapshot" value type.
- **`UIKeyboardUISnapshotView : UIView`** — holds a `UIKeyboardUISnapshot *snapshot` and overrides
  `intrinsicContentSize` (almost certainly derived from the snapshot's own cached `size`, not the live
  content's actual size).
- **`UIKeyboardUIService : NSObject <BSServiceConnectionListenerDelegate>`** — the actual backing service:
  owns a `CAContext *context`, an `NSMutableArray *_slots`, and critically **`- (int)createSlot:(CGSize)arg1`**
  — creates a slot *at a given, presumably fixed, size*. `+sharedService` — one shared instance, connected to
  over `BSServiceConnection` (a cross-process IPC mechanism), not per-appearance, not per-window.
- **`UIKeyboardUIHandle : NSObject <UIKeyboardUIServiceProtocol>`** — the client-facing handle: `- (id)
  snapshotForOptions:(id)arg1` and `- (id)snapshotForView:(id)arg1` — methods that *create* a snapshot from a
  live view.
- **`UIKeyboardUIClient : NSObject`** — `+sharedInstance`; `- (id)snapshotViewForOptions:(unsigned long long)
  arg1` (returns a snapshot *view*, presumably a `UIKeyboardUISnapshotView`, for reuse); `- (void)
  setKeyboardAlpha:(double)arg1 force:(bool)arg2` (remote control over the keyboard's visibility/opacity).
- **`UIKBRTIPartner`** — a large class bridging `RTIInputSystemClientDelegate`/`RTIInputSystemSessionDelegate`
  to the keyboard/window layer. Contains **`bool _dontTakeKeyboardSnapshot`** — direct, textual confirmation
  that "taking a keyboard snapshot" is a real, named, independently controllable behavior tied to an RTI
  session, not something inferred from architecture alone. Also owns `_isObservingGeometry`/
  `_updateGeometryObserverIfNecessary`/`_geometryChanged:forAncestor:` — active geometry-change observation
  wired into this same object.
- **`UIKeyboardViewController : UIViewController`** — holds a `UIInputViewController *_inputViewController`
  property (i.e., this class *wraps/hosts* an input view controller — plausibly the actual host-side container
  for both the system keyboard and third-party extensions alike), plus `bool resizable`, `unsigned long long
  serviceRole` (an enum/flag — consistent with one host-side class servicing multiple keyboard "roles," system
  and third-party extension alike, differentiated by this value), and `bool
  shouldUpdateLayoutAutomatically`.
- **`UIKeyboardVCPresentationController : UIPresentationController`** — a real, concrete presentation
  controller with `- (bool)shouldPresentInFullscreen`, `- (CGSize)sizeForChildContentContainer:
  withParentContainerSize:`, and `- (CGRect)frameOfPresentedViewInContainerView` — this is very plausibly
  where the actual frame Aura's window ends up with gets decided and applied, on the host side.
- **`UIKeyboardTrackingCoordinator`** — tracks `lastSentEndFrame`/`previousEndFrame` (both `CGRect`) across
  show/hide transitions — a place where a stale frame value could plausibly persist across what looks, from
  Aura's side, like a fresh appearance.

**Why this specifically reframes the investigation's working model, not just adds detail.** Everything
established before this — the ARC weak-reference proof, the matched UIKitCore create/deallocate log pairs —
showed conclusively that `_UIHostedWindow` and `_UIViewServiceViewControllerOperator` are genuinely fresh
every single appearance. That was real and remains true. But it left an open question this section has
explicitly flagged more than once: if the object is fresh every time, what accounts for the *value* coming
back wrong and consistent, appearance after appearance? `UIKeyboardUIService.createSlot:` is the first concrete
candidate found anywhere in this investigation for a piece of state that plausibly lives *outside* any single
window/operator's own lifecycle — a shared, `+sharedService`-backed slot pool, sized once via `createSlot:`,
addressed later by `slotID`, independent of whichever `_UIHostedWindow` instance happens to be asking. If a
slot gets created once at a wrong size and then reused (via `snapshotForOptions:`/`snapshotViewForOptions:`)
rather than recreated at the correct size on subsequent appearances, that would explain, precisely, both
things this section has proven true at once: fresh window objects every time, and a stubbornly consistent wrong
value every time.

**Practical honesty about what this does and doesn't change today.** `UIKeyboardUIService`/`UIKeyboardUIClient`
are `BSServiceConnection`-backed, `+sharedInstance`/`+sharedService`-style singletons — architecturally,
almost certainly host/system-process machinery (SpringBoard or a system daemon), not something instantiable or
safely inspectable from inside Aura's own sandboxed extension process, and several of their methods
(`setKeyboardAlpha:force:`, `snapshotViewForOptions:`) are actions, not reads — not something this codebase's
established "read-only, `responds(to:)`-guarded" caution would sanction probing blind. This is not a new
on-device diagnostic to add to `AuraKeyboardController.swift`. What it is: by far the most precise, specific,
technically-grounded hypothesis this investigation has produced for *where* the persistent wrong-size state
plausibly lives, naming exact classes and exact methods — `UIKeyboardUIService.createSlot:`,
`UIKeyboardUISnapshot.slotID`, `UIKBRTIPartner._dontTakeKeyboardSnapshot` — that no other public source
anywhere (checked exhaustively across this whole investigation) has ever connected to this bug. This is the
single strongest addition possible to a future Apple Feedback report: not "the window renders wrong" but "here
is the specific private class and method that most plausibly explains why."

**The two remaining research threads from this round closed out.** WWDC 2024/2025 have no keyboard-extension-
relevant sessions; iOS 17/18/26 release notes add no new sizing API; `UIKeyboardLayoutGuide` and TextKit 2 are
both confirmed unrelated; BrowserEngineKit is scoped to Safari/browser extensions only — nothing suggests
keyboard extensions have moved off the legacy ViewService architecture already reverse-engineered here. A live
iOS 26 forum thread (800838) looked promising ("extra margins around custom keyboard extensions") but couldn't
be fetched directly (same Apple-forums bot-gate this investigation has hit before) — a second research pass
found it independently, via `lime-ime/limeime`'s own engineering docs, and got a secondhand description: it's
about Liquid Glass host-container insets/padding, not the fullscreen/undismissable growth this section tracks.
Adjacent, not a match — worth a human's manual look with a real browser session, not pursued further
automatically.

**No radar/FB number for this exact bug exists anywhere reachable — confirmed via the best available negative
evidence, not just an unsuccessful search.** `feedback-assistant/reports`, the actively-maintained community
GitHub repo where iOS developers publish their own filed FB numbers, has zero entries matching "keyboard" +
"UIInputViewController" or "keyboard" + "_UIHostedWindow" or any variant. Hacker News, searched directly via
its own Algolia API (not scraping), has zero stories or comments ever mentioning `UIInputViewController` or
`_UIHostedWindow`. Twitter/X, Mastodon, and Reddit were largely bot-walled rather than genuinely searched
(DuckDuckGo CAPTCHA, Bluesky 403, JS-only Bing results) — those remain open for a human to check directly, not
confirmed negatives. Combined with everything else this investigation has found, this continues to support the
same conclusion reached earlier: nobody else appears to have connected this symptom to its actual private
mechanism, at any level of detail, publicly, anywhere.

**2026-08-10, `useCooperativeContainerFill` repro: same lockup, plus one explained (not new) visual
side-effect, plus infrastructure failure that cut the capture short.** Founder reproduced; report: "its the
same except the bar saying 'turn on full access for auras nudges' is now following the top of the broken
container rather than staying next to the keys like it was earlier." This is a real, understood, and expected
consequence of this experiment's own top-pin change, not a new or separate bug: `suggestionBar` has always been
positioned at `y = 0` inside `view` (`viewDidLayoutSubviews`) — before this experiment, `view` itself was only
as tall as its real content (bottom/leading/trailing-pinned, no explicit height claim otherwise), so `y = 0`
sat right above the keys. With the top pin added, `view` now spans the entire oversized superview, so `y = 0`
is the literal top of that oversized area — far from the keys — and the upsell bar (which occupies that band
whenever there are no live suggestions) moved with it. Purely cosmetic, fully explained by the code change,
not evidence of anything new. No fresh capture data exists for this repro, though: the local machine's
`usbmuxd` (the USB daemon relaying device commands) segfaulted overnight, killing the syslog capture and the
whole device connection stack mid-session — confirmed via `systemctl status usbmuxd` showing a `SIGSEGV` crash
at the exact time the capture log went dead, and `lsusb` showing no device present at all afterward. Requires
the founder to restart the service (root access not available in this environment) and reconnect the device
before any further on-device work — **the `useCooperativeContainerFill` experiment's actual effect on the
lockup itself is still unconfirmed**, pending a clean capture.

**2026-08-10, founder pushback: "why is [the `UIKeyboardUIService` finding] only for future bugs" — can it
be used to actually fix this now?** Fair challenge, answered directly rather than deferred again. Re-examined
the actual headers: the one reset-shaped method found, `- (void)clearSlots`, belongs to `UIKeyboardUIService`
— the **server** side (`+sharedService`, a `BSServiceConnectionListenerDelegate`, architecturally the thing a
system process like SpringBoard runs, not something an app instantiates). The **client** side Aura's process
could plausibly reach, `UIKeyboardUIClient` (`+sharedInstance`), exposes no reset-shaped method in what's been
found — only `snapshotViewForOptions:` (fetch) and `setKeyboardAlpha:force:` (visibility control). So even
setting safety aside: **the specific lever we can see may not be reachable from app code at all** — it looks
like it belongs to whoever runs the system side, not to any app. Beyond that, actually invoking either of
these — undocumented, argument-types-unknown, private methods — carries two concrete risks beyond "might not
work": (1) real crash risk from guessing argument types through low-level selector dispatch, the same risk
this file has already declined to take once before with `NSISEngine`'s private trace selectors; (2) real App
Store rejection risk — Apple's App Review specifically screens for private, underscore-prefixed API usage, and
these classes are unambiguously that, not a gray area. **Decision: not attempting to call either class.** The
one thing that remains safely available and was proposed as a next step: a read-only `responds(to:)` check —
same pattern as every other private-API probe in this file — to confirm whether `UIKeyboardUIClient` is even
reachable from Aura's own process at all, without ever invoking anything on it. Not yet implemented; blocked on
the same device-connection outage above, and the founder hasn't yet confirmed they want it added.

**Status as of 2026-08-10, end of this research/experiment round:** root cause is understood in more
architectural depth than any known public source has documented, with a specific, credible (though unconfirmed
and unreachable) hypothesis for the mechanism (`UIKeyboardUIService`'s slot pool). Two of three cheap
code-level experiments (offset trick, unconditional reassert) are confirmed ineffective, cleanly, on real
hardware. The third and most structurally significant one (`useCooperativeContainerFill`, currently shipped
and installed) has an unconfirmed result — reproduced once, same visible lockup, no clean capture data due to
an unrelated infrastructure failure. Two of three "how does everyone else build this" research threads found
no one else has solved this severity; the third (commercial keyboards) found only indirect, largely negative
evidence. No Apple radar/FB number exists for this bug anywhere reachable. Apple Feedback remains the
highest-confidence next lever not yet pulled, at the founder's discretion.

**2026-08-11, full ground-up re-evaluation at the founder's direction ("completely reevaluate the issue from
inside and out, be completely critical in every way") — an adversarial methodology audit, a differential code
audit, a fresh external research sweep, and a re-mining of the raw capture archive. The re-mining produced
the single largest evidentiary advance of the investigation, and the audit found that both conclusions
steering strategy were never actually controlled for.**

**Headline: the host side of the size negotiation had never been observed — and when the one truly
system-wide capture in the archive was finally mined for it, it contained the smoking gun in exact numbers.**
The capture this file's 2026-08-09 entry believed was "system-wide" (`ratchet_repro_syslog`) in fact contains
only AuraKeyboard-process lines; the genuinely system-wide capture (`urgent_syslog_1786296073.log`, 202MB,
2026-08-09 11:21–11:29, taken for an unrelated false-alarm check and never mined) shows, verbatim:

- `MobileSafari{UIKitCore}: -[_UIRemoteKeyboards signalToProxyKeyboardChanged:...] Signaling keyboard changed
  ... position {{0, -807}, {393, 1659}}; on screen YES ...` — **Safari believes the keyboard is 1659pt tall
  (852pt screen + 807pt above the top edge), and it signals this 190ms BEFORE Aura's view controller is even
  created** (44.155 vs 44.343 in the timeline). The wrong size is seeded from state carried inside the
  long-running host-app process from an earlier session — not computed during this appearance at all.
- A literal ratchet caught in-flight: `prepareToMoveKeyboard` heights going `1870 → 1887` (+17pt — exactly
  the hidden-keyboard strip height) **during a dismissal**, alongside eight
  `+[UIInputViewSetPlacementInvisible placementWithPlacement:]: Should not be called with an invisible
  placement` UIKitCore ERRORs in SpringBoard fired precisely during that churn. An accumulation mechanism,
  operating even while hiding, with an attached UIKit error signature nobody has previously connected to
  this bug.
- On iOS 26 the extension is hosted by the **client app itself** (Safari creates the
  `_UIRemoteInputViewController`; runningboardd shows Safari holding the `UIHostedWindow` assertion and
  endowing the extension's visibility) — not SpringBoard, not a daemon. The host-side keyboard-UI system
  process is `InputUI` (`/Applications/InputUI.app`, mach service `com.apple.inputservice.keyboardui` — the
  concrete server-side owner the `UIKeyboardUIService` header research could only hypothesize about), but it
  logs no geometry; the tracked-rect state lives in UIKit's `_UIRemoteKeyboards`/keyboard-tracking machinery
  **inside each host app's process**.

**This reframes the working model:** the "memory" that seeds every fresh `_UIHostedWindow` with a wrong size
is per-host-app, in-process UIKit state (`_UIRemoteKeyboards`' tracked keyboard rect), which ratchets across
show/hide transitions and resets only when the **host app** dies — matching the observed recovery
(force-close the host app) exactly, and explaining why every extension-side lever was structurally incapable
of touching it. It also connects directly to the SDK question below: this machinery runs inside host apps,
and iOS 26 gates host-app keyboard geometry on SDK/compatibility mode.

**The adversarial methodology audit (full report in issue #201) found, most load-bearing first:**
1. **No minimal control extension was ever built** — every "Aura-specific vs platform" conclusion rests on
   the Gboard comparison, which confounds codebase, toolchain, SDK, signing, and install path at once. The
   KeyboardKit maintainer's own prescribed control ("create a new iOS project with a custom keyboard
   extension") was quoted in this file and never run.
2. **The linked-SDK confound was never examined.** Aura is an iOS 18.2-SDK binary on iOS 26.5. Verified
   externally: Apple has required Xcode 26 / iOS 26 SDK for all App Store uploads **since 2026-04-28** (the
   current toolchain is un-submittable regardless of this bug); iOS 26 keyboard geometry is demonstrably
   gated on design/compatibility mode (IQKeyboardManager#2177: compatibility-mode apps get legacy
   keyboard-chrome metrics; Apple forums 800838 is titled "Extra margins around custom keyboard extensions in
   iOS 26 native apps"). Every mild-symptom public reporter is presumably a current-SDK binary; Aura may be
   alone on the legacy hosting path.
3. **Observer effect never controlled:** every capture since 2026-08-07 ran with the 100ms frameMonitor
   KVC-reading private hosting state, after this file itself proved a mere `self.inputView` read materially
   worsens the bug. No diagnostics-free repro exists.
4. **PG008 bucketing structurally blinded the investigation to the growth curve** (the "600-900" bucket is
   300pt wide; 700→852 growth logs identically), which is why the founder's screenshot-verified growth and
   the "flat forever" captures were never reconciled. PG008 governs the keyboard target only — host-side
   numeric logging was always available and never used.
5. Unrun controls now scheduled: Gboard through the actual burst-lockup protocol; Simulator repro check
   (would unlock the View Debugger); reboot/fresh-bundle-ID retest against the cache hypotheses; stripped
   sibling-extensions install; Release-config build; the unexplained "priming appearance"; browser-session
   verification of the DTS quote and LimeIME corpus per this file's own anti-fabrication rule.

**New scaffolding, in-tree and ready to build:**
- `tools/minimal-kbd/` — the control probe: stock keyboard template, no height constraint, no timers, no
  private API, fresh bundle identity (doubles as the different-bundle-ID cache test), host app that displays
  system-reported keyboard frames on screen. `KbdProbe.xcodeproj` already generated.
- `app-host/ios/AuraHost/Support/KeyboardFrameDiagnostic.swift` — DEBUG-only, logs the exact numeric
  keyboard frame the system reports to AuraHost (the `_UIRemoteKeyboards`-fed value the mining proved is
  where the defect lives), PG008-exempt by scope.
- A diagnostics master kill-switch in `AuraKeyboardController` (`enableKnown12Diagnostics`) for
  observer-effect-free control builds.
- pymobiledevice3 upgraded 10.3.2.dev36 → 10.7.3 (includes the June fix family for the `dvt oslog` decoder
  crash that destroyed the `useCooperativeContainerFill` capture; note v10.5+ changed machine-readable
  output formats).

**Ranked next experiments (each cheap, each decisive about a different branch):**
1. Minimal probe on-device through the burst repro — splits environment from Aura's code in one test.
2. Diagnostics-free Aura build (`enableKnown12Diagnostics = false`) — closes the observer-effect question.
3. **iOS 26 SDK rebuild** (Xcode 26.0–26.3 needs only macOS Sequoia 15.6+; also available via CI, which
   already targets Xcode 26 and is failing solely on a GitHub billing/spending-limit error) — tests the
   compatibility-path hypothesis and is mandatory for shipping anyway.
4. Repro typed into AuraHost with `KeyboardFrameDiagnostic` live — numeric host-side growth curve per cycle,
   in a host app we control end to end.
5. Next syslog captures: system-wide, filtered post-hoc on the now-known signatures
   (`signalToProxyKeyboardChanged`, `prepareToMoveKeyboard`, `UIInputViewSetPlacementInvisible`,
   KeyboardArbiter) — the host side, no longer the extension side.

**Infrastructure state (2026-08-11):** phone not connected (no Apple USB device); `usbmuxd` still dead from
its 2026-08-10 segfault (needs `sudo systemctl restart usbmuxd`); Mac VM unreachable (connection refused —
QEMU guest on the brother's host appears down; also needs its macOS version checked against Xcode 26's
Sequoia 15.6 floor); GitHub Actions blocked by account billing. A stale mem-poll loop from the 2026-08-09
session was found still running against the disconnected device and killed.

**2026-08-11, same day, on-device: the fix. Three single-variable experiments, measured host-side in exact
numbers (phone reconnected, VM restored, device now on iOS 26.6 — bug reproduced identically there first).**

- **Control probe verdict:** the stock-template probe keyboard (fresh bundle ID, no constraints/timers/
  private API) showed the ratchet too — transient spike growing exactly +195pt per attach across ten
  appearances (801→996→…→2361) — but **settled to a healthy 216 within ~30ms every time**. The ratchet is
  the platform's (iOS 26.5 and 26.6, host-side per-attach accumulation, step size host-app-dependent:
  +228 Safari, +195 ProbeHost); the *failure to settle* was Aura's. Also established numerically: the
  remembered height is per keyboard identity per host app, survives extension-process death, resets with
  the host app — and every fresh host session starts sane, retracting "wrong from the very first
  appearance" (that was accumulated host state).
- **Arm A (diagnostics-off build): clean negative.** With `enableKnown12Diagnostics = false` (zero
  instrument reads), Aura still held its spike value for whole appearances while the probe settled beside
  it in the same session. The instruments were not the amplifier. `enableKnown12Diagnostics` stays `false`
  as the new default — host-side measurement (`KeyboardFrameDiagnostic`, ProbeHost) is the observer-clean
  replacement.
- **Arm B (`useContentDrivenHeightChain`, shipped `true`): the fix.** Root `view`'s height is derived
  purely from content (suggestion-bar/reflect-card band + `keyboardView.preferredHeight(forWidth:)`) via a
  once-installed constraint chain — no reads of `view.bounds.height` anywhere (the self-referential clamp
  that killed both 2026-08-07 TAMIC attempts), no height constraint on `view`, no cooperative-fill top pin.
  Result, on-device: **every Aura attach now spikes once and settles to Aura's correct 342pt within ~30ms —
  the same shape as the stock probe — and the ratchet stops accumulating entirely** (spikes bounded at
  settled+195, because each settle rewrites the host's remembered value; nothing above 537 across the whole
  session, versus 2361 and climbing before). Zero crashes. The lockup's mechanism (unbounded accumulation +
  no settle) is eliminated at both ends.

**Mechanism, final statement:** iOS 26.x's host-side keyboard-height memory adds a fixed per-attach offset
and applies the remembered value on every attach; the host then *corrects* to the extension's content-derived
fitting size, if the extension's hierarchy yields one. Keyboards whose root view mirrors the container
(Aura's every configuration until today) give the correction path nothing to correct to, so they render at
the accumulated value forever — the growth, the gray box, and (once past ~3 cycles) the lockup. The fix is
to be correctable, not to win the container fight this file spent five days losing.

**Still open on this issue:** founder visual/typing confirmation of the arm-B build (numeric result is
unambiguous; regression risk in this change family is real and checked next), a Safari dismiss/reopen burst
through the original lockup protocol, and the founder's call on filing Apple Feedback for the platform-side
ratchet — the evidence is now arithmetic-grade with a stock-template repro. The 30ms one-step flash that
remains is the same class of transient every third-party keyboard shows on this OS (Gboard's "sliver").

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
