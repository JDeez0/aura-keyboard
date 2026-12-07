# Aura — Build Plan (v3, current)

**Status:** CURRENT plan of record. Written 2026-07-26. Supersedes three earlier build plans (see §9).
**Precedence:** [`00-v1-scope.md`](00-v1-scope.md) decides *what* v1 is. This doc decides *when and in what order* it gets built. [`docs/DEVELOPMENT.md`](../docs/DEVELOPMENT.md) decides *how* we work. Where this doc and the scope doc disagree, **the scope doc wins and this doc is the bug.**
**Companions:** [`04-risk-register.md`](04-risk-register.md) · [`09-dependency-risk-matrix.md`](09-dependency-risk-matrix.md) · [`10-phase-gates.md`](10-phase-gates.md) · [`07-phase1-tasks.md`](07-phase1-tasks.md)

> **Read §8 "Open decisions" before you use any number in this document.** **Ten** unresolved founder decisions move the timeline by months — five from consolidation, five added 2026-07-26 by the verification audit. This plan states what happens under the *default* answer to each, and names the alternative.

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
| Swift classifier port | Rewritten against the v2 schema; validates `feature_config` at load and fails loudly rather than scoring noise. Never compiled (KNOWN-1a) |
| iOS keyboard | Source-only, no Xcode project committed: key layout, ring buffer, sampling timer, signal emitter, reflect card, mode handling. **Never compiled or run on a device.** |
| iOS host app | Native Swift/SwiftUI model layer being scaffolded under `app-host/ios/AuraHost/` — note this *pre-empts* open decision OD-2 |
| Tests | First files appearing; **no suite, no coverage of the privacy or parity invariants** |
| CI | **None** — `.github/workflows/` is empty, so no acceptance criterion in this plan is currently enforced |
| Apple Family Controls entitlement | **Not submitted.** Longest external lead time in the project, no published SLA, no status UI, and nobody has started it. **Four separate requests** (host + 3 extensions). Note it gates *distribution*, not development — the self-serve development capability is available today |
| Bundled classifier model | **Stale.** `app-host/keyboards/ios/nb_v0.json` is v0 schema against a v2 source and would fail load-time validation (KNOWN-1b) |
| Bias audit | Runs, produces a verdict, and **FAILS** — 4.29× register disparity against a 1.3× gate (KNOWN-4) |
| Python↔Swift parity | Verified on Linux against a transliteration (716 inputs, 0 diffs, bit-identical log-scores). **The Swift half has never been compiled** (KNOWN-1a) |
| FDA-lawyer consult | Not scheduled |
| Android | No code, no decision |

The code is growing quickly, but none of it has been compiled for iOS or measured on hardware, and none of it is covered by CI. Markdown still outweighs verified behaviour by a wide margin, and that — not line count — is the honest summary of where this project is.

---

## 4. Pre-flight (gate P0) — before Phase 1 feature work

Pre-flight is not a phase you "do", it is a set of long-lead external dependencies you **start on day one and then work around while they run.** Effort is about a week; elapsed time is 2–4 weeks and mostly out of our hands.

| # | Task | Effort | Blocks | Owner |
|---|---|---|---|---|
| P0-1 | **Submit the Family Controls (Distribution) request — ×4, one per App ID including every extension** (`pre-flight/01a-how-to-submit-walkthrough.md`) | ~20 min each | **TestFlight and App Store submission only.** *(Corrected 2026-07-26: this row said it blocks the Screen Time epic and spike-2. It does not — `family-controls.development` is self-serve in Xcode and needs no approval.)* | Founder (Account Holder only) |
| P0-2 | **Book + run the FDA/healthcare-lawyer consult** (`pre-flight/02-…`) | 1 h + prep | Public claims, `docs/claims-language.md` ratification, marketing copy | Founder |
| P0-3 | **Ratify the privacy posture** (`pre-flight/03-privacy-posture.md`) | 1 h | Privacy label, Full Access copy, code-review rule | Founder |
| P0-4 | **Run spike-1** — keyboard text read + memory on a physical iPhone 15 | 1–2 h at a Mac | Confidence in the whole keyboard premise | Founder (Mac required) |
| P0-5 | **Decide OD-1 … OD-10** (§8) | — | Phase 1 shape and Phase 1 estimate. **OD-6 and OD-9 should be *informed* by spikes before being decided** — both are answerable in a few device-hours | Founder |
| P0-6 | **Write the onboarding question set** → [`12-onboarding-question-set.md`](12-onboarding-question-set.md) — *a draft now exists; it needs founder edit, not creation* | 2–3 h | Onboarding build, bot personalisation | Founder |
| P0-7 | **Beta recruitment plan** → [`11-beta-recruitment.md`](11-beta-recruitment.md) — *drafted; needs founder to name actual people* | 2 h | Phase-1 gate (a beta needs testers) | Founder |
| P0-8 | Run spike-2 — Screen Time shield apply/lift, **plus: can the *keyboard* target hold the entitlement and write `ManagedSettingsStore` directly?** | 2–4 h at a Mac | Screen Time epic; the second half resolves R1 **and** R29 in one session and is the highest-value unknown in the repo | Founder. **NOT gated on P0-1** — runs today on the self-serve development entitlement |
| P0-9 | Stand up CI (`.github/workflows/`): run the classifier training + assert a metric floor; add a Swift build job once an Xcode project exists | 4 h | Nothing, but everything decays without it | Either |

**Gate P0 (see [`10-phase-gates.md`](10-phase-gates.md) for the checkable version):** P0-1 submitted · P0-2 memo received and claims language ratified · P0-3 ratified · P0-4 passed · OD-1…OD-10 answered · P0-6/P0-7 signed off.

**What Phase 1 does *not* wait for:** entitlement *approval*. Keyboard, classifier, signals, host app, nudge, **the Screen Time epic and spike-2** all proceed without it, on the self-serve `com.apple.developer.family-controls.development` capability. Apple's manual grant gates **TestFlight and App Store distribution, and nothing else** ([Apple — Requesting the Family Controls entitlement](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement), retrieved 2026-07-26) `[apple]`. *(Corrected 2026-07-26: the previous sentence said "Only the Screen Time epic and spike-2 are gated." That was still wrong, in the same direction as every earlier version — the whole repo has been treating a distribution gate as a development gate.)*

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

> **OD-6 … OD-10 were added 2026-07-26** from the verification audit. They are open *decisions*, not
> corrections — the settled corrections were applied in place and are marked inline in each file.
> OD-6 (real-time shield) and OD-9 (Full Access) are both cheap to *inform* with a device spike; run
> the spikes before deciding either.
>
> **2026-07-26, later the same day: OD-1, OD-2, OD-5, OD-6 and OD-8 are now DECIDED** — see each
> section below. **Also decided: the device question ([#8](https://github.com/JDeez0/aura-keyboard/issues/8)) —
> acquire or borrow an iPhone 15 Pro / 16**, rather than staying on the base iPhone 15 or declaring
> the Pro the v1 minimum. This unblocks the OD-6 and OD-9 device spikes (both need a physical device
> regardless of which iPhone), the Apple Foundation Models path, and accurate on-device MLX
> measurements. Not yet acquired as of this writing — still a founder action item, not a code change.
> OD-3, OD-4, OD-7, and OD-10 remain genuinely open.

### OD-1 · Is the conversational bot in v1, or Phase 2? — **DECIDED 2026-07-26**

**Bot stays in v1, but as a deterministic Tier-0 composer, not the Phi-4-mini/MLX generative
path.** Confirmed by the founder in response to [#60](https://github.com/JDeez0/aura-keyboard/issues/60)
and [#61](https://github.com/JDeez0/aura-keyboard/issues/61). `00-v1-scope.md` §A.3 has the full
rationale and is now the authority — `ScriptedReflectionEngine.swift` already implements this and is
already the effective shipping default (`AppDependencies.live()` falls through to it). MLX/Phi-4-mini
is demoted to an optional Phase-3 rewriter behind a kill switch. This also substantially de-risks OD-7
(SB 243/companion-chatbot exposure) without fully resolving it — still route the statutes into the
lawyer briefing as #61 asks. Original framing preserved below for the historical record.

- **In v1:** `00-v1-scope.md:27` ("**This is the heart of the v1 experience**"), §D, §G; `README.md`; `docs/DEVELOPMENT.md` locked decision 12; `research/hurdles-deep-dive.md:62,64,143`. This was an explicit founder correction (commit `5f81ac2`, recorded in `docs/DEVELOPMENT.md` §8 drift 2).
- **Phase 2:** `archive/03-build-plan-v2-realistic.md:17,57,367`; `archive/07-phase1-tasks-v2.md:201`; and — still live and unfixed — `05-stack.md:48` ("the deep LLM is Phase 2, not Phase 1") **inside the same file whose one-line summary at `:6` makes the bot the headline**; `06-classifier-design.md:37,94,100`; `pre-flight/03-privacy-posture.md:26,62`; `models/README.md:8`. `pre-flight/02-fda-lawyer-consult-briefing.md:24` describes v1 to the lawyer as "a short on-device reflection prompt" — **with no bot at all**, which means the legal briefing currently describes a different product.
- **Default in this plan:** bot is **in v1**. The scope doc has declared precedence and records a direct founder correction; an AI-authored plan revision does not override it.
- **Recommendation:** keep it in v1 *scope*, but do not let it gate the **first TestFlight build**. Ship the first beta on keyboard + classifier + nudge + host app, and treat "bot working on device" as a v1 **launch** gate rather than a beta gate. That honours the founder's product without putting an unproven `lib_mlx`/`mlx-swift` integration on the critical path to first user contact. **Whatever is decided, `05-stack.md`, `06-classifier-design.md`, `pre-flight/02`, `pre-flight/03` and `models/README.md` all need correcting to match.**

### OD-2 · Flutter host app, or native SwiftUI? — **DECIDED, native — see #36**

Native SwiftUI (iOS) / native Kotlin+Compose (Android) already ships — `app-host/ios/AuraHost/` and
`android/app/` are 100% native, no Flutter dependency anywhere in the repo. `02-architecture.md` §2.2
and `05-stack.md` §3 are being brought in line with this; the two `docs/iotone-*.md` guides are being
archived. Original framing preserved below for the historical record.

- **Flutter:** `02-architecture.md:44,81,83,171`; `05-stack.md:41–44,94`; `archive/03-build-plan-v1-flutter-iotone.md`; `docs/archive/iotone-template-usage-guide.md`; `docs/archive/iotone-flutter-integration-analysis.md`.
- **SwiftUI:** `archive/03-build-plan-v2-realistic.md:16,353`; `archive/07-phase1-tasks-v2.md`; `app-host/keyboards/ios/README.md:15`; and **a SwiftUI host-app model layer is already being written into `app-host/ios/AuraHost/` right now**, which makes this decision urgent rather than theoretical.
- `archive/08-flutter-integration-analysis.md:633` shows the decision was explicitly left open on 2026-07-25 and never closed. That same file estimates the recommended approach at "3–4 weeks" (`:183`) and then lays out a **12-week** step plan for the identical approach (`:347–578`).
- **Default in this plan:** **native Swift/SwiftUI**, on the technical merits below.
- **Recommendation: SwiftUI.** Three reasons. (a) If OD-1 keeps the bot in v1, the mature on-device-LLM binding is `mlx-swift`; the Flutter binding `lib_mlx` is v0.1.1/"Phase 0" — choosing Flutter puts the riskiest v1 feature behind the least mature dependency. (b) Screen Time, App Groups and the shield extensions are all Swift-native; Flutter adds a Pigeon bridge in front of every one of them. (c) The Android code-reuse argument is worth ~1–2 weeks by `archive/ios-android-reality.md:153–155`'s own analysis, and only pays out in Phase 3, which may not happen (OD-4). **Cost of choosing SwiftUI:** the IoTone template work, `docs/iotone-*.md` (1,751 lines) and `archive/08-flutter-integration-analysis.md` all become dead weight and should be archived; `02-architecture.md` §2.2 and `05-stack.md` §3 need rewriting.

### OD-3 · If the Family Controls entitlement is denied or delayed past the Phase-1 gate, do we ship a v1 without app shielding?
- App shielding is `00-v1-scope.md` §A.4 — an **IN-v1 capability**. Shipping without it is a scope change, not a schedule tweak.
- **Half of this contradiction dissolved on 2026-07-26.** `pre-flight/01` and `pre-flight/README.md` treated the entitlement as gating *development*; **it never did.** The development capability is self-serve; Apple's grant gates **TestFlight and App Store distribution only**. Both files are corrected. `pre-flight/spike-2-screentime-shield/README.md:10` still says "This spike cannot run without it" and is owned by another workstream — reported for correction.
- **What genuinely remains open** is the product question below: if approval never arrives, is a shield-less v1 still the product?
- **Default in this plan:** entitlement **submission** is a P0 gate item; the **feature** is not a Phase-1 gate item; if it is missing at the gate we ship the beta without it and re-open v1 scope.
- **Recommendation:** accept the default, and additionally answer *now* whether a shield-less v1 is a real product to the founder. If the answer is no, then the entitlement genuinely is a launch blocker and the plan should say so out loud instead of hedging.

### OD-4 · Android: Phase 3, Phase 5, or in v1?
- **Phase 3:** `00-v1-scope.md` §B row 2; `05-stack.md:3,42,90`; `docs/DEVELOPMENT.md` locked decision 2. **Phase 5:** `04-risk-register.md` R10 mitigation (pre-rewrite). **"v2":** `docs/archive/iotone-template-usage-guide.md:931`. **Co-equal in v1:** `02-architecture.md` §2.1/§2.3/§6 still describes a two-platform architecture with no phasing at all. **Scaffold it now:** `archive/08-flutter-integration-analysis.md:350` runs `flutter create --platforms ios,android`.
- Against all of that, the founder said "**we should be doing iOS and Android!**" (recorded in `archive/2026-07-25-session-log.md`), and `archive/ios-android-reality.md` concluded solo + AI cannot.
- **Default in this plan:** iOS-first, Android Phase 3, revisit after the P1 gate.
- **Recommendation:** hold Android at Phase 3 and **do not scaffold any Android target now**, but keep the cheap hedge — the classifier ships as a cross-platform model file, and the derived-signal schema stays platform-neutral. Revisit the moment there is either (a) a passing Phase-1 gate or (b) budget for an Android engineer. Note the honest number: `archive/ios-android-reality.md:228` estimates 52–60 weeks for solo+AI to do both, and that estimate is built on the same optimistic per-epic figures §2 disputes.

### OD-5 · How does the classifier training set actually get built? — **DECIDED 2026-07-26: (d)**

Confirmed by the founder alongside OD-8, which reaches the identical answer from the operating-point
direction — see below. `classifier/README.md`'s "Acceptance criteria" section now records the
production operating-point policy. Original framing preserved below for the historical record.

- Every plan requires "≥5,000 labelled examples per class, dialect-balanced, licence-documented" and none says where they come from. The repo has 65 hand-authored seeds. This is the schedule.
- **Options:** (a) buy labelling (~15k items; real money, real calendar time); (b) licence an existing corpus and re-frame the labels — the closest public options (GoEmotions et al.) are exactly the biased, weak-F1 datasets `06-classifier-design.md:17` argues against; (c) LLM-synthesised data with human spot-check — cheap and fast, but a synthetic-data model has a provenance story that a bias audit will struggle to defend; (d) cut the target: ship a smaller, narrower, higher-precision detector with a documented recall ceiling and honest onboarding copy.
- **Recommendation: (d) then (c).** Narrow v1 detection to the highest-precision slice of regret-risk, accept low recall, say so plainly in onboarding, and use synthesis only to broaden dialect coverage under audit. A tool that fires rarely and is right is a better v1 than one that fires often and is wrong — and `00-v1-scope.md` §A already says tune precision over recall. **This decision changes the Phase-1 estimate more than any other.**

### OD-6 · The shield is not applied in real time. Do we fix it, rename it, or cut it? — **DECIDED 2026-07-26: spike (a) first**

Confirmed by the founder in response to [#45](https://github.com/JDeez0/aura-keyboard/issues/45). This
is a device spike, not yet run — **blocked on physical Mac + device access**, same as OD-9 below.
Whoever runs it should try giving the keyboard target the Family Controls entitlement and writing
`ManagedSettingsStore` directly from it, in the same session as the App Group write test (#46) and the
Full Access read test (#82) — all three are cheap, keyboard-side, and answer questions this repo cannot
answer on Linux. Original framing preserved below for the historical record.

- **The finding.** The keyboard writes a signal and dies; **nothing wakes the host app.** Guideline 4.4.1 forbids a keyboard extension launching another app, and `BGProcessingTask` is idle-only. The shield therefore lands whenever the user next opens Aura — minutes or hours later. `02-architecture.md` §1's diagram skipped this step and no planning document addressed it before 2026-07-26. **The nudge is real-time; the shield is not.** R29 / KNOWN-5.
- **Why it is a decision and not a bug.** It materially changes what §A-4 delivers, and §A-4 is an IN-v1 capability.
- **Options:** **(a)** give the *keyboard* target the Family Controls entitlement so it writes the `ManagedSettingsStore` shield itself at detection. `AppGroup.StoreName` is already a fixed shared pool precisely so a second process can drive it. **Unverified**, and a keyboard requesting Screen Time access is an unusual combination with real App Review risk — note it also contradicts the "not central to the keyboard" argument in `pre-flight/01` §4, so that justification would need rewriting. **(b)** Accept the latency and rename the capability: "nudge now, lockout when you next open the app." Honest, arguably still useful, **not what §A-4 promises.** **(c)** Cut shielding from v1 and ship nudge-only.
- **Recommendation: spike (a) before deciding.** It is half a day on a device, it runs on the self-serve development entitlement, and **it resolves R1's open question at the same time.** If a keyboard extension can write a shield, the original real-time loop is buildable for the pre-selected set and both this decision and R1 collapse. If the entitlement is refused for keyboard targets, R1 stands with *process lifecycle* named as the cause and this becomes a straight (b)-vs-(c) choice.

### OD-7 · Is the bot a "companion chatbot" under California SB 243 and the New York law?
- **The finding.** §A-3 (adaptive back-and-forth, user-shaped personality) and §A-5 ("references past reflections over time") meet both statutory definitions on a plain reading. Obligations if in scope include AI-status disclosure (NY: at start *and at least every 3 hours*), **detecting suicidal ideation and referring to crisis services**, publishing the crisis protocol, and annual CA Office of Suicide Prevention reports from 2027-07-01. CA carries a **private right of action at $1,000+ per violation plus fees**; NY is AG enforcement up to $15,000/day. R31.
- **The contradiction that must be resolved either way:** §B-1 defers self-harm detection out of v1. **If SB 243 applies, that deferral is not available.** Both cannot hold.
- **Options:** **(a)** don't be a companion chatbot — a deterministic, non-adaptive responder has a genuine argument for falling outside "adaptive, human-like responses" and "simulate a sustained relationship". Not certain; a lawyer question. **(b)** Be one and comply — build and publish the crisis protocol, do the disclosures and the reporting, i.e. implement the exact self-harm-adjacent capability §B-1 defers.
- **Recommendation: (a)**, and route all four statutes (plus Illinois WOPR, Nevada AB 406, WA HB 2225, OR SB 1546) into the lawyer briefing as **named questions** before any bot ships. **Not a legal opinion.** Interacts directly with OD-1: if the bot moves to Phase 2, this decision moves with it.

### OD-8 · What is the classifier's operating point? — **DECIDED 2026-07-26: (c)**

Confirmed by the founder in response to [#70](https://github.com/JDeez0/aura-keyboard/issues/70). The
specific numeric threshold cannot be derived from the 252-seed corpus (it needs the real-message score
distribution) — that data collection is exactly what #71's validation sprint's "real-text classifier
eval" step is for, and is not yet run. Until then, `classifier/README.md`'s 0.80 corpus-tuned threshold
must be treated as a development stand-in, not shipped to the keyboard target unrevised. Original
framing preserved below for the historical record.

- **The arithmetic.** `classifier/README.md` requires precision ≥ 0.70 **and** neutral false-nudge < 10%. At TPR 0.75 those hold jointly only if ~23.7% of typed messages are genuine escalations. The real base rate is under 2%. At p = 2%, precision 0.70 needs a neutral FPR ≤ **0.66%** — a **43×** improvement on measured, not 3×. At the README's own 10% target the user gets ~27 nudges/week, ~19 in 20 wrong. R32.
- **Why nobody noticed:** false positives were framed as "cheap because it's a dismissible nudge." Cheap individually, ruinous in aggregate — and aggregate is what the user experiences.
- **Options:** **(a)** hold both targets and accept that the classifier epic has no defined end. **(b)** Relax precision and ship a noisy nudge. **(c) RECOMMENDED** — fire only on the top ~0.5% of scores, accept catastrophic recall (~1 in 10 real escalations caught), and market it honestly: *"Aura catches the worst ones."* A product that nudges twice a week and is right half the time is plausible; 14/day is not.
- **This is the same answer OD-5(d) reaches from the data-supply direction.** Decide them together.

### OD-9 · Full Access: technical requirement, or consent policy?
- **The finding.** `02-architecture.md` CON2 asserted Full Access is required to read typed text. **Apple's open-access documentation does not say this** — `UITextDocumentProxy` is not on the restricted list — and three independent workstreams reached that reading. **Neither direction is verified**; CON2 is now marked UNVERIFIED with both readings. KNOWN-7.
- **The decision that follows either way.** If reads work, the gate is a **policy** choice. **The counter-argument is real:** Full Access is the only consent signal the keyboard process can observe, and without it the shared container is closed, so the keyboard cannot read the user's rules or write signals. Analysing text the user never consented to analyse — even locally, even ephemerally — betrays the product's central promise, and is arguably worse for trust than the prompt is for conversion.
- **Options:** **(a) RECOMMENDED** — keep Full Access as the *consent* gate, **stop describing it as a technical requirement**, and re-cost the offline-mode workstream (including the autocorrect engine) now that it is a policy consequence rather than an Apple mandate. **(b)** Analyse without Full Access using an in-app consent flow as the signal; removes the biggest funnel cliff but requires solving how the keyboard learns the user's rules without a shared container.
- **Cheap to inform:** one hour on a Mac with a device (spike-1). Decide after, not before.

### OD-10 · Convert the Apple account to Organization before or after requesting the entitlement?
- Two pre-flight items give conflicting orders. `docs/compliance/app-store-review-readiness.md` §1.5 recommends converting Individual → Organization before first submission (Guideline 5.1.1(ix) risk for a health-adjacent app). `pre-flight/01` says submit the entitlement immediately because Apple's queue is the long pole. **No definitive answer was found on whether an account-type conversion invalidates a pending or granted Family Controls entitlement**, and Apple requires membership changes at renewal.
- **Options:** **(a)** convert first, then request — safe, costs calendar time. **(b)** Request now, convert later — faster, and risks re-requesting four entitlements.
- **Recommendation:** add the **development** capability today regardless (self-serve, unaffected by either), then resolve the entity question, then submit the four distribution requests. That sequence loses nothing. **Resolve it explicitly rather than letting whichever gets done first decide.**

### OD-11 · Adopt the Cactus needle model for reflection-memory retrieval (§A.5)?

**Filing (2026-10-04):** decision brief at [`17-needle-integration-decision.md`](17-needle-integration-decision.md).

- **The recommendation in one line:** adopt needle, **in scope**, only for §A.5 reflection-memory retrieval — embed each reflection, surface "resembles a past reflection" beside the current one. Read the brief's §4 flow before quoting any estimate.
- **What survives Aura's gates:** only **text embedding** for retrieval. needle is **not** a chat
  model (cannot replace the bot, OD-1); it cannot run in the keyboard process (`<30 MB` budget,
  `<1 ms/job`); it cannot classify in real time (the host never sees raw text — `RuleEvaluator` is
  enum-only); and the **Cactus *engine*** variant (prebuilt Swift bindings + vector DB) is licensed
  with a $2M-funding-or-$2M-revenue cap (17 §6) — disqualifying. Use only `libneedle.a`
  (Apache-2.0).
- **Default in this plan:** adopt needle, embedded in the host app, **retrieval card only** — no
  inferred narrative, because Aura's count-only insight rule (`InsightsCalculator`, citing the 28.6%
  false-positive rate) is load-bearing in v1.
- **The one genuinely open product sub-decision (17 §5):** does the memory feature *surface* similar
  past reflections (retrieval — ship, no scope change), or *narrate* a pattern ("you're more
  frustrated on Sundays" — requires relaxing the count-only rule, v2)? **Recommendation: retrieval.**
- **Only open engineering item:** a half-day static-link spike of `libneedle.a` into `AuraHost`
  (`needle_init`+`needle_embed` on a physical iPhone 15, record `phys_footprint` + latency) — see R36.
- **The research appendix stays out of `planning/`** (R15): the technical source is
  `~/needle_in_aura_FINAL.md` (supersedes `~/needle_in_aura_ios_path.md`,
  `~/needle_in_aura_deep_analysis.md`), kept in the founder's home as a non-repo reference.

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

**Still to clean up, outside this pass's ownership:** `docs/archive/iotone-template-usage-guide.md` (1,283 lines) and `docs/archive/iotone-flutter-integration-analysis.md` (468 lines) are Flutter-conditional and should be archived if OD-2 chooses SwiftUI. `02-architecture.md` §2.2 and `05-stack.md` §3/§4 still assert Flutter and still contain the `05-stack.md:6`-vs-`:48` bot contradiction; they need a pass once OD-1 and OD-2 land.

---

## 10. Weekly watch list

1. **The entitlement clock** — submitted? how long ago? (P0-1 is the single longest external lead time and it has not started.)
2. **Classifier trajectory** — precision on the held-out set, and the neutral false-nudge rate. If the false-nudge rate is not falling, OD-5 option (d) is the answer.
3. **Python↔Swift parity** — one number, from one harness, both languages. If it drifts, the shipped model is not the model that was audited.
4. **Zero raw-text persistence** — every PR that touches the buffer, the signal struct, logging, crash reporting, or LLM input. This is the brand.
5. **Full Access enable rate** in beta — redesign onboarding below 40%.
6. **Scope pressure** — anything new gets `00-v1-scope.md` §F applied to it, in writing.
7. **Open decisions** — are OD-1…OD-11 still open? Every week they stay open, the estimate in §2 gets less meaningful.
