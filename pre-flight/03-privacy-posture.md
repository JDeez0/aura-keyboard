# Pre-flight 03 — Privacy Posture (the moat)

**Status:** Foundational. This is not a feature — it's the **defensible trust claim** that counters Apple's "Allow Full Access = keylogger" warning. It feeds the Family Controls request (`01`), the lawyer consult (`02`), the App Store submission, and all marketing.
**Decision basis:** #5 (on-device text, signal-only cloud). Locked.

---

## The one-sentence posture

> **Aura runs all text analysis on your device, in memory, and never stores, uploads, or transmits the words you type. Only anonymous, derived signals (an escalation score, a timestamp) ever leave the keyboard — and only to show you your own insights.**

This must be **literally true and structurally enforced**, not a policy.

---

## The four pillars

### 1. No raw-text persistence — anywhere
- The keyboard holds typed text in an **in-RAM ring buffer** only.
- The classifier reads from the buffer, emits a **derived signal**, and the buffer is **overwritten**.
- No Core Data, no UserDefaults, no Keychain, no disk, no logs contain raw text. **Enforced in code review for every PR touching the buffer.**
- Crash logs are scrubbed (Sentry/OTel with PII redaction; never log buffer contents).

### 2. On-device inference only (for text)
- The fast classifier runs **in the keyboard process** (LiteRT/ONNX/Core AI).
- The deep reflection LLM (Phase 2, MLX) runs **in the host app process** on-device.
- **No raw or partial text is sent to any server, ever.** (Anti-goal in `00-v1-scope.md`.)

### 3. Signal-only cloud
Only these leave the device, all **derived/non-reconstructable**:
- **Twilio SMS/voice** — to the user's own number or their accountability partner. Payload is a **pre-written reminder + a coarse signal** ("Jasper is having a hard moment and asked Aura to reach out"), never the typed text.
- **Anonymous crash/error reporting** — stack traces, no buffer contents.
- **Opt-in aggregate usage stats** — counts and scores only (e.g., "escalation events this week"), no text, no app contents.

### 4. User control & transparency
- Full Access and Screen Time Access are **opt-in**, requested in the host app with a clear, honest explanation.
- The user can export/delete all stored **signals** (the only thing stored about them).
- A plain-language "What Aura stores / doesn't" page in-app and on the landing page.
- Privacy nutrition label matches reality (App Store requirement).

---

## What's stored about a user (the full inventory)

| Stored? | Item | Where | Why |
|---|---|---|---|
| ✅ | Derived signals (score, rule_id, timestamp, app_bundle_id) | On-device | User's own insights |
| ✅ | User config (selected apps, sensitivity, reminders) | On-device + Keychain | Personalization |
| ✅ | Aggregate weekly stats | On-device | Insights |
| ❌ | **Raw typed text** | **never** | — |
| ❌ | Keystroke timings traceable to content | **never** | — |
| ⚠️ | Twilio message payload | Twilio (transient) | Only if user enables reminders; signal-only |

This table is the single source of truth for the privacy label and the "what we store" page.

---

## Enforcement checklist (engineering, before launch)

- [ ] Ring buffer is the **only** structure holding text; confirm via grep/audit no other path writes buffer contents.
- [ ] Classifier output struct contains **no** text fields — only `{score, rule_id, ts, app_id}`.
- [ ] Deep LLM (Phase 2): input text is read from a transient field, response rendered, field cleared — never persisted.
- [ ] Twilio integration unit-tested to **reject** any payload containing free text beyond the approved templates.
- [ ] Crash reporter configured with a denylist for the buffer/memory regions.
- [ ] Network egress audit: a test build with network logging confirms only Twilio + crash + opt-in stats endpoints are hit, and their payloads are signal-only.
- [ ] Third-party privacy audit (lightweight) before public launch — budget ~$5–15k or find a pro-bono digital-privacy reviewer.

---

## The "Allow Full Access" counter-narrative (marketing + UX)

Apple's warning is scary and non-negotiable. Our job is to make the user *choose* to enable it anyway. The posture above is the substance; the copy is the packaging.

**Onboarding flow (in host app, before sending user to Settings):**
1. Show the TLE origin story (why this exists).
2. State the posture plainly: "Aura analyzes your typing **on your phone** to notice when you're escalating. **It never stores or sends what you type.** Here's exactly what it does and doesn't keep." (→ the inventory table.)
3. *Then* walk to Settings → Full Access, with screenshots.
4. Make the offline fallback (`00-v1-scope.md` §A-0) genuinely useful, so users get value first and *opt up* for more — never forced.

**Copy guardrails** (to be ratified by the lawyer consult `02`):
- ✅ "On-device," "never stored," "never sent," "only you see your insights."
- ✅ Honest about *what* Full Access technically permits, then immediately the structural guarantees.
- ❌ Never overclaim ("100% secure" / "unhackable").
- ❌ No dark patterns; respect Apple HIG Privacy (one Continue button, no alert-mirroring — hurdle H1).

---

## How this posture reduces risk

| Risk (from `04-risk-register.md`) | How posture mitigates |
|---|---|
| R4 (keylogger breach) | Nothing to breach — no text stored to steal |
| R5 (Full Access conversion) | Trust claim is the conversion lever |
| R2 (medical/SaMD) | Signal-only, no diagnosis → supports wellness classification |
| R9 (App Store rejection) | Privacy label + data-minimization compliant by design |

---

## Acceptance criteria

- [ ] This doc ratified by founder + (ideally) reviewed by the lawyer consult
- [ ] Inventory table finalized → drives privacy label + in-app "what we store" page
- [ ] Enforcement checklist turned into engineering tickets before Phase 1 gate
- [ ] Onboarding copy drafted (pending claims-language guardrail from `02`)
- [ ] External audit scheduled pre-launch

---

> This posture is the **moat**, not a feature. Every product decision should be checked against it: *does this weaken "Aura never sees your words"?* If yes, don't ship it.
