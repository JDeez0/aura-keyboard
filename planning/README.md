# planning/ — what to read, in order

**Updated 2026-07-26.** There is exactly one current build plan and one current Phase-1 task list. Everything else in `archive/` is superseded and kept only as the historical record — **do not build from it, do not edit it.**

1. **[`00-v1-scope.md`](00-v1-scope.md)** — what v1 is and is not. Highest authority on *what we build*. Six capabilities, §A.0–A.5.
2. **[`03-build-plan.md`](03-build-plan.md)** — the current plan: phases, honest timeline, and **§8 Open decisions** (read this before quoting any date).
3. **[`07-phase1-tasks.md`](07-phase1-tasks.md)** — the current ticket backlog. Also defines the ID namespaces (`K/C/S/A/B/SH/N/Q` tickets vs `R` risks vs `H` hurdles vs `CON` constraints).
4. **[`10-phase-gates.md`](10-phase-gates.md)** — the objectively checkable definition of done per phase.
5. **[`04-risk-register.md`](04-risk-register.md)** and **[`09-dependency-risk-matrix.md`](09-dependency-risk-matrix.md)** — what can kill us; what we don't control.
6. **Reference, read when relevant:** [`01-critical-analysis.md`](01-critical-analysis.md) (why the original deck was re-scoped) · [`02-architecture.md`](02-architecture.md) · [`05-stack.md`](05-stack.md) · [`06-classifier-design.md`](06-classifier-design.md) · [`11-beta-recruitment.md`](11-beta-recruitment.md) · [`12-onboarding-question-set.md`](12-onboarding-question-set.md).
7. **Decision briefs / pending ODs:** [`17-needle-integration-decision.md`](17-needle-integration-decision.md) — adoption of the needle memory model (OD-11, filed 2026-10-04).
8. **Process** lives outside this folder: [`../docs/DEVELOPMENT.md`](../docs/DEVELOPMENT.md) — setup, standards, and the definition of done for a ticket.

**Archived** (`archive/`, superseded 2026-07-26): three build plans (`03-build-plan-v0-original`, `-v1-flutter-iotone`, `-v2-realistic`) · three Phase-1 task lists (`07-phase1-tasks-v0-original`, `-v1-flutter-iotone`, `-v2`) · `00-reconciliation-iotone` · `plan-comparison-v1-vs-v2` · `08-flutter-integration-analysis` (input to open decision OD-2) · `ios-android-reality` (input to OD-4) · `plan-update-summary-v1/-v2` · `2026-07-25-session-log`.

> **Caveat on the reference docs.** `02-architecture.md` and `05-stack.md` still assert a Flutter host app and still contain the unresolved bot-phasing contradiction (`05-stack.md:6` vs `:48`). They are correct on the keyboard, the two-tier split, the memory constraints and the Screen Time limits, and wrong-or-pending on the host app. They get a pass once **OD-1** and **OD-2** in `03-build-plan.md` §8 are answered.

**The rule that keeps this folder readable:** when a plan changes, **edit the current file**. Do not create `-updated`, `-v2` or `-realistic`. That habit is what produced ~9,000 lines of contradictory planning and is logged as risk R15.
