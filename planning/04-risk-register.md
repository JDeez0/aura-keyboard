# Aura — Risk Register

**Status:** CURRENT. Rewritten 2026-07-26 — renumbered, deduplicated, and extended with the risks a code and documentation review surfaced.
**How to use it:** re-read at every phase gate ([`10-phase-gates.md`](10-phase-gates.md)). External-dependency risks live in [`09-dependency-risk-matrix.md`](09-dependency-risk-matrix.md); this register is for risks we own.

**Severity:** ☠️ existential (kills the product or the company) · ⚠️ serious (changes scope, schedule or positioning) · • manageable (costs time, not the product).
**Tier = severity.** Every risk sits in the tier its own severity says it does — the previous version filed a risk titled "EXISTENTIAL" under "Manageable", which is how a register stops being read.

**ID rules.** `R` numbers are risks and only risks. Phase-1 tickets use `K/C/S/A/B/SH/N/Q`; hurdles use `H`; platform constraints use `CON`; live bugs use `KNOWN-`. See `07-phase1-tasks.md` §"ID namespaces". `R1–R16` keep their original meanings so existing citations elsewhere in the repo stay correct; `R17–R20` were re-tiered, not renumbered; `R21–R28` are new.

---

## Tier 1 — Existential ☠️

### R1. iOS cannot disable apps in real time from typed content
**What:** The original deck's headline ("type X → Aura disables apps") is not implementable on consumer iOS. No `SYSTEM_ALERT_WINDOW`; Screen Time shields apply to a **pre-selected** set on a schedule or trigger, not dynamically to whatever the user just opened.
**Likelihood:** 100% — a platform fact, confirmed by a 9-path investigation (`research/ios-rescope-investigation.md`).
**Mitigation:** Already re-scoped to in-keyboard nudge + notification + shield-on-pre-selected-apps (`02-architecture.md`). **The residual risk is human:** the founder must stay bought into the narrower headline.
**Status:** Mitigated by design.

### R2. Medical-device / regulatory exposure
**What:** Anything that reads as detecting a mental-health state — especially suicide or self-harm — is plausibly FDA SaMD, with 510(k)/De Novo, EU MDR, and wrongful-death exposure on false negatives.
**Likelihood:** High if any clinical claim ships.
**Mitigation:** Self-harm detection is out of v1 entirely and lives only behind a funded regulatory project. Wellness-only language enforced by `docs/claims-language.md`. **Every public claim gated on the lawyer consult (P0-2), which has not happened yet.**
**Open flaw:** `pre-flight/02-fda-lawyer-consult-briefing.md:23–25` describes v1 to the lawyer with a fixed "1–3 min" shield, no conversational bot, and an accountability partner — **none of which match current scope.** Briefing the lawyer on the wrong product produces a memo that does not protect us. Fix before P0-2 runs.
**Status:** Mitigated by deferral; **the briefing itself is a live defect.**

### R3. Apple or Google restricts the permission model out from under us
**What:** Both platforms periodically tighten keyboard, accessibility, overlay and screen-time permissions. Apple already absorbed the third-party screen-time market with its own Screen Time.
**Likelihood:** Medium over 12–24 months; near-certain over five years.
**Mitigation:** Be a permission-model citizen and justify every entitlement honestly. Keep a fallback that survives losing the shield (nudge + reflection still works standalone). Build the credibility of the *content* layer, which is the part no platform gives away.
**Status:** Live. Watch iOS/Android beta release notes every cycle.

### R4. Breach or exfiltration of a keyboard used by a mental-health population
**What:** Software that can read everything typed is a high-value target, and the user population makes the blast radius worse. One incident ends the brand.
**Likelihood:** Low-medium; impact total.
**Mitigation:** Structural no-persistence (buffer in RAM only, discarded); text-free signal struct enforced by the type system; automated privacy assertions in CI (Q5); least-privilege; minimal cloud; external review before launch. **See also R21 (data at rest) and R22 (LLM input).**
**Status:** Design is right; enforcement does not exist yet because there are no tests.

### R5. Nothing in this repo is verified by a test
**What:** Zero tests, no CI. Every acceptance criterion in `07-phase1-tasks.md` — memory budget, no-persistence, classifier precision, model parity — is currently an assertion in a Markdown file. A privacy guarantee that is not tested is a marketing claim.
**Likelihood:** Certain; it is the present state, not a forecast.
**Mitigation:** Q5 (test + CI baseline) is a Phase-1 gating ticket. Minimum bar: classifier metric floor, Python↔Swift parity, and the no-raw-text assertions run on every push.
**Status:** **Open. Highest-leverage unstarted work in the repo.**

---

## Tier 2 — Serious ⚠️

### R6. Classifier latency and memory inside the keyboard process
The keyboard has ~60–70 MB before Jetsam, and a keyboard that stutters gets uninstalled. This is why the architecture is two-tier: a tiny classifier in the keyboard, the LLM in the host app. **Mitigation:** <50 MB sustained budget (K5), event-triggered rather than per-keystroke inference (C4), measured on a physical device — the simulator does not enforce the cap.

### R7. Classifier quality — false positives annoy, false negatives erode trust
Escalation detection from short text is genuinely hard. The v0 baseline's neutral false-nudge rate is far above the <10% target. **Mitigation:** frame every output as a dismissable nudge; tune precision over recall; user-calibratable sensitivity; debounce; beta feedback before general release. **If precision cannot be reached, the honest answer is a narrower detector with a stated recall ceiling (OD-5 option d), not a looser threshold.**

### R8. The training dataset does not exist and no plan says how it will
Every ticket assumes ≥5k labelled, dialect-balanced, licence-documented examples per class. The repo has 65 authored seeds. **This is the schedule risk, not a data-quality risk.** **Mitigation:** OD-5 must be answered before C1 starts. Options and a recommendation are in `03-build-plan.md` §8.
**Status:** Open, and it gates the critical path.

### R9. App Store / Play rejection
Keyboard + Full Access + Screen Time + notifications is a high-scrutiny stack; first-submission rejection is likely. **Mitigation:** the two-mode keyboard requirement built in from K1; honest permission justifications; internal mock review (Q4); budget at least one rejection cycle in the launch schedule.

### R10. Schedule and cost are systematically under-estimated
"App development is affordable" is false for this product. **Mitigation:** the honest numbers are in `03-build-plan.md` §2 — 10–14 months full-time-equivalent to an iOS v1 with the bot. Non-obvious costs: Apple entitlement lead time, legal consults ($400–1,500), external security/privacy review ($5–15k), model hosting, and — if OD-5 chooses paid labelling — the dataset.

### R11. "Allow Full Access" kills conversion
Apple's warning reads as "this may be a keylogger", which is the worst possible framing for a trust-first mental-health brand. **Mitigation:** privacy-as-feature onboarding, honest copy, deep link into Settings, instrument the enable rate, redesign below 40%. *(Was R5 in the previous version; renumbered because R5 is now the tests risk. Cited as the "Full Access conversion" risk elsewhere.)*

### R12. Python↔Swift model parity drift (KNOWN-1)
Two independent implementations of the same model with different JSON schemas and different featurisation. The Swift side has historically fallen back to a stub at runtime while the docs claimed the real model was live — meaning the shipped behaviour was not the audited behaviour, and nobody could tell from reading the repo. **Mitigation:** ticket C6 (parity harness) with a CI gate. **Every bias-audit result is meaningless until parity is proven**, because the audit runs against the Python model and the phone runs the Swift one.

### R13. Non-reproducible dataset and model artefacts
A model you cannot regenerate is a model you cannot audit, defend to a reviewer, or roll back. Earlier dataset generation was non-deterministic across runs, and augmented rows leaked across the train/test split, inflating apparent sample size and hiding the generalisation gap. **Mitigation:** fixed seeds keyed independently of iteration order; a committed dataset manifest with a content hash; split by authored seed, never by augmented row; metrics emitted by the run, not transcribed. Regression-guard this in CI (Q5).

### R14. Two-brand / multi-use-case scope creep
Viral-youth + wellness-CBT + seven use cases is five products; building all of them satisfies none. **Mitigation:** one brand, one wedge for v1; `00-v1-scope.md` §F applied in writing to every request; expansion strictly sequenced to Phase 5+.

### R15. Documentation sprawl obscures the plan of record
Three build plans, three Phase-1 task lists and five summary documents contradicted each other on the two biggest questions in the project (is the bot in v1? is the host app Flutter?). Nobody — human or agent — could determine current intent without reading ~9,000 lines. **Mitigation:** one build plan, one task list, everything else in `planning/archive/` with a superseded header; `planning/README.md` as the ten-line index; open contradictions recorded as OD-1…OD-5 rather than silently re-decided.
**Status:** Mitigated 2026-07-26 — **stays on the register because it recurs.** The failure mode is writing a new "-updated" or "-v2" file instead of editing the current one.

### R16. Single founder, single point of failure
Solo founder, product authentic to a personal condition, no co-founder, no second reviewer on privacy-critical code, and — with an empty bus factor — no continuity if the founder is unavailable. **Mitigation:** document aggressively (this folder); find a clinical and a technical advisor early; get a second pair of eyes on every privacy-critical PR even informally; the auditable/open inference path so trust does not depend on one person's word.

### R17. Flutter cannot live in an iOS keyboard extension
The Flutter engine alone exceeds the keyboard memory cap; it crashes in debug on device and is unstable in release. **Likelihood:** 100% if attempted. **Mitigation:** the keyboard is pure Swift, permanently and unconditionally. This constraint holds regardless of how OD-2 resolves the *host app* question. **Status:** Mitigated by design.

### R18. The on-device LLM binding may not be production-ready
`lib_mlx` is v0.1.1 / "Phase 0". If the bot is in v1 (OD-1 default) this is on the critical path. **Mitigation:** ticket B1 is a real device spike with a binding decision at the end; fallbacks are `mlx-swift` directly (mature, Swift-only — which is also an argument in OD-2) or llama.cpp via FFI. Last-resort fallback is a non-LLM reflection surface, which is a **scope change requiring founder sign-off**, not an engineering decision.

### R19. Keyboard ↔ host app IPC is a silent-failure surface
App Group misconfiguration fails silently: writes appear to succeed and reads return nothing. If the bridge breaks, detection appears to work and nothing happens. **Mitigation:** startup round-trip validation on both sides (K4, A6); surface failure to the user rather than degrading invisibly; test on a physical device.

### R20. Template / framework debt
Adopting a large starter template wholesale imports code nobody understands and cannot maintain — the IoTone starter is 40–50% irrelevant (BLE/Wi-Fi). **Mitigation:** adopt patterns, not code; if OD-2 selects SwiftUI this risk lapses entirely and 1,751 lines of IoTone documentation should be archived with it.

### R21. Shared-container data at rest is not protected
Derived signals, rules, reflections and user goal text are written to an App Group container. That data is readable by anything with the App Group entitlement, is included in unencrypted device backups by default, and is available whenever the device is unlocked. It is not raw typed text — but "escalation events with timestamps and app bundle IDs, plus the user's own words about what they are struggling with" is sensitive on its own, and a reviewer will see it that way.
**Likelihood:** Medium. **Mitigation:** classify what is stored where; use Data Protection classes deliberately (`completeUntilFirstUserAuthentication` at minimum, Keychain with `first_unlock` for anything secret); exclude reflections from iCloud backup unless the user opts in; bound retention with a user-visible delete-all that actually deletes; document all of it in `pre-flight/03-privacy-posture.md`.
**Status:** Open. Not currently addressed anywhere.

### R22. LLM input is a privacy back door
The bot's whole value is context, and the shortest path to good context is feeding it what the user typed — which is precisely the thing that must never happen. This is a one-line mistake with existential consequences (R4).
**Mitigation:** structurally typed LLM input accepting only derived signals plus user-authored text; a test asserting no buffer-derived string can reach it; explicit code-review rule (`docs/DEVELOPMENT.md`); bounded, user-clearable conversation memory (B4).

---

## Tier 3 — Manageable •

### R23. Model licensing and availability
Phi-4-mini (MIT) vs LFM2.5-8B-A1B (Liquid licence) vs Qwen (Apache-2.0) differ on licence, export and content-policy terms. **Mitigation:** keep the model layer swappable; prefer MIT/Apache; review any non-permissive licence before it ships, not after.

### R24. Battery and thermal cost of on-device inference
Continuous inference drains batteries and heats phones; competitor AI keyboards measurably do this. **Mitigation:** event-triggered classifier only; LLM strictly on explicit user action; respect Low Power mode; measure on device (Q2).

### R25. Accessibility of the app itself
A self-regulation app that a blind user cannot operate is both a rejection risk and a credibility failure. **Mitigation:** VoiceOver labels written at build time, not retrofitted (K3, Q3).

### R26. Billing and entitlement plumbing for a keyboard-led product
A keyboard extension cannot run StoreKit; purchases must happen in the host app and be read through shared storage. v1 is free, so this is deferred — but it constrains the eventual paid design, and Guideline 4.10 forbids monetising the Screen Time primitive itself.

### R27. Cross-device / cross-platform history
Users on two devices will want one history. **Mitigation:** if it ever happens, signal-only sync, opt-in, never text. Post-v1.

### R28. Unverified market and demand statistics
The positioning rests on numbers that do not survive checking. The deck's "$7.5B (2024) → $18B (2030) at 14.5% CAGR" is **internally inconsistent** — 14.5% compounded from $7.5B reaches ~$16.5B by 2030, not $18B. A second research file gives a different series entirely ($9.44B 2026 → $18.45B 2030 at 18.2%). The "$525B intelligent apps by 2034" figure is enterprise AI and irrelevant to a consumer keyboard. The "84% of heavy texters regret a text" stat is a single soft-sourced self-report survey.
**Why it matters:** these numbers will end up in a pitch, a landing page or an App Store description. Repeating a number you cannot source is an unforced credibility loss, and — for a health-adjacent product — an FTC-substantiation question.
**Mitigation:** cite nothing publicly that does not have a primary source and a date; prefer the universal, defensible framing ("people send texts they regret") over a borrowed market size; strike the $525B figure entirely.

---

## Heatmap

```
Likelihood →     Low                Medium                    High / certain
Severity ↓
☠️ Existential   R4                 R3                        R1*  R2*  R5
⚠️ Serious       R18 R21 R22        R9 R12 R13 R19 R20 R28    R6 R7 R8 R10 R11 R14 R15 R16 R17*
•  Manageable    R23 R26 R27        R24 R25
```
`*` = high likelihood but mitigated by design (re-scope, deferral, Swift-only keyboard). The genuinely live existential concerns are **R5** (nothing is verified), **R3** (platform restriction over time) and **R4** (breach).

Every ID in this diagram is defined above. The previous version's heatmap referenced two dozen identifiers (`J1`, `A4`, `C2`, `D1`, `E2`, `F3`, `G3`, `H1`…) that were defined in a different, now-archived document — which is how a heatmap becomes unreadable.

---

## What to watch weekly

1. **R5 / R12** — do tests exist yet, and does Python still agree with Swift?
2. **R8** — is the dataset question answered, and is precision actually moving?
3. **R4 / R21 / R22** — every PR touching the buffer, the signal struct, storage, logging or LLM input.
4. **R2** — has the lawyer been briefed on the *current* product, and has `docs/claims-language.md` been ratified?
5. **R11** — Full Access enable rate in beta; redesign below 40%.
6. **R3** — platform beta release notes touching keyboards, Screen Time or accessibility.
7. **R15** — is anyone about to create a `-v2` file instead of editing the current one?
