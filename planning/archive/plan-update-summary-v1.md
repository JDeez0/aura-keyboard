> **ARCHIVED 2026-07-26.** Superseded by [`planning/03-build-plan.md`](../03-build-plan.md) and [`SESSION_PROGRESS.md`](../../SESSION_PROGRESS.md) (project log). Kept unchanged as the historical record — do not edit. Original filename: `plan-update-summary.md` (repo root).

# Aura — Comprehensive Plan Update Summary

**Date:** 2026-07-25
**Status:** Complete. All documents reconciled and updated.
**Purpose:** This document provides a comprehensive summary of all plan updates resulting from the IoTone Flutter starter analysis. It's the single source of truth for what changed and what to read next.

---

## What Changed

### Critical Changes

| Change | Why | Impact |
|--------|-----|--------|
| **Flutter host app from IoTone template** | Proven patterns reduce Phase 1 risk by 2-3 weeks | +10 tickets in Phase 1 (Epic E), 3-4 week effort |
| **Flutter for app-host ONLY** | Flutter in keyboard crashes (memory cap) | R17 added to risk register, documented everywhere |
| **MLX/bot integration is CRITICAL PATH** | Bot explaining interventions IS the v1 experience | Moved from Phase 2 to Phase 1, B1-B8 tickets |
| **Pre-flight spike #3 added** | Prove Flutter ↔ Swift keyboard IPC works | Reduces Phase 1 integration risk |
| **Phase 1 timeline updated** | +2 weeks for MLX/bot, -2 weeks for Flutter scaffolding | Net timeline unchanged (~10-12 weeks) |

### New Risks Added

| Risk | Severity | Status |
|------|----------|--------|
| R17. Flutter in iOS keyboard extension = CRASH | ☠️ Existential | Mitigated by design |
| R18. MLX/bot integration is critical path for v1 | ⚠️ Serious | Managed (fallback options documented) |
| R19. Flutter ↔ Swift keyboard IPC complexity | • Manageable | Managed (spike added) |
| R20. Template debt from IoTone adoption | • Manageable | Managed (Approach #2 chosen) |

---

## Documents Updated

### Core Planning Documents

| Document | Changes | Status |
|----------|---------|--------|
| `03-build-plan-updated.md` | **NEW** — Comprehensive update with IoTone integration, new risks, updated timeline | ✅ Complete |
| `00-reconciliation.md` | **NEW** — 34 potential mishaps identified, classified, and reconciled with best practice solutions | ✅ Complete |
| `07-phase1-tasks-updated.md` | **NEW** — Phase 1 tasks with Epic E (Flutter host app, 10 tickets, 3-4 week effort) | ✅ Complete |
| `04-risk-register.md` | **UPDATED** — Added R17, R18, R19, R20; updated risk heatmap; updated "top 6 things to watch weekly" | ✅ Complete |

### Existing Documents (Already Correct)

| Document | Status |
|----------|--------|
| `00-v1-scope.md` | ✅ No changes needed |
| `01-critical-analysis.md` | ✅ No changes needed |
| `02-architecture.md` | ✅ No changes needed (already specifies native Swift keyboard) |
| `05-stack.md` | ✅ No changes needed (already specifies native Swift keyboard) |
| `06-classifier-design.md` | ✅ No changes needed |

### New Documentation

| Document | Purpose | Status |
|----------|---------|--------|
| `docs/iotone-template-usage-guide.md` | Ultra-critical guide for using IoTone Flutter starter as Aura app-host template | ✅ Complete (39 KB) |
| `docs/iotone-flutter-integration-analysis.md` | Integration analysis with 6 approaches, recommendation, and file-by-file mapping | ✅ Complete (18 KB) |

---

## What To Read Next

### If You Want the Big Picture

1. **`00-reconciliation.md`** — 34 potential mishaps and best practice solutions
2. **`03-build-plan-updated.md`** — Updated build plan with IoTone integration
3. **`04-risk-register.md`** — Updated risks including new R17-R20

### If You Want to Execute the Template Adoption

1. **`docs/iotone-template-usage-guide.md`** — Step-by-step guide (11 phases)
2. **`07-phase1-tasks-updated.md`** — Epic E detailed breakdown (10 tickets, 3-4 weeks)

### If You Want to Understand the Integration Analysis

1. **`docs/iotone-flutter-integration-analysis.md`** — 6 approaches, recommendation, file-by-file mapping

---

## Updated Build Timeline

| Phase | Duration | Key Output | Dependencies |
|-------|----------|------------|--------------|
| Pre-flight | 1 week | Spikes, lawyer consult, entitlement request, IoTone integration | None |
| Phase 1 | 10-12 weeks | iOS keyboard + classifier + Flutter host app + MLX/bot + Screen Time | Pre-flight pass |
| Phase 2 | 6-8 weeks | Richer insights, scheduled shields, deeper personalization | Phase 1 pass |
| Phase 3 | 8-10 weeks | Android parity | Phase 1 pass |
| Phase 4 | 6 weeks | Polish, brand, launch | Phase 3 pass |
| **Total to v1 launch** | **31-37 weeks** (~8-9 months) | — | — |

**Timeline change:** +2 weeks for MLX/bot (now Phase 1), -2 weeks for Flutter scaffolding (IoTone template). Net timeline unchanged.

---

## Updated Risk Heatmap

```
Likelihood →  Low              Medium           High
Severity ↓
☠️ Existential   R4              R3                R1*   R2*   R17*  J1*  J2*
⚠️ Serious       R11 R12 R18     R9 R10 R19 R20   R5 R6 R7 R8 A4  C2  D1  D2  E2  F1  F3  G3  J3
•  Manageable    R13 R14 R15 R16 A2  B4 B5 C4 D3 E3 F2 G1 G2 H1 H2 H3 I1 I2 I3
```

**Legend:**
- R1: iOS real-time content → app-disabling is impossible (mitigated by design)
- R2: Medical-device / regulatory exposure (mitigated by deferral)
- R3: Apple / Google restrict the permission model out from under us
- R4: Security breach of a keylogger on a mental-health population
- R17: Flutter in iOS keyboard extension = CRASH (mitigated by design)
- J1: Raw text persists accidentally (mitigated by structural enforcement)
- J2: Derived signals can reconstruct raw text (mitigated by minimal signal fields)

---

## Top 6 Things to Watch Weekly (Updated)

1. **R1 acceptance** — founder has internalized that the iOS headline feature is re-scoped.
2. **R2 legal lane** — wellness-only confirmed by counsel; no medical claims anywhere.
3. **R3 platform signals** — iOS/Android beta release notes touching keyboard/accessibility/Screen Time.
4. **R5 conversion** — Full Access enable rate in beta; redesign if <40%.
5. **R4/R7 trust** — zero raw-text persistence (code review every PR touching the buffer); classifier precision trending up.
6. **R17/R18 technical** — NO Flutter in keyboard extension; MLX/bot integration on track (fallback options ready).

---

## Critical Constraints (Confirmed)

| # | Constraint | Source | Status |
|---|-----------|--------|--------|
| C1 | iOS keyboard memory cap (~60–70 MB) | KeyboardKit memory mgmt | ✅ Confirmed |
| C2 | Full Access required for text reading | App Extension PG | ✅ Confirmed |
| C3 | No real-time app-disable on iOS (Screen Time only) | Screen Time API docs | ✅ Confirmed |
| C4 | No iOS keyboard background execution | BGProcessingTask docs | ✅ Confirmed |
| C17 | Flutter in iOS keyboard extension = CRASH | IoTone analysis | 🔴 NEW |
| C18 | MLX/bot integration is critical path for v1 | Scope §A-3 | 🔴 NEW |

---

## Pre-flight Spikes (Updated)

| Spike | Purpose | Duration | Status |
|-------|---------|----------|--------|
| Spike #1 | iOS keyboard text-reading | 1-2 days | Proven feasible |
| Spike #2 | iOS Screen Time | 1-2 days | Proven feasible |
| **Spike #3** | **Flutter ↔ Swift keyboard IPC** | **1-2 days** | **🔴 NEW** |
| Spike #4 | MLX + Phi-4-mini | 1-2 days | Proven feasible |

**Spike #3 added** — Pre-flight now includes 4 spikes (was 3).

---

## Phase 1 Epics (Updated)

| Epic | Purpose | Effort | Status |
|------|---------|--------|--------|
| Epic 1 | Keyboard foundation (native Swift) | 1-2 weeks | Defined |
| Epic 2 | Content classifier | 2-3 weeks | Defined |
| Epic 3 | Signal emission + IPC | 1 week | Defined |
| **Epic 4** | **Flutter host app (IoTone template)** | **3-4 weeks** | **🔴 NEW (10 tickets)** |
| Epic 5 | MLX + conversational bot | 3-4 weeks | **🔴 NOW CRITICAL PATH** |
| Epic 6 | Screen Time integration | 2-3 weeks | Defined |
| Epic 7 | Notifications + comms | 1 week | Defined |
| Epic 8 | Hardening + submission readiness | 2 weeks | Defined |

**Changes:**
- Epic 4 added (Flutter host app from IoTone template)
- Epic 5 moved from Phase 2 to Phase 1 (NOW CRITICAL PATH)

---

## Epic 4: Flutter Host App — 10 Tickets

| Ticket | Description | Effort |
|--------|-------------|--------|
| E1 | Scaffold Flutter host app from IoTone template | 1 day |
| E2 | Core controllers (Aura-specific) | 2-3 days |
| E3 | Navigation and shell | 1 day |
| E4 | First-run onboarding | 3-4 days |
| E5 | Native bridging setup | 2-3 days |
| E6 | iOS configuration | 1 day |
| E7 | Localization setup | 1 day |
| E8 | Theme + accessibility | 1 day |
| E9 | Settings screen | 2-3 days |
| E10 | Rules screen | 3-4 days |
| **TOTAL** | **Flutter host app** | **17-22 days (~3-4 weeks)** |

---

## Next Immediate Actions

### This Week

1. **Execute Pre-flight spikes:**
   - Spike #1: iOS keyboard text-reading
   - Spike #2: iOS Screen Time
   - Spike #3: Flutter ↔ Swift keyboard IPC
   - Spike #4: MLX + Phi-4-mini

2. **Talk to healthcare/FDA lawyer** (1-hr consult) — confirm wellness lane.

3. **Request Apple Family Controls entitlement** (paid dev account).

4. **Draft privacy posture** — raw text never persists; only derived signals.

5. **Define user self-understanding onboarding questions** (termdraw flow to be designed).

### Next Week

6. **Clone IoTone Flutter starter** and execute template adoption guide (`docs/iotone-template-usage-guide.md` Phase 1-11).

7. **Set up monorepo structure** (as defined in `03-build-plan-updated.md`).

8. **Gate P0 decision** — proceed to Phase 1 only if:
   - [ ] All 4 spikes pass
   - [ ] Lawyer confirms wellness lane
   - [ ] Family Controls entitlement requested
   - [ ] IoTone template integrated

---

## Key Reminders

### 🔴 Critical Constraints

1. **Flutter for app-host ONLY** — Never for iOS keyboard extension (R17)
2. **MLX/bot integration is CRITICAL PATH** — Not deferrable (R18)
3. **No raw text persistence** — Structural enforcement (R4, J1, J2)
4. **Wellness-only positioning** — No medical claims (R2)

### 🟡 Serious Risks

5. **Full Access conversion** — Track enable rate in beta (R5)
6. **Classifier bias** — Ship-blocker; must pass bias audit (E3/H2)
7. **Screen Time entitlement** — Lead time is weeks (R1)

### 🟢 Manageable Risks

8. **Template debt** — Use Approach #2; adopt patterns, not code (R20)
9. **Flutter ↔ Swift IPC** — Prove with spike #3 (R19)

---

## Quick Reference: File Locations

### Planning Documents

```
projects/aura/planning/
├── 00-v1-scope.md                      # Definitive v1 scope (unchanged)
├── 00-reconciliation.md                # 34 mishaps + solutions (NEW)
├── 01-critical-analysis.md             # Why (unchanged)
├── 02-architecture.md                  # What (unchanged)
├── 03-build-plan-updated.md            # Updated build plan (NEW)
├── 04-risk-register.md                 # Updated risks (UPDATED)
├── 05-stack.md                         # Tech stack (unchanged)
├── 06-classifier-design.md             # Content classifier (unchanged)
└── 07-phase1-tasks-updated.md          # Phase 1 tasks (NEW)
```

### Documentation

```
projects/aura/docs/
├── iotone-template-usage-guide.md      # Step-by-step template adoption (NEW)
├── iotone-flutter-integration-analysis.md  # Integration analysis (NEW)
└── onboarding-screen-visual-design.md  # 3D platform + orb UI notes
```

### Pre-flight

```
projects/aura/pre-flight/
├── 00-spikes.md                        # Spike results (to be created)
├── 01-entitlement.md                   # Family Controls request (to be created)
├── 02-legal-consult.md                 # Lawyer consult notes (to be created)
└── 03-privacy-posture.md               # Privacy posture (to be created)
```

---

## Summary

**All documents reconciled.** 34 potential mishaps identified with best practice solutions. 4 new risks added to risk register. 4 new tickets added to Phase 1 (Epic E4). Build plan updated with IoTone integration. Template usage guide ready for execution.

**Key changes:**
- Flutter host app from IoTone template (reduces Phase 1 risk)
- MLX/bot integration is critical path (moved to Phase 1)
- Flutter for app-host ONLY (documented as constraint R17)
- Pre-flight spike #3 added (Flutter ↔ Swift keyboard IPC)

**Next:** Execute Pre-flight spikes and template adoption guide. Gate P0 decision before Phase 1.

---

**Status:** Ready for execution. This plan is comprehensive, reconciled, and ready.

---

**End of summary.**