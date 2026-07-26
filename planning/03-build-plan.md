# Aura — Build Plan (v3, current)

**Status:** CURRENT plan of record. Written 2026-07-26. Supersedes three earlier build plans (see §9).
**Precedence:** [`00-v1-scope.md`](00-v1-scope.md) decides *what* v1 is. This doc decides *when and in what order* it gets built. [`docs/DEVELOPMENT.md`](../docs/DEVELOPMENT.md) decides *how* we work. Where this doc and the scope doc disagree, **the scope doc wins and this doc is the bug.**
**Companions:** [`04-risk-register.md`](04-risk-register.md) · [`09-dependency-risk-matrix.md`](09-dependency-risk-matrix.md) · [`10-phase-gates.md`](10-phase-gates.md) · [`07-phase1-tasks.md`](07-phase1-tasks.md)

> **Read §8 "Open decisions" before you use any number in this document.** Five unresolved founder decisions move the timeline by months. This plan states what happens under the *default* answer to each, and names the alternative.

---

## 1. What we are building (one paragraph, no hedging)

An iOS keyboard extension that scores the **semantic content** of what the user is typing for escalation / regret-risk, entirely on-device; shows an in-keyboard pause card when a user-defined trigger fires; optionally shields user-pre-selected apps for a user-chosen duration via Screen Time; and hands off to a host app where an **on-device LLM conversationally explains why it intervened** and remembers past reflections. 18+, wellness-only, free at launch, iOS-first. Raw typed text never persists and never leaves the device.

That is `00-v1-scope.md` §A, capabilities 0–5 — **six** of them. All six are in v1.

---

## 2. Honest schedule (read this before the phase tables)

**The published estimates in the archived plans are not supported by their own arithmetic.**

- `archive/03-build-plan-v2-realistic.md` headlines "Phase 1 = 12–14 weeks". Its own companion task list (`archive/07-phase1-tasks-v2.md` §"Total Effort") totals **86 person-days without Screen Time (17 weeks) or 98 with it (20 weeks)**, then quietly reports a "realistic estimate" of 15–18 weeks. Three numbers, one document.
- Every plan prices **Epic C (classifier) at 3–4 weeks** while its acceptance criterion is "≥5,000 labelled, licence-documented, dialect-balanced examples **per class**" plus a passing bias audit. Today the repo has 65 hand-authored seeds. Producing ~15,000 curated, dialect-balanced examples with a defensible provenance trail is not a 3–4 week solo task; it is the single largest under-estimate in the whole plan set and is a **months-scale** item unless the scope of the dataset is cut or the labelling is paid for.
- No plan budgets for: fixing the Python↔Swift model parity bug (KNOWN-1), writing the first test in the repo, standing up CI, or the founder's iOS learning curve. All four are real, unstarted work.

**What I actually believe, for a solo founder working full-time with heavy AI assistance:**

| Milestone | Honest estimate | Why |
|---|---|---|
| Pre-flight complete (gate P0) | **2–4 weeks** of elapsed time, ~1 week of work | Dominated by waiting on Apple + the lawyer, not by effort |
| Phase 1 gate (keyboard + classifier that *meets its own gate* + host app + nudge + 2-week beta) | **20–28 weeks** | 17–20 weeks of bottom-up estimate + the dataset reality + zero existing tests/CI |
| Conversational bot working on-device | **+8–12 weeks** | `lib_mlx` is v0.1.1; `mlx-swift` is the mature path but is a Swift-only path (see OD-2) |
| Public v1 launch on iOS (polish, claims review, submission, App Review round-trips) | **+6–10 weeks** | App Review rejection on a Full-Access keyboard is likely on first submission (R9) |
| **Total to public iOS v1 with the bot** | **10–14 months full-time-equivalent. Plan to 12.** | |
| Android parity on top of that | **+10–16 weeks and realistically a hire** | See OD-4 |

The archived "6 months" (`archive/03-build-plan-v2-realistic.md:6`) and "31–37 weeks" (`archive/03-build-plan-v1-flutter-iotone.md`) figures should not be quoted to anyone. If the founder is working part-time, multiply elapsed time accordingly.

**The two things that will actually set the date**, and neither is engineering:
1. How the classifier dataset gets built (see OD-5).
2. Apple — the Family Controls entitlement and App Review (see [`09-dependency-risk-matrix.md`](09-dependency-risk-matrix.md)).

---

## 3. Current state (2026-07-26)

| Area | State |
|---|---|
| Planning docs | Consolidated today; three competing build plans archived |
| Classifier (Python) | Pure-stdlib multinomial NB v0, end-to-end runnable. Metrics are v0-honest and **do not meet the ticket's acceptance criteria** — see `classifier/README.md` for current numbers |
| Swift classifier port | Present; historically schema-mismatched with the Python model (KNOWN-1) — under active repair |
| iOS keyboard | Source-only, no Xcode project committed: key layout, ring buffer, sampling timer, signal emitter, reflect card, mode handling. **Never compiled or run on a device.** |
| iOS host app | Native Swift/SwiftUI model layer being scaffolded under `app-host/ios/AuraHost/` — note this *pre-empts* open decision OD-2 |
| Tests | First files appearing; **no suite, no coverage of the privacy or parity invariants** |
| CI | **None** — `.github/workflows/` is empty, so no acceptance criterion in this plan is currently enforced |
| Apple Family Controls entitlement | **Not submitted.** This is the longest external lead time in the project and nobody has started it |
| FDA-lawyer consult | Not scheduled |
| Android | No code, no decision |

The code is growing quickly, but none of it has been compiled for iOS or measured on hardware, and none of it is covered by CI. Markdown still outweighs verified behaviour by a wide margin, and that — not line count — is the honest summary of where this project is.

---

## 4. Pre-flight (gate P0) — before Phase 1 feature work

Pre-flight is not a phase you "do", it is a set of long-lead external dependencies you **start on day one and then work around while they run.** Effort is about a week; elapsed time is 2–4 weeks and mostly out of our hands.

| # | Task | Effort | Blocks | Owner |
|---|---|---|---|---|
| P0-1 | **Submit the Family Controls entitlement request** (`pre-flight/01a-how-to-submit-walkthrough.md`) | 20 min | Screen Time epic, spike-2, App Store submission | Founder (Account Holder only) |
| P0-2 | **Book + run the FDA/healthcare-lawyer consult** (`pre-flight/02-…`) | 1 h + prep | Public claims, `docs/claims-language.md` ratification, marketing copy | Founder |
| P0-3 | **Ratify the privacy posture** (`pre-flight/03-privacy-posture.md`) | 1 h | Privacy label, Full Access copy, code-review rule | Founder |
| P0-4 | **Run spike-1** — keyboard text read + memory on a physical iPhone 15 | 1–2 h at a Mac | Confidence in the whole keyboard premise | Founder (Mac required) |
| P0-5 | **Decide OD-1 … OD-5** (§8) | — | Phase 1 shape and Phase 1 estimate | Founder |
| P0-6 | **Write the onboarding question set** → [`12-onboarding-question-set.md`](12-onboarding-question-set.md) — *a draft now exists; it needs founder edit, not creation* | 2–3 h | Onboarding build, bot personalisation | Founder |
| P0-7 | **Beta recruitment plan** → [`11-beta-recruitment.md`](11-beta-recruitment.md) — *drafted; needs founder to name actual people* | 2 h | Phase-1 gate (a beta needs testers) | Founder |
| P0-8 | Run spike-2 — Screen Time shield apply/lift | 2–4 h at a Mac | Screen Time epic | Founder, **gated on P0-1 approval** |
| P0-9 | Stand up CI (`.github/workflows/`): run the classifier training + assert a metric floor; add a Swift build job once an Xcode project exists | 4 h | Nothing, but everything decays without it | Either |

**Gate P0 (see [`10-phase-gates.md`](10-phase-gates.md) for the checkable version):** P0-1 submitted · P0-2 memo received and claims language ratified · P0-3 ratified · P0-4 passed · OD-1…OD-5 answered · P0-6/P0-7 signed off.

**What Phase 1 does *not* wait for:** entitlement *approval*. Keyboard, classifier, signals, host app and nudge work all proceed without it. Only the Screen Time epic and spike-2 are gated. (Earlier docs contradicted each other on this; this is the resolution.)

**Spikes.** Three are live: spike-1 (keyboard read + memory), spike-2 (Screen Time shield). A third — **on-device LLM feasibility on the iPhone 15** — is required and does not exist yet; it is folded into ticket B1. The "Flutter ↔ Swift IPC" spike from the archived v1 plan is void unless OD-2 selects Flutter. The Android accessibility spike is deferred with Android.

---

## 5. Phase 1 — "The keyboard sees and speaks"

**Goal:** a TestFlight-able iOS build that types, detects, nudges, shields (if the entitlement lands), and — per scope §A.3 — explains itself conversationally.
**Tickets:** [`07-phase1-tasks.md`](07-phase1-tasks.md).
**Estimate:** 20–28 weeks (§2). **Gate:** [`10-phase-gates.md`](10-phase-gates.md) §P1.

| Epic | What | Gating? |
|---|---|---|
| **K** — Keyboard foundation | Two-mode shell (works with Full Access OFF), real key layout, ring buffer, reflect card, App Group, memory hygiene | Yes |
| **C** — Content classifier | Dataset, training, bias audit (ship-blocker), export, on-device inference, escalation score + debounce, **Python↔Swift parity harness** | Yes — and it is the critical path |
| **S** — Signal emission | Text-free derived-signal struct, App Group IPC | Yes |
| **H** — Host app | Onboarding, rules builder, settings, minimal insights | Yes |
| **B** — Conversational bot | On-device LLM, chat surface, "explain why" grounding, memory of past reflections, per-rule bot-message customisation | **Depends on OD-1.** Default = yes, in v1 |
| **R** — Screen Time | FamilyControls auth + picker, shield apply/lift, shield UI | Only if entitlement granted; documented fallback if not |
| **N** — Notifications | Time Sensitive notification linking into the app | No (parallel) |
| **Q** — Hardening | Privacy audit, battery, a11y, mock App Review, TestFlight beta | Yes |

**Sequencing.** C and K run in parallel from day one; C is the long pole because of the dataset. S depends on C. H is independent and can absorb slack. B depends on H and on OD-2 (the host-app framework determines which LLM binding is available). R is opportunistic. Q is last and is not compressible — it contains the privacy audit, which is the thing that protects the brand.

**Cuts, in the order we would take them if the gate is in danger:**
1. Cut R (Screen Time) — ship nudge + notification + bot. Already the fallback if the entitlement is late.
2. Cut N (notifications).
3. Cut the insights screen from H.
4. Reduce the classifier to a lexicon/keyword regret-risk model with a documented precision floor. **The bias audit is still a ship-blocker even for a lexicon model** — a hand-written word list is not automatically unbiased.
5. Last resort: B moves to Phase 2 — **this is a scope change to `00-v1-scope.md` §A.3 and requires founder sign-off, not a schedule decision.**

We do **not** cut: the two-mode keyboard (App Store requirement), the bias audit, the privacy audit, or the beta.

---

## 6. Phase 2 — "Depth"

**Estimate:** 8–12 weeks. **Only starts after the P1 gate passes.**

- Whatever was cut from Phase 1 under §5, in the order it was cut.
- Richer insights (weekly trends, time-of-day, per-app patterns) — the "self-knowledge" value.
- Scheduled / multi-condition rules (time-window, app + content).
- Classifier v2 trained on consented beta signal data (**derived signals and user-authored rule text only — never captured messages**).
- Deeper personalisation: the onboarding question set feeds bot behaviour.
- Model swap evaluation (Phi-4-mini → alternatives) once there is a device benchmark.

---

## 7. Phase 3 (Android) and Phase 4 (launch)

**Phase 3 — Android.** Blocked on OD-4. If taken: 10–16 weeks and realistically one Android hire. Android keyboard (`InputMethodService`), same model file via a cross-platform runtime, AccessibilityService + overlay blocker, `FOREGROUND_SERVICE_SPECIAL_USE` with an honest justification, Play pre-submission review. The one thing Android buys that iOS cannot do is a real-time overlay pause screen.

**Phase 4 — Polish, brand, launch.** 6–10 weeks. Brand and voice; full VoiceOver pass; the Full Access permission moment redesigned to be honest and least-scary; clinical advisor review of the bot's reflection prompts; external privacy review; counsel sign-off on every public claim; TestFlight → App Store. Budget for **at least one App Review rejection cycle**.

Phase 4 can run *before* Phase 3 — a v1 iOS launch does not need Android. Under the default answers in §8 that is exactly what happens: Pre-flight → 1 → 2 → 4 (launch) → 3 (Android).

**Phase 5+ (post-traction, sequenced lowest-risk first):** accountability partner · drunk-text / time-window rules · prose improvement · screen-time-reduction mode · second brand · teen (13–17) access with its own legal gate · medical-device path with FDA counsel (where suicide/self-harm detection lives, and nowhere else).

---

## 8. Open decisions — needs the founder

These are the contradictions consolidation could **not** resolve. Each is filed as a GitHub issue. Until answered, the "default" column is what this plan assumes.

### OD-1 · Is the conversational bot in v1, or Phase 2?
- **In v1:** `00-v1-scope.md:27` ("**This is the heart of the v1 experience**"), §D, §G; `README.md`; `docs/DEVELOPMENT.md` locked decision 12; `research/hurdles-deep-dive.md:62,64,143`. This was an explicit founder correction (commit `5f81ac2`, recorded in `docs/DEVELOPMENT.md` §8 drift 2).
- **Phase 2:** `archive/03-build-plan-v2-realistic.md:17,57,367`; `archive/07-phase1-tasks-v2.md:201`; and — still live and unfixed — `05-stack.md:48` ("the deep LLM is Phase 2, not Phase 1") **inside the same file whose one-line summary at `:6` makes the bot the headline**; `06-classifier-design.md:37,94,100`; `pre-flight/03-privacy-posture.md:26,62`; `models/README.md:8`. `pre-flight/02-fda-lawyer-consult-briefing.md:24` describes v1 to the lawyer as "a short on-device reflection prompt" — **with no bot at all**, which means the legal briefing currently describes a different product.
- **Default in this plan:** bot is **in v1**. The scope doc has declared precedence and records a direct founder correction; an AI-authored plan revision does not override it.
- **Recommendation:** keep it in v1 *scope*, but do not let it gate the **first TestFlight build**. Ship the first beta on keyboard + classifier + nudge + host app, and treat "bot working on device" as a v1 **launch** gate rather than a beta gate. That honours the founder's product without putting an unproven `lib_mlx`/`mlx-swift` integration on the critical path to first user contact. **Whatever is decided, `05-stack.md`, `06-classifier-design.md`, `pre-flight/02`, `pre-flight/03` and `models/README.md` all need correcting to match.**

### OD-2 · Flutter host app, or native SwiftUI?
- **Flutter:** `02-architecture.md:44,81,83,171`; `05-stack.md:41–44,94`; `archive/03-build-plan-v1-flutter-iotone.md`; `docs/iotone-template-usage-guide.md`; `docs/iotone-flutter-integration-analysis.md`.
- **SwiftUI:** `archive/03-build-plan-v2-realistic.md:16,353`; `archive/07-phase1-tasks-v2.md`; `app-host/keyboards/ios/README.md:15`; and **a SwiftUI host-app model layer is already being written into `app-host/ios/AuraHost/` right now**, which makes this decision urgent rather than theoretical.
- `archive/08-flutter-integration-analysis.md:633` shows the decision was explicitly left open on 2026-07-25 and never closed. That same file estimates the recommended approach at "3–4 weeks" (`:183`) and then lays out a **12-week** step plan for the identical approach (`:347–578`).
- **Default in this plan:** **native Swift/SwiftUI**, on the technical merits below.
- **Recommendation: SwiftUI.** Three reasons. (a) If OD-1 keeps the bot in v1, the mature on-device-LLM binding is `mlx-swift`; the Flutter binding `lib_mlx` is v0.1.1/"Phase 0" — choosing Flutter puts the riskiest v1 feature behind the least mature dependency. (b) Screen Time, App Groups and the shield extensions are all Swift-native; Flutter adds a Pigeon bridge in front of every one of them. (c) The Android code-reuse argument is worth ~1–2 weeks by `archive/ios-android-reality.md:153–155`'s own analysis, and only pays out in Phase 3, which may not happen (OD-4). **Cost of choosing SwiftUI:** the IoTone template work, `docs/iotone-*.md` (1,751 lines) and `archive/08-flutter-integration-analysis.md` all become dead weight and should be archived; `02-architecture.md` §2.2 and `05-stack.md` §3 need rewriting.

### OD-3 · If the Family Controls entitlement is denied or delayed past the Phase-1 gate, do we ship a v1 without app shielding?
- App shielding is `00-v1-scope.md` §A.4 — an **IN-v1 capability**. Shipping without it is a scope change, not a schedule tweak.
- Docs currently say both things: `pre-flight/01-family-controls-entitlement-request.md:3,11` and `pre-flight/spike-2/README.md:10` treat it as hard-gating; `pre-flight/README.md:18`, `docs/DEVELOPMENT.md:296` and the v2 plan treat it as optional.
- **Default in this plan:** entitlement **submission** is a P0 gate item; the **feature** is not a Phase-1 gate item; if it is missing at the gate we ship the beta without it and re-open v1 scope.
- **Recommendation:** accept the default, and additionally answer *now* whether a shield-less v1 is a real product to the founder. If the answer is no, then the entitlement genuinely is a launch blocker and the plan should say so out loud instead of hedging.

### OD-4 · Android: Phase 3, Phase 5, or in v1?
- **Phase 3:** `00-v1-scope.md` §B row 2; `05-stack.md:3,42,90`; `docs/DEVELOPMENT.md` locked decision 2. **Phase 5:** `04-risk-register.md` R10 mitigation (pre-rewrite). **"v2":** `docs/iotone-template-usage-guide.md:931`. **Co-equal in v1:** `02-architecture.md` §2.1/§2.3/§6 still describes a two-platform architecture with no phasing at all. **Scaffold it now:** `archive/08-flutter-integration-analysis.md:350` runs `flutter create --platforms ios,android`.
- Against all of that, the founder said "**we should be doing iOS and Android!**" (recorded in `archive/2026-07-25-session-log.md`), and `archive/ios-android-reality.md` concluded solo + AI cannot.
- **Default in this plan:** iOS-first, Android Phase 3, revisit after the P1 gate.
- **Recommendation:** hold Android at Phase 3 and **do not scaffold any Android target now**, but keep the cheap hedge — the classifier ships as a cross-platform model file, and the derived-signal schema stays platform-neutral. Revisit the moment there is either (a) a passing Phase-1 gate or (b) budget for an Android engineer. Note the honest number: `archive/ios-android-reality.md:228` estimates 52–60 weeks for solo+AI to do both, and that estimate is built on the same optimistic per-epic figures §2 disputes.

### OD-5 · How does the classifier training set actually get built?
- Every plan requires "≥5,000 labelled examples per class, dialect-balanced, licence-documented" and none says where they come from. The repo has 65 hand-authored seeds. This is the schedule.
- **Options:** (a) buy labelling (~15k items; real money, real calendar time); (b) licence an existing corpus and re-frame the labels — the closest public options (GoEmotions et al.) are exactly the biased, weak-F1 datasets `06-classifier-design.md:17` argues against; (c) LLM-synthesised data with human spot-check — cheap and fast, but a synthetic-data model has a provenance story that a bias audit will struggle to defend; (d) cut the target: ship a smaller, narrower, higher-precision detector with a documented recall ceiling and honest onboarding copy.
- **Recommendation: (d) then (c).** Narrow v1 detection to the highest-precision slice of regret-risk, accept low recall, say so plainly in onboarding, and use synthesis only to broaden dialect coverage under audit. A tool that fires rarely and is right is a better v1 than one that fires often and is wrong — and `00-v1-scope.md` §A already says tune precision over recall. **This decision changes the Phase-1 estimate more than any other.**

**Also unresolved but lower stakes:** critical-app exemption defaults (`docs/DEVELOPMENT.md` §9 open 1 — assumed, never confirmed); public origin-story positioning (deferred to the lawyer's claims memo); the model swap (Phi-4-mini → LFM2.5-8B-A1B, licence review pending).

---

## 9. How we got here (what this document replaced)

| Archived doc | Was | Why superseded |
|---|---|---|
| `archive/03-build-plan-v0-original.md` | The first plan, 3 spikes, Flutter host, bot in Phase 2 | Pre-dates the founder's bot-in-v1 correction |
| `archive/03-build-plan-v1-flutter-iotone.md` | Reworked around the IoTone Flutter starter; bot moved to Phase 1; 31–37 weeks | The Flutter premise is now OD-2; timeline unsupported |
| `archive/03-build-plan-v2-realistic.md` | Cut Flutter and the bot; 36–42 weeks | Cut a founder-locked scope item unilaterally (OD-1); own arithmetic contradicts its headline |
| `archive/00-reconciliation-iotone.md` | 34 "mishaps" + mitigations (its own summary says 23 in one place and 34 in another) | Durable mitigations folded into `04-risk-register.md`; the rest is Flutter-conditional |
| `archive/plan-comparison-v1-vs-v2.md` | v1-vs-v2 diff | Both compared plans are archived |
| `archive/08-flutter-integration-analysis.md` | Six integration approaches | Input to OD-2, not a plan |
| `archive/ios-android-reality.md` | Cross-platform effort analysis | Input to OD-4 |
| `archive/plan-update-summary-v1.md`, `-v2.md` | Change summaries | Superseded by this table and `SESSION_PROGRESS.md` |
| `archive/2026-07-25-session-log.md` | Session transcript | Replaced by the dated project log |

Three Phase-1 task lists were archived the same way; the current one is [`07-phase1-tasks.md`](07-phase1-tasks.md).

**Still to clean up, outside this pass's ownership:** `docs/iotone-template-usage-guide.md` (1,283 lines) and `docs/iotone-flutter-integration-analysis.md` (468 lines) are Flutter-conditional and should be archived if OD-2 chooses SwiftUI. `02-architecture.md` §2.2 and `05-stack.md` §3/§4 still assert Flutter and still contain the `05-stack.md:6`-vs-`:48` bot contradiction; they need a pass once OD-1 and OD-2 land.

---

## 10. Weekly watch list

1. **The entitlement clock** — submitted? how long ago? (P0-1 is the single longest external lead time and it has not started.)
2. **Classifier trajectory** — precision on the held-out set, and the neutral false-nudge rate. If the false-nudge rate is not falling, OD-5 option (d) is the answer.
3. **Python↔Swift parity** — one number, from one harness, both languages. If it drifts, the shipped model is not the model that was audited.
4. **Zero raw-text persistence** — every PR that touches the buffer, the signal struct, logging, crash reporting, or LLM input. This is the brand.
5. **Full Access enable rate** in beta — redesign onboarding below 40%.
6. **Scope pressure** — anything new gets `00-v1-scope.md` §F applied to it, in writing.
7. **Open decisions** — are OD-1…OD-5 still open? Every week they stay open, the estimate in §2 gets less meaningful.
