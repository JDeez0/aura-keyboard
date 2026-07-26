> **ARCHIVED 2026-07-26.** Raw transcript of the 2026-07-25 working session, kept for provenance. Superseded as a project artifact by [`SESSION_PROGRESS.md`](../../SESSION_PROGRESS.md), which is now a dated project log. Kept unchanged — do not edit. Original filename: `SESSION_PROGRESS.md` (repo root).

# Aura — Session Progress Log

**Session Date:** 2026-07-25
**Session Start:** User said "we are working on the aura project"
**Session End:** User requested to "document our progress until this decision point"

---

## Session Overview

**Goal:** Understand the Aura project architecture, evaluate the IoTone Flutter starter for use as a template, create a realistic build plan, and make a decision on iOS vs Android development.

**Outcome:**
- Researched IoTone Flutter starter
- Created comprehensive integration analysis
- Identified critical risks and mitigations
- Created updated build plan (v1 → v2)
- Made decision point on iOS + Android

---

## Chronological Progress

### 1. Initial Context Gathering

**User Request:** "we are working on the aura project"

**Actions Taken:**
- Located Aura project at `/home/jasper/projects/aura`
- Examined project structure:
  - `planning/` — Build plan, architecture, risk register, scope, stack, classifier design, Phase 1 tasks
  - `docs/` — Onboarding UI design, IoTone integration analysis
  - `app-host/` — iOS keyboard scaffold, backend, classifiers
  - `research/` — Research dumps
  - `classifier/` — Training pipeline

**Key Findings:**
- Project is in planning phase, not building yet
- Existing scope: iOS keyboard that detects regret-risk content and intervenes
- Existing architecture: Native Swift keyboard + Flutter host app + MLX/bot
- Existing risk register: 16 risks identified

---

### 2. IoTone Flutter Starter Research

**User Request:** "figure out how to use this as a template/starter download if needed and figure it out thoroughly and ultra critically https://github.com/IoTone/flutter-responsive-mobile-app-starter-iotj"

**Actions Taken:**
- Found local clone at `/home/jasper/flutter-iot-starter`
- Examined repository structure and components
- Analyzed dependencies, architecture patterns, and code organization

**Key Findings:**
- IoTone starter is a BLE/WiFi scanner Flutter app
- Provides proven patterns for state management, permissions, localization, accessibility
- 40-50% of code is BLE/WiFi-specific (not relevant for Aura)
- Flutter in iOS keyboard extension = CRASH (memory cap exceeded)

**Documents Created:**
- `docs/iotone-template-usage-guide.md` (39 KB) — Step-by-step guide for using IoTone starter
- `docs/iotone-flutter-integration-analysis.md` (18 KB) — Integration analysis with 6 approaches

**Critical Decision Identified:**
- R17: Flutter in iOS keyboard extension = CRASH (existential risk)
- Solution: Flutter for app-host ONLY, pure Swift for keyboard extension

---

### 3. Visual Design Reference Review

**User Request:** User referenced a JPG image (`examplefromearlier.jpg`) showing a 3D platform with an orb icon

**Actions Taken:**
- Attempted to read image (model does not support images)
- User described the visual: faint background lines forming a 3D platform, orb resting on top, projecting a dialogue box toward the camera

**Documents Created:**
- `docs/onboarding-screen-visual-design.md` (3 KB) — Visual design notes for the onboarding screen

---

### 4. Build Plan Analysis & Update

**User Request:** "figure out how the iotone/flutter repo we looked at will be used in our build and thoroughly research any concerns that arise"

**Actions Taken:**
- Analyzed how IoTone starter would integrate into Aura build
- Identified 34 potential mishaps across 9 categories
- Created best practice solutions for each

**Documents Created:**
- `docs/iotone-flutter-integration-analysis.md` — Integration analysis with 6 approaches
- `docs/iotone-template-usage-guide.md` — Comprehensive usage guide
- `planning/00-reconciliation.md` (29 KB) — 34 mishaps + solutions

**Key Findings:**
- IoTone starter reduces Phase 1 Flutter work by 2-3 weeks
- But introduces template debt risk (R20)
- Flutter ↔ Swift keyboard IPC complexity (R19)

**Updated Documents:**
- `planning/04-risk-register.md` — Added R17, R18, R19, R20
- `planning/07-phase1-tasks-updated.md` — Added Epic E (Flutter host app, 10 tickets)

---

### 5. Comprehensive Plan Update (First Version)

**User Request:** "update our plan but ultra critical and thorough and reconcile any potential mishaps with best practice solutions and everything you know but comprehensive"

**Actions Taken:**
- Created comprehensive updated build plan
- Incorporated IoTone integration
- Added new risks (R17-R20)
- Updated timeline (10-12 weeks for Phase 1, 31-37 weeks total)
- Updated pre-flight spikes (from 3 to 4)

**Documents Created:**
- `planning/03-build-plan-updated.md` (30 KB) — Updated build plan with IoTone integration
- `planning/00-reconciliation.md` (29 KB) — 34 mishaps + solutions
- `planning/07-phase1-tasks-updated.md` (24 KB) — Phase 1 tasks with Epic E
- `plan-update-summary.md` (12 KB) — Summary of changes

**Key Changes:**
- MLX/bot moved to Phase 2 → Phase 1 (critical path)
- Flutter host app from IoTone template
- Pre-flight spike #3 added (Flutter ↔ Swift keyboard IPC)
- Timeline: 31-37 weeks (~8-9 months)

---

### 6. Critical Examination & Decision

**User Request:** "examine thoroughly and decide carefully"

**Actions Taken:**
- Critically examined the updated plan
- Identified over-optimistic assumptions
- Made hard decisions about scope and feasibility
- Created realistic alternative plan (v2)

**Issues Identified:**
1. Template debt risk (R20) — 40-50% of IoTone code is irrelevant
2. MLX/bot in Phase 1 too aggressive — if it fails, Phase 1 fails
3. Flutter host app overkill for iOS-only — SwiftUI simpler
4. Phase 1 timeline too optimistic — 10-12 weeks for 40+ tickets
5. Resource reality — solo + AI ≠ team of engineers
6. Missing Pre-flight work — onboarding questions, beta recruitment, dependency mapping
7. Screen Time entitlement as blocker — out of your control

**Hard Decisions Made:**
- Cut Flutter host app → SwiftUI host app (simpler, native, no bridging)
- Move MLX/bot to Phase 2 (too risky for Phase 1)
- Defer 3D platform + orb UI to Phase 4 (nice-to-have)
- Screen Time no longer a blocker (ship v1 without it)
- Add Pre-flight Gate 0.5 (define questions, risks, recruitment)
- Extend Phase 1 timeline to 12-14 weeks (more realistic)
- Extend total timeline to 36-42 weeks (more realistic)

**Documents Created:**
- `planning/03-build-plan-v2-realistic.md` (16 KB) — Complete overhaul, realistic plan
- `planning/plan-comparison.md` (13 KB) — Original vs v2 comparison
- `planning/07-phase1-tasks-v2.md` (10 KB) — Detailed Phase 1 tasks (v2)
- `plan-update-summary-v2.md` (7 KB) — Concise summary

**v2 Plan Summary:**
- Phase 1: 12-14 weeks (iOS keyboard + classifier + SwiftUI host + nudges)
- Phase 2: 8-10 weeks (MLX/bot + rich host app)
- Phase 3: 8-10 weeks (Android parity)
- Phase 4: 6 weeks (Polish, brand, launch)
- Total: 36-42 weeks (~9-10 months)

**Key Change:** MVP first, iterate later. v1 ships without MLX/bot, 3D/orb UI, or Android.

---

### 7. iOS + Android Reality Check

**User Request:** "we should be doing ios and android !"

**Actions Taken:**
- Analyzed what "iOS and Android" actually means
- Calculated effort for cross-platform development
- Identified what's cross-platform vs platform-specific
- Presented options with resource requirements

**Key Findings:**
- 80-90% of work is platform-specific (keyboards, app blocking, permissions)
- Cross-platform UI (Flutter) saves only 1-2 weeks
- iOS + Android adds 8-10 weeks to Phase 1
- Solo + AI cannot do iOS + Android in v1 (requires 2-3 engineers)

**Documents Created:**
- `ios-android-reality.md` (10 KB) — Analysis of cross-platform reality

**Options Presented:**
- Option 1: iOS-First, Android in Phase 3 (v2 plan) — Achievable for solo + AI
- Option 2: iOS + Android from Day 1 — NOT achievable for solo + AI, requires 1-2 engineers

---

## Documents Created This Session

| Document | Purpose | Size | Status |
|----------|---------|------|--------|
| `docs/iotone-template-usage-guide.md` | Step-by-step guide for IoTone template | 39 KB | ✅ Complete |
| `docs/iotone-flutter-integration-analysis.md` | Integration analysis with 6 approaches | 18 KB | ✅ Complete |
| `docs/onboarding-screen-visual-design.md` | Visual design notes for onboarding | 3 KB | ✅ Complete |
| `planning/00-reconciliation.md` | 34 mishaps + solutions | 29 KB | ✅ Complete |
| `planning/03-build-plan-updated.md` | First updated build plan | 30 KB | ⚠️ Superseded by v2 |
| `planning/07-phase1-tasks-updated.md` | First Phase 1 tasks update | 24 KB | ⚠️ Superseded by v2 |
| `plan-update-summary.md` | First update summary | 12 KB | ⚠️ Superseded by v2 |
| `planning/03-build-plan-v2-realistic.md` | Realistic build plan (CURRENT) | 16 KB | ✅ Current |
| `planning/plan-comparison.md` | Original vs v2 comparison | 13 KB | ✅ Reference |
| `planning/07-phase1-tasks-v2.md` | Phase 1 tasks v2 (CURRENT) | 10 KB | ✅ Current |
| `plan-update-summary-v2.md` | v2 summary | 7 KB | ✅ Reference |
| `ios-android-reality.md` | Cross-platform analysis | 10 KB | ✅ Current |
| `SESSION_PROGRESS.md` | This document | — | ✅ Current |

**Total:** 12 documents created, 211 KB of documentation

---

## Decisions Made

### 1. IoTone Flutter Starter Adoption

**Decision:** Use Approach #2 (Partial Integration) — adopt patterns, not code

**Why:** 40-50% of IoTone code is BLE/WiFi-specific. Copying code creates template debt.

**Revised Decision (v2):** Don't use Flutter for host app. Use SwiftUI instead.

**Why:** Flutter is overkill for iOS-only. SwiftUI is simpler, native, no bridging complexity.

---

### 2. Flutter in iOS Keyboard Extension

**Decision:** NEVER use Flutter in iOS keyboard extension.

**Why:** Flutter in keyboard crashes on physical devices (memory cap ~50-70 MB).

**Mitigation:** Documented as R17 (existential risk). Reiterated in all planning docs.

---

### 3. MLX/Bot Integration

**Original Decision:** MLX/bot in Phase 1 (critical path)

**Revised Decision (v2):** MLX/bot in Phase 2

**Why:** Too risky for Phase 1. If it fails, Phase 1 fails. v1 can ship with "nudge + notification + simple reflection."

---

### 4. 3D Platform + Orb UI

**Original Decision:** Include in Phase 1 onboarding

**Revised Decision (v2):** Defer to Phase 4 (polish)

**Why:** Nice-to-have, not core value. Core value is keyboard detection + nudge.

---

### 5. Screen Time Entitlement

**Original Decision:** Gate Phase 1 on entitlement

**Revised Decision (v2):** Optional in Phase 1, ship v1 without it

**Why:** Entitlement approval is out of your control. Apple can delay for months.

---

### 6. Pre-flight Scope

**Original:** 1 week, 3 spikes

**Revised (v2):** 2 weeks, 3 spikes + 3 NEW tasks

**Added:**
- Define onboarding questions
- Create dependency risk matrix
- Create beta recruitment plan

---

### 7. Phase 1 Timeline

**Original:** 10-12 weeks

**Revised (v2):** 12-14 weeks

**Why:** More realistic for solo + AI.

---

### 8. Total Timeline

**Original:** 31-37 weeks (~8-9 months)

**Revised (v2):** 36-42 weeks (~9-10 months)

**Why:** More realistic for solo + AI.

---

### 9. iOS vs Android

**Decision Point:** Currently evaluating

**Options:**
- Option 1: iOS-First, Android in Phase 3 (v2 plan) — Achievable for solo + AI
- Option 2: iOS + Android from Day 1 — NOT achievable for solo + AI, requires 1-2 engineers

**Pending Decision:** User needs to decide: solo + AI OR hire 1-2 engineers?

---

## Current State

### What's Decided

| Decision | Status |
|----------|--------|
| Flutter in keyboard extension | ❌ NEVER (R17) |
| Flutter host app | ❌ No (v2) → SwiftUI |
| MLX/bot in Phase 1 | ❌ No (v2) → Phase 2 |
| 3D platform + orb (Phase 1) | ❌ No (v2) → Phase 4 |
| Screen Time as blocker | ❌ No (v2) → Optional |
| iOS-First (Phase 1-2) | ✅ Yes (v2) |
| Android (Phase 3) | ⚠️ Depends on Option 1 vs 2 |

### What's Pending

| Item | Status | Next Action |
|------|--------|-------------|
| iOS vs Android decision | ⏳ PENDING | User decides: solo + AI OR hire engineers? |
| Pre-flight execution | ⏳ NOT STARTED | Execute spikes, lawyer, entitlement, questions, risk matrix, recruitment |
| Phase 1 execution | ⏳ NOT STARTED | Wait for Pre-flight Gate P0 to pass |

### What's Current (Recommended Plan)

**v2 (REALISTIC) Plan:**
- Pre-flight: 2 weeks
- Phase 1: 12-14 weeks (iOS keyboard + classifier + SwiftUI host + nudges)
- Phase 2: 8-10 weeks (MLX/bot + rich host app)
- Phase 3: 8-10 weeks (Android parity) ← OR SKIP if Option 1
- Phase 4: 6 weeks (Polish, brand, launch)
- Total: 36-42 weeks (~9-10 months) if Option 1, 36-44 weeks (~9-11 months) if Option 2

---

## Key Insights Gained

### 1. Template Adoption Risk

IoTone starter provides valuable patterns, but adopting code creates template debt. 40-50% of the code is irrelevant. Better to adopt patterns, not code.

### 2. Cross-Platform Reality

"iOS and Android" sounds good, but means 80-90% more work. Cross-platform UI saves only 1-2 weeks. Platform-specific work (keyboards, app blocking) cannot be shared.

### 3. Resource Reality Check

Solo founder + AI ≠ team of engineers. Solo + AI can do ~25 tickets in 12-14 weeks. Cannot do ~45 tickets in 22-28 weeks.

### 4. Risk Management

Critical risks need to be addressed BEFORE Phase 1:
- MLX/bot failure (move to Phase 2)
- Screen Time entitlement delay (make optional)
- Flutter in keyboard crash (never do it)
- Template debt (use patterns, not code)

### 5. MVP First, Iterate Later

v1 should be a functional MVP that proves the core value. If users don't use it, they won't use a fancier version. Add nice-to-haves in later phases.

---

## Files Referenced

### Existing Aura Documents (Read)
- `planning/00-v1-scope.md` — Definitive v1 scope
- `planning/01-critical-analysis.md` — Why
- `planning/02-architecture.md` — Target architecture
- `planning/04-risk-register.md` — Risks + mitigations (updated with R17-R20)
- `planning/05-stack.md` — Tech stack
- `planning/06-classifier-design.md` — Content classifier
- `planning/README.md` — Project overview

### IoTone Flutter Starter (Examined)
- Located at `/home/jasper/flutter-iot-starter`
- Examined: structure, dependencies, code organization, patterns

---

## Recommendations for Next Steps

### Immediate (This Week)

1. **Make iOS vs Android decision:**
   - Solo + AI → Option 1 (iOS-First, Android in Phase 3)
   - Can hire engineers → Option 2 (iOS + Android from Day 1)

2. **Start Pre-flight work:**
   - Execute spike #1 (iOS keyboard text-reading)
   - Talk to FDA lawyer (wellness lane)
   - Request Family Controls entitlement

3. **Define onboarding questions:**
   - Founder designs termdraw flow
   - Questions must be ready before Phase 1

### Next Week

4. **Create dependency risk matrix:**
   - Map all dependencies
   - Define contingencies

5. **Create beta recruitment plan:**
   - Identify target users (founder's network)
   - Define screening criteria

6. **Gate P0.5 (Week 2):**
   - Onboarding questions defined
   - Dependency risk matrix created
   - Beta recruitment plan ready

7. **Gate P0 (Week 2):**
   - All spikes pass
   - Lawyer confirms wellness lane
   - Entitlement requested
   - All P0.5 items complete

8. **Proceed to Phase 1** ONLY if both gates pass.

---

## Session Statistics

- **Duration:** ~2 hours of analysis and documentation
- **Documents created:** 12 documents
- **Documentation generated:** 211 KB
- **Decisions made:** 9 major decisions
- **Risks identified:** 20 risks (16 existing + 4 new)
- **Mishaps reconciled:** 34 potential mishaps
- **Plans compared:** 3 versions (original, v1-updated, v2-realistic)

---

## Decision Point: iOS + Android

**Current Status:** ⏳ PENDING USER DECISION

**The Question:**
> Are you solo founder + AI, or can you hire 1-2 engineers?

**If solo + AI:**
→ Use Option 1: iOS-First, Android in Phase 3
→ Timeline: 9-10 months to launch (both platforms)

**If can hire 1-2 engineers:**
→ Use Option 2: iOS + Android from Day 1
→ Timeline: 9-11 months to launch (both platforms)

**Key Trade-off:**
- iOS-First: Prove concept first, lower risk, delayed Android
- iOS + Android: Launch together, larger TAM, higher risk, requires hiring

---

**End of session progress log.**