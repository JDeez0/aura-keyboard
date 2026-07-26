# Aura — Risk Register

The risks that can kill or cripple Aura, ranked by severity × likelihood, each with a concrete mitigation. This is the document to re-read every phase gate.

Severity: ☠️ = existential / company-ending · ⚠️ = serious, scope-changing · • = manageable.

---

## Tier 1 — Existential (☠️)

### R1. iOS real-time content → app-disabling is impossible
- **What:** The deck's headline feature ("type X → Aura disables apps") cannot run on iOS (no `SYSTEM_ALERT_WINDOW`; Screen Time shields are pre-selected + scheduled only).
- **Likelihood of biting:** 100% — it's a platform fact.
- **Mitigation:** Re-scope to "in-keyboard reflect card + notification + scheduled shield on pre-selected apps" (`02` §1). Done in the plan. **Owner risk:** founder must accept the narrower headline.
- **Status:** Mitigated by design — *if* the revised loop is accepted.

### R2. Medical-device / regulatory exposure (suicide detection)
- **What:** "Suicide content alerts" = likely FDA SaMD (Software as a Medical Device) → 510(k)/De Novo, EU MDR, and wrongful-death liability on false negatives.
- **Likelihood:** High if the feature ships as marketed.
- **Mitigation:** Out of v1 entirely (`03` Phase 0). Wellness-only positioning. Any clinical claim reviewed by counsel. Revisit only as a deliberate, funded regulatory project.
- **Status:** Mitigated by deferral — needs the lawyer consult in Pre-flight.

### R3. Apple / Google restrict the permission model out from under us
- **What:** Both platforms periodically tighten keyboard/accessibility/overlay permissions; Apple ate the third-party screen-time market with its own Screen Time. Your moat lives on the two platforms most likely to regulate it away.
- **Likelihood:** Medium over 12–24 months; near-certain over 5 years.
- **Mitigation:** (a) Be a permission model citizen — justify every entitlement. (b) Keep a fallback path that survives losing the overlay (nudge+notification still works). (c) Diversify distribution (web/PWA companion, desktop). (d) Build brand + clinical credibility so the *content* layer survives even if the interceptive layer is restricted.

### R4. Security breach of a keylogger on a mental-health population
- **What:** Even on-device, software that reads everything typed is a high-value target. One breach = brand death.
- **Likelihood:** Low-medium, but impact ☠️.
- **Mitigation:** Structural no-persistence (`02` §3); open-source/audited inference path; pen-test before launch; bug bounty; minimal cloud (signal-only); least-privilege architecture.

---

## Tier 2 — Serious, scope-changing (⚠️)

### R5. "Allow Full Access" kills conversion
- **What:** Apple's Full Access warning reads as "this may be a keylogger." For a trust-first mental-health brand, this is the single biggest funnel risk.
- **Likelihood:** High.
- **Mitigation:** Radical privacy-as-feature (`02` §3, `03` Phase 4 onboarding); A/B test the permission screen; lead with the TLE origin story (why a keylogger-vibe is justified); possibly iOS-first where the friction is expected.

### R6. Real-time classifier latency / memory in the keyboard process
- **What:** A 3B LLM is too slow (11–15 tok/s) and too big (60–70 MB iOS cap) for the real-time path.
- **Likelihood:** Certain — it's why the two-tier architecture exists.
- **Mitigation:** Fast classifier tier (≤30 MB, sub-ms) + deep LLM in host app (`02` §2.1/§2.2). Validated by the Phase-0 spike.

### R7. Classifier quality — false positives annoy, false negatives erode trust
- **What:** Emotion/escalation detection from short text is genuinely hard; users will see misfires.
- **Likelihood:** High.
- **Mitigation:** Frame output as a *nudge* (false positives are cheap); let users tune sensitivity; combine linguistic score with behavioral signals (typing speed, length, time-of-day) rather than text alone; collect beta feedback before general release.

### R8. Two-brand / multi-use-case scope creep
- **What:** Viral-youth + wellness-CBT + 7 use cases = five products; building all satisfies none.
- **Likelihood:** High if not governed.
- **Mitigation:** One brand, one wedge for v1 (`03` Phase 0). Expansion strictly sequenced (Phase 5+).

### R9. App Store / Play rejection
- **What:** Keyboard + accessibility + overlay + notifications is a high-scrutiny category; rejections likely, especially the accessibility-service justification on Play.
- **Likelihood:** Medium-high on first submission.
- **Mitigation:** 2026 policy compliance built in from day one (`01` §9); honest permission justifications; pre-submission internal reviews; phased submission (keyboard first, then accessibility features).

### R10. Build cost / timeline underestimate
- **What:** "App development is affordable" is false here — two native keyboards + Flutter app + two-tier ML + legal + security is a 12–18-month, multi-engineer effort.
- **Likelihood:** Certain if resourced like a simple app.
- **Mitigation:** Honest resourcing (`03` "Reality check"); iOS-first to serialize; cut Android to Phase 5 if solo; AI-assist aggressively for the deterministic work.

---

## Tier 3 — Manageable (•)

### R17. Flutter in iOS keyboard extension = CRASH (EXISTENTIAL)
- **What:** Attempting to use Flutter for the iOS keyboard extension will crash on physical devices in debug mode and is unstable in release mode due to memory constraints (~50-70 MB cap).
- **Likelihood of biting:** 100% if attempted — it's a platform fact.
- **Mitigation:** Pure Swift keyboard extension (already scaffolded in `app-host/keyboards/ios/`). Use Flutter ONLY for the host app. Document this constraint everywhere (`04-risk-register.md`, `05-stack.md`, `02-architecture.md`, `03-build-plan.md`, `docs/iotone-template-usage-guide.md`). **Status:** Mitigated by design — *if* no one tries to put Flutter in the keyboard extension.

### R18. MLX/bot integration is critical path for v1 (SERIOUS)
- **What:** The bot explaining its interventions IS the v1 experience (scope §A-3). If MLX integration fails or `lib_mlx` is not production-ready, Phase 1 gate fails.
- **Likelihood of biting:** Medium — `lib_mlx` is v0.1.1 / "Phase 0."
- **Mitigation:** Have fallback options ready: (a) Native SwiftUI reflection screen using `mlx-swift` directly (WWDC-2025-blessed path), (b) llama.cpp FFI (the mature Flutter-LLM path), (c) Defer bot to Phase 2 and ship v1 with nudge+notification+Screen Time only (last resort). Decision point at end of Phase 1 ticket B1. **Status:** Managed — fallback options documented.

### R19. Flutter ↔ Swift keyboard IPC complexity (MANAGEABLE)
- **What:** App Groups + Pigeon contracts + signal emission is a non-trivial integration point. If it fails, keyboard and host app can't communicate.
- **Likelihood of biting:** Medium — no reference implementation exists.
- **Mitigation:** Pre-flight spike #3 (Flutter ↔ Swift keyboard IPC). Prove it works before Phase 1. Test on physical device, not simulator. **Status:** Managed — spike added to Pre-flight.

### R20. Template debt from IoTone adoption (MANAGEABLE)
- **What:** Copying too much IoTone template code without understanding it creates "template debt" — code that exists but no one knows why.
- **Likelihood of biting:** Medium — template is 40-50% irrelevant (BLE/WiFi scanning).
- **Mitigation:** Use Approach #2 (Partial Integration) — adopt patterns, not code. Cherry-pick the most valuable pieces. Remove ALL BLE/WiFi code before Phase 1 starts. **Status:** Managed — approach chosen; guide documents what to keep/remove.

### R11. Model licensing / availability
- LFM2.5-8B-A1B (Liquid license) vs Phi-4-mini (MIT) vs Qwen2.5 (Apache 2.0). License + export + content-policy terms vary. **Mitigation:** keep model layer swappable; prefer MIT/Apache for the deep tier to reduce friction.

### R12. Battery / thermal from on-device inference
- Continuous keyboard-time inference drains battery. **Mitigation:** classifier only, event-triggered (not every keystroke); deep LLM only on explicit user action; respect Low Power mode.

### R13. Cross-platform insight sync
- Users on both iOS + Android want one history. **Mitigation:** signal-only cloud sync (never text), optional, opt-in. Defer to post-v1.

### R14. Accessibility (a11y) of the app itself
- 2026 stores mandate a11y; a self-regulation app that's inaccessible is both a rejection risk and bad faith. **Mitigation:** Phase 4 a11y pass; voice-over/TalkBack from the start of each UI.

### R15. Account / billing complexity for a keyboard-led product
- Keyboard extension can't easily run IAP; purchases happen in the host app. **Mitigation:** standard StoreKit/Play Billing in the Flutter app; keyboard just checks entitlement via shared storage.

### R16. Founder single-point-of-failure
- Solo founder, authentic-to-condition product. **Mitigation:** document aggressively (this folder); find a clinical/technical co-founder or advisor early; build the open-source/auditable moat so trust doesn't depend on one person.

---

## Risk heatmap (severity × likelihood)

```
Likelihood →  Low              Medium           High
Severity ↓
☠️ Existential   R4              R3                R1*   R2*   R17*  J1*  J2*
⚠️ Serious       R11 R12 R18     R9 R10 R19 R20   R5 R6 R7 R8 A4  C2  D1  D2  E2  F1  F3  G3  J3
•  Manageable    R13 R14 R15 R16 A2  B4 B5 C4 D3 E3 F2 G1 G2 H1 H2 H3 I1 I2 I3
```
*R1/R2 are high-likelihood but already mitigated by design (re-scope + deferral). The live existential concern is **R3** (platform restriction over time) and **R4** (breach).

---

## Top 6 things to watch weekly (Updated)

1. **R1 acceptance** — founder has internalized that the iOS headline feature is re-scoped.
2. **R2 legal lane** — wellness-only confirmed by counsel; no medical claims anywhere.
3. **R3 platform signals** — iOS/Android beta release notes touching keyboard/accessibility/Screen Time.
4. **R5 conversion** — Full Access enable rate in beta; redesign if <40%.
5. **R4/R7 trust** — zero raw-text persistence (code review every PR touching the buffer); classifier precision trending up.
6. **R17/R18 technical** — NO Flutter in keyboard extension; MLX/bot integration on track (fallback options ready).

---

End of register. Re-read at every phase gate in `03-build-plan.md`.
