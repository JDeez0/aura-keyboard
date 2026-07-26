# Pre-flight (Phase 0)

De-risk the killers before any feature work. Each item is gated; the build doesn't start until the gates pass. From `planning/03-build-plan.md` §Pre-flight.

## The queue (do in this order)

| # | Task | Why first | Status |
|---|---|---|---|
| **01** | [Family Controls entitlement request](01-family-controls-entitlement-request.md) | 🔥 **Time-critical because Apple's queue has no published SLA** — reports range from days to 2+ months, with no status UI. It gates **TestFlight and App Store distribution only**. Submit on day 1, in parallel with everything else. | ⏳ |
| **02** | [FDA-lawyer consult briefing](02-fda-lawyer-consult-briefing.md) | Legal gate — confirms v1 = wellness, not medical device. ~1h consult. | ⏳ |
| **03** | [Privacy posture (the moat)](03-privacy-posture.md) | Foundational — feeds 01, 02, App Store, marketing. Ratify before code. | ⏳ |
| **spike-1** | [Keyboard text-read + memory check](spike-1-keyboard-read/README.md) | Proves the 3 hardest keyboard facts on the iPhone 15. Do on day 1. **Add the Full-Access-OFF read test** — whether `documentContextBeforeInput` returns text without Full Access is the highest-leverage unverified claim in the repo (KNOWN-7). | ⏳ |
| **spike-2** | Screen Time shield apply/lift (5 min) | Proves the iOS blocking primitive. **NOT blocked** — `family-controls.development` is self-serve, so this runs today. **While you are there, test whether the *keyboard* target can hold the entitlement and write `ManagedSettingsStore().shield.applications`** — that one answer resolves both R1 and R29. | ⏳ |
| (later) spike-3 | (Android only, Phase 3) | Accessibility + overlay blocker. Not yet. | 🔒 |

> **Corrected 2026-07-26.** spike-2 was listed as 🔒 "Blocked on entitlement (01)". It never was.
> Apple's grant is required for **distribution**, not development; the development entitlement is
> self-serve in Xcode. `pre-flight/spike-2-screentime-shield/README.md:10` still says "This spike cannot
> run without it" — that file belongs to another workstream and has been reported for correction.

## Gates to start Phase 1 (the build)

- [ ] Family Controls entitlement **submitted** (approval is a TestFlight gate, not a Phase-1 gate, and not a spike-2 gate)
- [ ] spike-1 **passes** (text-read + two-mode + globe button + no leak + a **measured** memory number from `os_proc_available_memory()` and Instruments — there is no Apple-documented cap to check against, so the spike produces the number rather than confirming one)
- [ ] Lawyer consult gives **written "v1 = wellness" opinion** + claims-language guardrail
- [ ] Privacy posture **ratified**
- [ ] **One brand, one wedge, privacy moat** all confirmed (decisions locked ✅)

## Suggested day-1 sequence (Jasper)

1. (15 min) Add `com.apple.developer.family-controls.development` in Xcode — self-serve, no waiting — then submit the **four** Family Controls (Distribution) requests, one per App ID including every extension — `01`. There is no status UI and no published SLA; set a weekly reminder and escalate via code-level support at three weeks.
2. (15 min) Send the lawyer-consult briefing to 2–3 digital-health attorneys — `02`. Ask for a fixed-fee wellness memo.
3. (1 h) Read + ratify (or edit) the privacy posture — `03`.
4. (1–2 h) Run spike-1 on the iPhone 15 — `spike-1-keyboard-read/`. Record results in `notes/spike-1-results.md`.

By end of day 1 you've unblocked the two long-lead items (entitlement, lawyer) and proven the keyboard works for real. Phase 1 can start as soon as the lawyer's memo lands.
