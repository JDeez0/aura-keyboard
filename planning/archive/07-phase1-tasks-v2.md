> **ARCHIVED 2026-07-26.** Superseded by [`planning/07-phase1-tasks.md`](../07-phase1-tasks.md) (v3). Kept unchanged as the historical record — do not edit. Original filename: `planning/07-phase1-tasks-v2.md`.

# Phase 1 Tasks v2 (REALISTIC)

**Scope source:** [`03-build-plan-v2-realistic.md`](03-build-plan-v2-realistic.md)
**Duration:** 12-14 weeks
**Platform:** iOS only
**Changes from v1:** Flutter → SwiftUI, MLX/bot moved to Phase 2, 3D platform moved to Phase 4

---

## Epic 1: Keyboard Foundation (Native Swift)

**Effort:** 2-3 weeks
**Dependencies:** None

| Ticket | Description | Acceptance Criteria | Est. Days |
|--------|-------------|---------------------|-----------|
| **K1** | Two-mode keyboard shell | `KeyboardViewController` + KeyboardKit; functional baseline (keys, lexicon, globe) when `hasFullAccess == false`; never hard-blocks | 3 |
| **K2** | Full-Access text read | Read `textDocumentProxy` into in-RAM ring buffer when `hasFullAccess == true`; buffer holds last N chars; never written to disk; unit test asserts no persistence path | 3 |
| **K3** | Reflect-card UI | Collapsible SwiftUI card region: breath timer + "This is getting intense — pause for a breath?" + dismiss/snooze; shows/hides on signal; non-blocking; a11y-correct (VoiceOver labels) | 4 |
| **K4** | App Group setup | Configure `group.io.aura` across keyboard targets; keyboard reads host-app config via UserDefaults(suiteName:); validate App Groups access at startup | 2 |
| **K5** | Memory hygiene | Weak/unowned refs to `UIInputViewController`; profile on iPhone 15; budget <50 MB sustained; no Jetsam kills across 30-min typing session | 3 |

**Total:** 15 days (~3 weeks)

---

## Epic 2: Content Classifier (The Core IP)

**Effort:** 3-4 weeks
**Dependencies:** None

| Ticket | Description | Acceptance Criteria | Est. Days |
|--------|-------------|---------------------|-----------|
| **C1** | Task definition + dataset | Frame as escalation/regret-risk (3-class: neutral/escalating/high-regret-risk); assemble training data (curated, demographically balanced — esp. AAVE); document dataset with licenses; ≥5k labeled examples per class; bias-audit harness defined | 4 |
| **C2** | Train classifier | FastText or char-CNN (INT8, <30 MB); precision ≥0.7 at chosen recall on held-out; benchmark <1 ms per inference | 5 |
| **C3** | Bias audit (SHIP-BLOCKER) | Evaluate across demographics; if AAVE/specific groups trigger disproportionately, debias (CFA + reweighting) and re-eval; no group triggers >X% more than baseline; results in `notes/bias-audit.md` | 5 |
| **C4** | Convert + deploy | Export to ONNX/LiteRT; load in keyboard process; run on event-trigger (timer/length-threshold); inference <5 ms on iPhone 15 | 4 |
| **C5** | Escalation score + debounce | Combine content score with length context → single escalation score; debounce so a sustained pattern triggers; user-calibratable sensitivity; one false-nudge per session max in dogfooding | 3 |

**Total:** 21 days (~4 weeks)

**Note:** C3 is a SHIP-BLOCKER. If it fails, can't launch.

---

## Epic 3: Signal Emission

**Effort:** 1 week
**Dependencies:** C5

| Ticket | Description | Acceptance Criteria | Est. Days |
|--------|-------------|---------------------|-----------|
| **S1** | Derived-signal struct | Output `{score, rule_id, ts, app_bundle_id}` only — **no text fields**, enforced by struct/type; compiler-level guarantee no text can leak | 2 |
| **S2** | IPC to host app | Write signals to shared App Group container; host app reads signals via UserDefaults(suiteName:); keyboard never blocks on it | 3 |

**Total:** 5 days (~1 week)

---

## Epic 4: Minimal Host App (SwiftUI)

**Effort:** 2-3 weeks
**Dependencies:** None

| Ticket | Description | Acceptance Criteria | Est. Days |
|--------|-------------|---------------------|-----------|
| **H1** | Scaffold SwiftUI app | Tab-based nav: Home (insights) | Rules | Settings; SwiftUI views for each tab; navigation works | 2 |
| **H2** | Onboarding flow | 4-step: (1) install keyboard, (2) enable Full Access (explain why + privacy reassurance), (3) Screen Time Access (if entitlement granted), (4) set sensitivity slider; completes in <2 min | 4 |
| **H3** | Rules screen | List of rules (enabled/disabled); add rule (trigger config, apps, duration); edit rule; delete rule; changes persist | 3 |
| **H4** | Settings screen | Threshold slider; enable/disable features; permissions status; data export/delete; privacy policy; about | 3 |
| **H5** | Insights screen | Weekly escalation count; time-of-day heat map; app-specific patterns; no raw text anywhere | 3 |
| **H6** | App Groups integration | Host app reads/writes config via UserDefaults(suiteName:); validate App Groups access at startup | 2 |

**Total:** 17 days (~3-4 weeks)

---

## Epic 5: Screen Time Integration (OPTIONAL)

**Effort:** 2-3 weeks
**Dependencies:** Family Controls entitlement

| Ticket | Description | Acceptance Criteria | Est. Days |
|--------|-------------|---------------------|-----------|
| **R1** | FamilyControls auth + picker | `requestAuthorization(for: .individual)`; `FamilyActivityPicker` for pre-selected apps; user picks own apps; tokens stored in App Group | 3 |
| **R2** | Shield apply/lift | `DeviceActivityMonitor` extension applies `ManagedSettingsStore` shield on a trigger, for per-rule duration (minutes → capped max; critical apps exempt); shield applies within ~2 s; lifts reliably from background even for long (multi-hour) windows | 5 |
| **R3** | Custom shield UI | `ShieldConfiguration` + `ShieldAction` — calm copy, "Open Aura" button; non-alarming; matches claims guide | 4 |

**Total:** 12 days (~2-3 weeks)

**Note:** This epic is OPTIONAL. If entitlement not granted by end of Phase 1, ship v1 WITHOUT this epic.

---

## Epic 6: Notifications

**Effort:** 1 week
**Dependencies:** None (can be done in parallel)

| Ticket | Description | Acceptance Criteria | Est. Days |
|--------|-------------|---------------------|-----------|
| **N1** | Time Sensitive notifications | Escalation → notification that links to host app; respects Focus where appropriate; copy is 🟢 per claims guide | 5 |

**Total:** 5 days (~1 week)

---

## Epic 7: Hardening

**Effort:** 2-3 weeks
**Dependencies:** All epics

| Ticket | Description | Acceptance Criteria | Est. Days |
|--------|-------------|---------------------|-----------|
| **Q1** | Privacy enforcement audit | Grep/code-audit: ring buffer is only text holder; classifier output struct is text-free; crash reporter scrubbed; network egress audit; checklist in `pre-flight/03` all green | 4 |
| **Q2** | Battery pass | Event-triggered classifier inference; Low Power mode respected; measure daily drain (target <5%); results in `notes/battery-results.md` | 3 |
| **Q3** | a11y pass | VoiceOver; keyboard + host app; fully navigable with VoiceOver | 3 |
| **Q4** | Internal mock App Review | Walk the submission: Full Access copy, Screen Time justification (if applicable), privacy label, claims language (post-lawyer), no medical claims | 3 |

**Total:** 13 days (~2-3 weeks)

---

## Phase 1 Gate (Definition of Done)

- [ ] Epic 1 complete (keyboard works)
- [ ] Epic 2 complete (classifier works)
- [ ] Epic 3 complete (signals emit)
- [ ] Epic 4 complete (host app works)
- [ ] Epic 5 complete (Screen Time works) OR explicitly cut with documented fallback
- [ ] Epic 6 complete (notifications work)
- [ ] Epic 7 complete (hardening passes)
- [ ] Bias audit passed (C3)
- [ ] Privacy audit passed (Q1)
- [ ] Memory stable under Jetsam on iPhone 15 (<50 MB)
- [ ] 2-week TestFlight beta with acceptable precision in real use
- [ ] Mock review clean

---

## Critical Path

```
Epic 2: Classifier (4 weeks) — BLOCKED BY C3 (bias audit)
    ↓
Epic 1: Keyboard (3 weeks)
    ↓
Epic 3: Signals (1 week)
    ↓
Epic 4: Host App (3 weeks)
    ↓
Epic 7: Hardening (3 weeks)
    ↓
TestFlight Beta (2 weeks)
    ↓
Phase 1 Gate
```

**Optional path:** Epic 5 (Screen Time) — can ship without
**Parallel path:** Epic 6 (Notifications) — can be done in parallel

---

## Total Effort

| Epic | Days | Weeks |
|------|------|-------|
| Epic 1 | 15 | 3 |
| Epic 2 | 21 | 4 |
| Epic 3 | 5 | 1 |
| Epic 4 | 17 | 3-4 |
| Epic 5 | 12 | 2-3 |
| Epic 6 | 5 | 1 |
| Epic 7 | 13 | 2-3 |
| TestFlight Beta | 10 | 2 |
| **TOTAL (without Epic 5)** | **86** | **17 weeks** |
| **TOTAL (with Epic 5)** | **98** | **20 weeks** |

**With parallel work:**
- Epic 6 can be done in parallel (reduces by 1 week)
- Epic 5 can be done in parallel with Epic 4 (reduces by 1-2 weeks)

**Realistic estimate:**
- Without Epic 5: 15-16 weeks
- With Epic 5: 16-18 weeks

---

## Cut to Hit the Gate if Needed

1. **Drop Epic 5 (Screen Time)** if entitlement delayed or denied
2. **Drop Epic 6 (Notifications)** if time-constrained
3. **Simplify Epic 4 (remove insights screen)** if time-constrained
4. **Drop to keyword/lexicon classifier** if FastText/char-CNN training fails
5. **Reduce Epic 7 (hardening)** to bare minimum if time-constrained

---

## Explicitly NOT in Phase 1 (Moved to Later Phases)

- MLX + conversational bot (Phase 2)
- User self-understanding onboarding questions (Phase 2)
- 3D platform + orb visualizations (Phase 4)
- Rich rules (multi-condition triggers) (Phase 2)
- Advanced rules (scheduled windows) (Phase 2)
- Cross-platform insights sync (Phase 3)
- Twilio SMS (Phase 2)
- Android (Phase 3)

---

## Next Actions

1. **Start Pre-flight TODAY:**
   - Execute spike #1 (iOS keyboard text-reading)
   - Execute spike #2 (iOS Screen Time)
   - Execute spike #3 (SwiftUI host app feasibility)
   - Talk to FDA lawyer (wellness lane)
   - Request Family Controls entitlement

2. **Define onboarding questions THIS WEEK:**
   - Founder designs termdraw flow
   - Questions must be ready before Phase 1

3. **Create dependency risk matrix THIS WEEK:**
   - Map all dependencies
   - Define contingencies

4. **Create beta recruitment plan THIS WEEK:**
   - Identify target users (founder's network)
   - Define screening criteria

5. **Gate P0.5 (Week 2):**
   - Onboarding questions defined
   - Dependency risk matrix created
   - Beta recruitment plan ready

6. **Gate P0 (Week 2):**
   - All spikes pass
   - Lawyer confirms wellness lane
   - Entitlement requested
   - All P0.5 items complete

7. **Proceed to Phase 1** ONLY if both gates pass.

---

**Status:** Ready for execution. This is a realistic, achievable Phase 1 plan for solo founder + AI.

---

**End of Phase 1 tasks.**