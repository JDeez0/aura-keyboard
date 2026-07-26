# Aura — Phase Gates (definition of done)

**Status:** CURRENT. Written 2026-07-26.
**Purpose:** one objectively checkable list per phase. The archived plans stated gates as prose ("detection precision acceptable", "memory stable") that cannot be failed, which means they cannot be passed either.

**The rules:**
1. **Every criterion names its evidence.** A box is ticked by a test name, a committed artefact, a measured number, or a dated sign-off — never by opinion.
2. **A criterion measured on a simulator is not met.** Memory, thermal, Screen Time and on-device LLM behaviour are device-only facts.
3. **Ship-blockers cannot be waived.** Everything else can be cut, but the cut must be written into the plan, not made silently.
4. **A gate is passed on a date, by a person, in writing.** Record it in `SESSION_PROGRESS.md`.

---

## Gate P0 — Pre-flight

| # | Criterion | Evidence | Blocker? |
|---|---|---|---|
| P0.1 | Family Controls **(Distribution)** submitted for **all four** App IDs, **and `family-controls.development` added in Xcode** | Four Apple confirmation emails with dates; a screenshot of the capability in Signing & Capabilities | ✅ Ship-blocker for *distributing* the shielding capability. **Not a blocker for building or spiking it** — the development capability is self-serve |
| P0.2 | Lawyer consult held **on the current product description** | Memo in `pre-flight/`; `docs/claims-language.md` marked ratified with a date | ✅ |
| P0.3 | Privacy posture ratified | `pre-flight/03-privacy-posture.md` status changed from Draft, signed and dated | ✅ |
| P0.4 | spike-1 passed on a **physical iPhone 15** | `notes/spike-1-results.md` with measured `phys_footprint` and a screenshot of the card | ✅ |
| P0.5 | OD-1 … OD-10 answered | Each recorded in `03-build-plan.md` §8 with a date and the chosen option | ✅ |
| P0.6 | Onboarding question set signed off | `12-onboarding-question-set.md` edited and approved by the founder | — |
| P0.7 | Beta recruitment plan has **named people**, not personas | `11-beta-recruitment.md` §"The list" filled in | — |
| P0.8 | CI runs on push | A green run visible in `.github/workflows/` | — |

**Not required to pass P0:** entitlement *approval*. Phase-1 keyboard, classifier, signal, host-app work **and spike-2** all proceed without it, on the self-serve development capability. Apple's grant gates TestFlight and App Store distribution only. *(Corrected 2026-07-26 — the repo had been treating a distribution gate as a development gate in five places.)*
**If P0 fails:** stop and re-scope. Do not start Phase 1 "in parallel while we wait" on P0.2 or P0.5 — a claims memo or a scope answer arriving late invalidates work already done.

---

## Gate P1 — Phase 1 (the MVP)

### Ship-blockers — cannot be waived

| # | Criterion | Evidence |
|---|---|---|
| P1.1 | The keyboard is **fully functional with Full Access OFF** | Manual walkthrough on device, recorded; typing, autocorrect and globe all work; no feature wall |
| P1.2 | **No raw-text persistence path exists** | Automated assertions in CI: no file write, no `UserDefaults` write, no log line, no network payload contains buffer content. Named test IDs listed in `pre-flight/03-privacy-posture.md` |
| P1.3 | **Bias audit passed** | `classifier/models/bias_audit.json` emitted by the run (not transcribed), naming the model content hash. Gate is **two-sided**: max/min register disparity <1.3× **in either direction**, and minimal-pair spread <0.10. **Status 2026-07-26: FAILING at 4.29× and 0.142.** Register labels must additionally have been reviewed by someone other than their author — they are currently authorial, which lets the audit fail usefully but not pass convincingly (KNOWN-4) |
| P1.4 | **Python↔Swift parity proven** | C6 harness green in CI; identical scores on the full fixture set within a stated tolerance |
| P1.5 | **Memory <30 MB sustained** on a physical iPhone 15 over a 30-minute typing session, **plus a recorded `os_proc_available_memory()` reading** | Instruments trace or `phys_footprint` log committed to `notes/`. *(Was "<50 MB". Corrected 2026-07-26: Apple publishes no keyboard memory cap; evidence spans 40–70 MB and the tightest well-attested figure is 48 MB, so a 50 MB budget is not a budget. R6.)* |
| P1.6 | **Claims gate clean** | Every user-visible string reviewed against `docs/claims-language.md`; zero 🟡/🔴 survive; reviewed after the lawyer memo, not before |

### Functional criteria

| # | Criterion | Evidence |
|---|---|---|
| P1.7 | **A single, explicitly chosen operating point** is met, with its precision/recall/false-nudge triple stated and justified against a named base-rate assumption | `classifier/models/metrics.json` from a training run, on a held-out set of authored (not augmented) examples. **⚠️ The previous criterion — precision ≥0.7 AND neutral false-nudge <10% — is arithmetically unsatisfiable** below a ~24% base rate; the real rate is <2%. It could never be passed and was therefore not a gate. Choose the operating point first (OD-8 / R32), then measure against it |
| P1.8 | End-to-end loop works on device: type → score → nudge → signal reaches the host app | Recorded walkthrough |
| P1.9 | Host app: onboarding, rules CRUD, settings, delete-all | Walkthrough; delete-all verified to actually empty the store |
| P1.10 | Bot explains a real intervention accurately, offline, on device *(if OD-1 keeps it in v1)* | Recorded conversation referencing the rule that fired |
| P1.11 | Shielding applies and **lifts reliably across a multi-hour window**, **and the sub-15-minute path is proven or the minimum is raised to 15 minutes** *(entitlement needed only to ship it, not to test it)* | spike-2 result + an in-app long-window test + a recorded short-duration test against `MonitoringError.intervalTooShort` (KNOWN-6) |
| P1.12 | VoiceOver navigates keyboard, host app and bot surface end to end | Walkthrough per flow |
| P1.13 | Daily battery drain <5% | `notes/battery-results.md`, measured on device |

### Evidence criteria

| # | Criterion | Evidence |
|---|---|---|
| P1.14 | ≥5 real beta users (excluding the founder) used it for ≥2 weeks | TestFlight metrics + written feedback from each |
| P1.15 | Full Access enable rate recorded | Instrumented number. **<40% triggers an onboarding redesign, not a gate waiver** |
| P1.16 | False-nudge rate in real use is tolerable to real users | Per-user feedback, not aggregate telemetry — "tolerable" is a human judgement and must come from humans |
| P1.17 | Internal mock App Review passed | Written walkthrough of Full Access copy, Screen Time justification and the privacy label vs actual behaviour |
| P1.18 | Every cut made under `03-build-plan.md` §5 is written down | A dated entry in `SESSION_PROGRESS.md` per cut |

**If P1 fails:** identify which criterion, and either fix it or take the next cut in the documented cut order. Do not renegotiate the criterion.

---

## Gate P2 — Phase 2

| # | Criterion | Evidence |
|---|---|---|
| P2.1 | Everything cut from Phase 1 is either delivered or formally moved out of v1 | Written decision per item |
| P2.2 | Insights show a pattern a user can act on | ≥3 beta users can describe something they learned about themselves |
| P2.3 | Classifier v2 retrained on consented data; precision improved over v1 with the bias audit still passing | Metrics artefact + refreshed `notes/bias-audit.md` |
| P2.4 | Consent basis for any beta-derived training data is documented and auditable | Consent copy + a record of what was and was not collected |
| P2.5 | Advanced rules are configurable without a support conversation | ≥3 beta users build a multi-condition rule unaided |
| P2.6 | No regression: P1.1–P1.6 still pass | CI green + a re-run of the device checks |

---

## Gate P3 — Phase 3 (Android) — only if OD-4 selects it

| # | Criterion | Evidence |
|---|---|---|
| P3.1 | Feature parity on a Pixel and a mid-range Samsung | Walkthrough on both |
| P3.2 | The same model artefact runs on both platforms with equivalent scores | Cross-platform parity harness, extending C6 |
| P3.3 | Accessibility-service justification survives an internal pre-submission review | Written review against current Play policy |
| P3.4 | Privacy posture holds on Android — no raw text at rest, no raw text off device | Android equivalents of the P1.2 assertions in CI |
| P3.5 | Overlay pause screen works without being classifiable as an obstruction pattern | Walkthrough + policy check |

---

## Gate P4 — Launch

| # | Criterion | Evidence |
|---|---|---|
| P4.1 | Counsel has signed off on every public claim | Dated sign-off referencing the final copy, not a draft |
| P4.2 | External privacy/security review completed and findings closed or accepted in writing | Report + a disposition per finding |
| P4.3 | Privacy label matches measured behaviour | Side-by-side of the label against the CI egress test |
| P4.4 | ≥50 beta users with a retention signal | Retention curve, and a stated threshold decided **before** looking at it |
| P4.5 | Support path exists for a user in distress who contacts us | Written policy and a real response template — an emotion-adjacent product will receive these messages |
| P4.6 | Rollback plan for a bad release | Written procedure: how a shipped classifier that misfires gets disabled without an App Store round-trip |
| P4.7 | All P1 ship-blockers re-verified on the release build | Fresh evidence against the actual submitted binary |

---

## Recording a gate

Append to `SESSION_PROGRESS.md`:

```
## 2026-MM-DD — Gate P<n>: PASSED / FAILED
Decided by: <name>
Evidence: <links to the artefacts>
Criteria not met: <list, with the decision taken for each>
Cuts taken: <list, with the reason>
```

A gate with no recorded failures and no recorded cuts is a gate that was not actually run.
