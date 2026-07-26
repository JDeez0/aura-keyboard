> **ARCHIVED 2026-07-26.** Superseded by [`planning/03-build-plan.md`](../03-build-plan.md) and [`SESSION_PROGRESS.md`](../../SESSION_PROGRESS.md) (project log). Kept unchanged as the historical record — do not edit. Original filename: `plan-update-summary-v2.md` (repo root).

# Aura — Critical Plan Update v2 (SUMMARY)

**Date:** 2026-07-25
**Status:** COMPLETE OVERHAUL — Realistic, achievable, ruthless prioritization.
**Core decision:** MVP first, iterate later.

---

## The Hard Truth

**Original plan was not achievable for solo founder + AI.**

| Metric | Original | v2 | Reality |
|--------|----------|-----|---------|
| Phase 1 tickets | ~50 | ~25 | Solo can't do 50 tickets |
| Phase 1 duration | 10-12 weeks | 12-14 weeks | Solo needs more time |
| Total to launch | 31-37 weeks | 36-42 weeks | Solo needs more time |
| Flutter host app | Yes | No | Overkill for iOS-only |
| MLX/bot in Phase 1 | Yes | No | Too risky |
| Screen Time as blocker | Yes | No | Out of your control |

**Solo founder + AI ≠ team of engineers.**

---

## What I Cut

### 1. Flutter Host App → SwiftUI Host App

**Why:** Flutter is overkill for iOS-only. SwiftUI uses native iOS APIs (simpler for Screen Time, App Groups). No native bridging complexity.

**Impact:** -4 tickets, -1-2 weeks, significant risk reduction

**Trade-off:** Can't reuse code for Android in Phase 3 (acceptable)

---

### 2. MLX/Bot Moved to Phase 2

**Why:** Too risky for Phase 1. If it fails, Phase 1 fails. v1 can ship with "nudge + notification + simple reflection."

**Impact:** -8 tickets from Phase 1, -2-3 weeks, significant risk reduction

**Trade-off:** v1 experience is less differentiated (but Phase 2 adds it quickly)

---

### 3. 3D Platform + Orb UI Deferred to Phase 4

**Why:** Nice-to-have, not the core value. Core value is keyboard detection + nudge.

**Impact:** -5 tickets, -2-3 weeks

**Trade-off:** Onboarding is less impressive (but functional onboarding is sufficient)

---

### 4. Screen Time No Longer a Blocker

**Why:** Entitlement approval is out of your control. Apple can delay for months. Ship v1 without shields, add in Phase 2.

**Impact:** Reduces Phase 1 risk significantly

**Trade-off:** v1 has less value without shields (but v1 still has value)

---

### 5. Added Pre-flight Gate 0.5

**Why:** Onboarding questions, dependency risks, and beta recruitment need to be defined BEFORE Phase 1.

**Impact:** +1 week to Pre-flight, reduces Phase 1 risk significantly

**Trade-off:** Slower start, but reduces overall risk

---

## What I Kept

| What | Why |
|------|-----|
| Native Swift keyboard | Memory constraints require it |
| Content classifier | This IS the product |
| Bias audit | Ship-blocker; can't launch without it |
| Privacy posture | This IS the moat |
| In-keyboard nudge | The only real-time surface you own |
| Full Access onboarding | App Store requirement |
| iOS-first | Harder platform, do it first |

---

## Updated v1 Definition

Aura v1 is an iOS keyboard extension + minimal host app that:

1. **Detects escalation in real time** via content classifier (3-class)
2. **Shows an in-keyboard nudge** with breath timer + dismiss/snooze
3. **Optionally shields pre-selected apps** via Screen Time (if entitlement granted)
4. **Has a minimal host app** for onboarding, settings, and viewing insights

**What's OUT of v1:**
- Conversational bot (Phase 2)
- Rich onboarding UI (Phase 4)
- 3D platform + orb visualizations (Phase 4)
- User self-understanding questions (Phase 2)
- Advanced rules (Phase 2)

**Rationale:** This is a functional MVP that proves the core value proposition. If users don't use this, they won't use a fancier version.

---

## Updated Timeline

| Phase | Duration | Key Output |
|-------|----------|------------|
| Pre-flight | 2 weeks | Spikes, lawyer, entitlement, questions, risk matrix, recruitment |
| Phase 1 | 12-14 weeks | iOS keyboard + classifier + SwiftUI host + nudges |
| Phase 2 | 8-10 weeks | MLX/bot + rich host app |
| Phase 3 | 8-10 weeks | Android parity |
| Phase 4 | 6 weeks | Polish, brand, launch |
| **TOTAL** | **36-42 weeks** (~9-10 months) | — |

**Why the increase:**
- Solo founder + AI cannot match 2-3 engineers
- SwiftUI host app still requires real iOS development work
- Screen Time entitlement delay is accounted for
- Hardening and beta are non-trivial

---

## Dependency Risk Matrix

| Dependency | Probability | Impact | Contingency |
|------------|-------------|--------|-------------|
| Family Controls entitlement | Medium (30%) | High | Ship v1 without shields; add in Phase 2 |
| `lib_mlx` production-ready | High (50%) | Medium | Fallback: simple reflection without LLM |
| Classifier bias audit pass | Low (20%) | High | Fail → can't launch; fix before proceeding |
| iOS keyboard <50 MB memory | Low (10%) | High | Optimize or drop features |
| Full Access conversion >40% | Medium (40%) | High | Redesign onboarding; can't detect without it |
| Beta user recruitment | Medium (30%) | Medium | Founder's network (3-5 users minimum) |
| `phi-4-mini` Q4 license | Low (10%) | Medium | Use different model; re-eval |

**Decision gate:** At end of Pre-flight, review each dependency and make go/no-go decisions.

---

## Phase 1 Critical Path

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

## Phase 1 Epics & Effort

| Epic | Tickets | Effort |
|------|---------|--------|
| Epic 1: Keyboard foundation | K1-K5 (5) | 2-3 weeks |
| Epic 2: Content classifier | C1-C5 (5) | 3-4 weeks |
| Epic 3: Signal emission | S1-S2 (2) | 1 week |
| Epic 4: Minimal host app (SwiftUI) | H1-H6 (6) | 2-3 weeks |
| Epic 5: Screen Time integration | R1-R3 (3) | 2-3 weeks (OPTIONAL) |
| Epic 6: Notifications | N1 (1) | 1 week |
| Epic 7: Hardening | Q1-Q4 (4) | 2-3 weeks |
| **TOTAL** | **~26 tickets** | **12-14 weeks** |

---

## Next Actions (THIS WEEK)

1. **Start Pre-flight TODAY:**
   - Execute spike #1 (iOS keyboard text-reading)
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

## Documents Created

| Document | Purpose | Status |
|----------|---------|--------|
| `03-build-plan-v2-realistic.md` | Complete overhaul of build plan | ✅ Complete |
| `plan-comparison.md` | Original vs v2 comparison | ✅ Complete |
| `07-phase1-tasks-v2.md` | Detailed Phase 1 tasks (v2) | ✅ Complete |
| `plan-update-summary-v2.md` | This summary | ✅ Complete |

---

## The Bottom Line

**Original plan:** Over-engineered, not achievable for solo founder + AI

**v2 (REALISTIC):**
- Cut ruthlessly
- Focus on what actually ships
- Reduced Phase 1 risk
- Timeline is more realistic
- Clear decision gates
- MVP first, iterate later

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

**Status:** Ready for execution. This is a realistic, achievable plan for solo founder + AI.

**Next:** Start Pre-flight work TODAY.

---

**End of summary.**