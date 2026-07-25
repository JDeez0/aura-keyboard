# Pre-flight 02 — FDA / Healthcare-Lawyer Consult Briefing

**Status:** Schedule a ~1-hour consult with a lawyer familiar with **FDA Software as a Medical Device (SaMD)** and consumer health-app regulation. This is the legal gate that confirms v1 stays in the unregulated "wellness" lane.
**Why before building:** the line between "wellness app" (unregulated) and "medical device" (FDA-regulated, 510(k)/De Novo) is about *claims and functionality*, and getting it wrong is company-ending. Cheapest to settle before code/marketing exists.
**Owner:** Jasper. **Budget:** expect $400–$1,500 for a consult + a memo.

---

## What we need from the consult (the deliverables)

1. **A written opinion** confirming the v1 feature set (below) is **general wellness, not a medical device**, under FDA's "General Wellness: Policy for Low Risk Devices" guidance.
2. **A claims-language guardrail** — a list of words/phrases we can and cannot use in marketing, in-app, and App Store copy (e.g., "helps you pause" ✅ vs "detects mania" ❌).
3. **Red lines for future features** — specifically whether/when "regret-risk / escalation detection from message content" crosses into diagnosis, and the conditions under which suicide/self-harm detection would require regulation (so we know the gate for Phase 5+).
4. **State-level considerations** — e.g., any consumer-health-data laws (CA, WA) beyond HIPAA (note: Aura is likely **not** a HIPAA covered entity, but a lawyer confirms).

---

## Background to give the lawyer — the v1 product (be precise)

**What Aura v1 does (locked scope — `planning/00-v1-scope.md`):**
- An iOS keyboard that, with the user's opt-in (Allow Full Access), runs an on-device **content classifier** that reads the **semantic content** of what's being typed and scores it for **escalation / regret-risk** (3 classes: neutral / escalating / high-regret-risk). This is content understanding, not a diagnosis of any condition. (Message length is a minor contextual modulator of *when* to nudge, not the basis of detection.)
- When the score crosses the user's *self-set* threshold, the keyboard shows a **reflect/pause card** (a breath timer / "This is getting intense — pause for a breath?").
- Optionally, the user pre-selects their own apps to be **temporarily shielded (1–3 min)** via Screen Time during a cooldown.
- A short on-device reflection prompt afterward.
- Communications to the user or an accountability partner carry only **derived signals** (no raw text).

**What Aura v1 explicitly does NOT do:**
- No diagnosis of any condition (bipolar, mania, depression, anxiety, TLE, etc.).
- No suicide / self-harm / crisis detection (dropped — decision #1).
- No treatment recommendations, no medication references, no clinical scoring.
- No clinician-facing diagnostic output.
- The user is always the one who configures thresholds and selects apps.

**Founder context (share with lawyer):** the founder has Temporal Lobe Epilepsy and built this for personal use; the marketing leans on that origin story. We need guidance on how to tell that story **without** implying the app diagnoses or treats TLE or its symptoms.

---

## Specific questions to ask

1. **Wellness classification.** Given the above, is v1 "general wellness, low risk" per FDA guidance? What (if anything) pushes it toward SaMD?
2. **The classifier itself.** Does a regret-risk score (derived from message *content*) that triggers a *user-configured* nudge constitute "diagnosis"? Where is the line? (We believe it doesn't — the user sets the threshold and the output is a reflection nudge, not a condition label — confirm.)
3. **Claims language.** Provide a green/yellow/red word list for: landing page, App Store description, in-app copy, press. Specifically: can we say "helps with emotional self-regulation"? "digital wellbeing"? "notices when you're escalating"? What about referencing the founder's TLE?
4. **Suicide feature (Phase 5+ gate).** Under what conditions (if any) could we add passive crisis-content detection later? What regulatory pathway (De Novo? and at what cost/timeline)? This is so we know the gate, not because we're building it.
5. **Accountability partner / SMS.** When Aura texts a pre-written reminder to an accountability partner, what consent/disclosure is required? Does involving a third party change the regulatory posture?
6. **Data/privacy law.** Beyond HIPAA (likely N/A), what applies: FTC Health Breach Notification Rule? State consumer-health-data laws (CA AB 254/1184 etc., WA My Health My Data)? How does the "we never persist raw text" stance reduce exposure?
7. **App Store / Play posture.** Any regulatory flags in how we describe the app to the stores?
8. **Insurance/E&O.** Should the company carry errors-and-omissions / cyber insurance before launch? Recommended carrier type?

---

## Suggested lawyer profile / how to find one

- Search terms: "FDA SaMD lawyer," "digital health regulatory attorney," "consumer wellness app FDA."
- Firms with digital-health practices (examples, not endorsements; vet yourself): Hyman, Phelps & McNamara; King & Spalding; Hogan Lovells; or a solo/ boutique digital-health attorney (often cheaper, fine for a v1 memo).
- Many offer a fixed-fee "wellness app regulatory memo." Ask for that specifically — it's cheaper than open-ended hourly.
- Alternatively: a digital-health regulatory **consultant** (ex-FDA reviewer) can draft the memo, often more cheaply than a law firm, then a lawyer reviews/signs.

---

## Acceptance criteria

- [ ] Consult scheduled (target: within 2 weeks — not on the critical path, but don't let it drift)
- [ ] Written opinion received: v1 = general wellness
- [ ] Claims-language guardrail (green/yellow/red word list) filed in `docs/claims-guidelines.md`
- [ ] Phase-5 suicide-feature regulatory gate documented
- [ ] Any required policy/consent copy handed to engineering

---

## If the lawyer says v1 crosses into SaMD

This would be a serious finding. Options (in order of preference):
1. **Trim claims/functionality** to get back under the wellness line (cheapest; likely sufficient since our scope is already conservative).
2. **Pivot the wedge** away from anything emotion-adjacent (e.g., pure "typing-friction / take-a-breath" with no emotion signal) — damages the moat but stays unregulated.
3. **Pursue the regulatory pathway** (expensive, slow — 6–18 months; only if the moat truly requires it).

This is exactly why we do this *before* building.
