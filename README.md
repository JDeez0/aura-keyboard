# Aura

A personalizable iOS keyboard that notices when you're typing something you'll regret, locks the apps you chose for the duration you chose, and talks it through with you — explaining why it stepped in. Everything runs on-device; nothing you type leaves your phone.

**Status:** Pre-build. Planning, research, and scope are settled; code is scaffolded.

## Scope (v1)
- iOS keyboard that reads message **content** and scores regret-risk
- **Conversational on-device bot** that explains its interventions
- **User-customizable** app lockout (duration + apps + trigger rules + bot message)
- 18+ · wellness-only · free

## Out of scope (v1)
Android · accountability partner · teen access · suicide detection · cloud text inference · any non-core use case.

## Repo layout
- `planning/` — scope, architecture, build plan, risk register, stack, classifier design, Phase-1 tasks
- `research/` — sourced research dumps (on-device LLMs, iOS keyboard APIs, hurdles, benchmarks)
- `pre-flight/` — de-risk tasks (Family Controls entitlement, FDA-lawyer briefing, privacy posture, feasibility spikes)
- `app-host/keyboards/ios/` — Phase-1 keyboard skeleton (Swift)
- `classifier/` — content-classifier training pipeline (Python, pure-stdlib NB v0)

## Read first
[`planning/00-v1-scope.md`](planning/00-v1-scope.md) — the definitive v1 scope. Check any feature against it.

---
Private. Not for distribution.
