# Aura — External Dependency Risk Matrix

**Status:** CURRENT. Written 2026-07-26. Listed as a to-do in three archived plans and never written until now.
**Scope:** things Aura needs that Aura does not control. Risks we *do* control live in [`04-risk-register.md`](04-risk-register.md).
**Rule:** every row has a named owner, a lead time, a failure mode and a contingency. A dependency with no contingency is a launch date owned by someone else.

> **Confidence flags.** ✅ = sourced from a document in this repo or from the vendor. ❓ = estimate, not verified — treat as a planning placeholder and confirm before it matters.

---

## 1. The matrix

| # | Dependency | Owner | Lead time | Trigger by | Failure mode | Contingency |
|---|---|---|---|---|---|---|
| D1 | **Apple Family Controls entitlement** | Founder — *Account Holder only, cannot be delegated* | ✅ "Typical: a few days; can stretch to weeks" (`pre-flight/01-family-controls-entitlement-request.md:26`) | **Day 1. Not started.** | No Screen Time development on device, no spike-2, no App Store submission of the shielding feature | Ship v1 as nudge + notification + bot, shielding in a point release. **This is a v1 scope change — see OD-3.** Re-apply with a tightened wellness justification if denied |
| D2 | **Apple Developer Program account** | Founder | ✅ Active (Individual, Team `3X37886R5C`) | Done | Lapse blocks TestFlight, device provisioning and submission | Diarise the renewal date; a lapse mid-beta silently expires every tester's build |
| D3 | **App Review** (keyboard + Full Access + Screen Time + health-adjacent copy) | Founder | ❓ Days per round; **budget for ≥1 rejection round**, so 2–4 weeks of elapsed time | At Phase 4 | Rejection on Full Access justification, Screen Time use, or a claim reading as medical | Internal mock review first (Q4); lawyer-ratified claims before submission; keep the two-mode keyboard genuinely functional (H1) — that is the most common rejection cause for this app class |
| D4 | **FDA / healthcare lawyer consult** | Founder | ✅ ~1 h consult + memo; budget $400–1,500 (`pre-flight/02-…:5`) | **Now** — the memo gates all public copy | Claims ship unvetted → regulatory and liability exposure (R2) | None. This is not substitutable. **Fix the briefing first:** it currently describes a product that no longer exists (fixed 1–3 min shield, no bot, accountability partner) |
| D5 | **Model licence — Phi-4-mini** | Founder | ✅ MIT; no negotiation needed | Before B1 ships | Low risk. Terms change or the weights are withdrawn | Model layer stays swappable; Qwen (Apache-2.0) as the drop-in. Avoid non-permissive licences (LFM2.5 is Liquid-licensed — read it before adopting) |
| D6 | **On-device LLM binding** (`mlx-swift` / `lib_mlx` / llama.cpp) | Founder | ❓ Unknown until B1 runs on device | Ticket B1 | `lib_mlx` is v0.1.1; if it is not viable and the host app is Flutter, the v1 bot has no path | B1 is a spike with a mandatory binding decision. `mlx-swift` is the mature fallback — and is Swift-only, which feeds OD-2 |
| D7 | **Model hosting / CDN** for the ~2 GB first-launch download | Founder | ❓ Days to set up; ongoing bandwidth cost | Before B5 | Download fails → the bot silently does not exist for the user | Resumable download, storage pre-check, Wi-Fi-only default, and a defined non-LLM degradation path. Do **not** bundle the model in the IPA |
| D8 | **Beta testers (5–10 real users, 2 weeks)** | Founder | ❓ 2–4 weeks to recruit and onboard | Start recruiting at Phase-1 week 8, not at the gate | No beta → no Phase-1 gate evidence → the gate becomes self-certified, which is worthless | [`11-beta-recruitment.md`](11-beta-recruitment.md). Founder's own network is the floor; dogfooding alone does not satisfy the gate |
| D9 | **Classifier training data** | Founder / vendor | ❓ Weeks to months depending on OD-5 | **Before C1 starts** | The critical path stalls with no visible blocker | OD-5. The recommended answer narrows the detection target rather than buying 15k labels |
| D10 | **Clinical advisor review** of reflection and bot copy | Founder | ❓ Weeks to find someone credible | Phase 4 | Copy that sounds clinical without clinical grounding — the worst of both worlds | Recruit early; a named advisor is also an R16 mitigation (bus factor) and a credibility asset |
| D11 | **External privacy / security review** | Founder | ❓ Weeks; $5–15k (`pre-flight/03-privacy-posture.md:66`) | Before public launch | The privacy moat is self-asserted. For a keyboard on this population that is not enough | Budget it, or find a pro-bono digital-privacy reviewer. At minimum, publish the threat model and the CI privacy assertions |
| D12 | **Mac + physical iPhone 15** | Founder | ✅ Available | Continuous | Every iOS acceptance criterion (memory, thermal, Screen Time, MLX) is device-only. Simulators do not enforce the memory cap and MLX does not run on them | None. Any iOS work that cannot be device-verified is unverified work and must be labelled as such |
| D13 | **Twilio** (optional SMS) | Founder | ❓ Days; account + template approval | Only if N2 is built | Blocks an optional feature | Cut N2. It is not a v1 capability |
| D14 | **KeyboardKit** (if adopted) | Founder | ✅ Available; check licence tier | K1 | Commercial licensing terms, or abandonment | The keyboard can be built on `UIInputViewController` directly at the cost of several weeks. Confirm the licence before depending on it |

---

## 2. Critical-path dependencies, in order of when they bite

1. **D4 (lawyer)** and **D1 (entitlement)** — both should have been started already. Neither costs meaningful effort; both cost weeks of waiting. Every day of delay is a day added to launch, and neither is on anyone's calendar.
2. **D9 (training data)** — the largest schedule uncertainty in the project, and the only one where the contingency is a *scope* change (OD-5).
3. **D6 (LLM binding)** — unknowable until someone runs B1 on a real device. It is currently an assumption stacked on an assumption.
4. **D8 (beta testers)** — cheap to arrange, fatal to discover late. Recruit in parallel with Phase-1 build work.
5. **D3 (App Review)** — last, and the one most likely to add an unplanned month.

## 3. Review cadence

Review this table at **every phase gate** and whenever a dependency's status changes. Concretely, at each gate answer three questions per row: *has it started · what is its current status · has the contingency changed*. A row whose status has not been checked in a month is not a managed dependency.

## 4. What is deliberately not on this list

Anything Aura fully controls (code, tests, docs, model architecture) — those are risks in [`04-risk-register.md`](04-risk-register.md), not dependencies. And anything already cut from v1: Android tooling, Play Store, accessibility-service justification, and cross-device sync infrastructure all become dependencies the moment OD-4 resolves toward Android, and not before.
