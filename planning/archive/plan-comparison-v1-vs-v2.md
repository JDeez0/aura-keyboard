> **ARCHIVED 2026-07-26.** Superseded by [`planning/03-build-plan.md`](../03-build-plan.md) §"How we got here". Kept unchanged as the historical record — do not edit. Original filename: `planning/plan-comparison.md`.

# Build Plan Comparison — Original vs v2 (REALISTIC)

**Date:** 2026-07-25
**Purpose:** Explain exactly what changed and why.

---

## At a Glance

| Metric | Original Plan | v2 (REALISTIC) | Change |
|--------|---------------|----------------|--------|
| Phase 1 duration | 10-12 weeks | 12-14 weeks | +2 weeks (more realistic) |
| Total to v1 launch | 31-37 weeks | 36-42 weeks | +5-9 weeks (more realistic) |
| Phase 1 tickets | ~50 tickets | ~25 tickets | -25 tickets (cut in half) |
| Flutter host app | Yes | No | Cut |
| MLX/bot in Phase 1 | Yes (critical path) | No (Phase 2) | Moved |
| 3D platform + orb (Phase 1) | Yes | No (Phase 4) | Moved |
| Screen Time as blocker | Yes | No (optional) | Changed |
| SwiftUI host app | No | Yes | Added |
| Onboarding questions (Pre-flight) | No | Yes | Added |
| Beta recruitment plan (Pre-flight) | No | Yes | Added |
| Dependency risk matrix (Pre-flight) | No | Yes | Added |
| Pre-flight duration | 1 week | 2 weeks | +1 week |

---

## Hard Decisions Made

### Decision 1: Cut Flutter Host App

**Original:**
- Epic E: Flutter host app from IoTone template
- 10 tickets (E1-E10)
- 3-4 weeks effort
- Risk: Template debt (R20), complexity, native bridging

**v2:**
- Epic 4: Minimal SwiftUI host app
- 6 tickets (H1-H6)
- 2-3 weeks effort
- Simpler, native, no bridging

**Why:**
- Flutter is overkill for iOS-only
- SwiftUI uses native iOS APIs (simpler for Screen Time, App Groups)
- No native bridging complexity = fewer bugs
- Solo founder can realistically build SwiftUI app in 2-3 weeks

**Trade-off:**
- Can't reuse code for Android in Phase 3
- But rebuilding for Android is acceptable (Phase 3 is 8-10 weeks anyway)

---

### Decision 2: Move MLX/Bot to Phase 2

**Original:**
- Epic 5: MLX + conversational bot (Phase 1)
- 8 tickets (B1-B8)
- 3-4 weeks effort
- Critical path for Phase 1
- Risk: Fallback if `lib_mlx` not ready

**v2:**
- Epic 8: MLX + conversational bot (Phase 2)
- 8 tickets (B1-B8)
- 4-5 weeks effort
- Not critical for v1

**Why:**
- Too risky for Phase 1 (if it fails, Phase 1 fails)
- v1 can ship with "nudge + notification + simple reflection"
- Rich bot is a nice-to-have, not a must-have
- Reduces Phase 1 risk significantly

**Trade-off:**
- v1 experience is less differentiated
- But Phase 2 adds it quickly (8-10 weeks)
- MVP first, iterate later

---

### Decision 3: Defer 3D Platform + Orb UI to Phase 4

**Original:**
- Implied in onboarding design
- Would require Epic F (5 tickets, 2-3 weeks)

**v2:**
- Simple 4-step onboarding (no fancy UI)
- Epic 14: 3D platform + orb visualizations (Phase 4)

**Why:**
- Nice-to-have, not the core value
- Core value is keyboard detection + nudge
- Fancy onboarding is polish work
- Saves 2-3 weeks in Phase 1

**Trade-off:**
- Onboarding is less impressive
- But functional onboarding is sufficient for v1

---

### Decision 4: Don't Gate Phase 1 on Screen Time Entitlement

**Original:**
- "Epic 5 entitlement granted — or explicitly cut"
- Gate P1 includes "Epic 5 complete"

**v2:**
- Epic 5 is OPTIONAL
- Ship v1 without shields if entitlement delayed
- Add shields in Phase 2

**Why:**
- Entitlement approval is out of your control
- Apple can delay for months
- Ship v1 without shields, add in Phase 2
- Reduces Phase 1 risk

**Trade-off:**
- v1 has less value without shields
- But v1 still has value (nudge + notification)

---

### Decision 5: Add Pre-flight Gate 0.5

**Original:**
- Pre-flight: 1 week, 3 spikes
- Gate P0: spikes pass + lawyer ok + entitlement requested

**v2:**
- Pre-flight: 2 weeks, 3 spikes + 3 NEW tasks
- Gate P0.5: onboarding questions defined + dependency risk matrix + beta recruitment plan
- Gate P0: all of the above + spikes pass + lawyer ok + entitlement requested

**Why:**
- Onboarding questions need to be defined BEFORE Phase 1
- Beta recruitment needs a plan (can't assume users will appear)
- Dependency risks need to be mapped
- Reduces Phase 1 risk significantly

**Trade-off:**
- Pre-flight takes 2 weeks instead of 1
- But reduces Phase 1 risk significantly

---

## Phase 1 Comparison

### Original Phase 1

| Epic | Tickets | Effort | Critical Path? |
|------|---------|--------|----------------|
| Epic 1: Keyboard foundation | K1-K5 (5) | 2-3 weeks | Yes |
| Epic 2: Content classifier | C1-C5 (5) | 3-4 weeks | Yes (C3 is ship-blocker) |
| Epic 3: Signal emission + IPC | S1-S2 (2) | 1 week | Yes |
| Epic 4: Flutter host app | E1-E10 (10) | 3-4 weeks | Yes |
| Epic 5: MLX + conversational bot | B1-B8 (8) | 3-4 weeks | Yes (critical path) |
| Epic 6: Screen Time integration | R1-R3 (3) | 2-3 weeks | Optional |
| Epic 7: Notifications + comms | N1-N2 (2) | 1 week | Parallel |
| Epic 8: Hardening | Q1-Q5 (5) | 2-3 weeks | Yes |
| **TOTAL** | **~40 tickets** | **10-12 weeks** | — |

### v2 Phase 1

| Epic | Tickets | Effort | Critical Path? |
|------|---------|--------|----------------|
| Epic 1: Keyboard foundation | K1-K5 (5) | 2-3 weeks | Yes |
| Epic 2: Content classifier | C1-C5 (5) | 3-4 weeks | Yes (C3 is ship-blocker) |
| Epic 3: Signal emission | S1-S2 (2) | 1 week | Yes |
| Epic 4: Minimal host app (SwiftUI) | H1-H6 (6) | 2-3 weeks | Yes |
| Epic 5: Screen Time integration | R1-R3 (3) | 2-3 weeks | Optional |
| Epic 6: Notifications | N1 (1) | 1 week | Parallel |
| Epic 7: Hardening | Q1-Q4 (4) | 2-3 weeks | Yes |
| **TOTAL** | **~25 tickets** | **12-14 weeks** | — |

**Changes:**
- Epic 4: Flutter (10 tickets) → SwiftUI (6 tickets)
- Epic 5: MLX/bot (8 tickets) → Moved to Phase 2
- Epic 6: Notifications (2 tickets) → 1 ticket
- Epic 7: Hardening (5 tickets) → 4 tickets

**Net change:** -15 tickets, +2 weeks

---

## Timeline Comparison

### Original Timeline

| Phase | Duration | Key Output |
|-------|----------|------------|
| Pre-flight | 1 week | Spikes, lawyer, entitlement |
| Phase 1 | 10-12 weeks | Keyboard + Flutter host + MLX/bot + Screen Time |
| Phase 2 | 6-8 weeks | Richer insights, scheduled shields |
| Phase 3 | 8-10 weeks | Android parity |
| Phase 4 | 6 weeks | Polish, brand, launch |
| **TOTAL** | **31-37 weeks** | — |

### v2 Timeline

| Phase | Duration | Key Output |
|-------|----------|------------|
| Pre-flight | 2 weeks | Spikes, lawyer, entitlement, questions, risk matrix, recruitment |
| Phase 1 | 12-14 weeks | Keyboard + SwiftUI host + nudges |
| Phase 2 | 8-10 weeks | MLX/bot + rich host app |
| Phase 3 | 8-10 weeks | Android parity |
| Phase 4 | 6 weeks | Polish, brand, launch |
| **TOTAL** | **36-42 weeks** | — |

**Changes:**
- Pre-flight: +1 week
- Phase 1: +2 weeks (more realistic)
- Phase 2: +2 weeks (MLX/bot moved here)
- Total: +5-9 weeks (more realistic)

---

## Risk Comparison

### Original Risks

| Risk | Severity | Mitigation |
|------|----------|------------|
| R17: Flutter in keyboard = crash | ☠️ Existential | Pure Swift keyboard |
| R18: MLX/bot is critical path | ⚠️ Serious | 3 fallback options |
| R19: Flutter ↔ Swift IPC complexity | • Manageable | Spike #3 |
| R20: Template debt from IoTone | • Manageable | Approach #2 |

### v2 Risks

| Risk | Severity | Mitigation |
|------|----------|------------|
| R17: Flutter in keyboard = crash | ☠️ Existential | Pure Swift keyboard |
| R18: MLX/bot delay | • Manageable | Phase 2 (not critical) |
| R19: Native SwiftUI complexity | • Manageable | Simpler than Flutter |
| R20: (Removed) | — | — |
| NEW: Screen Time entitlement delay | • Manageable | Ship without it |

**Changes:**
- R18: Downgraded from "serious" to "manageable" (moved to Phase 2)
- R19: Changed from "Flutter ↔ Swift IPC" to "Native SwiftUI complexity"
- R20: Removed (no template debt)
- NEW: Screen Time entitlement delay (manageable)

---

## What's the Same

| What | Status |
|------|--------|
| Native Swift keyboard | ✅ Unchanged |
| Content classifier | ✅ Unchanged |
| Bias audit (ship-blocker) | ✅ Unchanged |
| Privacy posture | ✅ Unchanged |
| In-keyboard nudge | ✅ Unchanged |
| Full Access onboarding | ✅ Unchanged |
| iOS-first | ✅ Unchanged |
| Wellness-only positioning | ✅ Unchanged |
| 18+ only (v1) | ✅ Unchanged |
| On-device inference | ✅ Unchanged |

---

## What's Different

| What | Original | v2 |
|------|----------|-----|
| Host app | Flutter | SwiftUI |
| MLX/bot | Phase 1 (critical path) | Phase 2 (optional) |
| 3D platform + orb UI | Phase 1 (implied) | Phase 4 |
| Screen Time | Phase 1 blocker | Phase 1 optional |
| Onboarding questions | Not defined | Pre-flight gate |
| Beta recruitment | Not planned | Pre-flight gate |
| Dependency risks | Not mapped | Pre-flight gate |
| Pre-flight duration | 1 week | 2 weeks |
| Phase 1 tickets | ~40 | ~25 |
| Phase 1 effort | 10-12 weeks | 12-14 weeks |
| Total to launch | 31-37 weeks | 36-42 weeks |

---

## Why This Is Better

### 1. More Realistic Timeline

**Original:** 10-12 weeks for Phase 1 with ~40 tickets
**v2:** 12-14 weeks for Phase 1 with ~25 tickets

Solo founder + AI cannot do ~40 tickets in 10-12 weeks. 25 tickets in 12-14 weeks is challenging but possible.

---

### 2. Lower Risk

**Original:**
- MLX/bot is critical path (if it fails, Phase 1 fails)
- Flutter host app has template debt risk
- Screen Time entitlement is a blocker

**v2:**
- MLX/bot is Phase 2 (if it fails, v1 still ships)
- SwiftUI host app is simpler (no template debt)
- Screen Time entitlement is optional

---

### 3. More Achievable

**Original:**
- Solo founder + AI expected to do 8 epics, 40+ tickets, 10-12 weeks

**v2:**
- Solo founder + AI does 7 epics, 25 tickets, 12-14 weeks
- Phase 3 (Android) requires hiring (acknowledged)

---

### 4. Better Focus

**Original:**
- Building everything at once (keyboard + classifier + Flutter host + MLX/bot + Screen Time)

**v2:**
- MVP first (keyboard + classifier + SwiftUI host + nudges)
- Iterate later (MLX/bot in Phase 2, Android in Phase 3)

---

### 5. Clearer Dependencies

**Original:**
- Dependencies not mapped
- Contingencies not defined

**v2:**
- Dependency risk matrix in Pre-flight
- Contingencies defined for each risk

---

## What I Assumed

### 1. Solo Founder + AI Capabilities

**Assumption:** Solo founder + AI can build SwiftUI app in 2-3 weeks

**Reality check:** Yes, this is feasible:
- SwiftUI is declarative and fast to build
- 6 tickets: scaffold, onboarding, rules, settings, insights, App Groups
- AI can help with boilerplate, but the founder needs to do the integration

**Risk:** Medium — depends on founder's iOS development experience

---

### 2. Phase 3 (Android) Requires Hiring

**Assumption:** Solo founder + AI cannot build Android keyboard + host app in 8-10 weeks

**Reality check:** Correct. Android requires:
- Kotlin + Compose expertise
- AccessibilityService complexity
- Different permission model
- Different testing workflow

**Risk:** Low — acknowledge and plan for it

---

### 3. Phase 4 (Polish) is Solo + AI Feasible

**Assumption:** Solo founder + AI can do polish, brand, launch in 6 weeks

**Reality check:** Yes, this is feasible:
- 3D platform + orb UI is mostly design work
- Copy validation is review work
- Beta recruitment is outreach work
- Launch is submission work

**Risk:** Low — these are non-technical tasks

---

## What I Didn't Cut

### 1. Bias Audit

**Kept:** Ship-blocker, must pass before launch

**Why:** Can't ship a biased classifier for an emotion-adjacent product

---

### 2. Privacy Posture

**Kept:** Zero raw text persistence, structural enforcement

**Why:** This IS the moat and the brand

---

### 3. Full Access Onboarding

**Kept:** 4-step onboarding with Full Access explanation

**Why:** App Store requirement; conversion is critical

---

### 4. Screen Time (as Optional)

**Kept:** Epic 5 is optional, can ship without it

**Why:** If entitlement granted, adds value; if not, v1 still ships

---

### 5. Notifications

**Kept:** Time Sensitive notifications

**Why:** Complements in-keyboard nudge

---

## What I Added

### 1. Pre-flight Gate 0.5

**Added:** Onboarding questions, dependency risk matrix, beta recruitment plan

**Why:** These need to be done BEFORE Phase 1

---

### 2. Dependency Risk Matrix

**Added:** Map all dependencies with contingencies

**Why:** Makes risks explicit and manageable

---

### 3. Beta Recruitment Plan

**Added:** Plan for recruiting 5-10 beta users

**Why:** Can't assume users will appear

---

### 4. SwiftUI Host App

**Added:** Epic 4 with 6 tickets

**Why:** Replaces Flutter host app; simpler, native

---

### 5. Rollback Plan

**Added:** If MLX/bot fails, ship without it

**Why:** Reduces Phase 2 risk

---

## The Bottom Line

**Original Plan:**
- Over-engineered for solo founder + AI
- Too many epics and tickets
- Too much risk in Phase 1
- Timeline was optimistic

**v2 (REALISTIC):**
- Cut ruthlessly
- Focus on what actually ships
- Reduced Phase 1 risk
- Timeline is more realistic
- Clear decision gates

**Both plans agree on:**
- Native Swift keyboard
- Content classifier
- Privacy-first posture
- Wellness-only positioning
- iOS-first

**The key difference:**
- Original: Build everything at once
- v2: MVP first, iterate later

---

**End of comparison.**