# Pre-flight (Phase 0)

De-risk the killers before any feature work. Each item is gated; the build doesn't start until the gates pass. From `planning/03-build-plan.md` §Pre-flight.

## The queue (do in this order)

| # | Task | Why first | Status |
|---|---|---|---|
| **01** | [Family Controls entitlement request](01-family-controls-entitlement-request.md) | 🔥 **Time-critical** — weeks of Apple lead time; gates Screen Time dev + App Store. Submit on day 1, in parallel with everything else. | ⏳ |
| **02** | [FDA-lawyer consult briefing](02-fda-lawyer-consult-briefing.md) | Legal gate — confirms v1 = wellness, not medical device. ~1h consult. | ⏳ |
| **03** | [Privacy posture (the moat)](03-privacy-posture.md) | Foundational — feeds 01, 02, App Store, marketing. Ratify before code. | ⏳ |
| **spike-1** | [Keyboard text-read + memory check](spike-1-keyboard-read/README.md) | Proves the 3 hardest keyboard facts on the iPhone 15. Do on day 1. | ⏳ |
| (later) spike-2 | Screen Time shield apply/lift (5 min) | Proves the iOS blocking primitive. **Blocked on entitlement (01).** | 🔒 |
| (later) spike-3 | (Android only, Phase 3) | Accessibility + overlay blocker. Not yet. | 🔒 |

## Gates to start Phase 1 (the build)

- [ ] Family Controls entitlement **submitted** (don't have to wait for approval to start Phase 1 — only for the Screen Time spike/feature)
- [ ] spike-1 **passes** (text-read + two-mode + memory <50 MB + globe button + no leak)
- [ ] Lawyer consult gives **written "v1 = wellness" opinion** + claims-language guardrail
- [ ] Privacy posture **ratified**
- [ ] **One brand, one wedge, privacy moat** all confirmed (decisions locked ✅)

## Suggested day-1 sequence (Jasper)

1. (15 min) Submit Family Controls entitlement — `01`. Set a calendar reminder to check status weekly.
2. (15 min) Send the lawyer-consult briefing to 2–3 digital-health attorneys — `02`. Ask for a fixed-fee wellness memo.
3. (1 h) Read + ratify (or edit) the privacy posture — `03`.
4. (1–2 h) Run spike-1 on the iPhone 15 — `spike-1-keyboard-read/`. Record results in `notes/spike-1-results.md`.

By end of day 1 you've unblocked the two long-lead items (entitlement, lawyer) and proven the keyboard works for real. Phase 1 can start as soon as the lawyer's memo lands.
