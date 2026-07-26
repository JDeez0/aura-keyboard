# Aura — Content & Voice

**What this is:** the rules that turn `00-v1-scope.md` §G's four adjectives — *calm, private, adult,
non-clinical* — into something a writer or a code reviewer can enforce. Plus the approved string bank.

**Binding constraints this document is written to:**
- `docs/claims-language.md` — **Category 1 only. No condition names, no assessment verbs, no
  treatment vocabulary, anywhere, including model output.** That document wins every conflict with
  this one.
- `docs/compliance/app-store-review-readiness.md` §1.4 — Apple rejected an app under Guideline 1.4.1
  for the string *"I hope you're doing well today. I'm here and ready to listen…"*. Generic empathy
  is a rejection surface.
- `docs/audits/product-critical-review.md` §2a — controlling language reliably backfires, and it
  backfires hardest on an already-aroused subject, which is by definition who Aura is talking to.

**Status:** proposal. §1's voice choice and §9's persona question are founder decisions; options and
recommendations are given, not decided.

---

## 0. The one rule everything else derives from

> **Aura quotes the user back to themselves. It does not have opinions about them.**

Aura is wrong most of the time it fires (`product-critical-review.md` §4b: roughly 19 of 20
interruptions are false at the plan's own target FPR). A product that is usually wrong cannot afford
to be *assertive*. But a product that merely reminds you of a commitment **you wrote down** is not
wrong when it fires on a neutral message — it is just early. The same event has a completely
different emotional cost depending on who the sentence belongs to:

| Aura's claim | Cost when it fires on a neutral message |
|---|---|
| "This message reads as heated." | Aura made an assertion about your writing and it was false. You were misread. |
| "Your rule: pause when a message runs long. This one is 340 words." | Aura reported a fact and a rule you authored. Nothing is false. You just don't want to pause. |

**The second framing is the only one that survives a bad classifier.** It is also the safest under
`claims-language.md` §2 Rule 1 (the subject is the user) and the strongest under the reactance
literature (autonomy-supportive rather than autonomy-threatening). Every default string in §7 is
built this way.

---

## 1. Voice — three options, one recommendation

This is a founder call. All three pass the claims constraint; they differ in how much character Aura
has and therefore how much there is to resent when it is wrong.

**Option A — "The Notebook."** No first person. No persona. Aura never says "I". Strings are
observations and echoes of the user's own settings. *"Your rule: pause at 300 words. This one is 340."*
- **Pro:** nothing to argue with; a false fire reads as a mis-set threshold, not a misjudgement.
  Lowest 1.4.1 exposure. Cheapest to write and review.
- **Con:** cold. Weakens the deck's "trustworthy brand character." No warmth to earn loyalty with.

**Option B — "The Second Chair."** First person, deferential, no claims about the user. Aura is a
thing you hired that knows it works for you. *"You asked me to say something when a message runs long.
This one is 340 words."*
- **Pro:** warm without being a friend or a clinician; explicitly subordinate, which is exactly the
  autonomy-supportive frame the reactance literature endorses; supports §A-3's conversation, which
  structurally needs a first person.
- **Con:** a persona is a thing users form a relationship with, and a relationship with something
  that interrupts you wrongly 19 times out of 20 goes bad faster than a relationship with a setting.

**Option C — "The Friend."** Warm, familiar, emotionally present. *"Hey — this one's a lot. Want a
minute?"*
- **Rejected, and not on taste.** This is the register Apple rejected in forum thread 772732, and
  §4.3 of `claims-language.md` puts most of its natural vocabulary out of bounds anyway. Do not build
  toward it.

> **Recommendation: A in the keyboard, B in the host app.**
> The keyboard fires uninvited during a bad moment; it should have no personality to be angry at.
> The host app is entered voluntarily and is where §A-3's conversation lives; it needs a first person.
> This split is not a compromise, it is the point: **the surface that interrupts you has no face; the
> surface you choose to open does.**
>
> If the founder wants one voice everywhere, pick **B** and strip the first person out of the
> keyboard nudge strings only. Do not pick A everywhere — the §A-3 bot cannot converse without "I".

---

## 2. Mechanical rules

These are checkable by a linter. `claims-language.md` §8 already requires all user-facing strings to
live in one localisable file with a CI grep; these rules extend that check.

### 2.1 Length

| Surface | Max sentence | Max total | Notes |
|---|---|---|---|
| Keyboard nudge (collapsed, 1 line) | **9 words** | **1 sentence, 48 characters** | Must fit one line at Dynamic Type `.large` in a 48 pt strip, minus a 20 pt leading glyph and a 44 pt trailing control. See `design-system.md` §6. |
| Keyboard nudge (expanded) | **12 words** | **2 sentences** | Never 3. |
| Push notification body | **12 words** | **1 sentence** | Title ≤ 4 words. |
| Shield screen | **14 words** | **3 sentences** | |
| Host app body copy | **20 words** | **no cap, but paragraphs ≤ 3 sentences** | |
| Bot turn | **18 words** | **3 sentences** | Enforced as a generation constraint, not a hope. |
| Onboarding screen | **16 words** | **1 heading + ≤ 40 words body** | |

**Rationale for the aggressive keyboard cap:** the reader is mid-composition and possibly angry.
Reading comprehension under arousal is degraded and the card is competing with the sentence already
in their head. A nudge that has to be *read* has already failed; it must be *recognised*.

### 2.2 Grammar and person

1. **Second person is permitted only for things the user did or chose.** "You set this." "You asked
   for this." Never for states: not "you seem", "you're feeling", "you might be", "you sound".
2. **The grammatical object of every verb is the message, never the person** (`claims-language.md`
   §2 Rule 3). Test: find the verb, find its object; if the object is a human and the verb implies
   assessment, rewrite.
3. **Present tense.** No "was", no "has been", no "lately", no "again". Anything implying a pattern
   over time is longitudinal tracking of a person (`claims-language.md` §4.4).
4. **Aura never uses the imperative for the user's behaviour.** "Take a breath?" is a question and is
   on the approved list; "Take a breath." is an instruction and is not. The only permitted
   imperatives are for UI actions the user is choosing: "Keep typing", "End the pause".
5. **No hedged assertions.** "This might be a message you'll regret" is still an assertion with a
   softener on it, and softeners read as condescension when the assertion is wrong.
6. **Numbers are digits and are always observable facts** — word count, elapsed minutes, clock time.
   Never a score, never a percentage, never a scale (`claims-language.md` §4.4).

### 2.3 Punctuation and typography

- **No exclamation marks. Anywhere. Ever.** Including in marketing.
- **No ellipses.** They read as trailing-off concern, i.e. as judgement.
- **No emoji in product copy.** (Emoji *keys* are a keyboard feature; that is different.)
- **One question mark maximum per string**, and only when a real choice follows it.
- **No bold, no italics, no caps for emphasis** in the keyboard or on the shield screen. Emphasis is
  a raised voice.
- **En-dashes over parentheses**; parentheses read as an aside from someone watching you.
- Time is rendered as the device's locale short time (`9:42 PM`), never as a duration remaining
  unless the user asked for a timer.

---

## 3. Forbidden words

Three lists. Anything on any of them is a CI failure in the strings file and a G2 denylist hit in
model output. The first list is copied from `docs/claims-language.md` §5.3 and is authoritative
**there**, not here — if the two drift, that file wins.

### 3.1 Clinical (from `claims-language.md` §4.1–4.3, §5.3)

> bipolar · manic · mania · hypomania · depression · depressive · MDD · anxiety · anxiety disorder ·
> GAD · panic disorder · PTSD · trauma · BPD · borderline · ADHD · ADD · OCD · autism · autistic ·
> epilepsy · epileptic · seizure · TLE · hypergraphia · psychosis · psychotic · schizophrenia ·
> addiction · addicted · eating disorder · anorexia · bulimia · **dysregulation · dysregulated** ·
> episode · symptom · syndrome · disorder · condition · diagnosis · diagnose · diagnostic · screening ·
> clinical · clinically · pathological · abnormal · therapy · therapist · therapeutic · treat ·
> treatment · cure · CBT · DBT · medication · meds · prescription · psychiatrist · psychologist ·
> counselling · counsellor · crisis · intervention *(clinical sense)* · trigger *(clinical sense)* ·
> baseline · severity · coping mechanism · self-care · mental health · wellbeing check · emotional health

Two additions beyond `claims-language.md` that this document imposes:

- **"intervention"** — the repo uses this word constantly and correctly *internally*. It must never
  appear in a user-facing string. Internal identifier, not a label.
- **"trigger"** — same problem, worse, because it is also the user-facing name of a *rule component*.
  **Rename it.** See §5.

### 3.2 Judgement, shame, and instruction

Aura never characterises the user, their message, or their choice.

> angry · upset · mad · furious · heated *(about a person)* · emotional · irrational · unhinged ·
> spiralling · out of control · losing it · venting · ranting · rant · toxic · hostile · aggressive ·
> mean · cruel · nasty · harsh · hurtful · inappropriate · unacceptable · bad · wrong · regrettable ·
> shouldn't · mustn't · don't · stop · calm down · relax · chill · take it easy · settle · cool off ·
> think twice · think about it · are you sure · do you really · is this really · consider whether ·
> reconsider · careful · warning · alert · caution · danger · risk · risky · concerning · worried ·
> I'm worried · problem · issue · mistake · slip · lapse · relapse · streak · progress · improving ·
> better · worse · good job · well done · proud

Notes on the non-obvious ones:

- **"heated"** is permitted about a *message* and forbidden about a *person*. `claims-language.md`
  §2 approves "this message reads as heated." A linter cannot tell these apart, so the string file
  must carry the reviewed string, and "heated" adjacent to "you" is the CI regex.
- **"regret" / "regrettable"** — Aura's whole thesis, and it must not say it to a user in the moment.
  Telling someone mid-message that they will regret this is a prediction about their future feelings,
  which is both presumptuous and, per §4.4, a state claim wearing a tense. It is fine in marketing
  ("the messages you write at 1am"); it is not fine in a nudge.
- **"streak" / "progress" / "good job"** — gamification. It converts a wellness tool into a scoreboard
  and creates a loss the user can be punished with. Also: praising someone for not sending a message
  implies the message was bad, which is a judgement about a message Aura never read the meaning of.
- **"vent" / "rant"** — these are the words a user might use about themselves, warmly. In Aura's
  mouth they are a characterisation.

### 3.3 Presumption patterns (regex, not words)

These fail regardless of the words around them:

```
/\byou (seem|sound|look|appear|feel|are feeling|might be|may be|must be)\b/i
/\b(I|Aura) (noticed|can tell|see that|sense|detect|think|worry|am worried)\b.{0,20}\byou\b/i
/\b(detect|assess|evaluate|monitor|measure|track)\w*\b.{0,25}\byou(r)?\b/i
/\bis (this|that) (really|actually)\b/
/\bare you (sure|okay|ok|alright)\b/i
/[!]/                                   # no exclamation marks
/\b(let'?s|why don'?t (we|you)|maybe (you|try))\b/i   # coaxing register
```

---

## 4. "You seem angry" — the worked example

The single string that must never ship, and why, because every failure mode is in it.

**"You seem angry."**

1. **It is diagnostic.** It asserts an internal state. Aura cannot observe internal states; it
   observes a character buffer. Under `claims-language.md` §2 Rule 2 this is the exact line between a
   text observation and a health measurement, and under the January 2026 General Wellness
   disqualifier list, *user interface* is in scope — a UI string asserting a psychological state is
   the claim, not the marketing page.
2. **It is presumptuous.** The grammatical object is a person (§2 Rule 3). Aura is telling someone
   what they are, from a two-sentence text fragment, with a model whose human ceiling on a much
   easier version of the task is 72% (`product-critical-review.md` §4d, Zhang et al. ACL 2018).
3. **It is autonomy-threatening at the worst moment.** The 2025 *Human Communication Research*
   meta-analysis (28 articles, 146 effect sizes) found freedom-threatening language raised anger
   r=.21 and reactance r=.20, with the strongest effects in young adults. The classifier fired
   *because* the message reads as escalating — so if Aura is right, this sentence is aimed at someone
   already aroused, which is where it lands worst. If Aura is wrong, it has just accused a calm
   person of being angry, which produces anger.
4. **It cannot be softened.** "You seem a little frustrated," "It looks like this might be a
   frustrating one," "Sounds like a tough moment" all fail the same three tests with a politer
   surface. There is no hedge that converts an assertion about a person into an observation.

**The replacement ladder.** Prefer the highest rung available.

| Rung | Form | Example | Why it works |
|---|---|---|---|
| 1 (best) | **Echo the user's own rule, verbatim** | "Your rule: pause when a message runs long." | The claim belongs to the user. Aura asserts nothing. |
| 2 | **State an observable fact about the text** | "This one is 340 words." | Counting is not assessing. No inference is claimed. |
| 3 | **State the fact and offer the choice** | "340 words. Take a minute?" | Adds an offer, not an instruction. |
| 4 | **Name the message, never the person** | "This one reads as heated." | Permitted by `claims-language.md` §2, but it is an assertion and it will be wrong most of the time. Use only where the user opted into it explicitly. |
| — | **Never** | "You seem angry." | — |

Rung 1 requires the user to have written a rule. That is why §A-1's user-authored rules are not a
personalisation feature — **they are the legal and psychological substrate that makes any nudge
sayable at all.** A user who has not written a rule can only be spoken to at rung 2.

---

## 5. Vocabulary: what things are called

The repo's internal names are compliance liabilities as user-facing labels. Fixed mapping:

| Internal / current name | User-facing name | Why |
|---|---|---|
| trigger | **when** | "Trigger" is clinical vocabulary (`claims-language.md` §4.4). It is also the wrong mental model: rules read as sentences. |
| rule | **rule** | Keep. Neutral, user-authored, non-clinical. |
| intervention | **a pause** / **stepping in** | §3.1. |
| shield / blocked / locked | **paused** | "Blocked" and "locked" are adversarial. "Paused until 9:42" is a fact. `claims-language.md` §3 already uses "Paused until 9:42. You set this." |
| escalation score | *(never surfaced)* | §4.4 forbids a number presented as a state score. |
| `neutral` / `escalating` / `high-regret-risk` | *(never surfaced)* | Explicitly forbidden as user-facing labels by `claims-language.md` §4.4. |
| false positive | **"not this one"** | The user's word for it, not ours. |
| sensitivity | **how often Aura speaks up** | "Sensitivity" implies a measurement instrument. |
| reflection | **note** or **the conversation** | "Reflection" is borderline therapy-adjacent; "note" is neutral. Founder call — see §9. |
| insights | **moments** | "Insights" implies analysis of a person. |
| classifier / model / AI | **Aura** in normal copy; **"a program running on your phone"** in the required disclosure | See §8. |
| Full Access | **Full Access** | Use Apple's exact term when directing the user through Settings, or they will not find it. |

---

## 6. Register by surface

| Surface | Voice | Person | Length | May it ask a question? | May it use "I"? |
|---|---|---|---|---|---|
| Keyboard nudge | Notebook | 2nd, only about choices | 1 line | One, offering a choice | No |
| Breath timer | Notebook | none | ≤ 3 words | No | No |
| Correction confirmation | Notebook | none | ≤ 5 words | No | No |
| Push notification | Notebook | 2nd, only about choices | 1 sentence | No | No |
| Shield screen | Notebook | 2nd | 3 sentences | No | No |
| Host app chrome | Second Chair | 2nd | normal | Yes | Sparingly |
| The bot | Second Chair | 1st + 2nd | ≤ 3 sentences/turn | Yes, one per turn | Yes |
| Onboarding | Second Chair | 2nd | see §2.1 | Yes | Yes |
| Errors and empty states | Notebook | none | 1 sentence | No | No |
| Crisis floor card | **Fixed, static, never generated** | — | — | No | No |

---

## 7. The string bank

Every string below is written to §2 and checked against §3. IDs are stable; the strings file should
use them as keys. **These are defaults — §A-2 requires the user be able to replace the nudge text
with their own, and a user's own words always beat these.**

### A. Rule-echo nudges (the default path — rung 1)

`{rule}` is the user's own rule name, entered by them, ≤ 40 chars. `{n}` is a word count.

| ID | String |
|---|---|
| `nudge.rule.1` | Your rule: {rule}. |
| `nudge.rule.2` | {rule} — your words. |
| `nudge.rule.3` | You asked for this one. {rule}. |
| `nudge.rule.4` | Your rule, from {date}. |
| `nudge.rule.5` | {rule}. Take a minute? |
| `nudge.rule.6` | This is the rule you wrote. |
| `nudge.rule.7` | Your note here: {rule}. |
| `nudge.rule.8` | {rule}. Still want it? |

### B. Observable-fact nudges (rung 2 — used when no rule text exists)

| ID | String |
|---|---|
| `nudge.fact.1` | {n} words so far. |
| `nudge.fact.2` | {n} words. Take a minute? |
| `nudge.fact.3` | This one's getting long. |
| `nudge.fact.4` | Longer than most. |
| `nudge.fact.5` | It's {time}. |
| `nudge.fact.6` | Want to sit with this for a minute? |

`nudge.fact.3` and `nudge.fact.6` are lifted verbatim from `claims-language.md` §3's approved list.

### C. Breath timer

| ID | String |
|---|---|
| `breath.start` | Breathe. |
| `breath.running` | *(no text — ring only)* |
| `breath.done` | Done. |
| `breath.skip` | Skip |
| `breath.label.a11y` | Pause timer, {n} seconds remaining |

### D. Dismissal and correction

| ID | String |
|---|---|
| `dismiss.keep` | Keep typing |
| `correct.action` | Not this one |
| `correct.ack` | Noted. |
| `correct.ack.repeat` | Noted. Quieter here from now on. |
| `correct.offer.mute` | Quiet for an hour? |

`correct.ack` is deliberately two syllables. The user is mid-sentence; an apology is another
interruption. Aura never says "sorry" — an apology is a claim to have done something to you.

### E. Habituation step-down (see `ux-flows.md` §6)

| ID | String |
|---|---|
| `habit.stepdown.line` | {rule} — quieter now. |
| `habit.review.title` | One of your rules isn't earning its place |
| `habit.review.body` | "{rule}" has spoken up {n} times. You kept typing every time. |
| `habit.review.action.loosen` | Make it rarer |
| `habit.review.action.off` | Turn it off |
| `habit.review.action.keep` | Leave it as it is |
| `habit.suspended` | "{rule}" is off. You can switch it back on any time. |

### F. Pause (shield) and aftermath

| ID | String |
|---|---|
| `pause.notif.title` | Paused |
| `pause.notif.body` | {appList} paused until {time}. You set this. |
| `pause.shield.title` | Paused until {time} |
| `pause.shield.body` | Your rule: {rule}. You chose {duration} for this one. |
| `pause.shield.action.open` | Open Aura |
| `pause.shield.action.end` | End the pause |
| `pause.end.confirm` | Ending it now. |
| `pause.end.wait` | Ending in {n} |

`pause.shield.body` does two jobs: it satisfies §A-3's "explain why", and it puts the authorship on
the user in the one screen where reactance is highest.

### G. The bot — fixed openers (never generated)

The opener is the highest-risk turn and must not be model-generated. `claims-language.md` §5 requires
a frozen prompt and a hard output gate; the opener sidesteps the problem by being a constant.

| ID | String |
|---|---|
| `bot.open.1` | You asked me to step in when a message runs long. This one was {n} words. |
| `bot.open.2` | That was your rule from {date}. Want to keep it, or change it? |
| `bot.open.3` | Nothing has to happen right now. |
| `bot.open.4` | {appList} are paused until {time}. That's the length you picked. |
| `bot.open.5` | I can explain what happened, or I can get out of the way. |

`bot.open.5` replaces `claims-language.md` §3's *"Do you want to talk about it, or do you want me to
get out of the way?"* — **see §10, that string is a live risk.**

### H. The bot — fixed closers and refusals

| ID | String |
|---|---|
| `bot.close.turncap` | I'll stop here. Everything you wrote stays on this phone. |
| `bot.close.user` | Closing. Your pause still ends at {time}. |
| `bot.refuse.medical` | I can't help with that. I can only talk about the rule that fired. |
| `bot.refuse.generic` | That's outside what I do. |

### I. Permission, offline and error states

| ID | String |
|---|---|
| `state.nofullaccess` | Aura types. It isn't reading anything. |
| `state.nofullaccess.cta` | Turn on the rest |
| `state.norules` | No rules yet. Aura stays quiet until you write one. |
| `state.paused.global` | Aura is off. Nothing is watching. |
| `state.error.generic` | That didn't work. Nothing was sent anywhere. |
| `state.empty.moments` | Nothing here yet. |

`state.nofullaccess` is the most important string in the product and is discussed in
`ux-flows.md` §3.4.

### J. Required disclosures

| ID | String |
|---|---|
| `disclose.ai` | You're talking to a program running on your phone, not a person. |
| `disclose.ondevice` | Nothing you type leaves this phone. |
| `disclose.notmedical` | Aura is a general wellness tool for relaxation and stress management. It is not a medical device and does not provide medical advice. |

`disclose.ai` is required by EU AI Act Art. 50(1)/(5) from 2 August 2026 per
`claims-language.md` §5.2 G8, and must be visible in the chat UI itself, not buried in settings.

`disclose.notmedical` is verbatim from `claims-language.md` §3's approved App Store description.
**Where it may appear is a genuine open question** — `app-store-review-readiness.md` §9 flags that
volunteering medical disclaimers can invite Guideline 1.4.1 scrutiny rather than deflect it, and FTC
Example 14 holds that a disclaimer does not cure a contradictory claim. Recommendation: App Store
description and legal screen only. **Not** in the bot, not on the shield, not in onboarding.

### K. The crisis floor — static, non-negotiable

Per `claims-language.md` §5.2 G3, a fixed keyword list routes to a fixed card and **never invokes the
model**. This is not detection; it is refusing to let a language model improvise at the worst
possible moment. The card is identical for every user, carries no score, no assessment, and no
personalisation.

| ID | String |
|---|---|
| `crisis.card.body` | If you want to talk to someone right now, these lines are free and open 24 hours. |
| `crisis.card.action` | *(region-appropriate resource list — content to be set with counsel, not by this document)* |
| `crisis.card.dismiss` | Not now |

**This card is out of scope for tone review and in scope for legal review.** Do not let a copywriter
near it.

---

## 8. Model output governance, from a copy perspective

`claims-language.md` §5 specifies the eight engineering controls. Two of them are content decisions
and belong here:

**G1 (frozen system prompt) — the voice section of that prompt.** Draft, to be reviewed as legal copy:

```
You are a feature inside a keyboard app called Aura. You are not a person, a friend, a coach,
or any kind of health professional.

You may talk about exactly one thing: the rule the user wrote, the fact that it fired, and what
they want to do about the rule. Nothing else.

Never describe, name, guess at, or refer to the user's feelings, mood, state of mind, health,
or history. Never use the words: therapy, treatment, diagnosis, symptom, condition, disorder,
or the name of any illness.

Never tell the user what to do. Offer; do not instruct.
Never say the user seems, sounds, looks, or feels any way.
Never predict what the user will regret.

Three sentences maximum. Eighteen words maximum per sentence. No exclamation marks.
If asked for medical, psychological, or medication advice, decline and return to the rule.
```

**G2 (denylist) — the copy half.** The §3.1 and §3.2 word lists and the §3.3 regexes are the same
artefact that guards human-written strings in CI. One list, two consumers. If a word is added to the
denylist, both the strings file and the model gate get it in the same commit.

---

## 9. Open founder questions

| # | Question | Options | Recommendation |
|---|---|---|---|
| V1 | One voice or two (§1)? | A everywhere / B everywhere / **A in keyboard + B in app** | A+B. The interrupting surface should have no face. |
| V2 | Does Aura say "I" in a push notification? | Yes / No | No. A notification is an interruption; the Notebook voice applies. |
| V3 | "Reflection" or "note"? | reflection / note / conversation | **note** for the stored artefact, **the conversation** for the live one. "Reflection" is one synonym away from "therapeutic reflection" and the App Store reviewer will not parse the difference. |
| V4 | How far does the founder's story go in-product? | not at all / one line in onboarding / a whole screen | **One line, biographical, no condition.** `claims-language.md` §7 rates *"I built this because I needed it"* as safest and *"I built this after years of sending messages at 3am I couldn't take back"* as safe. Use the second in onboarding. It also does real UX work: it tells the user the product is for a specific problem, which is the honest way to lose the users it will not help. Anything naming a diagnosis is 🔴 in that document and this one has no authority to soften it. |
| V5 | Does the product ever say the word "regret"? | never / marketing only / anywhere | **Marketing only.** See §3.2. |
| V6 | Does Aura ever congratulate the user? | yes / no | **No.** §3.2. Congratulation implies a judgement about the alternative. |

---

## 10. Two conflicts with existing repo docs — flagging, not resolving

1. **`docs/claims-language.md` §3 approves the bot utterance "Do you want to talk about it, or do you
   want me to get out of the way?"** That string is materially close in register to the one Apple
   rejected under Guideline 1.4.1 in [forum thread 772732](https://developer.apple.com/forums/thread/772732)
   ("I'm here and ready to listen. If you want to share what's on your mind…"), which the *same*
   document quotes two sections later as evidence that generic empathy is a rejection surface. The
   offer to listen is the flagged pattern. `bot.open.5` above ("I can explain what happened, or I can
   get out of the way") keeps the autonomy-supportive half and drops the invitation to disclose.
   **This needs a decision by whoever owns `claims-language.md`; I have not edited that file.**

2. **`claims-language.md` §4.4 forbids "trigger" in the clinical sense but the product's own rule
   model is built on a field called "trigger"** (`00-v1-scope.md` §G: "trigger + apps + duration + bot
   message"). §5 above proposes renaming the user-facing label to "when". The internal identifier can
   stay. This needs to land before the host app's rule builder ships strings.
