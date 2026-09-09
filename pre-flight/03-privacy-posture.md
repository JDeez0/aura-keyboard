# Pre-flight 03 — Privacy Posture (the moat)

**Status:** Revised 2026-07-26 after the first privacy & security audit
([`docs/audits/privacy-security-audit.md`](../docs/audits/privacy-security-audit.md),
[`docs/audits/threat-model.md`](../docs/audits/threat-model.md)). The previous version of this document
made claims the code could not support and omitted the two things that matter most — what happens to the
derived signal on disk, and what happens when someone installs Aura on another person's phone. Both are
now addressed here.
**Legal companion:** [`docs/compliance/regulatory-landscape.md`](../docs/compliance/regulatory-landscape.md)
is the reference for the AI Act, GDPR and US state health-privacy analysis; this document carries only the
consequences for engineering and copy.
**Decision basis:** #5 (on-device text, signal-only). Locked, but *narrowed* — see §3.

> **This document is a specification, not an aspiration.** Every claim below must be traceable to a
> mechanism: a CI rule, a test, a protection class, or an absent code path. If a claim here has no
> mechanism, it is marked **[UNENFORCED]** and is not permitted in public copy.

---

## 0. What changed in this revision, and why

| Was | Now | Why |
|---|---|---|
| "Only anonymous, derived signals ever leave the keyboard" — framed as harmless | The derived signal is treated as **sensitive on-device data**, and is being reduced to a 3-level enum | The escalation score is a high-precision function of the typed words, computed with a model that ships in the app bundle. Audit finding **B1**. |
| Cloud pillar: Twilio + crash reporting + opt-in aggregate stats | **v1 has no cloud path of any kind.** Those three move to §6 "Things that are not in v1", each with preconditions | None of the three are in `00-v1-scope.md` §A. Keeping them in the posture made the headline claim false. Audit finding **E1**. |
| Nothing about third parties installing Aura on someone else's phone | §5, ten binding design constraints | This is the most likely way Aura hurts someone. Audit finding **E2**, threat model §4. |
| "Crash logs are scrubbed (Sentry/OTel with PII redaction)" | **No crash-reporting SDK in the keyboard target, ever.** Host app only, or none | An SDK in the keyboard target is a network egress path in the one process that holds raw text. Audit finding **H4**. |
| Inventory table listed only signals + config | Adds reflection transcripts, rules, goal text, and states protection class / backup / retention for each | Those are the most sensitive things Aura stores and they were missing. Audit finding **A1**. |
| "Nothing to breach — no text stored to steal" (risk register R4) | Retracted. There *is* something to steal, and it is health-adjacent | Audit §0. |

---

## 1. The one-sentence posture

**The sentence to use** (revised 2026-08-25 for learned vocabulary — founder-approved carve-out;
"never stores it" was retired because the keyboard now stores single frequent words):

> **Aura reads what you type only on your phone, only in memory, and never uploads it or shows it
> to anyone — including us. Aura has no servers and no account. What it keeps, on your device only:
> a short, coarse record of *when* it noticed you were escalating, the single words you type often
> (so autocorrect learns your vocabulary), and whatever you chose to write in Aura itself. All of
> it can be deleted in one tap.**

**Why the old sentence is retired.** It read *"Only anonymous, derived signals (an escalation score, a
timestamp) ever leave the keyboard — and only to show you your own insights."* Two problems: "anonymous"
is not true of data that sits in your own phone alongside your own messages, and "derived signal" implied
harmlessness that the audit disproved.

**Sentences that must never be used again** (`docs/claims-language.md` should absorb these):

| ❌ Forbidden | Why |
|---|---|
| "Reconstructing your words from these is impossible" (`planning/02-architecture.md` §3.2) | False as written. Audit **B1**. |
| "Nothing to breach" | There is. |
| "Anonymous" applied to on-device data about one identified user | It is not anonymous; it is local. Say "local". |
| "100% secure" / "unhackable" / "military-grade" | Already forbidden by `claims-language.md`; now CI-enforced. |
| "Nothing you type ever leaves your phone" — **used alone, without the qualifier below** | Currently true of the *text*, and the strongest thing Aura can say. But it must be paired with an honest statement about what *is* kept, or it implies "we keep nothing", which is false. |

**The permitted strong form** (revised 2026-08-25 — the old form said "nothing you type is ever
written down, even on your phone", which learned vocabulary makes false):

> **Nothing you type ever leaves your phone. On the phone itself, Aura writes down only two things:
> a coarse note of when it stepped in, and single words you type often, so autocorrect learns your
> vocabulary. Both clear in one tap.**

---

## 2. The four pillars

### 1. No raw-text persistence — anywhere, with ONE narrow carve-out

**Learned vocabulary (added 2026-08-25, founder-approved).** The keyboard persists SINGLE
lower-cased words — never sentences, pairs, or punctuation — that the user typed and kept twice, or
restored by reverting an autocorrection, so autocorrect stops fighting their vocabulary
(`LearnedWords.swift`). Every property is load-bearing and each has a mechanism:

- **Keyboard-sandbox only, never the App Group** — the host never sees typed text; its "Clear
  learned words" button raises a wipe token (`AuraWire.learnedWordsWipeRequestKey`) that the
  keyboard honours on next activation. Mechanism: `LearnedWordsFile.url()` uses the extension's own
  Library directory; a test asserts the store honours wipe tokens exactly once.
- **Admission-gated** (2 kept uses or 1 revert), letters-only 2–24 chars, slur-blocklist screened
  (bundled `lexicon-blocklist.txt`, byte-identical to `scripts/data/` — test-enforced), capacity
  1000 with LRU eviction, no timestamps (a logical tick, so the file does not narrate when words
  were typed — iOS's `dynamic-text.dat` drew forensic attention for exactly that).
- **Excluded from backup, `CompleteUntilFirstUserAuthentication`, never logged, never synced**; the
  keyboard process has no network capability at all (pillar 2).
- **Reversible**: accepting a correction away from a learned word demotes it; "Clear learned words"
  and "Delete everything" both wipe it (§4).
- Fields where assistance is off (password / URL / email / card — `permitsTextAssistance`) never
  feed learning.

**Accepted corrections (added 2026-09-09, extends the learned-vocab carve-out).** The
keyboard also persists the *accepted* side of autocorrect: a `literal → corrected` pair,
both single lower-cased words, where the user kept a correction (typed past it to the next
word with no revert). This is how the system "knows the autocorrect was correct" across
sessions — so a word that was autocorrected stays corrected when the user goes back to edit,
and re-typing the literal converges on the accepted correction (`AcceptedCorrections.swift`).
Every learned-vocabulary property applies identically: keyboard-sandbox-only (same extension
Library dir, host never sees it), device-only and excluded from backup, admission-gated
(two kept corrections to believe), slur-blocklist screened on BOTH words, capacity-capped with
LRU eviction, no timestamps — and reversible: an explicit revert removes the pair so a
rejection is never fought by a stale acceptance. The host's existing "Clear learned words"
wipe token clears this store too.

**Apple on-device intelligence (approved 2026-08-25, [PLANNED — no build does this yet;
this paragraph activates with the Foundation Models judge]).** The keyboard may show the
in-progress draft to APPLE'S ON-DEVICE system model (Foundation Models framework) to judge
whether to interject — the same trust class as the OS spellchecker and supplementary
lexicon, which already see typed text as a matter of course. The inference daemon is
Apple's, runs on the phone, and sends nothing to any network; Apple's framework contract
says on-device requests are not persisted. The keyboard still links no networking
framework (pillar 2 unchanged, PG003 still enforced). Public copy stays: "nothing you
type ever leaves your phone."

Everything below still applies to RUNNING TEXT, which remains never-persisted in any form:

- The keyboard holds typed text in an **in-RAM buffer** only
  (`app-host/keyboards/ios/TextRingBuffer.swift`), bounded at 512 characters.
- The buffer is **zeroised** — every element overwritten with `U+0000` before release — on clear, on
  trim, and in `deinit`. Two documented non-guarantees, stated here because they are real: a grapheme
  cluster longer than 15 UTF-8 bytes is stored out-of-line and cannot be scrubbed, and the `String`
  returned by `snapshot()` is beyond reach once handed to the classifier.
- **iOS has no swap file.** Anonymous memory is never paged to persistent storage; memory pressure is
  handled by Jetsam termination. The buffer therefore cannot reach disk through paging. This is a genuine
  structural guarantee and we are entitled to state it.
- The buffer must be cleared on: keyboard dismissal, the document emptying, the input field changing,
  the host app backgrounding, a memory warning, and a 30-second idle TTL.
  **[PARTIAL — only dismissal is implemented; the rest is required work.]**
- No Core Data, no `UserDefaults`, no Keychain, no file, and no log line ever receives buffer contents.
  Enforced by `scripts/privacy_guard.py` (PG004, PG006) on every PR.
- **A hash of user text is user text.** A digest, a fingerprint, a length series, an encoding, or a score
  is not a safe form of text — it is a lossy form of text. Any of them crossing a boundary is a leak
  until proven otherwise, and the burden of proof is on whoever adds it.
- **No keystroke dynamics. Ever.** Typing speed, inter-key timing, dwell time, rhythm, pressure. This is
  a hard architectural prohibition, not a preference: behavioural typing signals would make Aura a
  *biometric* emotion-recognition system under the EU AI Act rather than a text classifier, and would
  engage Washington MHMD's "other unique biological patterns or characteristics" clause — which carries a
  private right of action. `04-risk-register.md` R7 currently recommends adding typing speed as a
  classifier mitigation; **that recommendation must be withdrawn.** Note that
  `messageLengthSnapshot` sampled every 3 s already *is* a coarse cadence series — bucketing it (§3 item
  5) removes this exposure too. Audit **L6**.

### 2. On-device inference only — for everything

- The fast classifier runs **in the keyboard process**, pure Swift, no runtime dependency.
- The reflection LLM runs **in the host app process**, on-device (MLX / Phi-4-mini).
- **The keyboard extension has no network capability at all.** Not "does not use the network" — links no
  networking framework, references no networking symbol, and embeds no third-party dependency. Verified
  statically on every PR (PG003) and, at release, against the built binary with `otool -L` / `nm -u`.
- **Full Access grants network access to a keyboard; Aura declines it.** This is the single most
  important thing to say in the Full Access onboarding copy, because it is the user's actual fear.

### 3. No cloud. At all. In v1.

This pillar used to be called "signal-only cloud" and listed three services. **In v1 there are none.**

- No analytics. No crash reporting. No SMS. No sync. No accounts. No user identifier of any kind.
- Aura makes exactly one network request in v1, from the **host app only**: downloading the reflection
  model on first launch, over HTTPS, verified against a SHA-256 pinned in the binary. It carries no user
  data and can be skipped (the scripted reflection engine works offline).
  **[If the model is bundled instead, v1 makes zero network requests — prefer this if IPA size allows.]**
- Consequence, and it is the strongest privacy claim in the product: **there is no server to breach, no
  database to leak, and nothing responsive to a subpoena served on us.** We can say that, and mean it.

### 4. User control & transparency

- Full Access and Screen Time authorization are **opt-in**, requested in the host app with honest copy
  that states what the permission technically allows before stating what Aura does with it.
- **One-tap delete of everything.** No confirmation gauntlet, no "are you sure", no account to close.
- **Export** produces a human-readable JSON file — the same file the app actually stores, because the
  store is a plain JSON document precisely so that "here is everything we keep" is demonstrable.
- A plain-language "What Aura keeps" page in-app and on the landing page, generated from the inventory
  table in §4 so the two cannot drift.
- The **"Is Aura yours?"** screen (§5, AB-8) is part of transparency, not an afterthought.

---

## 3. What actually happens to your typing — the honest version

Written to be pasteable into the App Store description and the onboarding screen. Every line is checkable.

1. You type. iOS hands your keyboard the text around the cursor.
   *(Note: this works with or without Full Access — reading the document context is not what Full Access
   gates. Full Access gates the network, the shared container, and the pasteboard. We gate content
   analysis on Full Access anyway, because it is the only opt-in signal the keyboard process can see.)*
2. The text goes into a 512-character buffer in memory. It is not written anywhere.
3. Every few seconds, a small model in the keyboard scores the buffer. The score is a number between 0
   and 1. The text is not sent anywhere to be scored — the model is on your phone.
4. If the score is high enough, the keyboard shows you a card. That is the whole real-time feature.
5. A **coarse level** — calm / elevated / high — is written into a private area shared with the Aura app,
   along with a rounded time. Not the score, not the length, not the text, not which app you were in.
6. When you close the keyboard, the buffer is overwritten with zeros.
7. The Aura app turns those levels into your insights and into the conversation the bot has with you.
8. Nothing in steps 1–7 involves a network connection.

**Item 5 is the change the audit forced.** Today the code emits a full-precision `Double` score, an exact
character count, and a full-precision timestamp, every 3 seconds, unconditionally. That is a
behavioural fingerprint, not a coarse note, and it is what makes the score partially invertible against
the shipped model. See audit **B1/B2/B3**. Until that lands, item 5 above is **[UNENFORCED]** and must
not appear in public copy.

---

## 4. Inventory — everything Aura keeps about a user

**This table is the single source of truth for the App Store privacy label, the in-app "what we keep"
page, and the privacy policy. If the code and this table disagree, the code is wrong.**
CI rule CI-4e fails any PR that changes the signal schema without changing this table.

| Kept? | Item | Where | Protection class | In backups? | Retention | Deletable |
|---|---|---|---|---|---|---|
| ❌ | **Raw typed text** | never written | — | — | RAM only, zeroised | n/a |
| ❌ | Any hash, digest, or fingerprint of typed text | never written | — | — | — | n/a |
| ❌ | Keystroke timings | never written | — | — | — | n/a |
| ❌ | Which app you were typing in (`appBundleID`) | **removed from the signal** | — | — | — | n/a |
| ❌ | Your date of birth (age gate) | used to compute 18+, then discarded | — | — | — | n/a |
| ❌ | Which apps you shielded, in readable form | Apple's opaque `ApplicationToken`s — Aura cannot read them either | — | — | — | n/a |
| ✅ | **Learned vocabulary** — single words typed twice or restored by revert | Keyboard extension sandbox (never App Group) | `CompleteUntilFirstUserAuthentication` | **Excluded** | Until demoted, evicted (cap 1000, LRU), or wiped | "Clear learned words" + "delete everything" |
| ✅ | **Accepted corrections** — single `literal→corrected` word pairs kept twice (the "autocorrect was right" record) | Keyboard extension sandbox (never App Group) | `CompleteUntilFirstUserAuthentication` | **Excluded** | Until reverted, evicted (cap 1000, LRU), or wiped | "Clear learned words" + "delete everything" |
| ✅ | **Escalation level** (3 values) + rounded timestamp + rule id | App Group file | `CompleteUntilFirstUserAuthentication` (extensions must read it while locked) | **Excluded** | Drained by the host app; ring of 64, ≤1 h | via "delete everything" |
| ✅ | **Reflection transcripts** — what you and the bot said | Host app document | `Complete` | **Excluded** | **90 days default**, user-adjustable incl. "keep forever"; hard cap 2 000 entries | per-entry + delete all |
| ✅ | **Your rules and goal text** — written by you, in Aura | Host app document | `Complete` | **Excluded** | Until you delete them | per-rule + delete all |
| ✅ | **Preferences, onboarding state, insights aggregates** | Host app document | `Complete` | **Excluded** | Until you delete them | delete all |
| ✅ | Shield configuration + `ApplicationToken`s | Host app document / shared state | `Complete` / `UntilFirstUserAuth` | **Excluded** | Until changed | delete all |

**Notes that must not be dropped from this table.**

- **"Excluded from backups" is a deliberate trade.** Restore to a new phone and your Aura history is
  gone. For this product that is correct, and it should be said out loud in onboarding: *"Your Aura
  history is not included in iPhone backups. If you get a new phone, you start fresh. We think that is
  the right default for this kind of data."* Offer an explicit opt-in toggle, default off.
  **[UNENFORCED — no `isExcludedFromBackup` call exists in the codebase yet.]**
- **The signal file must use the weaker protection class**, because Screen Time extensions
  (`DeviceActivityMonitor`, `ShieldConfiguration`) are invoked at arbitrary times including while the
  device is locked. That is a real constraint, not laziness. It is also exactly why the signal must be
  coarse: it is the one artefact an After-First-Unlock forensic extraction can reach.
- **The host document should be `Complete`, not `CompleteUnlessOpen`.** `FileStore.swift` currently uses
  `.completeFileProtectionUnlessOpen` for `aura-document.json`, with the justification that the host app
  only reads it unlocked — which is precisely the argument for `.complete`. `UnlessOpen` buys the ability
  to *create* a file while locked, which the host app does not need. Audit finding **A1c**.
- **A count cap is not a retention policy.** `maxReflectionEntries = 2_000` bounds storage but, at a
  handful of interventions a week, permits roughly a decade of history. Add age-based expiry.

---

## 5. Abuse, coercion, and third-party installation

**The question this document never asked before: can someone else set Aura up on your phone to watch or
restrict you?** Today, yes — in about four minutes, with nothing to sideload and nothing to detect.

Aura combines total input visibility, emotional-state inference, and app restriction. That is the
capability set of coercive-control software. The only thing that separates Aura from it is the list
below. Full analysis in [`docs/audits/threat-model.md`](../docs/audits/threat-model.md) §4.

**These ten are binding requirements, not principles. Two of them contradict `00-v1-scope.md` §A-4 and
that document must be amended.**

| # | Constraint |
|---|---|
| **AB-1** | **No secret may ever gate Aura's own controls.** No PIN, password, "strict mode", "parent mode", or accountability lock. Not even one the user sets for themselves — a secret the user can set is a secret an abuser can set. |
| **AB-2** | An unconditional **"End all shields now"** control, ≤2 taps from the first screen, no credential, works offline. A cooling-off *delay* of ≤60 s is permitted. Friction, never authorisation. |
| **AB-3** | **Shield duration hard cap: 24 hours.** `00-v1-scope.md` §A-4 currently says "minutes to days" — amend it. |
| **AB-4** | Critical apps (Phone, Messages, Emergency SOS, Maps, Settings) are **permanently exempt and non-removable**. §A-4 currently makes the list "user-editable", i.e. abuser-editable — amend it. |
| **AB-5** | **Never request `FamilyControls` authorization for `.child`.** `.individual` only. `.child` is the guardian-pairing model and would make third-party control a supported flow. |
| **AB-6** | **No inbound configuration channel, ever.** No partner-set rules, no pairing, no shared account, no remote push. If the accountability partner (§B-7, deferred) ever returns: outbound-only, user-initiated per message, instantly and silently revocable, and the partner never gets read access to anything. |
| **AB-7** | **Conspicuous, never discreet.** Honest name in the keyboard switcher, visible indicator whenever content analysis is on, and no stealth or hide-from-home-screen affordance under any circumstances. |
| **AB-8** | Ship the **"Is Aura yours?"** screen: *"If you did not install Aura yourself, someone else may have set it up on your phone."* One-tap complete removal of all local data, plus a link to a domestic-abuse / stalkerware resource. Launch blocker. |
| **AB-9** | Signal history retention ≤14 days by default; reflections 90 days by default; both auto-pruned. |
| **AB-10** | No export a bystander can trigger silently: biometric re-auth **and** a visible in-app record of every export. The visible record is the real control — re-auth does not stop a passcode holder, but removing covertness does. |

**The self-binding tension, resolved.** Users of commitment devices genuinely want to be unable to undo
their lockout, and every competitor ships a locking PIN. Aura will not. **Friction is legitimate;
authorisation is a weapon.** Delays, breathing exercises, and typed confirmations are fine. A secret is
not. This costs some efficacy and it is the correct trade. Add it to `00-v1-scope.md` §C as an anti-goal.

---

## 6. Things that are NOT in v1 (and the preconditions if they ever return)

The previous version of this document presented these as pillars of the current design. They are not in
`00-v1-scope.md` §A and they are what made the headline claim false.

| Deferred | Precondition before it may be reconsidered |
|---|---|
| **Accountability-partner message** | AB-6 satisfied by design. A written analysis of what the *recipient* learns. **Sent from the user's own phone via `MFMessageComposeViewController` — never from a server, never via Twilio.** That one choice removes the TCPA "maker of the call" exposure, removes the carrier A2P-registration problem (Twilio's own policy forbids consent given on behalf of a third party — which is exactly what "type your friend's number" is), keeps Aura out of GDPR controllership, and preserves the "no servers" claim. It costs one tap, in a product whose thesis is deliberate friction. Payload restricted to a closed set of build-time templates, unit-tested to reject free text, and **unbranded** — no app name, no link. See audit **L8**. |
| **Opt-in aggregate usage stats** | A written answer to: *what does a server holding weekly escalation counts per installation actually enable, and who could compel it?* Default off is not sufficient — the `aggregateStatsOptIn` flag already exists in `Preferences` with no endpoint behind it, which is the right state; it must stay that way until this question is answered. |
| **Crash / error reporting** | Host app only. Never linked into the keyboard target. Symbolicated stack traces only, no breadcrumbs, no local variables, no user identifier, opt-in. Verified by inspecting real captured reports for text fragments before enabling. |
| **Cross-device sync of insights** | Would require a server or CloudKit; both break "no cloud". Not before v2, and only with end-to-end encryption where Aura holds no key. |
| **Teen (13–17) access** | Separate legal gate (`00-v1-scope.md` §B-13). Note that an emotion-inference system used on minors is treated far more severely in every regime reviewed. |

---

## 7. Enforcement — what actually holds this up

A posture that lives only in markdown is a marketing document. These are the mechanisms.

**Already built** (`scripts/privacy_guard.py`, 7 rules, runs on every PR):

| Rule | Catches |
|---|---|
| PG001 | A `String`-ish field added to `AuraSignal` |
| PG002 | `%{public}` / `print()` of a text-derived value |
| PG003 | The keyboard target importing a networking module or analytics SDK |
| PG004 | A `UserDefaults` write that could carry text |
| PG005 | A committed secret |
| PG006 | Raw text written to disk / Core Data / Keychain |

**Known gaps in that guard — these are the priority engineering items**, specified in
[audit §4.1](../docs/audits/privacy-security-audit.md#41-ci-rules--exact-specification):

- PG001 is a **type-shape** check, not an information-content check. It permits `escalationScore: Double`,
  `messageLengthSnapshot: Int`, a full-precision `Date`, and would permit an array of per-feature scores.
  Replace it with an **exact field allowlist plus a schema hash** (CI-1).
- The guard's taint model treats `hash`, `digest`, `score`, and `length` as *taint-clearing*. It therefore
  passes the exact leak in `pre-flight/spike-1-keyboard-read/README.md` — verified by running it. Invert
  that assumption (CI-2c).
- The guard does not scan Swift inside fenced code blocks in markdown, which is where the spike leak lives
  and where contributors are told to copy code from.
- Add: a ban on **any** dynamic argument to `os_log`/`Logger` in the keyboard target (CI-2a); an **import
  allowlist** rather than a denylist (CI-3a); a binary-level `otool`/`nm` check at release (CI-3b); a ban
  on `.child` Screen Time authorization (CI-4b); a shield-duration cap check (CI-4c); and CI-4e, which
  fails any PR that changes the signal schema without changing this document.

**Manual gates, in the release checklist:**

- [ ] Network-egress test: release build on a device behind a logging proxy, ten minutes of typing across
      five apps, **zero** packets attributable to the keyboard process. Result recorded in `notes/`.
- [ ] Crash-report inspection: deliberately crash a build mid-typing, read the `.ips`, confirm no text
      fragments in registers or stack.
- [ ] Sensitive-field test: type a card number, a 2FA code and a search query; confirm no buffering and
      no signal emitted.
- [ ] Backup test: take a local unencrypted backup, unpack it, confirm no Aura file is present.
- [ ] Abuse walkthrough: perform the §5 covert-install attack against a test device and confirm AB-2,
      AB-3, AB-4, AB-8 all behave as specified.
- [ ] `PrivacyInfo.xcprivacy` present in every target; nutrition label matches §4.

**External audit:** yes, but **after** the CI rules and the signal-schema fix land, not before. An audit
of the current design would reproduce the internal audit at ten times the cost. Sequence it as
verification of a fixed design, immediately pre-launch. Budget ~$5–15k, or a pro-bono digital-privacy
reviewer.

**Responsible disclosure:** `SECURITY.md` + `/.well-known/security.txt` at launch, with a safe-harbour
clause and an explicit invitation to falsify the privacy claims. Credit-and-swag programme at v1, cash at
first revenue. See audit §4.3.

**The highest-leverage single action: publish the keyboard extension's source.** It answers the supply
chain, the acquirer, the founder's own future drift, and the Full Access conversion problem
simultaneously — and it is the only version of "auditable" that does not depend on anyone trusting us.
`planning/02-architecture.md` §3.5 already proposes it. Do it.

---

## 8. The "Allow Full Access" counter-narrative

Apple's warning is scary, non-negotiable, and **substantially correct** — Full Access does grant a
keyboard network access. The winning move is not to argue the warning is overblown; it is to agree with
it and then explain what Aura does about it.

**Onboarding flow (host app, before sending the user to Settings):**

1. State the problem the product solves. Keep the origin story neutral pending the claims memo (`02`).
2. **Explain the permission honestly, before defending it:** *"Full Access lets any keyboard send what
   you type over the internet. That is why Apple's warning is worded the way it is, and it is a fair
   warning. Aura's keyboard contains no networking code at all — it cannot make a network request even
   if it wanted to. Here is the source, and here is how to check."*
3. Show the inventory table (§4) as a plain-language "what Aura keeps" screen.
4. *Then* walk to Settings → Full Access, with screenshots.
5. Make the offline keyboard genuinely good (`00-v1-scope.md` §A-0) so users get value first and opt up.

**Copy guardrails** (subject to the lawyer consult `02`, and to `docs/claims-language.md`):

- ✅ "on your phone", "in memory", "never written down", "no servers", "no account", "delete in one tap"
- ✅ Honest about what Full Access technically permits, *first*.
- ❌ "anonymous", "impossible to reconstruct", "nothing to breach", "100% secure", "unhackable"
- ❌ Any absolute claim not backed by a mechanism in §7.
- ❌ Dark patterns. One Continue button, no alert-mirroring (hurdle H1, Apple HIG Privacy).

**An ethical obligation that comes with this narrative:** Aura's onboarding teaches users to enable the
most dangerous permission on iOS. That teaching must be *general* — the copy should leave the user better
at evaluating keyboard permissions, not just more willing to grant this one.

---

## 9. How this posture reduces risk

| Risk (`04-risk-register.md`) | How the posture mitigates | Honest residual |
|---|---|---|
| R4 (keylogger breach) | No servers, no text stored, keyboard has no egress capability | A local emotional-state record still exists and is worth stealing. "Nothing to breach" is retracted. |
| R5 (Full Access conversion) | Honest-first copy + published source is a stronger lever than reassurance | Conversion may still be low; measure it. |
| R2 (medical/SaMD) | Coarse levels, no diagnosis, no condition language | **This is not only an FDA question.** In the EU, MDR qualification ⇒ Class IIa ⇒ notified body ⇒ automatically high-risk under AI Act Art. 6(1). One line of marketing copy decides both. `docs/claims-language.md` is therefore a regulatory control, not a style guide. Audit **L5**. |
| **New — the recipient's non-consent** | Nothing in the posture addresses it, and on-device processing does not help: California's CIPA § 631(a) reaches an *attempt to read the contents* of a communication, with no transmission element. $5,000 per violation, no actual damages required. | Live. Must go to the lawyer consult. Audit **L4**. |
| R9 (App Store rejection) | Data minimisation by design; label matches §4 | Keyboards with Full Access get elevated scrutiny; expect questions. |
| **New — coercive use** | §5 AB-1…AB-10 | A passcode holder can still read on-screen state. Bounded, not eliminated. |
| **New — founder/acquirer drift** | CI rules + no servers + published source | Ultimately a governance question, not a technical one. |

---

## 10. Acceptance criteria

- [ ] This document ratified by the founder
- [ ] `planning/00-v1-scope.md` §A-4 amended for AB-3 and AB-4; §C gains the AB-1 anti-goal
- [ ] `planning/02-architecture.md` §3.2 "reconstruction is impossible" claim retracted
- [ ] `planning/04-risk-register.md` R4 "nothing to breach" retracted; a coercive-use risk added
- [ ] Signal schema reduced to level + rounded timestamp + rule id (audit B1/B2/B3) **before** the host
      app's insights code depends on the current shape
- [ ] `isExcludedFromBackup` applied and verified by the backup test
- [ ] Retention pruners implemented for signals and reflections
- [ ] CI gaps in §7 closed
- [ ] `PrivacyInfo.xcprivacy` written for every target; nutrition label drafted from §4
- [ ] `SECURITY.md` + `security.txt` published
- [ ] "Is Aura yours?" screen (AB-8) implemented — launch blocker
- [ ] **AI Act Art. 50(1) "you are talking to an AI" line added to the reflection chat UI** — applies
      **2 August 2026**, must appear at first interaction, not only in the terms (audit **L1**)
- [ ] Washington MHMD assessed: standalone consumer-health-data privacy policy behind its own distinct
      link, in both the App Store listing and in-app (audit **L3**, `docs/compliance/regulatory-landscape.md` §6.1)
- [ ] `04-risk-register.md` R7's "add typing speed" mitigation withdrawn (audit **L6**)
- [ ] `docs/claims-language.md` reframed as a regulatory control, with no disease names and no
      "detects"/"predicts" applied to a mental state (audit **L5**)
- [ ] Founder + counsel decide whether the buffer keeps `documentContextAfterInput` (audit **L4**)
- [ ] `pre-flight/02` rewritten to ask four questions, not one: FDA/SaMD, CIPA § 631(a), MDR Rule 11 ×
      AI Act Art. 6(1), and ePrivacy Art. 5(3) on-device storage (audit §5)
- [ ] Reviewed by the lawyer consult (`02`), with the EU AI Act question in audit §5 put to them explicitly
- [ ] External audit scheduled, after the above

---

> This posture is the moat. Check every product decision against it: *does this weaken "Aura never sees
> your words"?* And the question this document previously forgot to ask: *could someone use this against
> a person who did not choose it?* If either answer is yes, don't ship it.
