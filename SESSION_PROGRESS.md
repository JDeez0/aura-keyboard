# Aura — Project Log

A dated record of **decisions, gates and material changes**. Newest first.

**What goes in here:** a founder decision, a gate pass or fail, a scope change, a cut, a risk that opened or closed, a milestone. One entry, a few lines, with the evidence.
**What does not:** session transcripts, narration of what an assistant did, or "documents created" tables. The 2026-07-25 transcript that used to occupy this file is preserved verbatim at [`planning/archive/2026-07-25-session-log.md`](planning/archive/2026-07-25-session-log.md) — a dated transcript is provenance, not a project artefact, and it does not scale past a handful of sessions.

**Format:**

```
## YYYY-MM-DD — <headline>
**Decision / Change:** what
**Why:** the reason, in one or two lines
**Impact:** what it changes in the plan, scope, or schedule
**Evidence:** file, commit, measurement, or sign-off
```

---

---

## 2026-12-07 — The keyboard had not compiled since 2026-09-09; the first cloud build found it

**Finding:** the first Codemagic archive of `main` failed at `CompileSwift` in `AuraKeyboard` with
`AuraKeyboardController.swift:3194:34: value of type 'LexiconSuggestionEngine' has no member 'contractionSuggestion'`. The method is declared on `Lexicon` (which the engine owns); the call landed with the 2026-09-09 contraction commit (`360ce3c`). **The keyboard target has therefore been unbuildable for three months**, and no Linux check could see it: `AuraKeyboardController.swift` is excluded from `Package.swift`, the Swift tests call the method on a `Lexicon` (where it exists), and `swift_parse_check.sh` is syntax-only. It was caught by the only mechanism that can catch it — a real Xcode 26.6 compile — which the Codemagic workflow provides and which had not been run since the fix that introduced the defect.
**Change:** `engine.lexicon.contractionSuggestion(for: word)` (no behaviour change, same method through the object that declares it). `main` at `0284c7f` now archives cleanly, and the IPA contains all five bundles.
**Impact:** there is a working device build path again, from Linux, without the Mac VM: Codemagic API trigger → artifact download → `pymobiledevice3 apps install`. This is also the first time any of the 2026-12-07 controller changes (caret-trust veto, `WordCommitOutcome`, band-collapse-per-field, the `allowsSelfSizing` wiring) have been compiled. The parse check's blind spot is now demonstrated, not theorised.
**Evidence:** build `6b17649b5a2575cc096228ca` (failure, log line 694) → `0284c7f` (fix, #279) → build `6b17658e61504a0c67c935c8` (success); IPA `~/Downloads/aura-builds/AuraHost-0284c7f.ipa` (2.3 MB, 5 bundles, `com.jasperdeen.aura` 0.1.0/1).

---

---

## 2026-12-08 — Session review: one real fix, and a height problem that is the platform's

**Honest summary (founder's judgement, recorded as given):** most of the height work did not change what a user feels. One thing did, and it was blocking everything else — **the keyboard target had not compiled since 2026-09-09** (#279). Every fix merged in those three months went into a tree that could not build, and no Linux check could see it. The first cloud archive found it immediately.

**Measured, not inferred:** the host gives the extension **216 pt** on the first appearance after a cold app launch and **242** afterwards, and never re-measures inside a session. 216.0 is the stock keyboard's own keys-only area (`planning/16`: 240.5 container − 24.5 dock strip). Seven single-variable builds tested five mechanisms (allowsSelfSizing, preferredContentSize, intrinsic invalidation, reloadInputViews, early chain install, input-view constraints, conform-then-grow). None moved the first number; one showed that on iOS 27 `inputView === view`, which is why all input-view levers were no-ops.

**Process failures, recorded:** measurement came sixth when it should have been first (the overlay produced more in one build than four levers); five of the seven levers were the same idea with a different API; two self-inflicted regressions (an oscillating fit rule, and a band-to-keys gap with the wrong sign); one lever built and never installed.

**State:** `main` carries the compile fix, the build/install loop and the caret fixes verified on device (#281, #284). The height redesign is held on `fix/276-simple` — it removes the clipping but permanently shortens caps 2.9%, and the founder has not seen the current build. The problem is not resolved, and the two honest options both leave the cold/warm difference in place; `docs/fixes/session-review-2026-12-08.md` says so plainly, and `docs/research/apple-feedback-cold-launch-height.md` carries the platform report.

## 2026-12-08 — The cold-launch height difference is the host's, measured and closed

**Finding:** a diagnostic build that renders its numbers on screen (PG008 forbids logging them) measured the pair on an iPhone 15 / iOS 27.0: view **242** in both states, container and window **216** on the first appearance after a cold app launch, **242** after app activation. The host picks the session height itself, does not re-measure inside a session, and the extension cannot influence the first session through any API this file can reach. Six builds tested five mechanisms (`allowsSelfSizing`, `preferredContentSize`, `invalidateIntrinsicContentSize`, `reloadInputViews`, early constraint install, in-session grow, input-view constraints); none moved it. The key grid is pixel-identical cold and warm — only the suggestion band differs.
**Why it took six:** every lever but the last was a variant of "ask the host to re-measure after it sized the window", which the measurement says is hopeless. The overlay should have come before the first lever; it produced more in one build than four levers did. Lever C was built and never installed — a process error.
**Closed:** gh#276 is host-owned, measured and reported; the Feedback draft with the repro and the numbers is `docs/research/apple-feedback-cold-launch-height.md`. Also corrected a source comment this measurement falsified: on iOS 27 `self.inputView === self.view`, so "the input view" is not a separate object to constrain.
**Evidence:** device overlay readings and screenshots (cold `s216 w216`, warm `s242 w242`); builds `6b17...` for levers A–G; `docs/fixes/height-diagnosis.md`; gh#276 (closed). 991 Linux tests; parse 194 files.

## 2026-12-07 — The height bug is a cold-launch container clip, not the suggestion band

**Finding (founder repro + two screenshots, measured):** the keyboard is ~17 pt shorter on the **first** appearance in an app that was not already loaded, persists across keyboard dismiss/reopen, and is fixed only by backgrounding the app and returning. Pixel measurement of the pair: key row tops and row pitch are identical (684/750/819/879 px; 66 px), the suggestion text sits at the same offset above the keys (21 px) and is present in both, while the panel's top edge is **20.5 px (~17 pt) lower** with the loss entirely above the bar's text. That is a **clip at the top of the band** by a host container that is 17 pt short — not the per-field collapse (which is empty, by design, and field-triggered), not a surplus slab, not the dock row, not a layout-profile change.
**Why:** the container is the host's (KNOWN-12: it matches the requested height on 0/984 samples; declaring 300 vs 700 pt never changed the rendered size). A cold launch creates the input session with a remembered/default height (~225 pt vs Aura's 242.4); dismiss/re-show keeps that session, app activation creates a new one that measures the already-laid-out extension.
**Impact:** gh#261's remaining height question splits into two tracks — the per-field collapse (decided: keep) and host session sizing (gh#276). No Aura constraint can add height; the levers are `inputView.allowsSelfSizing`, `preferredContentSize`, an early forced measure, the offset trick, in that order, one variable per build.
**Also changed:** `useInputViewAllowsSelfSizing` was **dead code** — defined and never read, so any past experiment with it tested nothing. Now applied in `viewWillAppear` (not `viewDidLoad`, a documented hazard), still `false`: landing it changes no behaviour.
**Evidence:** `docs/fixes/height-diagnosis.md` ("the cold-launch signature"); gh#276; gh#277; `KeyboardChromePolicy.swift:27`; the two founder screenshots measured with `tools/screenshot_profile.py`. 991 Linux tests, 0 failures; 194-file parse.

---

## 2026-12-07 — Keyboard height: the model is correct, and the per-field difference is kept on purpose

**Decision / Change:** re-derived every input to the root-view height and checked it against the device log (220.726 keys + 21.7 bar = 242.43, measured 242.33), then separated the five mechanisms that can move the painted top edge. Two consequences were not previously written down: a container shortfall of 21.7 pt or less is geometrically identical to a collapsed suggestion band (only clipped bar *text* distinguishes them), and the system dock row moves the keys with the top edge (24.5 pt, toggled by `hasDictationKey`, which the code never reads). Established that gh#261 parts 1–2 cannot *add* height: a required height plus a bottom pin already resolves when the container is short, and the host clips the overflow; only `inputView.allowsSelfSizing` and the offset trick change what the host grants. **Founder decision: the per-field 21.7 pt difference stands** — Aura matches the system keyboard's no-QuickType behaviour rather than carrying a permanent empty strip. Parts 1–2 remain held until a build can compile them.
**Why:** the remaining "intermittent" variance was implicitly treated as a defect; the audit shows it is mostly the deliberate `isCollapsed` rule (which includes any host field with `autocorrectionType = .no`, hence "not obvious which/when"), and the unexplained carry-over was already fixed in #264.
**Impact:** no source change. The height question is now diagnostic, not speculative: a screenshot pair plus `tools/screenshot_profile.py` identifies the mechanism, with the decision table in `docs/fixes/height-diagnosis.md`.
**Evidence:** `docs/fixes/height-diagnosis.md`; `tools/screenshot_profile.py` (validated against the 2026-08-06 screenshot's known ~202 pt dead band); `KeyboardBandHeight.swift`; `KeyboardChromePolicy.swift:27`; gh#261 comment.

---

## 2026-12-07 — Fourth pass on the caret report: an automatic rewrite now needs a second, synchronous witness

**Decision / Change:** investigated the founder's recurring "the keyboard changes a word when I go back to it" report for the fourth time, this time against the assumption the first three fixes share: that `documentContextAfterInput` is fresh. It is not guaranteed to be (Apple documents nothing; third-party keyboards report per-line truncation and host-specific desync), and the code treats an empty read as "not mid-word", which is also what a caret at the end of the document returns. A throwaway harness modelled the stale read and proved four reachable mechanisms: (M1) an empty/stale after-read reproduces the original gh#257 corruption verbatim (`defin|itely` → `definitelyitely`); (M2) a stale *before*-read after Aura's own `adjustTextPosition` (space-bar drag) computes the delete count for the old word and executes it at the new caret; (M3) `applyRetroCorrection` ran even when the commit had correctly declined, and used the caret fragment as the whole next word (`i their the|re` + space → `i they're the re`); (M5) the double-space shortcut turned a mid-word split into `defin. itely`. Fix: `TextEditing.commitIsTrustworthy` requires, for every *automatic* replacement, that Aura's own recorded typed characters (`TapTrace.typedWord`, quote-folded) spell the word in front of the caret — fail-closed on an empty trace, which also covers M2. `commitPendingWord` returns `WordCommitOutcome` so `insertSpace` gates the retro step and the double-space shortcut on a whole committed word. The revert tuple carries `prefixBeforeWord`, closing KNOWN-9 without depending on `selectionDidChange` attribution. Two adjacent defects fixed: reverting an apostrophe correction failed because the document holds U+2019, and a next-word prediction tap inserted only a space (the gh#257 `deleteCount > 0` guard); and the tap trace is now recorded at insertion rather than at touch-down, because a punctuation commit runs before its mark is inserted and a slide-off key never activates.
**Why:** three prior fixes addressed the arithmetic and the revert semantics; none removed the single point of failure, so the reported symptom survived every one of them.
**Impact:** a word Aura did not type is never automatically rewritten or corrected; editing inside a word no longer lets the retro step rewrite the word before it; a prediction tap works again. **Not verified:** all of it in the controller (excluded from the Linux target, no Mac build available), and whether real hosts return empty/stale reads. Device checklist in `docs/fixes/caret-commit-trust.md`.
**Evidence:** `docs/fixes/caret-commit-trust.md`; `CaretCommitTrustTests.swift` (14 tests); `Autocorrect.swift` (`commitIsTrustworthy`, fold-aware `revertPlan`); `AuraKeyboardController.swift` (`WordCommitOutcome`, `replaceCurrentWord(automatic:)`); `planning/19` fourth-pass section. 991 Swift tests, 0 failures, 11 skipped; `check.sh` 8/8; 194-file parse.

---

## 2026-12-07 — gh#261, first part: the band's collapse state is now decided per field

**Change:** `suggestionBar.isCollapsed` had one writer (`updateSuggestions`, reached only through a document sync) and `resetForNewField()` did not reset it, so a reused controller carried the previous field's collapse — 21.7 pt of missing band, the only mechanism that lowers the top edge without moving or clipping the keys. `readHostFieldTraits()` now decides it beside the traits that decide it. Separately, the band's live constants moved into `KeyboardBandHeight` (pure Foundation) and `KeyboardBandHeightTests` now pins 21.7 / 0, the 220.73 pt grid at 393 pt and the 242.43 total instead of the stale 45 / 214 literals that made a 21.7 ↔ 0 flip invisible to every test. Three contradictory comments corrected (`SuggestionBarView` "45 pt", `KeyboardBandHeight` "45pt", `KeyboardLayout` "grid total 240.5").
**Why:** the founder's newest sign points *down* and no previous height investigation covered it; and the tests could not see the flip, so no earlier green run licensed any claim about the band.
**Impact:** the first-frame collapse surprise should be gone on the next build. Parts 1–3 of the issue (satisfiable constraint graph, yielding band priority, 24 pt capped surplus absorption) are held for a Mac build — `AuraKeyboardController.swift` is excluded from `Package.swift`, so constraint changes cannot be compiled here and a blind priority change is how this codebase produced a latent type error before. Part 3's cap is a judgement with no measurement behind it.
**Evidence:** `docs/fixes/top-edge-geometry-fix.md`; `KeyboardBandHeight.swift`; `KeyboardBandHeightTests.swift` (973 Swift tests, 0 failures); `readHostFieldTraits()`.

---

## 2026-12-07 — Caret state: a stale tap trace is no longer scored, a refused revert no longer eats a backspace

**Decision / Change:** fixed the two bugs found while tracing gh#257. (a) **gh#258** — the spatial corrector's per-word touch buffer was aligned with the current word by a length comparison only (`tapBuffer.count == word.count`), so after a host-side caret move a same-length word was scored against a different word's coordinates; `cachedCorrection` had the same gap keyed on `(word, previous)`. Replaced with `TapTrace` (point **and** character per tap, pure Foundation, in the Linux target): alignment now requires the tapped characters to spell the word, and the cache key carries the trace's fingerprint including rounded coordinates. `syncFromDocument` additionally drops the trace and cache when the preceding text cannot be explained by the document growing or shrinking at its end. (b) **gh#259** — `revertCorrection` declined a revert with a bare `return` after `didActivate` had already consumed `pendingRevertibleCorrection`, so the backspace deleted nothing. The branch arithmetic moved into `TextEditing.revertPlan(precedingText:literal:corrected:)` returning an optional plan; the controller's `revertCorrection` is now `-> Bool` and a refusal falls through to the ordinary single delete.
**Why:** both are silent quality bugs a user reads as "autocorrect is randomly wrong" and "the keyboard ignored me". Neither was reachable by any existing test because they lived in a 4,400-line UIKit file that no Linux compiler sees.
**Impact:** corrector behaviour changes only where the trace provably does not describe the word, and the refusal direction is fail-safe (no spatial scoring, or one deleted character, never a corrupted word). The controller wiring remains unverified until a device pass; recorded as such in `docs/fixes/caret-state-fix.md`.
**Evidence:** `TapTrace.swift`, `Autocorrect.swift` (`revertPlan(precedingText:…)`, `isContiguousChange`), `AuraKeyboardController.swift`, `app-host/keyboards/ios/KeyboardTests/CaretStateTests.swift` (21 tests), `docs/fixes/caret-state-fix.md`. 968 Swift tests, 0 failures, 11 skipped; swift build and 193-file parse green.

## 2026-12-07 — The Linux gate is green; three failures were environment, not code

**Change:** `.mlvenv/` (a 1.8 GB gitignored Python venv) was missing from all three scanners' skip lists, producing 9 false "committed secret" findings and 47,000+ lint findings; added it to `scripts/lint_text.py`, `scripts/privacy_guard.py` and `scripts/check_docs_links.py`. Corrected 70 stale file references left by the `app-host` move (pre-move paths such as `keyboards/ios/…`, `ios/AuraHost/…`, `Core/…`), stopped formatting third-party citations (KeyboardKit, Gboard dumps, OSX-KVM, FlorisBoard) as claims that a file exists in this repository, and declared the two paths documents instruct an engineer to create in `PLANNED_PREFIXES`. One broken anchor fixed.
**Why:** a gate that is red for reasons unrelated to the repository teaches everyone to ignore it, and every later claim inherits that unreliability.
**Impact:** `bash scripts/check.sh` now reports 8 passed / 0 failed. `#205`'s mechanical half is done; its KNOWN-ISSUES staleness remains.
**Evidence:** commits `c8817f1`, `f22f4b9`; PR #262. check.sh output pasted in the PR.

## 2026-12-07 — gh#257 landed: a corrected word is never rewritten from inside itself

**Change:** merged #260 (`71c5109`). Every commit path derived its delete count from `documentContextBeforeInput` alone, so with the caret inside a settled word "the current word" was a prefix of it, and the replacement deleted the prefix and left the rest stranded. `TextEditing.isCaretInsideWord(after:)` + `followingText:` on `replacementPlan` now decline the edit mid-word; the user's own keystroke still lands.
**Why:** founder-reported corruption, reproduced deterministically (45 of 45 truncations stranded characters before the guard, 0 after).
**Impact:** the UIKit wiring is still unverified — `documentContextAfterInput` is asynchronous on device and the controller is not in the Linux target. On-device confirmation is owed on gh#257 before it closes.
**Evidence:** `docs/fixes/caret-mid-word-fix.md`; `app-host/keyboards/ios/KeyboardTests/MidWordCaretTests.swift` (8 tests).

---

## 2026-10-04 — OD-11: adopt the needle model for reflection-memory retrieval (§A.5); recommend retrieval-only scope

**Decision / Change:** filed the needle integration as **OD-11** in `03-build-plan.md` §8 and risk **R36** in `04-risk-register.md`, backed by decision brief [`planning/17-needle-integration-decision.md`](planning/17-needle-integration-decision.md). Recommendation: **adopt needle, in scope, only for §A.5 reflection-memory retrieval** — embed each reflection, surface a "resembles a past reflection" card beside the current one. Key findings: needle is **not** a chat model (cannot replace the bot, OD-1); cannot run in the keyboard process (memory/latency); cannot classify in real time (the host never sees raw text — `RuleEvaluator` is enum-only); and the **Cactus engine variant is disqualified on license** (a $2M-funding-or-$2M-revenue cap) — use only `libneedle.a` (Apache-2.0), statically linked into `AuraHost` via Swift FFI.
**Why:** §A.5 ("bot references past reflections over time") is in scope, and needle's embeddings upgrade it from structural/count matching to semantic similarity — the one needle capability that survives Aura's gates. The research (three-iteration deep dive) ruled out every other needle use on evidence.
**Impact:** if approved, adds a new host-app model dependency + a 5th `StoreFile` for vectors (wired into `erase()`/`exportJSON()`), and a "resembles a past reflection" retrieval card. **Does not** touch the keyboard, the bot, or the shield. One open product sub-decision (17 §5): retrieval card (ship) vs. narrative (defer) — recommendation is retrieval, consistent with the count-only insight rule.
**Evidence:** `planning/17-needle-integration-decision.md`; `03-build-plan.md` §8 OD-11; `04-risk-register.md` R36; research appendix `~/needle_in_aura_FINAL.md` (supersedes `~/needle_in_aura_ios_path.md`, `~/needle_in_aura_deep_analysis.md`). Open engineering item = half-day `libneedle.a` static-link spike on a physical iPhone 15 (R36).

## 2026-09-09 — Remove the "fm1 no available" banner (gh#256 spike off)

**Change:** the Foundation Models diagnostic spike was left ON, so every keyboard
appearance printed its availability verdict ("fm1 avail NO <reason>" — always NO on
devices without Apple Intelligence) into the suggestion bar, where it sat on top
of the keyboard. The spike answered its question (framework reachable, daemon
unavailable on this hardware); `runFoundationModelsSpike` is now **false** so the
banner no longer appears. Code stays behind the flag for a future
Apple-Intelligence device.

---

## 2026-09-09 — "Keys appear but don't respond" — empty-hit-map self-heal

**Investigation:** the intermittent dead-keyboard bug (keys render, taps do nothing, only
dismiss-and-re-show works; reproducible via iMessage image-**Reply**). Critical re-reading of the
touch path (`TouchDecoder.bestCandidate` resolves every tap to SOME key and only returns nil on
an EMPTY list) narrows the mechanism: it is NOT stale-but-populated geometry (which would pick
the nearest *wrong* key), it is an EMPTY `cachedCandidates`/`hitTargets` on the view receiving
the touch. With an empty hit map, `KeyboardView.hitTest` bailed to `super.hitTest`, handing the
touch to a bare `KeyView` with NO wired touch handling in unified-dispatch mode — a silent
dead-tap. Dismiss/re-show forces a fresh layout that repopulates the cache, which is why it
always fixes it.

**Change (KeyboardView.swift, hit-arbitration):** `hitTest` in unified mode now returns `self`
(the container) for any in-bounds, interactive touch even when the hit map is empty — never a
handler-less `KeyView`. `arbitratedKey` self-heals an empty map by re-solving the key frames from
the CURRENT bounds (the same geometry painting uses, reconstructed at tap time) and retries once,
storing the rebuild so the next touch is a cache hit. New `KeyboardView.selfHealCount` diagnostic
counts self-heals so a device capture can confirm the mechanism (should climb 1:1 with the
symptom). Normal path unchanged (cached lookup; the full re-solve only ever runs on a miss).

**Impact:** a painted-but-empty keyboard now becomes tappable on its first tap instead of
requiring dismiss/re-show. No paint change; no new persisted state.

**Verification still required (not possible on Linux, UIKit-gated):** a Mac build + on-device
check — confirm `selfHealCount` climbs on the iMessage image-Reply repro, and that the bug is
gone. Parse-check + existing 936 tests + privacy/whitespace pass.

**Evidence:** `KeyboardView.swift`, `TouchDecoder.swift` (bestCandidate semantics).

---

## 2026-09-09 — Contractions: auto-commit where decisive, one-tap suggestions elsewhere

**Decision / Change:** made typing contractions ("we're", "you're", "its") natural and
conservative at the same time. (a) `RetroCorrector`'s following-word sets widened — the everyday
predicatives ("your happy/sorry/ready/tired/here/done..."), bare intensifiers, and the
sentence-initial "Were so/very/about to/home..." class now AUTO-COMMIT to the contraction when
the right context makes it near-certain (a subject-less sentence-initial "were" cannot be the
past tense; a possessive can't take "your here/not/that"). (b) A one-tap bar SUGGESTION for the
valid-word confusables restoration cannot reach: `LexiconSuggestionEngine.contractionSuggestion`
(an inverse index + an explicit `your→you're / their→they're / there→there's` table) offers
the contraction as a non-default, never-auto slot — so typing "were" surfaces "we're" without
breaking the founder rule that a correctly-typed real word is never silently rewritten.

**Why:** the founder wanted "context to naturally suggest" contractions while typing. The OOV
dropped-apostrophe spellings already auto-restored; the gap was the VALID-word confusables.

**Impact:** contractions converge more often (auto where the evidence is decisive) and are
always reachable one tap away where it is not. No new persisted state — no privacy change.

**Evidence:** `RetroCorrector.swift`, `Autocorrect.swift` (`contractionSuggestion`),
`SuggestionComposer.swift` (+`contraction` slot), `AuraKeyboardController.swift` (contraction
bar wiring + removal of a duplicate `let decision` from the scheduleCorrectionBar acceptance
integration — a latent type error the parse check can't catch, would have failed a Mac build).
Tests in RetroCorrectorTests, ApostropheRestorationTests, SuggestionBarLogicTests. 936 pass;
privacy guard + swift parse green.

---

## 2026-09-09 — Autocorrect "knows it was right": accepted-corrections store + revert-safety

**Decision / Change:** the autocorrect system learned the ACCEPTED side of a correction. New
`AcceptedCorrectionsStore` (durable, `pre-flight/03` carve-out) remembers `literal→corrected`
pairs the user kept twice (typed past a correction with no revert), the controller graduates a
kept correction at the next word boundary (`pendingAcceptedCorrection` →
`commitAcceptedCorrection()`), and re-typing an accepted literal converges on that SAME accepted
form — on BOTH correctors: the legacy `LexiconSuggestionEngine.autocorrection` and the active
context-aware `TapAwareCorrector` path (`applyContextCorrection` + `scheduleCorrectionBar`),
which now treat an accepted literal as a forced `.autocorrect(accepted)` decision. Explicitly: a
backspace/caret-drag no longer reverts a corrected word unless the caret is still right after it
(`revertCorrection` is now tail-anchored and `didDragCursorBy` clears the revert state).

**Why:** the system previously only ever recorded *rejection*; every corrected word stayed
tentative forever, so going back to edit re-triggered correction of settled words and a
surviving backspace-revert deleted the *wrong* word after a caret move — "it reverts everything
around it."

**Impact:** the durable-knowledge privacy carve-out is extended by one records-class (same
sandbox/backup/wipe discipline as learned vocabulary — founder approved for durable). Session
revert behaviour is safer. `teh`-style literal re-typing converges on the accepted correction.
`revertCorrection` now caret-anchors (never deletes a word that is no longer in front of the
caret) and handles every commit style — space, word-ending punctuation, or no trailing
character — by deleting exactly the corrected word plus its one commit character, instead of
assuming a trailing space. Rejection always overrides acceptance, in the engine and the
store.

**Evidence:** `app-host/keyboards/ios/AcceptedCorrections.swift`,
`AcceptedCorrectionsTests.swift`, `Autocorrect.swift`, `AuraKeyboardController.swift`,
`pre-flight/03-privacy-posture.md`. All 622 Linux keyboard tests pass.

---

## 2026-08-11 — KNOWN-12 fixed and closed; CI disabled in favor of the pre-commit gate

**Change:** the launch-blocking iOS keyboard lockup (KNOWN-12, #201) is fixed by
`useContentDrivenHeightChain` (commit `6e78275`) and founder-confirmed on-device. Root cause proven
numerically: iOS 26.x host-side keyboard memory inflates by a fixed offset per attach and only a
content-derived fitting size lets the host correct it; Aura's container-filling layouts were never
correctable. A stock-template control probe (`tools/minimal-kbd`) isolated platform vs Aura halves.
**Decision (founder):** GitHub Actions disabled repo-wide (macOS runner billing); the test gate moved
into the pre-commit hook (`scripts/preflight.sh` now runs Swift/Python/parity suites conditionally,
installed via `core.hooksPath`).
**Impact:** the keyboard is usable on-device; the remaining transient is the same ~30ms flash all
third-party keyboards show. NEW CONSTRAINT (#203): App Store uploads have required Xcode 26 / iOS 26 SDK
since 2026-04-28, the Mac VM (macOS 14.8.7) cannot run Xcode 26 (needs Sequoia 15.6+), and with Actions
off there is currently NO submittable-build path — resolve before any TestFlight/App Store milestone.
Apple Feedback decision tracked in #204 (draft: `docs/research/apple-feedback-known12.md`).
**Evidence:** #201 (closed, full numeric chain), `docs/KNOWN-ISSUES.md` 2026-08-11 entries.

## 2026-08-06 — iOS build/sign/install pipeline merged; verified on a physical iPhone

**Change:** the device-bringup branch (`Aura.xcodeproj` generation on Linux, VM-side signing, Linux-
side install via `pymobiledevice3`, a real Android IME) merged to `main` after sitting unreconciled
for four days. `docs/DEVICE-BRINGUP.md` now records the machine topology and the actual failure
modes encountered getting there (SSH-session code-signing trap, tar-vs-rsync symlink/permission
loss, UDID provisioning).
**Why:** reconciling it also surfaced two real bugs from the same investigation: a per-field privacy
gap (state persisted across a focus change within one keyboard appearance — a password field could
inherit a prior field's scoring/autocorrect permission) and a layout bug the founder found on a live
device (the keyboard reserving the home-indicator gap twice, producing a large dead zone above the
system dock row).
**Impact:** `docs/DEVICE-BRINGUP.md` §5's status table is the honest record of what's verified where.
Keyboard extension *behaviour* on-device is still not systematically measured — the next device pass
is for exactly that.
**Evidence:** commits `75ea39c` (merge), `926af55` (home-indicator fix), `c5e0b9b` (key visual
convergence). `docs/KNOWN-ISSUES.md` KNOWN-10, KNOWN-11.

## 2026-07-26 — Planning consolidated to one plan of record

**Change:** Three competing build plans and three Phase-1 task lists collapsed into one of each. Twelve superseded documents moved to `planning/archive/` unchanged, each with a superseded header. New: `planning/README.md` (index), `09-dependency-risk-matrix.md`, `10-phase-gates.md`, `11-beta-recruitment.md`, `12-onboarding-question-set.md`. `04-risk-register.md` rewritten and renumbered. Root `README.md` and `docs/DEVELOPMENT.md` rewritten.
**Why:** the documentation contradicted itself on the two largest questions in the project — whether the conversational bot is in v1, and whether the host app is Flutter or SwiftUI — and no reader could determine current intent without ~9,000 lines. That is a project risk, now logged as R15.
**Impact:** `planning/03-build-plan.md` and `planning/07-phase1-tasks.md` are the only current planning documents. Five unresolved contradictions are recorded as open decisions **OD-1 … OD-5** in the build plan §8 and filed as issues; they are **not** resolved and the plan states its default assumption for each. Schedule restated honestly: 10–14 months full-time-equivalent to a public iOS v1 including the bot, against the archived plans' 6 and 9–10 month figures.
**Also corrected:** `00-v1-scope.md` §E said "the four IN-capabilities" where §A lists six · architecture constraints renamed `C1–C8` → `CON1–CON8` to stop colliding with classifier ticket IDs · Screen Time tickets renamed `R1–R3` → `SH1–SH3` to stop colliding with risks · host-app tickets renamed `H1–H6` → `A1–A6` to stop colliding with hurdles.
**Evidence:** `planning/README.md`; `planning/archive/`.

## 2026-07-25 — Plan revised twice in one session; second revision never ratified

**Change:** A working session produced (a) a plan built around adopting the IoTone Flutter starter with the bot moved onto the Phase-1 critical path, then (b) a "realistic v2" that cut the Flutter host app for SwiftUI, moved the bot to Phase 2, and made Screen Time optional.
**Why:** the first revision was judged over-scoped for a solo founder; the second cut ruthlessly.
**Impact:** **The v2 revision cut a founder-locked scope item** (`00-v1-scope.md` §A.3, the conversational bot) without founder sign-off, and the founder's stated position on Android ("we should be doing iOS and Android") was never reconciled with the analysis concluding solo + AI cannot. Both were left open and are now OD-1 and OD-4.
**Evidence:** `planning/archive/2026-07-25-session-log.md`; commit `12b173e`.

## 2026-07-25 — Development process documented

**Change:** `docs/DEVELOPMENT.md` written — build loop, git workflow, environment split, classifier and keyboard subsystems, decisions registry, known issues.
**Evidence:** commit `33641e1`.

## 2026-07-24 — Swift classifier integrated (with a defect)

**Change:** `AuraClassifier.swift` added with the trained `nb_v0.json` committed alongside it.
**Impact:** the Swift model schema and featurisation do **not** match the Python trainer, so the keyboard silently falls back to a stub classifier — logged as KNOWN-1, and as risk R12. Documentation elsewhere claimed the real model was live, which it was not. Closing ticket: C6 (parity harness).
**Evidence:** commit `ffb6f93`; `docs/KNOWN-ISSUES.md`.

## 2026-07-24 — Scope rewritten around personalisation; bot moved into v1

**Decision (founder):** the post-intervention reflection is **conversational**, is **in v1**, and the lockout duration is **fully user-customisable** — correcting an assistant-introduced "one-shot reflection in Phase 2, fixed 1–3 minute lockout" drift taken from competitor research.
**Impact:** scope §A rewritten to six capabilities; the on-device LLM moved onto the v1 critical path.
**Evidence:** commit `5f81ac2`; `docs/DEVELOPMENT.md` §"History of scope corrections".

## 2026-07-24 — Scope parameters locked

**Decision (founder):** 18+ only · free for v1 · "Aura" is the real product name.
**Evidence:** commit `6edb81e`.

## 2026-07-24 — Detection realigned to content-primary

**Decision (founder):** the signal is **what the message says**, not typing speed — correcting an assistant-introduced behavioural-primary drift that had been adopted in reaction to bias findings in emotion-from-text research. The response to bias is to engineer around it, not to abandon content understanding.
**Impact:** scope, architecture, stack and tasks rewritten; behavioural signals demoted to a contextual modulator.
**Evidence:** commit `6312846`.

## 2026-07-24 — Classifier v0 baseline

**Change:** pure-stdlib Naive Bayes pipeline; dataset generated from hand-authored dialect-balanced seeds.
**Impact:** first honest metrics. An initial run reporting F1 = 1.0 was leakage; the corrected figure was far lower and far more useful. Acceptance criteria are **not** met.
**Evidence:** commit `7b41d93`; `classifier/README.md`.

## 2026-07-23/24 — Foundations

Apple Individual developer account confirmed (Team ID in `notes/apple-account.md`, not this repo — founder is Account Holder) · bundle ID `com.jasper.aura` locked · Phase-1 iOS keyboard skeleton added · Family Controls entitlement walkthrough, FDA-lawyer briefing, privacy posture and spike runbooks written · original pitch deck preserved verbatim and critically analysed; the headline "real-time content → disable apps" feature found impossible on consumer iOS after a nine-path investigation, and the product re-scoped around the in-keyboard surface.
**Evidence:** commits `eb56e0a`, `ef7e625`, `394b10a`, `3d640d3`.

---

## 2026-09-09 — Dead keys: self-heal fix pushed, stale ipa identified, lifecycle investigation underway

**Bug:** keys appear but don't respond — taps are silently dropped. The user's repro is a present/dismiss/re-present lifecycle pattern (tap image → reply → exit reply while still touching image → tap typing bar → dead keys). Always in "weird niche cases" where the keyboard was already up in a non-standard capacity.

**What was done:**
- Self-heal fix (81b9ac1) pushed to `origin/main` — rebuilds empty hit cache on tap miss
- FM1 diagnostic banner off (2b22590) pushed to `origin/main`
- **Critical finding:** the `.ipa` the user tested (AuraHost(1).ipa, Sep 9 17:31) was built from OLD code — remote main was at 8707670, the fixes weren't pushed yet. The self-heal fix has **never been tested on-device**.
- Lifecycle investigation: traced the full present/dismiss/re-present path through `viewWillAppear` → `viewDidLayoutSubviews` → `KeyboardView.layoutSubviews` → `cachedCandidates` population. The self-heal covers the gap between layout and first tap.
- `neutralizeForeignRecognizerDelays()` suppresses the system gesture gate that eats buffered touches
- `useContentDrivenHeightChain = true` means `teardownForDismissal()` does NOT zero `keyboardView.frame`, so stale geometry isn't the issue in the active path
- No second mechanism found that would cause persistent dead keys even with the self-heal fix working

**Next step:** user must rebuild via Codemagic (fresh build from new code) and retest the exact repro. If dead keys persist even with the fix in the binary, there's a second mechanism to investigate.

**Evidence:** commits `2b22590`, `81b9ac1`; `git ls-remote origin main` confirmed fix was not on remote when ipa was built; `KeyboardView.swift` hit-test/touch/lifecycle code; `AuraKeyboardController.swift` lifecycle and teardown code.

---

## Standing items

**Not started, longest lead time:** the Family Controls entitlement request (~20 minutes of work, days-to-weeks of Apple's time) and the FDA-lawyer consult. Both gate downstream work; neither is scheduled.

**Open decisions:** OD-1 … OD-5 in [`planning/03-build-plan.md`](planning/03-build-plan.md) §8. Every schedule figure in this repository is contingent on them.

**Gates passed:** none. P0 (pre-flight) is not yet met.
