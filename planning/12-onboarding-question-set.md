# Aura — Onboarding Question Set (personalisation)

**Status:** DRAFT for founder edit. Written 2026-07-26. Listed as a to-do in three archived plans ("define user self-understanding onboarding questions / termdraw flow") and never written.
**Purpose:** the scope doc says personalisation is the product (`00-v1-scope.md` §A intro, §G). Personalisation needs input. These are the questions that produce it.

---

## 1. Design rules (why the questions look like this)

1. **Every answer must change a behaviour.** If an answer doesn't set a threshold, seed a rule, or give the bot a specific sentence to use, cut the question. Each one below names what it drives.
2. **Nothing diagnostic.** No question about diagnoses, medication, symptoms, self-harm, or mood severity. Not "how often do you feel angry" — that is a screening instrument and it is off-limits (R2, `00-v1-scope.md` §C). Questions ask about **messages and situations**, which are behaviours the user observes about themselves.
3. **The user's own words are the asset.** Free text beats multiple choice, because the bot quoting the user back to them is the entire mechanic (§A.3). Every free-text answer is stored verbatim as user-authored text and is a legitimate LLM input — unlike anything typed into the keyboard, which never is.
4. **Everything is skippable and everything is editable later.** A skipped question yields a sane default, never a blocked flow. Onboarding target is under two minutes (`07-phase1-tasks.md` A2), so the required core is five questions; the rest are offered afterwards.
5. **Ask at the right moment.** Questions that shape the *first rule* come during onboarding. Questions that shape the *bot's voice* can wait until the first pause, when the user has context for them.
6. **The tone is a competent, calm adult.** Not clinical, not chirpy, not a therapist. Written to the standard in `docs/claims-language.md`.

---

## 2. Core set — asked during onboarding (5 questions, ~90 seconds)

### Q1 · What kind of message do you wish you hadn't sent?
*Free text, one or two sentences. Placeholder: "Long ones, late at night, when I'm arguing with someone."*
→ **Drives:** the first rule's name and the classifier sensitivity starting point. Also the single most useful sentence the bot will ever have — it is the user's own framing of the problem, in their words.
→ **If skipped:** default rule "Heated messages", default sensitivity.

### Q2 · Where does that usually happen?
*Multi-select from installed apps, via the system picker.*
→ **Drives:** the shield app list (`SH1`) and per-app rule scoping.
→ **If skipped:** no apps shielded; nudge-only mode. This is a legitimate way to use Aura and must not feel like a failure state.

### Q3 · When it happens, what would actually help?
*Single select:*
- Just make me stop and take a breath *(nudge only)*
- Lock the app for a bit so I can't keep going *(nudge + shield)*
- Let me talk it through with something before I go back *(nudge + bot)*
- All of it

→ **Drives:** which capabilities are switched on for this user, and therefore which permissions we ask for next. This question is what makes the Full Access and Screen Time prompts feel earned rather than demanded.
→ **If skipped:** nudge only. Escalate later.

### Q4 · How long should the pause be?
*Slider with named stops: 1 min · 5 min · 15 min · 1 hour · "until I turn it off". Shown only if Q3 included locking.*
→ **Drives:** the per-rule shield duration (`SH2`), which scope §A.4 requires to be the user's choice, capped, with critical apps exempt.
→ **Always shown alongside:** "Phone, Messages, Maps and emergency calls always stay available." — non-negotiable copy.
→ **If skipped:** 5 minutes.

### Q5 · What do you want to hear when Aura steps in?
*Free text. Placeholder: "Remind me that I always regret this in the morning."*
→ **Drives:** the reflect-card prompt text (`K3`) and the bot's opening line (`B3`, `B5`). This is the answer that makes the intervention feel like the user's own voice rather than an app scolding them.
→ **If skipped:** the default calm prompt.
→ **Guardrail:** whatever the user writes is shown back verbatim on the card, but the **bot** does not adopt language that would breach the claims gate. If a user writes something self-critical, the bot does not amplify it.

---

## 3. Deepening set — offered after onboarding, or at the first pause

Presented as "a few more questions and Aura gets better at this", never as a required flow.

### Q6 · Who are you usually messaging when it goes wrong?
*Chips: a partner · family · a friend · a colleague · an ex · a group chat · someone online.*
→ **Drives:** context for the bot; potential per-recipient rules in Phase 2. **Store the chip, never the contact.** Aura does not read the address book.

### Q7 · When is it worst?
*Chips: late at night · early morning · after drinking · when tired · when stressed about work · no pattern.*
→ **Drives:** time-window rule suggestions (Phase 2) and the sensitivity modulation window.
→ Note "after drinking" is a *user-declared context*, not something Aura detects. It seeds a scheduled rule the user turns on themselves.

### Q8 · What does "too far" look like for you?
*Free text. Placeholder: "When I start bringing up old stuff" / "When I send five messages in a row."*
→ **Drives:** user-defined trigger rules — the thing scope §A.1 calls out as the differentiator ("the user defines what escalating means for *them*"). In v1 this is matched against a small set of supported patterns (length, repetition, the classifier score); the free text is also carried into the bot's context so the explanation uses the user's own definition.

### Q9 · What are you trying to protect?
*Free text. Placeholder: "My relationship with my sister." / "Not being the person who says the unforgivable thing."*
→ **Drives:** the bot's grounding for `B3`/`B4` — the "why" it reaches for when explaining an intervention, and the thing it can reference weeks later. This is the highest-value question in the set and the one most likely to feel intrusive, which is why it comes last and is entirely optional.

### Q10 · How should Aura talk to you?
*Single select: Direct · Gentle · Dry · Minimal (as few words as possible).*
→ **Drives:** bot tone (`B5`).
→ **If skipped:** Direct.

---

## 4. Questions deliberately NOT asked

| Not asked | Why |
|---|---|
| Anything about diagnosis, medication, or treatment | Medical-device and claims exposure (R2). Aura is not allowed to know this and does not need to |
| Mood or symptom severity scales (PHQ-9, GAD-7 or similar) | These are clinical screening instruments. Using one makes Aura a screening tool |
| Age beyond the 18+ gate | Data minimisation |
| Gender, ethnicity, or dialect | Tempting for bias work, but collecting protected characteristics from users to tune a classifier is a much larger consent and governance problem than it solves. **Bias is addressed in the training set and the audit (C3), not by profiling users** |
| Contacts, relationship names, or anything identifying a third party | The other person in the conversation never consented to anything |
| "How often do you regret messages?" as a number | Invites a self-assessment the user cannot make accurately, and the answer would change nothing |

---

## 5. Storage and privacy

- Every answer is **user-authored text or a user-made selection**. It is stored in the host app's own store and is a legitimate input to the on-device LLM — this is the category distinction that makes the bot possible at all (`pre-flight/03-privacy-posture.md`).
- **None of it is ever transmitted.** Not in telemetry, not in crash reports, not in aggregate stats.
- All of it is visible, editable and deletable from Settings (`A4`), and delete-all removes it.
- It falls under R21 (data at rest): Q1, Q5, Q8 and Q9 are the most sensitive strings the app will ever hold, and they must be protected accordingly.

---

## 6. Open for the founder

1. **Q9 placement.** It is the best question and the most confronting. Onboarding, first pause, or day three?
2. **Q8 fidelity.** Free-text trigger definitions imply a matching capability v1 may not have. Does v1 honour them literally (needs a rules DSL), or use them only as bot context (cheap, and probably enough)? **Recommend: bot context only in v1.**
3. **Q5 guardrail.** How far does Aura go in refusing to repeat something self-critical the user wrote about themselves? There is a real tension between "your words" and "not making it worse".
4. **The termdraw / orb visual flow** referenced in the archived plans — this document specifies the *content*; the presentation is still undesigned (`docs/onboarding-screen-visual-design.md` is a sketch, and the visual treatment is a Phase-4 item).
