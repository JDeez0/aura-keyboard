# Aura

A personalisable iOS keyboard that notices when you're typing something you'll regret, locks the apps you chose for the duration you chose, and talks it through with you — explaining why it stepped in. Everything runs on-device; nothing you type leaves your phone.

**Status: pre-build.** Planning is consolidated; no phase gate has been passed. Snapshot as of 2026-07-26 — code is landing daily, so verify against the tree rather than trusting this table:

| | State |
|---|---|
| Planning & research | ~11,000 lines of Markdown. **One** current build plan, **one** current task list; twelve superseded documents in `planning/archive/` |
| iOS keyboard | Source-only, no Xcode project in the repo: key layout, ring buffer, reflect card, sampling timer, signal emitter, two-mode handling |
| iOS host app | Model layer scaffolded under `app-host/ios/AuraHost/`. No UI |
| Classifier | Pure-stdlib Python Naive Bayes v0, trains end-to-end. Metrics are honest v0 numbers that **do not meet the ticket's acceptance criteria** — see `classifier/README.md` |
| Swift ↔ Python model parity | Historically mismatched (`docs/KNOWN-ISSUES.md` KNOWN-1); under repair. Until a parity harness passes in CI, treat on-device scores as unverified |
| Tests | Starting to appear. No suite, **no CI** — `.github/workflows/` is empty |
| Android | No code, no decision |
| Apple Family Controls entitlement | **Not submitted.** Longest external lead time in the project, and nobody has started it |

**Nothing in this repo has been compiled or run on an iPhone.** Every claim about memory, latency, battery, Screen Time or on-device LLM behaviour is a design intent, not a measurement. The Linux dev environment cannot build iOS at all — see `docs/DEVELOPMENT.md` §2.

## Scope (v1)

Six capabilities, defined in [`planning/00-v1-scope.md`](planning/00-v1-scope.md) §A:

0. A keyboard that works fully **without** Full Access (App Store requirement)
1. On-device detection of escalation from **message content**, by user-defined rules
2. A real-time in-keyboard pause card
3. A **conversational on-device bot** that explains why it intervened *(currently open decision OD-1 — see below)*
4. User-customisable app shielding via Screen Time — their apps, their duration
5. A bot that references past reflections over time

18+ · wellness-only · free at launch · iOS-first · nothing typed ever leaves the device.

**Out of v1:** Android · accountability partner · teen access · suicide/self-harm detection (FDA-gated, and nothing less) · cloud inference of text (never) · every other use case.

## Read first (in this order)

1. [`planning/00-v1-scope.md`](planning/00-v1-scope.md) — what v1 is. Check every feature idea against it.
2. [`planning/03-build-plan.md`](planning/03-build-plan.md) — the current plan. **Its §8 lists five unresolved founder decisions** (is the bot in v1? Flutter or SwiftUI? is Screen Time a launch blocker? when does Android happen? how does the training data get built?). Every timeline in this repo is contingent on those five answers.
3. [`planning/README.md`](planning/README.md) — the ten-line index to everything else in `planning/`.
4. [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md) — setup, what can and cannot be built on Linux, coding standards, the privacy review rules, and the definition of done for a ticket. **Read this before touching code.**

## Repo layout

```
planning/     scope, build plan, tasks, gates, risks, dependencies  (archive/ = superseded)
docs/         process, known issues, claims language
pre-flight/   the long-lead de-risk tasks: Apple entitlement, lawyer consult, privacy posture, spikes
research/     sourced research dumps (on-device LLMs, keyboard APIs, iOS re-scope, hurdles)
classifier/   Python training pipeline (pure stdlib) + the trained v0 model
app-host/     iOS keyboard extension (Swift) and host app scaffolding
models/       large model files — gitignored, downloaded on first launch
notes/        working notes; *.local.md is gitignored
```

## The two rules that matter most

- **Nothing typed is ever persisted or transmitted.** Ring buffer in RAM → derived signal → discard. Enforced structurally in the type system and in code review, not by policy. If a change makes raw text reachable from disk, a log, a crash report, the network, or the LLM's input, it does not merge.
- **Scope is the gate.** If it isn't in `00-v1-scope.md` §A, the answer is no — log it in §B and revisit after launch.

---
Private. Not for distribution. No medical or diagnostic claims, anywhere, ever.
