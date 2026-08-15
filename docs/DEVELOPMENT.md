# Aura — Development Guide

> **How this project is built.** Read this before touching code.
> **Precedence:** `planning/00-v1-scope.md` decides *what* we build · `planning/03-build-plan.md` decides *when* · this file decides *how*. If this file conflicts with another doc on process, this one wins.
>
> Last updated 2026-08-02. Update it in the same commit as the process change it describes.
>
> **Getting code onto a phone — iOS and Android — is [DEVICE-BRINGUP.md](DEVICE-BRINGUP.md).** This file is process; that file is machines, access and deployment.
> **Actually running a device test pass — for a cold Claude session picking this up with no prior context — is [DEVICE-TEST-PASS.md](DEVICE-TEST-PASS.md).**

---

## 1. Fifteen-minute orientation

| Question | Answer |
|---|---|
| What is this? | An iOS keyboard extension that scores typed text for regret-risk on-device, nudges, optionally shields apps, and explains itself via an on-device LLM in a host app |
| What state is it in? | Building. The iOS app is generated, signed and installed on a physical iPhone (2026-08-02); test suites exist in all three languages (Python 175, Swift 21, Kotlin 74) and CI runs the Linux gate. Still open: the v0 classifier does not meet its own bar, and on-device behaviour is unmeasured |
| What's the plan? | `planning/03-build-plan.md`. **Read §8 first** — five unresolved decisions govern everything |
| What do I work on? | `planning/07-phase1-tasks.md`, one ticket per branch |
| What can I break irreversibly? | The privacy guarantee. See §7 |

---

## 2. Environment: what runs where

This is the constraint that shapes everything. **The Linux dev environment cannot compile, sign or run an iOS app.** Two things that sound Mac-only are not: `Aura.xcodeproj` is *generated* on Linux by XcodeGen (`tools/xcodeproj/generate.sh`), and the Swift classifier's own tests run on Linux against a hand-built sysroot (`scripts/swift_test.sh`). Anything touching UIKit, signing or the extension is Mac-only. Machines, access and deployment: [DEVICE-BRINGUP.md](DEVICE-BRINGUP.md).

| Work | Linux dev env | Mac + iPhone | Notes |
|---|---|---|---|
| Planning, docs, git | ✅ | ✅ | |
| Classifier training, evaluation, bias audit | ✅ | ✅ | Pure Python 3.13 stdlib by necessity — no pip, no root here |
| Reading/writing Swift | ✅ | ✅ | It can be *written* on Linux. It cannot be compiled, so it is **unverified until a Mac builds it** |
| Compiling Swift, running the keyboard, XCTest | ❌ | ✅ | |
| Memory / thermal / battery measurement | ❌ | ✅ **physical device only** | The simulator does not enforce the ~60–70 MB keyboard cap. Simulator numbers are worthless |
| Screen Time (FamilyControls, shields) | ❌ | ✅ physical device + entitlement | Simulator does not support Family Controls |
| On-device LLM (MLX) | ❌ | ✅ physical device | MLX needs real Metal hardware; it does not run in the simulator |
| Anything needing numpy / sklearn / torch / fasttext / pytest | ❌ | ✅ | See §4 |

**The rule that follows from this:** if you did not run it, say so. Write "not verified — cannot build in this environment" and hand off the exact steps. Never report a test as passing that you did not execute. A plausible-looking Swift diff is a hypothesis.

### Linux setup
```bash
git clone git@github.com:JDeez0/aura-keyboard.git
cd aura-keyboard
python3 --version          # expect 3.13.x
python3 -c "import sys; print(sys.prefix)"
```
That is the whole setup. There are no dependencies to install, deliberately — see §4.

### Mac setup (needed the day Phase 1 starts)

1. Xcode (latest) + command line tools.
2. Apple Developer account signed in — Individual account, founder is Account Holder. The Team ID is **not recorded in this repo**: see `notes/apple-account.md`, which points at the gitignored `apple-account.local.md` holding it. Builds read it from `$(AURA_DEVELOPMENT_TEAM)`. Ask for it; do not paste it into a tracked file.
3. A physical **iPhone 15** registered for development.
4. Python 3 with `pip` for the classifier upgrade path (`fasttext`, `onnxruntime`) — ticket C2/C4.
5. **Do not create the Xcode project by hand.** It is generated from `app-host/ios/project.yml` — which already encodes the targets, the App Group `group.com.jasper.aura` on both, the keyboard `Info.plist` keys, `nb_v0.json` in Bundle Resources, and the Family Controls entitlement gating. Run `tools/xcodeproj/generate.sh`. Editing the generated project in Xcode's UI does not persist.
6. Build, install and enable the keyboard: [DEVICE-BRINGUP.md](DEVICE-BRINGUP.md) §4.

> Bundle ID and App Group are `com.jasperdeen.aura` / `group.com.jasper.aura`. Some archived documents use `io.aura.apphost` / `group.io.aura` — those are **wrong**; they came from a template guide. A mismatched App Group fails **silently**, which is why K4/A6 require a startup round-trip check.

---

## 3. The build loop

```
planning/00-v1-scope.md  ─► is this in v1?  ── no ──► log in §B, defer. Done.
        │ yes
        ▼
planning/07-phase1-tasks.md  ─► which ticket?  (K/C/S/A/B/SH/N/Q)
        │
        ▼
branch: <epic>/<ticket>-<slug>      e.g. classifier/c6-parity-harness
        │
        ▼
implement ─► every AC met, with evidence (§8) ─► update the docs the change invalidates
        │
        ▼
merge to main ─► push
```

**Branching.** One ticket per branch. Never commit directly to `main` for anything non-trivial.
**Commits.** Imperative mood, ≤72-char subject, body explains *why*. Reference the ticket: `classifier: C6 add Python↔Swift parity harness`. Logical units only — don't bundle a README tweak with a model change.
**Docs in the same commit.** If you change how the classifier works, `planning/06-classifier-design.md` and this file change in the same commit. Drift between code and docs is how this project acquired three contradictory build plans.
**Never create `-v2` / `-updated` / `-realistic` versions of a planning doc.** Edit the current one. This is risk R15 and it has already cost this project a full consolidation pass.

---

## 4. The classifier

Two implementations of one model must agree: **Python trains, Swift infers.** They have disagreed before (KNOWN-1 / risk R12) and the keyboard silently scored noise while the docs claimed otherwise.

### Run it (Linux, no install needed)
```bash
cd classifier
python3 src/generate_dataset.py     # seeds -> data/{train,test}.jsonl (+ manifest)
python3 src/train.py                # -> models/nb_v0.json, prints + writes metrics
python3 src/bias_audit.py           # dialect-stratified trigger rate / precision
python3 src/predict.py "you always do this and i swear i'm done"
```

Copy a freshly trained model into the keyboard bundle:
```bash
cp classifier/models/nb_v0.json app-host/keyboards/ios/nb_v0.json
```

### Non-negotiables for anything touching the classifier
- **Deterministic.** Two runs from the same seed file produce byte-identical output. Seeds are keyed independently of iteration order — Python's per-process hash randomisation has already broken this once.
- **Split by authored seed, never by augmented row.** Augmented variants of a held-out seed appearing in training inflates the score and hides the generalisation gap. This has already happened once.
- **Metrics are emitted by the run**, as a machine-readable artefact. Never hand-transcribe a number into a README — that is how an F1 of 1.0 caused by leakage got published as a result.
- **Parity is proven, not assumed.** Ticket C6: one fixture set, both implementations, identical scores within a stated tolerance, enforced in CI.
- **The bias audit is a ship-blocker** and is only meaningful with real per-example dialect labels. A run where everything is labelled `mixed` measures nothing.

### Tests
All three ports have suites now (Python 175, Swift 21, Kotlin 74) and CI runs the Linux gate; broadening coverage is still ticket Q5 and still Phase-1 gating. Standards:
- Python: `unittest` from the stdlib (`python3 -m unittest discover -s classifier -p 'test_*.py'`). No pytest — it cannot be installed here.
- Swift: XCTest. The classifier suite runs on Linux via `scripts/swift_test.sh`; the `model_sha256` check skips there (no CryptoKit) and only counts on a Mac. Anything touching UIKit is Mac-only.
- Kotlin: `gradle :core:test :classifier:test`, no Android SDK required.
- **Every privacy invariant in §7 gets a test.** An untested privacy guarantee is a marketing claim.
- Every bug fixed gets a regression test naming the `KNOWN-` ID.

---

## 5. The keyboard

`app-host/keyboards/ios/` — the real Phase-1 foundation, not the throwaway spike.

```
user types → textDidChange (only when hasFullAccess)
   → TextRingBuffer.append   (in RAM, capped, cleared on viewDidDisappear)
   → sampling timer fires    (never per keystroke — battery + accuracy)
       → buffer.snapshot() → classifier.score(text:)
       → length-context modulation
       → AuraSignal { score, ruleID, ts, appBundleID, len }   ← NO TEXT FIELD
       → SignalEmitter.emit() → App Group
       → above threshold → show reflect card
```

**Two modes are mandatory.** With Full Access OFF the keyboard must be a genuinely good keyboard — real keys, autocorrect, globe button. Not a wall asking for a permission. This is an App Store requirement (hurdle H1) and the most common rejection cause for this class of app. **Never hard-block typing, in any state, for any reason.**

**Memory.** Keep total footprint under 50 MB sustained; the Jetsam cap is ~60–70 MB and frameworks consume it quickly. Use weak/unowned references to the input view controller. Measure on a physical iPhone 15 over a 30-minute session.

---

## 6. Coding standards

**Both languages**
- Clarity over cleverness. This code will be read by a lawyer's technical reviewer and possibly by a security auditor.
- Name things after the domain (`escalationScore`, `reflectCard`, `derivedSignal`), not the mechanism.
- No dead code, no commented-out blocks, no TODOs without a ticket ID.
- No new dependency without a written reason in the commit body — every dependency in a keyboard extension is memory you don't have.

**Swift**
- Swift API Design Guidelines. Explicit access control; `internal` is not a default you get to skip thinking about.
- **No force-unwraps and no `try!` in the keyboard target.** A crash in a keyboard extension takes down typing in whatever app the user is in.
- Value types for anything crossing a boundary. `AuraSignal` is a struct with no text field and it stays that way.
- `os_log` with the right privacy level. **Never** `%@` an interpolated user string.

**Python**
- Standard library only. If you need a third-party package, the work runs on the Mac and the script says so at the top.
- Type hints on anything non-obvious. Module docstrings explain *why*, especially where a subtlety has already bitten (determinism, split-by-seed).
- Scripts are deterministic and re-runnable, and write their outputs to a known path.

**Copy that a user can see** — in either language, or in a plist — goes through `docs/claims-language.md`. Nothing 🟡 or 🔴 ships. That includes error strings, notification text, shield copy and anything the bot can say.

---

## 7. Privacy code-review rules

These are not guidelines. A change that violates one does not merge, regardless of who wrote it or how convenient it is.

1. **Raw typed text lives in exactly one place: the in-RAM ring buffer.** It is never written to a file, `UserDefaults`, Keychain, a log, a crash report, an analytics event, a network request, or a database.
2. **The derived signal has no text field.** Adding one — even "just a hash", even "just the first word" — is a rejection. Enforce it in the type, not in a review comment.
3. **The LLM's input is derived signals plus the user's own authored text** (their goals, their rule wording, their onboarding answers). Buffer contents never reach it. This is risk R22 and it is a one-line mistake with existential consequences.
4. **Nothing derived from typed content leaves the device.** Telemetry is counts and scores. If a payload's size varies with what the user wrote, stop and think again.
5. **The crash reporter is scrubbed and opt-in.** Default-on crash reporting on a keyboard for this population is not acceptable.
6. **Deleting means deleting.** "Delete all my data" empties the store, not a flag.
7. **New storage requires a decision about data at rest** — Data Protection class, backup inclusion, retention (risk R21). Onboarding answers and reflections are the most sensitive strings this app holds.

**Checklist for any PR touching the buffer, the signal, storage, logging, networking, or LLM input:**

- [ ] Can raw text reach disk, a log, the network, or the LLM by any path in this diff?
- [ ] Is there a test that fails if someone later adds such a path?
- [ ] Does the privacy label in the App Store submission still match what this code does?
- [ ] Does `pre-flight/03-privacy-posture.md` still describe reality?

Privacy-critical changes get a second reader. With a solo founder that is hard (risk R16) — at minimum, sleep on it and re-read the diff cold.

---

## 8. Definition of done

A ticket is done when **all** of these are true. Not "mostly".

1. **Every acceptance criterion in `07-phase1-tasks.md` is met, with named evidence** — a test, a committed artefact, a measured number, or a recorded walkthrough. "Looks right" is not evidence.
2. **Device-dependent criteria were measured on a physical iPhone.** Simulator results do not count for memory, thermal, battery, Screen Time or MLX.
3. **Tests exist and pass**, including a regression test for any bug fixed.
4. **CI is green** (once Q5 lands).
5. **Privacy checklist in §7 completed** if the diff touches any of the listed surfaces.
6. **User-visible copy passed the claims gate** (`docs/claims-language.md`).
7. **Accessibility handled at build time** — VoiceOver labels and hints on anything new. Not deferred to a later pass; a retrofit is always worse.
8. **Docs updated in the same commit** — the design doc, this file, `docs/KNOWN-ISSUES.md`, whichever the change invalidates.
9. **No new `KNOWN-` issue introduced silently.** If you knowingly leave something broken, it gets an entry and a ticket.
10. **A decision was recorded** in `SESSION_PROGRESS.md` if the ticket resolved a scope question, a gate, or a cut.

Anything short of this is "merged", not "done", and it should say so in the commit body.

---

## 9. Git

- **Repo:** `github.com/JDeez0/aura-keyboard`, private. Default branch `main`. SSH remote.
- **`gh` CLI is installed but not authenticated** in the dev environment — repo administration happens through the web UI.
- **Committed model files:** `nb_v0.json` (~262 KB) is committed in both `classifier/models/` and `app-host/keyboards/ios/`. Large models (Phi-4-mini Q4, ~2 GB) are gitignored and downloaded on first launch — never bundle them in the IPA.
- **`.gitignore` covers** secrets (`.p8`, `.p12`, `.mobileprovision`, `.env`, `GoogleService-Info.plist`), Xcode artefacts, Flutter artefacts, large model formats, Python caches and `.venv/`, and `notes/*.local.md`.
- **Never commit** an entitlement file containing a Family Controls key before the entitlement is granted, a provisioning profile, or anything under `notes/*.local.md`.

---

## 10. Decisions

**Locked (founder-confirmed):** wellness-only, self-harm detection out of v1 · iOS-first · real-time app-kill re-scoped as impossible on consumer iOS · one brand, one wedge · on-device text, signal-only cloud · 18+ audience, teens Phase 5+ · free for v1 · "Aura" is the real name · bundle ID `com.jasperdeen.aura` · repo private · **the conversational bot is v1, not Phase 2** · lockout duration fully user-customisable · accountability partner is post-v1.

**Open — see `planning/03-build-plan.md` §8:** OD-1 bot in v1 vs Phase 2 (the archived v2 plan contradicts the locked decision above) · OD-2 Flutter vs SwiftUI host app · OD-3 does a shield-less v1 ship · OD-4 Android timing · OD-5 how the training data gets built. Plus: critical-app exemption defaults (assumed, never confirmed), public origin-story positioning (deferred to the lawyer's memo), and the eventual model swap.

---

## 11. Working with an AI assistant on this codebase

This project has drifted from founder intent **twice**, both times because an assistant let a research finding or a competitor precedent override what the founder actually said the product was — once making typing speed the primary signal instead of content, once turning the conversational bot into a one-shot Phase-2 prompt with a fixed lockout. Both cost multi-document rewrites. The consolidation this file was rewritten in was a third instance of the same class: plans revised without founder sign-off.

- **Founder's stated intent beats research findings.** If the literature says a thing is hard or biased, the answer is "engineer around it", not "abandon it" — unless the founder agrees to abandon it.
- **Do not assume a decision was made.** If it isn't in §10 Locked, ask. Especially for scope, pricing, audience, and anything medical-adjacent.
- **Surface assumptions in writing.** "I assumed X; override if wrong" — as done for critical-app exemptions.
- **Honest numbers over impressive ones**, always. The first classifier run reported F1 = 1.0 because of leakage; the corrected, much lower number was the useful one.
- **Say what you could not run.** Linux cannot build iOS. State it and hand off the steps.
- **Never open a competing document.** Edit the current one, or say why it needs to change.

## Seeing the app, not just compiling it (2026-08-15)

Three gates, in increasing cost and decreasing frequency:

| | catches | cost |
|---|---|---|
| `scripts/swift_test.sh` | pure-logic regressions | ~16s, Linux |
| `scripts/vm_build.sh` | anything that does not compile, including all SwiftUI | ~2 min, macOS VM |
| `scripts/vm_screenshot.sh` | launch crashes, blank screens, layout disasters | ~3 min, VM simulator |

The third exists because of a specific failure. The onboarding interview
shipped a screen with nothing on it and no way forward, and every gate above it
was green — a view that compiles and does nothing looks exactly like one that
works, to a compiler. It was found by opening the app.

`vm_screenshot.sh` launches and photographs; it does not tap. Reaching a screen
behind several taps needs XCUITest, which is not built yet.
