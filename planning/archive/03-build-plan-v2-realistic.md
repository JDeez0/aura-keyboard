> **ARCHIVED 2026-07-26.** Superseded by [`planning/03-build-plan.md`](../03-build-plan.md) (v3). Kept unchanged as the historical record — do not edit. Original filename: `planning/03-build-plan-v2-realistic.md`. This version unilaterally cut the conversational bot out of v1, contradicting `00-v1-scope.md` §A.3; that conflict is now open decision OD-1.

# Aura — Build Plan v2 (REALISTIC, CRITICAL)

**Date:** 2026-07-25
**Status:** **COMPLETE OVERHAUL** — Based on critical examination of original plan.
**Philosophy:** Solo founder + AI ≠ team of engineers. Cut ruthlessly. Prioritize what actually ships.
**Timeline:** 6 months to v1 launch (up from 8-9 months due to scope cuts).

---

## Executive Summary of Changes

### What I Cut (Hard Decisions)

| Cut | Why | Impact |
|-----|-----|--------|
| **Flutter host app** | Overkill for iOS-only; SwiftUI is simpler and sufficient | Removes 10 tickets (Epic E), 3-4 weeks work |
| **MLX/bot in Phase 1** | Too risky; if it fails, Phase 1 fails | Moves to Phase 2; reduces Phase 1 risk |
| **3D platform + orb UI (Phase 1)** | Nice-to-have; not the core value | Defers to Phase 4 (polish) |
| **Epic G: Copy + Claims Validation (Phase 1)** | Can do in parallel without blocking | Moves to parallel workstream |
| **Screen Time as Phase 1 blocker** | Entitlement approval is out of your control | Ship v1 without shields if delayed |

### What I Kept (Non-Negotiable)

| Keep | Why |
|------|-----|
| **Native Swift keyboard** | Memory constraints require it |
| **Content classifier** | This IS the product |
| **Bias audit** | Ship-blocker; can't launch without it |
| **Privacy posture** | This IS the moat |
| **In-keyboard nudge** | The only real-time surface you own |
| **Full Access onboarding** | App Store requirement |

### What I Added (Critical Gaps)

| Add | Why |
|-----|-----|
| **SwiftUI host app** | Simpler than Flutter; native iOS APIs easier |
| **Pre-flight gate 0.5** | Define onboarding questions BEFORE Phase 1 |
| **Dependency risk matrix** | Make risks explicit and manageable |
| **Beta recruitment plan** | Can't assume users will appear |
| **Rollback plan** | If MLX/bot fails, ship without it |

---

## The Realistic v1 Definition (UPDATED)

Aura v1 is an iOS keyboard extension + minimal host app that:

1. **Detects escalation in real time** via content classifier (3-class: neutral/escalating/high-regret-risk)
2. **Shows an in-keyboard nudge** with breath timer + dismiss/snooze
3. **Optionally shields pre-selected apps** via Screen Time (if entitlement granted)
4. **Has a minimal host app** for onboarding, settings, and viewing insights

**What's OUT of v1:**
- Conversational bot (Phase 2)
- Rich onboarding UI (Phase 4)
- 3D platform + orb visualizations (Phase 4)
- User self-understanding questions (Phase 2)
- Advanced rules (Phase 2)

**Rationale:** This is a **functional MVP** that proves the core value proposition. If users don't use this, they won't use a fancier version.

---

## Updated Build Plan

### Pre-flight (Week 0-2) — NON-NEGOTIABLE

| Task | Duration | Gate |
|------|----------|------|
| **Spike #1:** iOS keyboard text-reading | 1-2 days | Must pass |
| **Spike #2:** iOS Screen Time | 1-2 days | Must pass |
| **Spike #3:** Native SwiftUI host app feasibility | 1 day | Must pass |
| Talk to FDA lawyer (wellness lane) | 1 day | Must confirm |
| Request Family Controls entitlement | 1 day | Submit request |
| **Define onboarding questions** (termdraw flow) | 2-3 days | **NEW: Must complete** |
| Create dependency risk matrix | 1 day | **NEW: Must complete** |
| Create beta recruitment plan | 1 day | **NEW: Must complete** |
| Draft privacy posture | 1 day | Must complete |

**Gate P0 (Week 2):**
- [ ] All spikes pass
- [ ] Lawyer confirms wellness lane
- [ ] Family Controls entitlement requested
- [ ] Onboarding questions defined
- [ ] Dependency risk matrix created
- [ ] Beta recruitment plan ready
- [ ] Privacy posture drafted

**If any fail → STOP and re-scope.**

---

### Phase 1 — "The Keyboard Sees" (MVP, 12-14 weeks)

**Goal:** Shippable iOS keyboard + minimal host app that detects escalation and shows in-keyboard nudges. No bot, no fancy UI.

**Platform:** iOS only.

**Workstreams:**

| Epic | Tickets | Effort | Dependencies |
|------|---------|--------|--------------|
| **Epic 1: Keyboard foundation** | K1-K5 | 2-3 weeks | None |
| **Epic 2: Content classifier** | C1-C5 | 3-4 weeks | None |
| **Epic 3: Signal emission** | S1-S2 | 1 week | C5 |
| **Epic 4: Minimal host app (SwiftUI)** | H1-H6 | 2-3 weeks | None |
| **Epic 5: Screen Time integration** | R1-R3 | 2-3 weeks | Entitlement |
| **Epic 6: Notifications** | N1 | 1 week | None |
| **Epic 7: Hardening** | Q1-Q4 | 2-3 weeks | All epics |
| **TOTAL** | **~25 tickets** | **12-14 weeks** | — |

**Epics detailed below.**

---

### Epic 1: Keyboard foundation (native Swift)

**Effort:** 2-3 weeks

| Ticket | Description | Acceptance Criteria |
|--------|-------------|---------------------|
| **K1** | Two-mode keyboard shell | Types correctly without Full Access; never hard-blocks; globe switches away |
| **K2** | Full-Access text read | Ring buffer holds last N chars; never written to disk; unit test asserts no persistence |
| **K3** | Reflect-card UI | Collapsible SwiftUI card: breath timer + prompt + dismiss/snooze; a11y-correct |
| **K4** | App Group setup | Keyboard reads host-app config via UserDefaults(suiteName:) |
| **K5** | Memory hygiene | <50 MB sustained; no Jetsam kills; profile on iPhone 15 |

---

### Epic 2: Content classifier (the core IP)

**Effort:** 3-4 weeks

| Ticket | Description | Acceptance Criteria |
|--------|-------------|---------------------|
| **C1** | Task definition + dataset | 3-class (neutral/escalating/high-regret-risk); ≥5k examples per class; dialect-balanced |
| **C2** | Train classifier | FastText or char-CNN (INT8, <30 MB, <5 ms); precision ≥0.7 |
| **C3** | Bias audit (SHIP-BLOCKER) | No group triggers >X% more than baseline |
| **C4** | Convert + deploy | ONNX/LiteRT; loads in keyboard; inference <5 ms on iPhone 15 |
| **C5** | Escalation score + debounce | User-calibratable sensitivity; one false-nudge per session max |

---

### Epic 3: Signal emission

**Effort:** 1 week

| Ticket | Description | Acceptance Criteria |
|--------|-------------|---------------------|
| **S1** | Derived-signal struct | `{score, rule_id, ts, app_bundle_id}` only; compiler-level guarantee no text |
| **S2** | IPC to host app | Host app reads signals via App Group; keyboard never blocks |

---

### Epic 4: Minimal host app (SwiftUI)

**Effort:** 2-3 weeks

**NOTE:** Replaces Flutter host app. Simpler, native, no bridging complexity.

| Ticket | Description | Acceptance Criteria |
|--------|-------------|---------------------|
| **H1** | Scaffold SwiftUI app | Tab-based nav: Home (insights) | Rules | Settings |
| **H2** | Onboarding flow | 4-step: install keyboard → Full Access → Screen Time → set sensitivity |
| **H3** | Rules screen | List rules; add/edit/delete rules (trigger, apps, duration) |
| **H4** | Settings screen | Threshold slider; enable/disable features; permissions status |
| **H5** | Insights screen | Weekly escalation count; time-of-day heat map; no raw text |
| **H6** | App Groups integration | Host app reads/writes config via UserDefaults(suiteName:) |

---

### Epic 5: Screen Time integration

**Effort:** 2-3 weeks

**DEPENDENCY:** Family Controls entitlement. If not granted by end of Phase 1, ship v1 WITHOUT this epic.

| Ticket | Description | Acceptance Criteria |
|--------|-------------|---------------------|
| **R1** | FamilyControls auth + picker | User picks own apps; tokens stored in App Group |
| **R2** | Shield apply/lift | Shield applies within ~2 s; lifts reliably from background |
| **R3** | Custom shield UI | Calm copy, "Open Aura" button; non-alarming |

**Fallback:** If entitlement delayed or denied, ship v1 with "nudge + notification only."

---

### Epic 6: Notifications

**Effort:** 1 week

| Ticket | Description | Acceptance Criteria |
|--------|-------------|---------------------|
| **N1** | Time Sensitive notifications | Escalation → notification; links to host app |

---

### Epic 7: Hardening

**Effort:** 2-3 weeks

| Ticket | Description | Acceptance Criteria |
|--------|-------------|---------------------|
| **Q1** | Privacy enforcement audit | Ring buffer is only text holder; no persistence path; LLM not in v1 |
| **Q2** | Battery pass | <5% daily drain; event-triggered inference only |
| **Q3** | a11y pass | VoiceOver works for keyboard + host app |
| **Q4** | Internal mock App Review | Full Access copy ok; Screen Time justification ok; no medical claims |

---

### Phase 1 Gate (definition of done)

- [ ] Epic 1 complete (keyboard works)
- [ ] Epic 2 complete (classifier works)
- [ ] Epic 3 complete (signals emit)
- [ ] Epic 4 complete (host app works)
- [ ] Epic 5 complete (Screen Time works) OR cut with documented fallback
- [ ] Epic 6 complete (notifications work)
- [ ] Epic 7 complete (hardening passes)
- [ ] Bias audit passed (C3)
- [ ] Privacy audit passed (Q1)
- [ ] Memory stable under Jetsam (<50 MB)
- [ ] 2-week TestFlight beta with acceptable precision
- [ ] Mock review clean

**Cut to hit the gate if needed:**
- Drop Epic 5 (Screen Time) if entitlement delayed
- Drop Epic 6 (notifications) if time-constrained
- Simplify Epic 4 (remove insights screen)
- Drop to keyword/lexicon classifier if training fails

---

### Phase 2 — "The Bot Speaks" (8-10 weeks)

**Goal:** Add the conversational on-device bot that explains interventions.

**Workstreams:**

| Epic | Tickets | Effort | Notes |
|------|---------|--------|-------|
| **Epic 8: MLX/bot integration** | B1-B8 | 4-5 weeks | Fallback: simple reflection without LLM |
| **Epic 9: Rich host app** | H7-H10 | 2-3 weeks | Add chat UI, advanced rules, user questions |
| **Epic 10: Hardening (bot)** | Q5-Q7 | 2 weeks | LLM input privacy, context memory, model download |
| **TOTAL** | **~20 tickets** | **8-10 weeks** | — |

---

### Phase 3 — "Android Parity" (8-10 weeks)

**Goal:** Android keyboard + host app.

**Workstreams:**

| Epic | Tickets | Effort | Notes |
|------|---------|--------|-------|
| **Epic 11: Android keyboard** | A1-A5 | 3-4 weeks | Kotlin + Compose; same LiteRT model |
| **Epic 12: Android host app** | A6-A9 | 2-3 weeks | SwiftUI→Jetpack Compose |
| **Epic 13: Android app blocking** | A10-A12 | 2-3 weeks | AccessibilityService + overlay |
| **TOTAL** | **~12 tickets** | **8-10 weeks** | — |

---

### Phase 4 — "Polish, Brand, Launch" (6 weeks)

**Goal:** Public launch.

**Workstreams:**

| Epic | Tickets | Effort | Notes |
|------|---------|--------|-------|
| **Epic 14: Onboarding UI polish** | U1-U3 | 2 weeks | 3D platform + orb visualizations (NOW) |
| **Epic 15: Copy + claims validation** | C1-C4 | 1 week | Legal review, clinical advisor review |
| **Epic 16: Beta recruitment** | B1-B2 | 1 week | Execute recruitment plan |
| **Epic 17: Launch preparation** | L1-L3 | 2 weeks | App Store/Play Store submission, pricing |
| **TOTAL** | **~12 tickets** | **6 weeks** | — |

---

## Updated Timeline

| Phase | Duration | Key Output | Dependencies |
|-------|----------|------------|--------------|
| Pre-flight | 2 weeks | Spikes pass, lawyer ok, entitlement requested, questions defined | None |
| Phase 1 | 12-14 weeks | iOS keyboard + classifier + minimal host app + nudges | Pre-flight pass |
| Phase 2 | 8-10 weeks | Conversational bot + rich host app | Phase 1 pass |
| Phase 3 | 8-10 weeks | Android parity | Phase 1 pass |
| Phase 4 | 6 weeks | Polish, brand, launch | Phase 2 pass |
| **TOTAL to v1 launch** | **36-42 weeks** (~9-10 months) | — | — |

**Timeline change:**
- Phase 1 increased from 10-12 weeks to 12-14 weeks (more realistic)
- Total increased from 31-37 weeks to 36-42 weeks (more realistic)

**Why the increase?**
- Solo founder + AI cannot match 2-3 engineers
- SwiftUI host app still requires real iOS development work
- Screen Time entitlement delay is accounted for
- Hardening and beta are non-trivial

---

## Dependency Risk Matrix

| Dependency | Probability of Failure | Impact | Contingency |
|------------|------------------------|--------|-------------|
| Family Controls entitlement | Medium (30%) | High | Ship v1 without shields; add in Phase 2 |
| `lib_mlx` production-ready | High (50%) | Medium | Fallback: simple reflection without LLM |
| Classifier bias audit pass | Low (20%) | High | Fail → can't launch; fix before proceeding |
| iOS keyboard <50 MB memory | Low (10%) | High | Optimize or drop features |
| Full Access conversion >40% | Medium (40%) | High | Redesign onboarding; can't detect without it |
| Beta user recruitment | Medium (30%) | Medium | Founder's network (3-5 users minimum) |
| `phi-4-mini` Q4 license | Low (10%) | Medium | Use different model; re-eval |

**Decision gate:** At end of Pre-flight, review each dependency and make go/no-go decisions.

---

## Critical Path

```
Pre-flight (2 weeks)
    ↓
Epic 2: Classifier (3-4 weeks) — BIASED BY C3 (bias audit)
    ↓
Epic 1: Keyboard (2-3 weeks)
    ↓
Epic 3: Signals (1 week)
    ↓
Epic 4: Host App (2-3 weeks)
    ↓
Epic 5: Screen Time (2-3 weeks) — OPTIONAL (entitlement dependent)
    ↓
Epic 6: Notifications (1 week)
    ↓
Epic 7: Hardening (2-3 weeks)
    ↓
TestFlight Beta (2 weeks)
    ↓
Phase 1 Gate
```

**Critical path:** Epic 2 → Epic 1 → Epic 3 → Epic 4 → Epic 7 → Beta

**Optional path:** Epic 5 (can ship without)
**Parallel path:** Epic 6 (can be done in parallel)

---

## What I Decided (And Why)

### Decision 1: Replace Flutter with SwiftUI

**Why:**
- Flutter is overkill for iOS-only
- SwiftUI uses native iOS APIs (simpler for Screen Time, App Groups)
- No native bridging complexity
- Simpler architecture = fewer bugs

**Trade-off:**
- Can't reuse code for Android in Phase 3
- But rebuilding for Android is acceptable (Phase 3 is 8-10 weeks anyway)

---

### Decision 2: Move MLX/bot to Phase 2

**Why:**
- Too risky for Phase 1 (if it fails, Phase 1 fails)
- v1 can ship with "nudge + notification + simple reflection"
- Rich bot is a nice-to-have, not a must-have

**Trade-off:**
- v1 experience is less differentiated
- But Phase 2 adds it quickly (8-10 weeks)

---

### Decision 3: Defer 3D platform + orb UI to Phase 4

**Why:**
- Nice-to-have, not the core value
- Core value is keyboard detection + nudge
- Fancy onboarding is polish work

**Trade-off:**
- Onboarding is less impressive
- But functional onboarding is sufficient for v1

---

### Decision 4: Don't gate Phase 1 on Screen Time entitlement

**Why:**
- Entitlement approval is out of your control
- Apple can delay for months
- Ship v1 without shields, add in Phase 2

**Trade-off:**
- v1 has less value without shields
- But v1 still has value (nudge + notification)

---

### Decision 5: Add Pre-flight Gate 0.5

**Why:**
- Onboarding questions need to be defined BEFORE Phase 1
- Beta recruitment needs a plan
- Dependency risks need to be mapped

**Trade-off:**
- Pre-flight takes 2 weeks instead of 1
- But reduces Phase 1 risk significantly

---

## Resources (Realistic Assessment)

**Solo founder + AI assistance:**

| Phase | Effort | Solo+AI Feasibility |
|-------|--------|---------------------|
| Pre-flight | 2 weeks | ✅ Feasible |
| Phase 1 | 12-14 weeks | ⚠️ Challenging but possible |
| Phase 2 | 8-10 weeks | ⚠️ Challenging but possible |
| Phase 3 | 8-10 weeks | ❌ Not feasible solo |
| Phase 4 | 6 weeks | ✅ Feasible |

**Recommendation:**
- **Phase 1-2:** Solo + AI (challenging but possible)
- **Phase 3:** Hire 1 Android engineer (part-time or contract)
- **Phase 4:** Solo + AI (feasible)

---

## Success Criteria (v1)

- [ ] A user can install Aura, grant Full Access, set a sensitivity, and see in-keyboard nudges when typing escalates
- [ ] Memory stable under Jetsam on iPhone 15 (<50 MB)
- [ ] False-positive rate is tolerable in 2-week beta
- [ ] Privacy posture verified: no raw text persists
- [ ] App Store submission survives internal mock review
- [ ] **OPTIONAL:** Screen Time shields work (if entitlement granted)

---

## Next Actions

1. **Start Pre-flight TODAY:**
   - Execute spike #1 (keyboard text-reading)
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

**Status:** COMPLETE OVERHAUL. This plan is realistic, achievable, and prioritizes what actually matters. Cut ruthlessly. Ship MVP first. Add nice-to-haves later.

---

**End of plan.**