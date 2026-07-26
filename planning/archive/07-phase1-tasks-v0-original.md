> **ARCHIVED 2026-07-26.** Superseded by [`planning/07-phase1-tasks.md`](../07-phase1-tasks.md) (v3). Kept unchanged as the historical record — do not edit. Original filename: `planning/07-phase1-tasks.md`.

# Phase 1 — Task Backlog (the MVP build)

**Scope source:** [`00-v1-scope.md`](00-v1-scope.md) — exactly five capabilities. **Gates:** Pre-flight (`pre-flight/README.md`) must pass before starting.
**Duration target:** 8–10 weeks. iOS-only. Solo founder + AI assist (see `03-build-plan.md` reality check).

> This is a ticket-able backlog, ordered by dependency. Each ticket has acceptance criteria. Anything not here is out of v1 (check against `00-v1-scope.md` §F before adding).

---

## Epic 1 — Keyboard foundation (native Swift)
*Proven feasible by spike-1.*

- **K1 · Two-mode keyboard shell.** `KeyboardViewController` + KeyboardKit. Functional offline baseline (keys, bundled autocorrect lexicon, globe button, static reflection prompt) when `hasFullAccess == false`. **AC:** types correctly without Full Access; never hard-blocks; globe switches away. *(Hurdle H1 — App Store requirement.)*
- **K2 · Full-Access text read.** Read `textDocumentProxy.documentContextBeforeInput/AfterInput` into an in-RAM ring buffer when `hasFullAccess == true`. **AC:** buffer holds last N chars; never written to disk; unit test asserts no persistence path.
- **K3 · Reflect-card UI.** Collapsible SwiftUI card region: breath timer + "This is getting intense — pause for a breath?" + dismiss/snooze. **AC:** shows/hides on signal; non-blocking; a11y-correct (VoiceOver labels).
- **K4 · App Group + Keychain Sharing.** Configure `group.com.<domain>.aura` across host + keyboard targets; `flutter_secure_storage` with `accessibility: first_unlock`. **AC:** keyboard reads host-app config; secrets shared; no silent-write failures.
- **K5 · Memory hygiene.** Weak/unowned refs to `UIInputViewController`; profile on iPhone 15; **budget <50 MB sustained.** **AC:** no Jetsam kills across 30-min typing session; no growing footprint on keyboard-switch. *(Hurdle H4.)*

## Epic 2 — Content classifier (the core IP)
*Design: [`06-classifier-design.md`](06-classifier-design.md). Primary signal = semantic content; length is contextual.*

- **C1 · Task definition + dataset.** Frame as **escalation / regret-risk** (2–3 class), NOT 27-way emotion. Assemble training data (curated, demographically balanced — esp. AAVE). **AC:** documented dataset with licenses; ≥5k labeled examples per class; bias-audit harness defined.
- **C2 · Train small classifier.** DistilBERT/TinyBERT/MobileBERT (INT8, <30 MB, <5 ms). **AC:** precision ≥0.7 at chosen recall on held-out; subgroup F1 variance within threshold (bias gate).
- **C3 · Bias audit (ship-blocker).** Evaluate across demographics; if AAVE/specific groups trigger disproportionately, debias (counterfactual augmentation, reweighting) and re-eval. **AC:** no group triggers >X% more than baseline; results in `notes/bias-audit.md`. *(Hurdle H2.)*
- **C4 · Convert + deploy.** Export to ONNX/LiteRT; load in keyboard process; run on event-trigger (timer/length-threshold, not per-keystroke). **AC:** inference <5 ms on iPhone 15; battery impact within budget (H5).
- **C5 · Escalation score + debounce.** Combine content score with length context → single escalation score; debounce so a sustained pattern (not a single word) triggers. **AC:** user-calibratable sensitivity; one false-nudge per session max in dogfooding.

## Epic 3 — Signal emission + IPC
- **S1 · Derived-signal struct.** Output `{score, rule_id, ts, app_bundle_id}` only — **no text fields**, enforced by struct/type. **AC:** compiler-level guarantee no text can leak. *(Privacy posture `pre-flight/03`.)*
- **S2 · IPC to host app.** Write signals to shared App Group container (iOS). **AC:** host app reads signals; keyboard never blocks on it.

## Epic 4 — Host app (Flutter) — minimal
- **H1 · Onboarding flow.** Install keyboard → (opt) Full Access → (opt) Screen Time Access → pick ≤5 danger apps → set sensitivity. Lead with TLE origin story + privacy posture. Respect HIG Privacy (no alert-mirroring). **AC:** completes in <2 min; Full Access enable-rate instrumented.
- **H2 · Settings + sensitivity.** Adjust classifier threshold; add/remove danger apps; enable/disable features. **AC:** changes reflected in keyboard via App Group on next keystroke.
- **H3 · Insights (minimal).** Weekly view of derived signals only ("N escalation events, mostly late-night"). **AC:** no raw text anywhere; export/delete-all works.

## Epic 5 — Restriction layer (Screen Time) — gated on entitlement
*Proven feasible by spike-2.*

- **R1 · FamilyControls auth + picker.** `requestAuthorization(for: .individual)`; `FamilyActivityPicker` for pre-selected apps. **AC:** user picks own apps; tokens stored in App Group.
- **R2 · User-customizable shield apply/lift.** `DeviceActivityMonitor` extension applies `ManagedSettingsStore` shield on a trigger, for the **per-rule user-chosen duration** (minutes → capped max; critical apps exempt by default), then auto-lifts. **AC:** shield applies within ~2 s; lifts reliably from background even for long (multi-hour) windows (the spike-2 critical test); user can override via Settings.
- **R3 · Custom shield UI.** `ShieldConfiguration` + `ShieldAction` — calm copy, "Open Aura" button. **AC:** matches `docs/claims-language.md` 🟢; non-alarming.

## Epic 5 — Conversational bot (the heart of v1 — CRITICAL PATH)
*Why critical path: the bot that explains its intervention IS the v1 experience (scope §A-3). The MLX/lib_mlx integration (hurdle H3) is therefore on the front of the schedule, not deferred.*

- **B1 · MLX runtime integration.** Get Phi-4-mini (Q4) running on-device in the host app via MLX. Start with `lib_mlx`; if it's not production-ready (H3), fall back to (a) native SwiftUI reflection screen using `mlx-swift` directly, or (b) llama.cpp FFI. **AC:** model loads, generates text, runs in a long-lived isolate; benchmarked tokens/sec on iPhone 15. *Decision point: pick the binding by end of this ticket.*
- **B2 · Conversation surface.** SwiftUI chat UI in the host app: user can converse back-and-forth with the bot during a pause/lockout. **AC:** streaming responses; works offline; no typed-message text fed to the LLM (only the derived signal + user's own goal/rule text).
- **B3 · "Explain why" grounding.** The bot's opening message explains *why* it intervened: references the trigger that fired + the user's own pre-configured rule (apps, duration, custom message). **AC:** explanation is accurate to the rule, uses the user's own words where set; copy is 🟢 per claims guide.
- **B4 · Learns over time.** The conversation references past reflections and the user's stated goals (stored as derived signals + user goal text, never raw messages). **AC:** bot recalls a prior reflection in a follow-up; storage honors privacy posture.
- **B5 · Bot-message customization.** User can edit the bot's tone/opening message per rule. **AC:** changes reflected next trigger; no medical/clinical phrasing allowed (claims gate).

## Epic 6 — Notifications + comms
- **N1 · Local + Time Sensitive notifications.** Escalation → notification that links into the bot conversation. **AC:** respects Focus where appropriate; copy is 🟢 per claims guide.
- **N2 · (Optional) Twilio SMS.** Signal-only payload to user's own number (accountability partner is v2). **AC:** unit test rejects free-text payloads; consent flow; Twilio templates approved.

## Epic 7 — Hardening + submission readiness
- **Q1 · Privacy enforcement audit.** Grep/code-audit: ring buffer is the only text holder; classifier output struct is text-free; LLM input is derived-signal + user-goal-text only (never buffer contents); crash reporter scrubbed; network egress audit. **AC:** checklist in `pre-flight/03` all green.
- **Q2 · Battery pass.** Event-triggered classifier inference; LLM only on explicit user action (pause); Low Power mode respected; measure daily drain (target <5%). **AC:** `notes/battery-results.md`.
- **Q3 · a11y pass.** VoiceOver; keyboard + host app + bot conversation. **AC:** fully navigable with VoiceOver. *(2026 store mandate.)*
- **Q4 · Internal mock App Review.** Walk the submission: Full Access copy, Screen Time justification, privacy label, claims language (post-lawyer), bot copy review. **AC:** no 🟴/🔴 claims; label matches reality.
- **Q5 · TestFlight beta.** 5–10 users incl. founder, 2 weeks. **AC:** Phase-1 gate criteria met (`03-build-plan.md`).

---

## Phase 1 gate (definition of done)
- [ ] Epics 1–4 complete (keyboard + content classifier + signals + Screen Time shielding all work)
- [ ] Epic 5 complete (conversational bot explains interventions, runs on-device) — **no longer deferrable**
- [ ] Epic 5 entitlement granted (Screen Time) — or explicitly cut to "nudge+notification+bot only" if delayed
- [ ] Bias audit passed (C3)
- [ ] Privacy audit passed (Q1) — incl. LLM-input audit
- [ ] 2-week TestFlight beta with acceptable precision in real use
- [ ] Mock review clean

## Explicitly NOT in Phase 1 (per `00-v1-scope.md` §B)
Android (Phase 3) · accountability partner (v2) · any deferred use case · cloud text inference (never) · games/emoji · second brand.
