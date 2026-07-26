# Terms of Service — DRAFT

> ## ⚠️ DRAFT REQUIRING COUNSEL REVIEW — NOT LEGAL ADVICE
>
> **I am not a lawyer. This is not legal advice.** This document is a structured first draft written
> to save billable hours, not to be published. It has **not** been reviewed by an attorney and
> **must not be shipped** until counsel has reviewed and revised it.
>
> Specific items counsel must resolve before publication are marked **[COUNSEL]** inline and are
> collected in `pre-flight/02-fda-lawyer-consult-briefing.md`.
>
> Placeholders in `{{BRACES}}` must be filled before publication.
>
> **Drafted:** 26 July 2026 · **Status:** unreviewed draft · **Version:** 0.1-draft

---

**Aura Terms of Service**

**Last updated:** {{DATE}}
**Effective:** {{DATE}}

These Terms of Service ("Terms") are a contract between you and {{LEGAL_ENTITY_NAME}}
("Aura", "we", "us"), {{ENTITY_TYPE, e.g. a Delaware limited liability company}}, governing your use
of the Aura iOS application, the Aura keyboard extension, and any related services (together, the
"App").

**By downloading, installing, or using the App, you agree to these Terms.** If you do not agree,
do not install or use the App.

---

## 1. Aura is not a medical device, and not a substitute for care

**Read this section carefully. It is the most important part of these Terms.**

- Aura is a **general wellness and self-reflection tool**. It is intended to support general
  well-being and healthy habits around digital communication.
- **Aura is not a medical device.** It does not diagnose, treat, cure, mitigate, or prevent any
  disease or medical condition, and it is not intended to.
- **Aura does not provide medical, psychological, psychiatric, therapeutic, counselling, or clinical
  advice**, and no part of the App creates a clinician–patient, therapist–client, or professional
  relationship of any kind.
- **Aura is not a crisis service.** It does not monitor for, detect, or respond to emergencies,
  self-harm, or suicidal ideation. **If you are in crisis or think you may harm yourself or someone
  else, stop using the App and contact emergency services or a crisis line immediately.**
  In the United States, call or text **988** (Suicide & Crisis Lifeline). Outside the United States,
  contact your local emergency number. {{LOCALIZE PER STOREFRONT}}
- Aura's suggestions are **automated, imperfect, and general**. Do not rely on them for any decision
  that matters to your health, safety, finances, legal position, or relationships.
- **Never delay, disregard, or discontinue professional advice or treatment because of anything Aura
  says or does.**

**[COUNSEL]** Confirm this section's framing does not itself create a health claim or an assumption
of a duty of care, and confirm whether including crisis-line numbers helps (user safety, and it is
the right thing to do) or hurts (arguably signals that the product anticipates crisis users). See
`pre-flight/02` Q13.

## 2. Eligibility — 18+

- The App is for people **aged 18 or older**. By using it you represent that you are at least 18.
- The App is not directed to children, and we do not knowingly collect personal information from
  anyone under 18. If we learn that a user is under 18, we will terminate access.
- Note that the App's App Store age rating is a separate mechanism from this contractual
  requirement; both apply.

**[COUNSEL]** Is 18+ the right line, or does 16+/13+ with parental-consent handling open a market
without meaningfully increasing risk? What is the actual COPPA exposure of an 18+-rated app that a
minor nonetheless installs? See `pre-flight/02` Q9.

## 3. What the App does, in plain terms

You are entitled to an accurate description, so here it is:

1. Aura provides a **keyboard** you can install and use like any other iOS keyboard. This works with
   no special permissions and sends nothing anywhere.
2. If you enable **Allow Full Access** in iOS Settings, the keyboard additionally analyses the text
   you are currently composing, **on your device**, to estimate whether that message is the kind of
   message people often regret sending.
3. If that estimate crosses a threshold **you set**, the keyboard shows you a card suggesting you
   pause.
4. If you grant **Screen Time access** and configure it, the App can temporarily restrict apps
   **you chose in advance**, for a duration **you chose in advance**.
5. The Aura app includes an **AI assistant that runs entirely on your device** and can talk with you
   about the moment. **You are talking to a computer program, not a person.**

## 4. The AI assistant

- The assistant is an **artificial intelligence language model**. It is not a human. It is not a
  professional of any kind.
- Its output is **generated automatically and may be wrong, inappropriate, or nonsensical.** It has
  no understanding of your circumstances beyond what is in front of it.
- Do not treat anything it says as advice. See Section 1.
- We apply filters intended to prevent the assistant from producing medical, diagnostic, or
  crisis-related content, but **no filter is perfect** and we do not warrant that it will always
  succeed.
- You must not attempt to use the assistant to obtain medical, legal, or financial advice, or to
  generate content that is illegal or that harms others.

**[COUNSEL]** Does an explicit statement that the model's output "may be wrong" adequately disclaim
liability for a harmful generated utterance to a distressed user, in the states we ship to? What
else is needed? See `pre-flight/02` Q10 and Q11.

## 5. Your responsibilities

You agree that you will not:

- use the App to break the law or to harm, harass, or deceive anyone;
- use the App on behalf of, or to monitor, another person without their knowledge and consent — the
  App is a self-management tool for the device's own user only;
- deploy the App in a workplace, school, or other institutional setting to monitor employees,
  students, or any other person;
- reverse-engineer, decompile, or extract the models or components of the App except to the extent
  that applicable law expressly permits despite this restriction;
- attempt to defeat, disable, or circumvent the App's safety filters.

**Note on the second and third bullets:** these are not boilerplate. Institutional or employer-imposed
emotion inference is a prohibited practice in the European Union under Article 5(1)(f) of the EU AI
Act, and imposing this App on another person is exactly the use we must prevent.

## 6. Screen Time and app restrictions — read this before enabling

- Aura uses Apple's Screen Time (Family Controls) APIs. Those restrictions are applied by **iOS**,
  not by us.
- **You choose** which apps to restrict, and for how long.
- **You can always remove a restriction**, through the App or through iOS Settings → Screen Time.
  Aura does not and cannot lock you out permanently.
- Aura excludes certain critical apps (including Phone and emergency-calling functionality) from
  restriction by default, and lets you exclude more.
- **You are responsible for your own configuration.** If you restrict an app you later need, that is
  a consequence of the settings you chose. Do not use Aura to restrict any app you may need in an
  emergency.
- We do not guarantee that a restriction will apply, that it will apply on time, or that it will lift
  on time. Screen Time is a platform service with known reliability limitations outside our control.

**[COUNSEL]** What is the realistic liability if a user restricts an app and suffers a harm because
of it (missed message, missed alert)? Is the critical-app exemption list plus this disclaimer
adequate, and should there be a hard cap on restriction duration as a legal matter rather than only a
product matter? See `pre-flight/02` Q12.

## 7. Privacy

Our handling of your information is described in the **Privacy Policy** at {{PRIVACY_POLICY_URL}},
which is incorporated into these Terms. In summary, and as a binding commitment:

- **The text you type is never stored and never leaves your device.**
- Analysis happens **on your device**.
- We do not sell your information and we do not use it for advertising.

## 8. Fees

The App is currently provided **free of charge**. If we introduce paid features in future, we will
say so clearly before you are charged, and purchases will be handled by Apple under Apple's terms.
Nothing in these Terms obliges us to keep any feature free.

## 9. Intellectual property

- We own the App, its design, and its content, except for third-party components.
- We grant you a personal, non-exclusive, non-transferable, revocable licence to use the App on
  Apple-branded devices you own or control, consistent with the App Store Terms of Service.
- The App incorporates third-party open-source components. Their licences and required notices are
  available in the App under Settings → Acknowledgements, and govern those components. Nothing in
  these Terms limits your rights under those licences.
- **You own your content** — the reflections, notes, goals, and rules you write. We claim no rights
  in them. They stay on your device.

## 10. Disclaimers

**THE APP IS PROVIDED "AS IS" AND "AS AVAILABLE", WITHOUT WARRANTIES OF ANY KIND, EXPRESS OR IMPLIED,
INCLUDING WITHOUT LIMITATION IMPLIED WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE,
AND NON-INFRINGEMENT.**

Without limiting the above, we specifically do not warrant that:

- the App will detect any particular message, emotional state, or situation;
- the App will not produce false alarms, or miss messages you go on to regret;
- any restriction will be applied or lifted correctly or on time;
- the AI assistant's output will be accurate, appropriate, or helpful;
- the App will be uninterrupted, error-free, or secure.

**The App's analysis is probabilistic and frequently wrong. It is a prompt to think, nothing more.**

Some jurisdictions do not allow the exclusion of certain warranties; in those jurisdictions, some of
the above may not apply to you, and you may have additional rights.

## 11. Limitation of liability

**TO THE MAXIMUM EXTENT PERMITTED BY LAW, {{LEGAL_ENTITY_NAME}} WILL NOT BE LIABLE FOR ANY INDIRECT,
INCIDENTAL, SPECIAL, CONSEQUENTIAL, EXEMPLARY, OR PUNITIVE DAMAGES, OR FOR ANY LOSS OF PROFITS,
DATA, GOODWILL, OR RELATIONSHIPS, ARISING OUT OF OR RELATING TO YOUR USE OF OR INABILITY TO USE THE
APP, WHETHER BASED ON WARRANTY, CONTRACT, TORT, OR ANY OTHER LEGAL THEORY, AND WHETHER OR NOT WE WERE
ADVISED OF THE POSSIBILITY OF SUCH DAMAGES.**

**OUR TOTAL AGGREGATE LIABILITY FOR ALL CLAIMS RELATING TO THE APP WILL NOT EXCEED THE GREATER OF
(A) THE AMOUNT YOU PAID US FOR THE APP IN THE TWELVE MONTHS BEFORE THE CLAIM, OR (B) {{US$100}}.**

Nothing in these Terms excludes or limits liability that cannot lawfully be excluded or limited,
including liability for death or personal injury caused by negligence, for fraud, or for fraudulent
misrepresentation.

**[COUNSEL] — the hardest question in this document.** A limitation-of-liability clause is
significantly weaker where the plaintiff alleges personal injury and where the defendant marketed an
emotional-wellbeing product to a vulnerable population. Please advise on (a) enforceability across
our target states, (b) whether the assumption-of-risk framing should be strengthened, (c) whether an
arbitration clause and class-action waiver are advisable here or whether they create more
reputational risk than they avert for a trust-first brand, and (d) whether E&O / tech-liability
insurance should be in place before launch. See `pre-flight/02` Q14 and Q15.

## 12. Indemnity

You agree to indemnify and hold harmless {{LEGAL_ENTITY_NAME}} from claims arising out of your
misuse of the App, your violation of these Terms, or your violation of any law or third-party right.

## 13. Termination

You may stop using the App at any time by deleting it. Deleting the App removes the data it stored on
your device. We may suspend or terminate access if you materially breach these Terms or if we
discontinue the App. Sections 1, 9, 10, 11, 12, and 14 survive termination.

## 14. Governing law and disputes

These Terms are governed by the laws of {{STATE}}, {{COUNTRY}}, without regard to conflict-of-laws
rules. **[COUNSEL]** — choice of law, choice of forum, and whether to include arbitration. Note that
consumer-protection statutes in several states (and mandatory consumer protections in the EU and UK)
may override a choice-of-law clause for consumers resident there.

## 15. Apple-specific terms

Required by the Apple Developer Program License Agreement:

- These Terms are between you and {{LEGAL_ENTITY_NAME}} only, **not with Apple**. Apple is not
  responsible for the App or its content.
- Apple has **no obligation** to furnish any maintenance or support for the App.
- If the App fails to conform to any applicable warranty, you may notify Apple, and Apple will refund
  the purchase price (if any). To the maximum extent permitted by law, Apple has no other warranty
  obligation with respect to the App.
- {{LEGAL_ENTITY_NAME}}, not Apple, is responsible for addressing any claims relating to the App,
  including product liability claims, claims that the App fails to conform to legal or regulatory
  requirements, and claims arising under consumer protection or similar legislation.
- {{LEGAL_ENTITY_NAME}}, not Apple, is responsible for the investigation, defence, settlement, and
  discharge of any third-party intellectual-property infringement claim relating to the App.
- You represent that you are not located in a country subject to a U.S. Government embargo or
  designated as a "terrorist supporting" country, and that you are not on any U.S. Government list of
  prohibited or restricted parties.
- **Apple and its subsidiaries are third-party beneficiaries of these Terms** and, upon your
  acceptance, will have the right to enforce these Terms against you.

## 16. Changes

We may update these Terms. If we make a material change, we will notify you in the App before it
takes effect and update the "Last updated" date. Continued use after the effective date means you
accept the revised Terms.

## 17. Contact

{{LEGAL_ENTITY_NAME}}
{{ADDRESS}}
{{SUPPORT_EMAIL}}

---

## Appendix — drafting notes (delete before publication)

**Design decisions embedded above, so counsel can challenge them:**

1. **Section 1 leads.** Normally the medical disclaimer is buried at §12. Putting it first is a
   deliberate choice: it is the section most likely to matter and most likely to be read, and its
   prominence is itself evidence of good faith.
2. **Crisis language is included** despite the scope doc deferring crisis detection
   (`planning/00-v1-scope.md` §B-1). Deferring the *feature* is not a reason to omit the *warning*.
   A user in crisis will use this app; that is foreseeable.
3. **§5's institutional-use prohibition is load-bearing**, not boilerplate — it is the contractual
   backstop for the EU AI Act Art. 5(1)(f) analysis in `docs/compliance/regulatory-landscape.md`.
4. **§4's "you are talking to a computer program" is also load-bearing** — it discharges EU AI Act
   Art. 50(1), which applies from 2 August 2026. But the ToS is not sufficient on its own: Art. 50(5)
   requires the information "at the latest at the time of the first interaction," so **this must also
   appear in the chat UI**, not only here.
5. **No arbitration clause is drafted.** That is a deliberate omission pending counsel's view, not an
   oversight.
6. **No "consult your doctor" language.** See `docs/compliance/app-store-review-readiness.md` §1.4 —
   volunteering it may invite App Review to classify Aura as a medical app under Guideline 1.4.1.
   Counsel should weigh liability benefit against that review risk.

**Open placeholders that block publication:** `LEGAL_ENTITY_NAME`, `ENTITY_TYPE`, `ADDRESS`,
`SUPPORT_EMAIL`, `PRIVACY_POLICY_URL`, `STATE`, `COUNTRY`, `DATE`, liability cap amount, per-storefront
crisis line numbers.
