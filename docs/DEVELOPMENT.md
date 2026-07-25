# Aura — Development Process Documentation

> The single reference for **how this project is built and developed**. Read this before touching code. If it conflicts with another doc, this one wins for *process*; `planning/00-v1-scope.md` wins for *what* we build.
>
> Last updated: 2026-07-25. Maintained alongside the codebase — update it when process changes.

---

## 1. Project status (honest, as of this commit)

| Layer | State |
|---|---|
| **Planning** (scope, architecture, build plan, risk register, stack, classifier design, Phase-1 tasks) | ✅ Complete and internally consistent |
| **Research** (on-device LLMs, iOS keyboard APIs, iOS re-scope 9-path, hurdles, benchmarks, behavioral signals, content detection) | ✅ Complete, sourced |
| **Pre-flight docs** (Family Controls walkthrough, FDA-lawyer briefing, privacy posture, spike-1, spike-2 runbooks) | ✅ Written |
| **Classifier pipeline** (Python, pure-stdlib NB) | ✅ Works end-to-end; v0 baseline only (see §6) |
| **iOS keyboard skeleton** (`AuraKeyboardController.swift`) | ✅ Plumbing complete; ⚠️ classifier integration has a known bug (see §7 KNOWN-1) |
| **Swift classifier** (`AuraClassifier.swift`) | ⚠️ Written but **schema-mismatched** with the Python model — currently falls back to stub at runtime (KNOWN-1) |
| **GitHub repo** (`github.com/JDeez0/aura-keyboard`, private) | ✅ Live, `main` synced |
| **Family Controls entitlement** | ⏳ **NOT submitted** — long-pole, blocks Screen Time work |
| **FDA-lawyer consult** | ⏳ Not scheduled |
| **Phase 1 build** | ⏳ Not started (gated on pre-flight) |

**The one sentence that matters:** planning is done; the build hasn't started; the highest-leverage unblocked action is fixing KNOWN-1 and submitting the entitlement.

---

## 2. The build loop (how work flows)

```
planning/00-v1-scope.md  ──►  is this feature IN v1?
        │ yes                          │ no → log in §B, defer
        ▼
planning/07-phase1-tasks.md  ──►  which ticket (K/C/S/H/R/B/N/Q)?
        │
        ▼
implement on a branch  ──►  git commit (see §3)
        │
        ▼
does it pass the ticket's AC?  ──►  yes → merge to main → push
        │ no                              │
        ▼                                 ▼
keep working                        update this doc + relevant planning doc
```

**Rules:**
1. **Scope is the gate.** Every feature checked against `planning/00-v1-scope.md` §A (in), §B (out), §C (anti-goals), §F (the 4-question check). Default answer to "can we add X?" is *no*.
2. **One ticket per branch.** Branch naming: `<epic>/<ticket-id>-<slug>` (e.g., `classifier/c1-synthetic-dataset`, `keyboard/k3-reflect-card`).
3. **AC must pass before merge.** Each ticket in `07-phase1-tasks.md` has explicit acceptance criteria — don't merge until they're met.
4. **Update docs in the same commit as the change.** If you change how the classifier works, update `06-classifier-design.md` and this doc in the same commit. Drift is how scope rot happens (we've already corrected two drifts — see §8).

---

## 3. Git workflow

- **Repo:** `github.com/JDeez0/aura-keyboard` (private). **Default branch:** `main`.
- **Remote:** `origin` over SSH (`git@github.com:JDeez0/aura-keyboard.git`). Auth via `~/.ssh/id_ed25519` (fingerprint `SHA256:CnTQb8YDZFPTHVqW4kdQfDjGwL/oE4nimmCaGG1AuYI`, on file at github.com/settings/keys).
- **Commit style:** conventional-ish, imperative mood, first line ≤72 chars, body explains *why*. Reference ticket IDs (e.g., `classifier: C1 synthetic dataset (closes #12)`).
- **Commit cadence:** commit logical units; don't bundle unrelated changes. The classifier-port commit that also rewrote the keyboard controller is an example of acceptable bundling (they're one change); mixing the classifier with, say, a README tweak would not be.
- **Pushing:** `git push origin main` (or the feature branch). CI is not yet set up (`.github/workflows/` is empty — see §11 TODO).
- **No `gh` CLI in the dev environment** — repo admin (description, issues, settings) is done via the GitHub web UI. Issues can be created from `07-phase1-tasks.md` by pasting (see §10).

### `.gitignore` covers
Secrets (`.p8`, `.p12`, `.mobileprovision`, `.env`, `AuthKey_*.p8`, `GoogleService-Info.plist`, `**/secrets.*`) · Xcode (`xcuserdata/`, `DerivedData/`, `*.ipa`, `.DS_Store`) · Flutter (`Pods/`, `.dart_tool/`, `build/`) · models (`models/*.gguf|*.mlmodel|*.safetensors|*.onnx|*.tflite`) · Python (`__pycache__/`, `*.pyc`, `.venv/`) · `notes/*.local.md` (local-only notes, e.g. account details).

> ⚠️ **`nb_v0.json` IS committed** (in `classifier/models/` and copied to `app-host/keyboards/ios/`). It's small (~262 KB) and needed by the Swift classifier. Larger models (Phi-4-mini Q4 ~2 GB) are gitignored and downloaded on first launch.

---

## 4. Environment & tooling

### Where things run
| Component | Where it builds/runs | Notes |
|---|---|---|
| **iOS keyboard + host app** | **Your Mac + Xcode** | Cannot build/run iOS from the Linux dev env. Test on the physical **iPhone 15** (simulator lies about the 60–70 MB keyboard memory cap). |
| **Classifier training** (Python) | **Either env** — Linux dev env works (pure stdlib, no pip needed for v0) | See §6. |
| **Flutter host app** | Your Mac | Not yet scaffolded (`app-host/` has the keyboard only). |
| **MLX / deep LLM (bot)** | **Your Mac + iPhone 15** | MLX needs real Metal hardware — **does not work in iOS Simulator**. (hurdle H3) |
| **Docs, planning, git ops** | Either env | |

### Dev env (Linux) constraints (be aware)
- **No `pip`, no root.** Python is 3.13 stdlib only. The classifier v0 is pure-stdlib by necessity (see KNOWN-2). Anything needing numpy/sklearn/fasttext/torch must run on your Mac.
- **No `gh` CLI.** GitHub admin via web UI.
- **Can't compile/run Swift.** Swift code is written here but only compiles/tests on your Mac.

### Your Mac (what you need installed when Phase 1 starts)
- Xcode (latest) + your Apple Developer account (Individual, Team `3X37886R5C`, Account Holder = you).
- For the classifier upgrade path: Python 3 + `pip install fasttext onnxruntime` (C2/C4).
- For the bot (B1): the MLX Swift package (auto-resolved by SwiftPM) OR llama.cpp.
- Flutter (when the host app is scaffolded).

---

## 5. Repository layout (what lives where)

```
aura/
├── README.md                       ← minimal public-facing summary
├── docs/
│   ├── DEVELOPMENT.md              ← THIS FILE (process)
│   └── claims-language.md          ← 🟢/🟡/🔴 claim list (lawyer-ratified pre-launch)
├── planning/
│   ├── 00-v1-scope.md              ← THE scope (in/out/anti-goals) — read first
│   ├── 01-critical-analysis.md     ← the critical read of the original deck
│   ├── 02-architecture.md          ← the buildable v1 architecture
│   ├── 03-build-plan.md            ← phased, gated roadmap
│   ├── 04-risk-register.md         ← risks ranked
│   ├── 05-stack.md                 ← finalized tech stack
│   ├── 06-classifier-design.md     ← content classifier design (the core IP)
│   └── 07-phase1-tasks.md          ← Phase-1 ticket backlog (K/C/S/H/R/B/N/Q epics)
├── pre-flight/                     ← Phase 0 de-risk (do before building)
│   ├── README.md                   ← the queue + day-1 sequence
│   ├── 01-family-controls-entitlement-request.md
│   ├── 01a-how-to-submit-walkthrough.md   ← click-by-click
│   ├── 02-fda-lawyer-consult-briefing.md
│   ├── 03-privacy-posture.md       ← the moat
│   ├── spike-1-keyboard-read/      ← iPhone 15 feasibility probe (runbook)
│   └── spike-2-screentime-shield/  ← Screen Time shield probe (gated on entitlement)
├── app-host/
│   └── keyboards/ios/
│       ├── AuraKeyboardController.swift   ← keyboard VC, ring buffer, signal emitter, reflect card
│       ├── AuraClassifier.swift           ← NB classifier + StubClassifier (⚠️ KNOWN-1)
│       ├── nb_v0.json                     ← trained model (committed)
│       └── README.md                      ← iOS keyboard integration notes
├── classifier/                     ← Python training pipeline
│   ├── README.md                   ← honest v0 metrics + acceptance (NOT yet met)
│   ├── data/{train,test}.jsonl     ← 65 seeds → 455 examples
│   ├── models/nb_v0.json           ← trained model (source of truth; copied to ios/)
│   └── src/{generate_dataset,featurize,train,bias_audit,predict}.py
├── research/                       ← sourced research dumps (depth-2 multi-agent)
│   ├── on-device-llm-landscape.md, keyboard-api-landscape.md,
│   ├── ios-rescope-investigation.md (9-path), ios-rescope-raw-research.md,
│   ├── hurdles-deep-dive.md, hurdles-raw-research.md,
│   ├── content-detection-raw-research.md, behavioral-signals-raw-research.md,
│   ├── litert-and-small-llm-benchmarks.md, small-vlm-and-quantization.md,
│   └── original-deck.md            ← the pitch as provided
├── notes/                          ← working notes
│   ├── apple-account.md            ← sanitized stub (real details in .local.md, gitignored)
│   └── *.local.md                  ← gitignored local-only notes
└── models/                         ← large model files (gitignored; download-on-launch)
```

---

## 6. The classifier subsystem (in depth)

This is the core IP. Two implementations must stay in sync: **Python (training)** and **Swift (inference)**.

### Pipeline (Python, `classifier/src/`)
```
generate_dataset.py   →  data/{train,test}.jsonl   (65 dialect-balanced seeds → 455 augmented)
        │
        ▼
featurize.py          →  word unigrams+bigrams, char 3-5 grams (prefixes w:, wb:, c3:/c4:/c5:)
        │
        ▼
train.py              →  models/nb_v0.json  (multinomial NB, alpha=0.5, Laplace smoothing)
        │                 serializes: classes, log_prior, default_ll, fll, vocab_size
        ▼
bias_audit.py         →  dialect-stratified trigger-rate/precision (C3 harness)
predict.py            →  CLI + standalone reference inference object (mirrors Swift)
```

**Run it** (works in the Linux dev env — pure stdlib):
```
cd classifier
python3 src/generate_dataset.py
python3 src/train.py          # prints metrics + writes models/nb_v0.json
python3 src/bias_audit.py
python3 src/predict.py "you always do this to me"
```

### Honest v0 metrics (NOT production-ready)
| metric | v0 | target |
|---|---|---|
| Test macro-F1 | **0.626** | — |
| `high-regret-risk` P / R | 1.00 / 0.38 | P ≥ 0.7 |
| **Neutral false-nudge rate** | **28.6%** | **<10%** |
| Model size | 262 KB | <1 MB |

The 28.6% false-nudge rate is the key weakness — would erode trust. Closes via more/better data (C1) + FastText/char-CNN upgrade (C2). **Acceptance criteria in `classifier/README.md` are NOT yet met.**

### Swift inference (`app-host/keyboards/ios/AuraClassifier.swift`)
- Loads `nb_v0.json` from bundle at `viewDidLoad`; falls back to `StubClassifier` (rule-based patterns) if the model is missing/invalid.
- Implements `EscalationDetecting.score(text:) -> Double` (0–1) consumed by `AuraKeyboardController`.
- Converts 3-class posterior into a weighted 0–1 score (neutral=0, escalating=0.6, high-regret=1.0) modulated by confidence.

### ⚠️ KNOWN-1: Python↔Swift schema mismatch (MUST FIX before C4)
**The trained `nb_v0.json` will NOT load in Swift today.** The two sides disagree on the JSON schema:

| | Python `train.py` emits | Swift `AuraClassifier` expects |
|---|---|---|
| Priors key | `log_prior` (already log-probs, keyed by class) | `class_priors` (raw probs, then Swift takes `log()`) |
| Features key | `fll` (sparse per-class log-likelihoods) | `feature_log_probs` |
| Smoothing | `default_ll` per class | `feature_counts` (int) |
| Top-level | `classes`, `vocab_size` | (none) |

Additionally, the **feature names differ**: Python uses prefixes `w:`, `wb:`, `c3:`/`c4:`/`c5:` over the whole string; Swift uses `w_`, `wb_`(implied), `c_` over 2–3 grams *within words*. **Even if the schema aligned, the features wouldn't match** — the models would score noise.

**Fix (pick one, ticket it as part of C4):**
1. **Align Swift to Python** (recommended — Python is the source of truth): rewrite `AuraClassifier.init(json:)` to read `log_prior`/`fll`/`default_ll`, and rewrite `extractFeatures` to match `featurize.py` exactly (`w:`/`wb:`/`c3:`-`c5:`, char grams over the whole string). Add a round-trip test: same text → same score in Python `predict.py` and Swift.
2. Or align Python to the Swift schema (less work now, but Python is the training side — worse long-term).

**Until KNOWN-1 is fixed, the keyboard silently runs `StubClassifier`** (the `os_log` line `"Using StubClassifier..."` is the tell). Don't assume the NB model is live.

---

## 7. The keyboard subsystem (in depth)

`app-host/keyboards/ios/AuraKeyboardController.swift` — the real foundation (not the throwaway spike).

**Lifecycle & data flow:**
```
user types → textDidChange(textInput:)
               │  (only if hasFullAccess)
               ▼
          TextRingBuffer.append(last char)   ← in-RAM, 512-char cap, cleared on dismiss
               │
          sampleTimer fires every 3s ────────► sampleOnce()
               │                                  │
               │                                  ├─ buffer.snapshot() → classifier.score(text:)
               │                                  ├─ length-context modulation (+0.05 if >200 chars)
               │                                  ├─ AuraSignal { score, ruleID, ts, appBundleID, len }  ← NO TEXT
               │                                  ├─ SignalEmitter.emit() → UserDefaults(suiteName: group.com.jasper.aura)
               │                                  └─ if score ≥ 0.7 && !nudgeShown → show reflectCard
               ▼
          (derived signal only crosses to host app via App Group)
```

**Two-mode (App Store requirement, hurdle H1):** keyboard must be functional with Full Access OFF. `viewDidAppear` checks `hasFullAccess`; if false, shows an info card ("enable Full Access for full features") and **never hard-blocks typing**.

**Privacy enforcement (pre-flight/03):**
- `TextRingBuffer` is in-memory only; `clear()` on `viewDidDisappear`.
- `AuraSignal` has **no text field** — adding one is a review-rejection (enforced structurally).
- Classifier receives a snapshot; snapshot is local and discarded after scoring.
- `SignalEmitter` writes only derived signals to the shared `UserDefaults`.

**Wiring into Xcode** (when you create the project — see `app-host/keyboards/ios/README.md`):
1. Host app target `Aura` (`com.jasper.aura`); add Keyboard Extension target `AuraKeyboard` (`com.jasper.aura.keyboard`).
2. App Group `group.com.jasper.aura` on BOTH targets. Keychain Sharing + App Group in entitlements.
3. Info.plist: `RequestsOpenAccess = YES`, `NSExtensionPointIdentifier = com.apple.keyboard-service`, `NSExtensionPrincipalClass = …AuraKeyboardController`.
4. Add `nb_v0.json` to the keyboard target's Bundle Resources.
5. Run on iPhone 15, enable keyboard + Full Access, type in Notes.

**Memory budget:** keep total footprint **<50 MB** (the ~60–70 MB Jetsam cap is lower than it sounds once frameworks load). Test on the physical device — simulator allows far more. This is K5 + hurdle H4.

---

## 8. History of scope corrections (lessons learned)

This project has drifted from the founder's intent twice. Both times the fix was expensive (rewrites across many docs). Documenting so we catch it faster next time:

1. **Behavioral-primary drift.** After finding that emotion-from-text is biased (AAVE → "angry" 2.5×), I over-rotated and made *typing-speed* the primary detection signal. The founder corrected: **content is the signal** (the problem was "lengthy emotional messages" — about *what* is written). Fix: rewrote scope/arch/stack/tasks to content-primary; behavioral signals demoted to a minor contextual modulator. Commit `6312846`.
2. **One-shot-reflection / fixed-duration drift.** I hardcoded "1–3 min lockout" (from competitor research) and a "Phase-2 one-shot reflection prompt." The founder corrected: the reflection is **conversational** and **in v1**; the duration is **fully user-customizable**. Fix: rewrote scope §A, added Epic 5 (B1–B5), escalated MLX to critical-path. Commit `5f81ac2`.

**The pattern in both:** I let a research finding or competitor precedent override what the founder actually said the product was. **Mitigation:** every scope-affecting decision now goes through `00-v1-scope.md` §F (the 4-question check), and I ask before assuming (see §12).

---

## 9. Decisions registry (what's locked vs open)

### Locked (founder-confirmed)
1. Wellness-only for v1; suicide detection dropped (medical device).
2. iOS-first; Android Phase 3.
3. Real-time app-kill re-scoped (impossible on iOS consumer APIs — 9-path investigation).
4. One brand, one wedge (emotional-text regulation for adults).
5. On-device text, signal-only cloud.
6. MLX runtime + Phi-4-mini (Q4) to start; LFM2.5-8B-A1B Phase-2 swap-in.
7. Audience **18+** (teens = Phase 5+ gated). No marketing to minors.
8. **Free for v1**; pricing decided post-launch.
9. **Aura** is the real product name.
10. Bundle ID `com.jasper.aura`; App Group `group.com.jasper.aura`.
11. Repo: private, `github.com/JDeez0/aura-keyboard`.
12. Conversational bot (explains its interventions) is **v1**, not Phase 2.
13. Lockout duration fully user-customizable (minutes → capped max; critical apps exempt by default — *assumed, see open #3*).
14. Accountability partner is **v2**, not v1.

### Open (need founder input)
1. **Critical-app exemptions** — I assumed Phone/Maps/emergency are exempt by default (safety). Founder hasn't confirmed. Override if you want pure user sovereignty.
2. **Origin story positioning** — how far to lean on the TLE/hypergraphia story publicly; deferred to the lawyer's claims memo.
3. **MLX binding choice** (B1) — `lib_mlx` vs native SwiftUI+`mlx-swift` vs llama.cpp FFI. Go/no-go at Phase-1 ticket B1.

---

## 10. Pre-flight status (the gate before Phase 1)

| Task | Status | Blocks |
|---|---|---|
| Family Controls entitlement submitted | ⏳ **NOT DONE** | Screen Time feature (R epic), spike-2 |
| spike-1 (keyboard read + memory on iPhone 15) | ⏳ Not run | Confidence in keyboard feasibility |
| FDA-lawyer consult | ⏳ Not scheduled | Legal sign-off on claims/wellness lane |
| Privacy posture ratified | ⏳ Drafted (`pre-flight/03`), not ratified | App Store submission, marketing copy |
| Repo + git baseline | ✅ Done | — |
| Scope locked | ✅ Done | — |

**Gate P0:** entitlement submitted + lawyer confirms wellness-lane + privacy ratified + spike-1 passes. Phase 1 can start on the keyboard/classifier before the entitlement lands (those don't need it); only the Screen Time work (R epic) is gated.

---

## 11. Known issues & TODOs

### Known issues (in the code now)
- **KNOWN-1: Python↔Swift classifier schema mismatch** (§6). The trained model won't load in Swift → silent `StubClassifier` fallback. **Fix as part of C4.** Also: feature-name prefixes differ (`w:` vs `w_`) → must align featurizers.
- **KNOWN-2: No pip in Linux dev env.** Classifier v0 is pure-stdlib NB as a result. FastText/char-CNN (C2) requires running on the Mac.
- **KNOWN-3: `textDidChange` delta tracking is naive** — appends only the last char. Track last-seen length for a clean delta (K2).

### TODOs (process/infra)
- **CI** (`.github/workflows/`): no workflows yet. Add: Python classifier tests (run `train.py` + assert F1 floor), Swift build check (once Xcode project exists).
- **Issue creation:** `07-phase1-tasks.md` tickets (K1–Q5) → GitHub Issues. No `gh` CLI; paste manually or use the web UI.
- **Branch protection:** solo for now; add when a second contributor joins.
- **Model download flow:** v1 must download-on-first-launch (don't bundle the 2 GB Phi-4-mini in the IPA).
- **Bias audit enrichment:** `bias_audit.py` is a harness; needs richer dialect labels (SAE/AAVE/etc. per example) before C3 is meaningful. Currently all examples are `dialect=mixed`.

---

## 12. Working with the AI assistant (expectations)

To avoid repeating the two scope drifts:
- **Don't assume scope is locked** if the founder hasn't said it directly. If unsure, **ask** (especially for: pricing, audience, feature in/out, anything medical-adjacent, anything that changes the loop).
- **Founder's words beat research findings.** If a paper says X is hard/biased, the answer is "engineer around it," not "abandon X" — unless the founder agrees to abandon.
- **Honest numbers over impressive ones.** The classifier's first run reported F1=1.0 (leakage); the honest 0.626 was more useful. Never dress up metrics.
- **Surface assumptions explicitly** — e.g., "I assumed critical-app exemptions; override if wrong."
- **When you can't run something (iOS, MLX, pip), say so** and hand off the exact steps rather than pretending.

---

## 13. Quick reference — the 5 commands you'll actually use

```bash
# Sync with remote
cd /home/jasper/projects/aura && git pull origin main

# Retrain the classifier (after editing seeds/features)
cd /home/jasper/projects/aura/classifier && python3 src/generate_dataset.py && python3 src/train.py

# Test the classifier on a phrase
python3 src/predict.py "you always do this and i swear i'm done"

# Copy the freshly-trained model into the iOS keyboard bundle
cp classifier/models/nb_v0.json app-host/keyboards/ios/nb_v0.json

# Commit + push
cd /home/jasper/projects/aura && git add -A && git commit -m "…" && git push origin main
```
