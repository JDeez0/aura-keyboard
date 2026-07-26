# Phase 1 — Task Backlog (v3, current)

**Status:** CURRENT. Written 2026-07-26. Supersedes `archive/07-phase1-tasks-v0-original.md`, `-v1-flutter-iotone.md`, `-v2.md`.
**Scope source:** [`00-v1-scope.md`](00-v1-scope.md) — six capabilities (§A.0–A.5). **Plan:** [`03-build-plan.md`](03-build-plan.md). **Gate:** [`10-phase-gates.md`](10-phase-gates.md) §P1.
**Estimate:** 20–28 weeks solo + AI. See `03-build-plan.md` §2 for why, and why the archived "12–14 weeks" is not believable.

> One ticket per branch (`<epic>/<id>-<slug>`). A ticket is done when every acceptance criterion is demonstrably met — see `docs/DEVELOPMENT.md` §"Definition of done". Anything not on this list is out of Phase 1; check `00-v1-scope.md` §F before adding.

---

## ID namespaces (read this once — the repo has three colliding sets)

| Prefix | Means | Defined in |
|---|---|---|
| `K, C, S, A, B, SH, N, Q` + number | **Phase-1 tickets** (this file) | this file |
| `R` + number | **Risks** | [`04-risk-register.md`](04-risk-register.md) |
| `H` + number | **Hurdles** | `research/hurdles-deep-dive.md` |
| `CON` + number | **Platform constraints** | [`02-architecture.md`](02-architecture.md) §1 |
| `KNOWN-` + number | **Live bugs** | `docs/KNOWN-ISSUES.md` |

Changed in v3 to remove collisions: host-app tickets were `H1–H6` (collided with hurdles) → now **`A1–A6`**. Screen Time tickets were `R1–R3` (collided with risks R1–R3) → now **`SH1–SH3`**. Architecture constraints were `C1–C8` (collided with classifier tickets) → now **`CON1–CON8`**. Classifier `C1–C5`, keyboard `K1–K5`, bot `B1–B5`, signal `S1–S2`, notification `N1–N2` and hardening `Q…` are unchanged, because they are referenced from code-adjacent docs.

---

## Epic K — Keyboard foundation (native Swift)

- **K1 · Two-mode keyboard shell.** `UIInputViewController` (+ KeyboardKit if adopted). **A real key layout** — the current skeleton has none. Functional offline baseline with `hasFullAccess == false`: keys, bundled autocorrect lexicon, globe/next-keyboard button, static reflection prompt. **AC:** types correctly and completely with Full Access OFF; never hard-blocks input; globe switches away; verified on a physical iPhone. *(Hurdle H1 — App Store requirement, non-negotiable.)*
- **K2 · Full-Access text read.** Read `textDocumentProxy` context into an in-RAM ring buffer only when `hasFullAccess == true`. Fix KNOWN-3 (delta tracking currently appends only the last character). **AC:** correct delta on paste, autocorrect, cursor moves and multi-char input; buffer capped; cleared on `viewDidDisappear`; **a test asserts no file/UserDefaults/log write path exists for buffer contents.**
- **K3 · Reflect-card UI.** Collapsible card region: breath timer, the user's own prompt text, dismiss/snooze. **AC:** shows/hides on signal; never blocks typing; full VoiceOver labels and hints.
- **K4 · App Group configuration.** `group.com.jasper.aura` on both targets; startup validation that a write→read round-trips (App Group misconfiguration fails *silently*). **AC:** keyboard reads host config; validation logs and degrades gracefully on failure.
- **K5 · Memory hygiene.** Weak/unowned refs to the input VC; profile a 30-minute typing session on a physical iPhone 15. **AC:** `phys_footprint` stays **<30 MB** sustained; no growth across keyboard switches; no Jetsam kills; **and the run records `os_proc_available_memory()` at launch**, which is the only authoritative figure and is per-device. Simulator results do not count. *(Hurdle H4. **Corrected 2026-07-26:** the AC used to read "<50 MB sustained (the cap is ~60–70 MB)". **Apple publishes no cap.** Evidence spans 40–70 MB; the tightest well-attested figure is 48 MB. A 50 MB budget against a possible 48 MB ceiling is not a budget. See `04-risk-register.md` R6.)*

## Epic C — Content classifier (the core IP, and the critical path)

*Design: [`06-classifier-design.md`](06-classifier-design.md). Primary signal is semantic content; message length is a contextual modulator, never the basis.*

- **C1 · Dataset.** Resolve **OD-5 first** — decide how the data gets built before building it. Frame the task as escalation / regret-risk (3-class), not emotion labelling. **AC:** a written dataset card covering source, licence, consent basis, dialect composition and generation procedure; deterministic, re-runnable generation (fixed seeds, manifest with a content hash); train/test split **by seed**, never by augmented row; the volume target and the recall ceiling that follows from it are stated explicitly rather than assumed.
- **C2 · Train the classifier.** Whatever architecture the memory budget and OD-5 allow. **AC:** precision ≥0.7 at the chosen operating point on a held-out set of *authored* examples; **neutral false-nudge rate <10%**; metrics emitted as a machine-readable artefact by the training run, not transcribed by hand.
- **C3 · Bias audit — SHIP-BLOCKER.** Dialect-stratified trigger rate and precision. Requires real per-example dialect labels; today every row is tagged `mixed`, which makes the current harness decorative. **AC:** no dialect group triggers >1.3× the baseline rate; result committed as `notes/bias-audit.md` with the exact model hash it was run against. *(Hurdle H2.)* **A lexicon fallback model does not exempt this ticket.**
- **C4 · Convert + deploy on device.** Load in the keyboard process; run on an event trigger (timer / length threshold), never per keystroke. **AC:** inference well inside the frame budget on a physical iPhone 15; measured, not assumed; memory delta recorded against K5's budget.
- **C5 · Escalation score + debounce.** Content score modulated by length context → one 0–1 score; debounce so a sustained pattern fires, not one word. **AC:** user-calibratable sensitivity; ≤1 false nudge per session in founder dogfooding.
- **C6 · Python↔Swift parity harness. (NEW — closes KNOWN-1.)** One shared fixture set scored by both implementations. **AC:** identical featurisation and identical scores within a stated tolerance on every fixture; the check runs in CI; a mismatch fails the build. *Rationale: until this exists, the model that was audited is not provably the model that ships.*

## Epic S — Signal emission + IPC

- **S1 · Derived-signal struct.** `{score, ruleID, ts, appBundleID, len}` — **no text fields**, enforced by the type. **AC:** a test asserts the encoded signal contains no substring of the input; adding a text field is a review rejection.
- **S2 · IPC to host app.** Write signals to the shared App Group container. **AC:** host app reads them; the keyboard never blocks on the write; behaviour is defined when the container is unavailable.

## Epic A — Host app

*Framework is **open decision OD-2** (SwiftUI vs Flutter). Tickets are written framework-neutrally; a SwiftUI model layer is already being scaffolded under `app-host/ios/AuraHost/`.*

- **A1 · App shell + navigation.** Tabs: Insights · Rules · (Chat, if OD-1 keeps the bot in v1) · Settings. **AC:** navigation works; state survives restart.
- **A2 · Onboarding.** Install keyboard → Full Access (with the privacy explanation, not a wall of text) → Screen Time access → pick apps → first rule → sensitivity → done. Lead with the privacy posture. **AC:** completes in <2 min; Full Access enable rate is instrumented; deep link to Settings works; respects HIG privacy (no alert-mirroring).
- **A3 · Rules builder.** CRUD over rules: trigger config, apps, duration, bot message, enabled flag. **AC:** changes reach the keyboard via App Group by the next sampling window; duration is validated against the cap; critical-app exemptions are enforced.
- **A4 · Settings.** Threshold, feature toggles, permission status, data export, delete-all, privacy policy. **AC:** delete-all actually removes every stored signal and reflection; permission status is accurate, not cached.
- **A5 · Insights (minimal).** Weekly derived-signal counts, time-of-day pattern. **AC:** no raw text anywhere on the screen or in the store; export produces exactly what the user is shown.
- **A6 · App Group + secure storage integration.** Startup validation both directions. **AC:** round-trip verified; failure surfaces to the user rather than silently disabling detection.

## Epic B — Conversational bot (`00-v1-scope.md` §A.3)

*In v1 by default — see **OD-1**. If OD-1 moves it to Phase 2, this whole epic moves and the Phase-1 estimate drops ~8–12 weeks.*

- **B1 · On-device LLM runtime + device spike.** Get a Q4 small model generating on a physical iPhone 15. Binding choice is open: `mlx-swift` (mature, Swift-only), `lib_mlx` (v0.1.1, Flutter), llama.cpp FFI. **AC:** model loads; tokens/sec, time-to-first-token, peak memory and thermal behaviour measured on device and written up; **binding decided and recorded at the end of this ticket.** *(Hurdle H3, risk R6.)*
- **B2 · Conversation surface.** Back-and-forth chat during a pause/lockout. **AC:** streaming responses; works fully offline; **no typed-message text is ever an input** — only the derived signal plus the user's own goal/rule text.
- **B3 · "Explain why" grounding.** The opening message references the trigger that fired and the user's own configured rule (apps, duration, their wording). **AC:** the explanation is factually accurate to the rule that fired; copy passes `docs/claims-language.md` 🟢.
- **B4 · Memory across sessions.** References past reflections and stated goals, stored as derived signals + user-authored text only. **AC:** recalls a prior reflection; retention is bounded and user-clearable; storage honours `pre-flight/03-privacy-posture.md`.
- **B5 · Bot-message customisation + model delivery.** User edits tone/opening per rule; model downloads on first launch (resumable, progress, storage pre-check, Wi-Fi-only default) rather than shipping in the IPA. **AC:** customisation applies on the next trigger; no clinical phrasing survives the claims gate; a failed download degrades to a non-LLM reflection rather than a broken app.

## Epic SH — Screen Time shielding (`00-v1-scope.md` §A.4)

*Gated on the Family Controls entitlement (P0-1). If it has not landed by the gate, see **OD-3**.*

- **SH1 · FamilyControls auth + picker.** `requestAuthorization(for: .individual)`; `FamilyActivityPicker`. **AC:** user picks their own apps; tokens stored in the App Group; authorisation loss is handled.
- **SH2 · Shield apply / lift.** `DeviceActivityMonitor` applies a `ManagedSettingsStore` shield for the per-rule user-chosen duration (minutes → a capped maximum), then auto-lifts. **AC:** applies within ~2 s; **lifts reliably from the background across a long multi-hour window** — this is the test that actually matters; user can override from Settings at any time; critical apps (Phone, Messages, Maps, emergency) exempt by default.
- **SH3 · Shield UI.** `ShieldConfiguration` + `ShieldAction`, calm copy, "Open Aura". **AC:** 🟢 per `docs/claims-language.md`; non-alarming; VoiceOver-correct.

## Epic N — Notifications

- **N1 · Local + Time Sensitive notification.** Escalation → notification that opens the relevant surface. **AC:** respects Focus; copy is 🟢. **Not** Critical Alert — Apple will not grant it for wellness.
- **N2 · (Optional) Twilio SMS.** Signal-only payload to the user's own number. **AC:** a test rejects any free-text payload; explicit consent flow. *Defer unless a beta user asks for it.*

## Epic Q — Hardening + submission readiness

- **Q1 · Privacy enforcement audit.** Automated where possible: ring buffer is the only text holder; the signal struct is text-free; LLM input is derived-signal + user-authored text only; crash reporter scrubbed; network egress enumerated. **AC:** every item in `pre-flight/03-privacy-posture.md` green, with the evidence (test name or grep) named next to it.
- **Q2 · Battery + thermal pass.** Event-triggered inference; LLM only on explicit user action; Low Power mode respected. **AC:** measured daily drain <5% on a real device, written up in `notes/battery-results.md`.
- **Q3 · Accessibility pass.** VoiceOver across keyboard, host app and bot surface; Dynamic Type; reduce-motion. **AC:** fully navigable with VoiceOver, verified by walking each flow.
- **Q4 · Internal mock App Review.** Full Access copy, Screen Time justification, privacy label vs actual behaviour, claims language post-lawyer, bot copy. **AC:** no 🟡/🔴 claims survive; the privacy label matches what the code does.
- **Q5 · Test + CI baseline. (NEW.)** There are currently zero tests and no CI in this repo. **AC:** `.github/workflows/` runs the classifier training with a metric floor, the parity harness (C6), and the privacy assertions on every push; a Swift test target exists and runs on the Mac. *This is a Phase-1 ticket, not a nice-to-have — every other AC on this page is unenforceable without it.*
- **Q6 · TestFlight beta.** 5–10 real users including the founder, ≥2 weeks, recruited per [`11-beta-recruitment.md`](11-beta-recruitment.md). **AC:** the P1 gate in `10-phase-gates.md` is met with real usage data, not projections.

---

## Explicitly NOT in Phase 1

Android (OD-4) · accountability partner (Phase 5+) · rich insights dashboard (Phase 2) · scheduled and multi-condition rules (Phase 2) · 3D/orb onboarding visuals (Phase 4) · cross-device sync (post-v1) · teen access (Phase 5+, own legal gate) · suicide/self-harm detection (FDA-counsel-gated project, and nothing less) · any cloud inference of text (never).
