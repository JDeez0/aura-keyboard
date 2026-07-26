# Aura — Beta Recruitment Plan

**Status:** DRAFT — needs the founder to name actual people in §3. Written 2026-07-26.
**Why it exists:** the Phase-1 gate requires ≥5 real users for ≥2 weeks (`10-phase-gates.md` P1.14). Three archived plans listed "create a beta recruitment plan" as a to-do and none wrote one. Testers are a dependency with a lead time (D8) — discovering at the gate that there are none costs a month.

---

## 1. What the beta has to answer

Not "do people like it". Four specific questions, each mapping to a gate criterion:

| Question | Gate criterion | How it is answered |
|---|---|---|
| Does the classifier fire on the right messages, in real life? | P1.16 | Per-nudge feedback: "was this a good moment to interrupt?" — one tap, plus an optional note |
| Will people grant Full Access at all? | P1.15 | Instrumented enable rate + an exit interview with anyone who refused |
| Does the intervention change what they do next? | Product validity | Self-report at the end of week 2: "did Aura stop you sending something at least once?" |
| Does it hurt the phone? | P1.5, P1.13 | Battery and any crash/Jetsam reports |

If the beta cannot answer these, it is dogfooding with extra steps.

---

## 2. Who we need

**8–12 recruited to land 5–7 who actually use it for two weeks.** Assume 30–40% attrition; that is normal for an unpaid beta of an unfinished product, and worse for one that asks for a scary permission.

**Must-haves:**
- **18+** (v1 is 18+ only; no exceptions — an under-18 tester is a COPPA and App Store problem).
- **iPhone**, iOS version at or above the deployment target, willing to install a TestFlight build.
- **Willing to enable Full Access on a keyboard** after a plain-language explanation. This self-selects hard and that is fine — it is the funnel we actually have.
- **Actually sends emotionally charged texts.** A tester who never escalates generates no signal. Screen for this directly (§4).
- **Willing to be interviewed for 20 minutes at the end.** The qualitative read is the point; the telemetry is thin by design.

**Deliberately mixed on:**
- Dialect and regional English — the bias audit is a lab measurement; the beta is the only chance to see whether it holds in the wild. **A beta cohort of seven people who all write like the founder validates nothing about R7 or C3.**
- Age within 18+, gender, and relationship context (the founder's wedge is conflict messaging; group chats and work Slack are different regimes).

**Exclude:**
- Anyone in acute crisis. This is not a clinical tool, it is unfinished, and it may misfire. Say so up front and mean it.
- Anyone who would find a false nudge genuinely distressing rather than annoying.
- Under-18s, including "my little sister would love this".

---

## 3. The list

*Founder: replace these rows with real names. This is the part that cannot be outsourced.*

| # | Name | Relationship | Device | Why them (which question they answer) | Asked? | Status |
|---|---|---|---|---|---|---|
| 1 | *(founder — dogfood, does not count toward the five)* | — | iPhone 15 | Everything, first | — | — |
| 2 | | | | | | |
| 3 | | | | | | |
| 4 | | | | | | |
| 5 | | | | | | |
| 6 | | | | | | |
| 7 | | | | | | |
| 8 | | | | | | |
| 9 | | | | | | |
| 10 | | | | | | |

**Sourcing order — nearest first, because trust is the constraint:**
1. **Personal network.** People who already know the founder will forgive a rough build and will tell the truth in an interview. This is the floor and it is usually enough for 5–7.
2. **The founder's university network (CU Boulder).** iPhone-heavy, 18+, reachable. Note the age-gate discipline: undergrad ≠ under-18, but check.
3. **One or two strangers, late.** A small number of people who do *not* know the founder are worth a lot — they will not politely under-report annoyance. Recruit from a relevant community only with the moderator's permission and an honest, non-clinical pitch.

**Do not** recruit from mental-health support communities. The population overlap is real and the ethics are not: an unfinished, misfiring emotion-adjacent tool aimed at people who are struggling is exactly the thing this product is not allowed to be.

---

## 4. Screening (5 questions, sent before the invite)

1. What iPhone do you have, and are you on the latest iOS?
2. Roughly how many texts do you send on a heavy day?
3. Have you ever sent a message you wished you hadn't? Roughly how recently?
4. Aura's keyboard needs "Allow Full Access" — the same permission any third-party keyboard needs to work fully. Everything it reads stays on your phone; nothing is uploaded. Are you comfortable with that? *(If they hesitate, that is data — record it, and ask what would change their mind.)*
5. Can you commit to two weeks of normal use plus a 20-minute call at the end?

A "no" to 3 means they will generate no signal. A "no" to 5 means they will churn in week one.

---

## 5. Onboarding a tester

1. **A real conversation first**, not a link. Explain in plain words: what it does, what it reads, what it never stores, that it will sometimes be wrong, and that they can uninstall at any moment with no hard feelings.
2. **Written consent** covering: what telemetry is collected (derived signals only — score, rule, timestamp, app bundle ID), that no message content is ever transmitted or stored, that feedback may be quoted anonymously, and how to withdraw and have their data deleted.
3. TestFlight invite + a one-page getting-started.
4. **Set the first rule together** in the first session. A tester who never configures a rule will never see the product.
5. A stated escalation path: how they reach the founder if something breaks, and what to do if the app says something upsetting.

---

## 6. During the two weeks

- **Day 1, day 3, day 7, day 14 check-ins.** Short, human, asynchronous. Silence is the failure signal, not the neutral one.
- **In-app per-nudge feedback**: one tap, good/bad moment, optional note. This is the highest-value data in the beta.
- **Weekly 3-question pulse:** how many nudges felt right, how many felt wrong, anything annoying.
- Log every crash, Jetsam kill, and battery complaint against P1.5 / P1.13.

## 7. Exit interview (20 min, semi-structured)

- Walk me through the last time it nudged you. What were you writing? Was it right?
- Was there a time it should have nudged and didn't?
- Did it ever stop you doing something you'd have regretted? What happened instead?
- What did you tell other people it was?
- What made you nearly delete it?
- Full Access — how did that feel, honestly?

Record the answers verbatim. **"Would you pay for this" is not asked** — v1 is free and the answer would be worthless anyway.

---

## 8. Timing

| When | What |
|---|---|
| Phase 1, week ~8 | Draft the list; have the first conversations. Recruiting is not a gate-week activity |
| Phase 1, week ~12 | Screen and confirm; collect consent |
| First TestFlight build | Onboard 2–3 friendliest testers as a smoke test |
| +1 week | Onboard the rest; the 2-week clock starts |
| +2 weeks | Exit interviews, then the P1 gate |

## 9. If recruitment fails

- **Fewer than 5 committed:** extend the window rather than lowering the bar. A gate passed on three friends is not evidence.
- **Nobody will enable Full Access:** that is a **product** finding, not a recruitment failure, and it is arguably the most important thing the beta could tell us. Escalate it to R11 and redesign onboarding before writing more features.
- **Testers install but never configure a rule:** the onboarding is the problem. Fix it before recruiting more people into the same funnel.
