# Aura — Privacy & Security Audit

**Date:** 2026-07-26 · **Companion:** [`threat-model.md`](threat-model.md) ·
**Revises:** [`pre-flight/03-privacy-posture.md`](../../pre-flight/03-privacy-posture.md)

**Scope.** Source review of `app-host/keyboards/ios/` and `app-host/ios/AuraHost/`, the existing CI guard
`scripts/privacy_guard.py`, and the design in `planning/` and `pre-flight/`, plus primary-source
verification of the Apple-platform and legal claims the design depends on.

**Environment caveat, stated up front.** This audit was performed on Linux. **No Swift in this repo has
been compiled, run, or observed on a device.** Every claim about runtime behaviour is derived from source
reading and Apple documentation, not from execution. Items marked **[VERIFY-ON-DEVICE]** must be confirmed
on an iPhone before launch. Where a Python check *was* executed, the command is shown.

**Moving target.** `app-host/` was under active development by parallel workstreams during this audit.
Findings cite file and line as of 2026-07-26 09:00 MDT. Several findings against the older skeleton were
resolved mid-audit and are recorded as **fixed** rather than deleted, because the *reasoning* that produced
them is still live elsewhere.

---

## 0. Bottom line

> **The claim "nothing you type ever leaves your phone" is defensible about the *text*. It is not
> defensible as a statement about *the product*, because it implies Aura keeps nothing — and Aura keeps a
> psychological-state time series that is currently fine-grained enough to be partially inverted back
> toward the words.**

Four independent reasons the sentence cannot ship as written today:

1. **Something does leave the keyboard and land on disk.** `AuraSignal` carries a full-precision
   `Double` escalation score, an exact character count, and a full-precision timestamp, emitted every
   3 seconds unconditionally. The score is a deterministic function of the typed words computed against a
   model that ships in plaintext inside the app bundle. That is a lossy encoding of the text, not a
   text-free artefact. Findings **B1–B3**.
2. **The reasoning error that produces such leaks is already in the codebase twice, and the CI guard
   built to catch it endorses it.** `pre-flight/spike-1-keyboard-read/README.md` logs a hash of the user's
   typed characters on every keystroke, under a comment asserting it logs "never raw text". Running
   `scripts/privacy_guard.py` against that exact code returns **clean** — because its taint model treats
   `hash`, `digest`, `score`, and `length` as taint-*clearing*. Findings **C1**, **G2** (both reproduced).
3. **The stated posture contradicted the claim.** The previous `pre-flight/03` §3 listed Twilio, crash
   reporting and opt-in aggregate stats as "signal-only cloud" pillars — none of which are in v1 scope.
   Finding **E1** (fixed in this revision).
4. **Two of the strongest controls do not exist.** No `isExcludedFromBackup` call anywhere, so everything
   Aura keeps is swept into iTunes and iCloud backups — and **iCloud Backup is not end-to-end encrypted
   under the default configuration, and UK users cannot turn on the setting that would make it so.** No
   time-based retention anywhere either, so a count cap of 2 000 reflection entries permits roughly a
   decade of history. Findings **F2**, **A1**.

**And one finding that is not about privacy at all, but is the largest risk in this document.** App Store
Guideline 4.4.1 requires a keyboard extension to *"collect user activity only to enhance the functionality
of the user's keyboard extension on the iOS device."* Aura routes a derived signal out of the keyboard to
drive the host app's insights, the reflection bot, and Screen Time shields. Under a strict reading that is
not permitted, and "it never leaves the device" is not a defence because the guideline already says *on
the iOS device*. Nobody in the repo has noticed this. It is not fixable by minimising the signal. Finding
**K1** — treat it as a pre-flight gate alongside the Family Controls entitlement.

**And one more that inverts the repo's central legal assumption.** The project treats on-device processing
as the answer to every regulatory question. It is not the answer to the wiretap question. California's
CIPA § 631(a) reaches an attempt *"to read, or to learn the contents or meaning"* of a communication —
**no transmission element to defeat** — the person being messaged never consented, consent must be prior,
and § 637.2 gives $5,000 per violation with no actual damages required. Finding **L4**. Relatedly,
**L5**: in the EU the SaMD question and the AI Act high-risk question are the *same* question, because
MDR qualification ⇒ Class IIa ⇒ notified body ⇒ automatically high-risk under Art. 6(1). That makes
`docs/claims-language.md` the single most load-bearing regulatory control in the repository.

**What is genuinely good, and should be said.** The two-tier architecture is right. `TextRingBuffer` now
zeroises its storage — a real, unusual discipline. `FileStore` picks data-protection classes deliberately
and documents the trade. `UserAuthoredText` as the only text type in the host app is an excellent idea.
The host store is a plain JSON document *specifically* so "here is everything we keep" is demonstrable —
that is privacy engineering, not privacy marketing. `scripts/privacy_guard.py` is 1 091 lines of real
enforcement where most projects have a wiki page. And "we have no servers, so there is nothing to
subpoena" is a claim almost nobody in this market can make.

**What would make the claim true:** §6.

### Findings at a glance

| ID | Sev | Finding | Status |
|---|---|---|---|
| **K1** | Critical | App Store Guideline 4.4.1 — *"collect user activity only to enhance the functionality of the user's keyboard extension"* — may prohibit routing the signal to the host app at all. Never noticed in the repo. Not a privacy problem; a product-existence problem | Open |
| **B1** | Critical | `escalationScore: Double` is an invertible function of typed words, sampled over nested prefixes, against a model shipped in plaintext | Open |
| **A1** | High | No backup exclusion, no time-based retention, no re-auth gate on the reflection history | Open |
| **C1** | High | Spike code logs a per-keystroke hash of typed characters; the guard passes it | Open |
| **F2** | High | Nothing is excluded from backup; the App Group container leaves the device via iCloud/iTunes | Open |
| **G2** | High | `privacy_guard.py` treats `hash`/`digest`/`score`/`length` as taint-clearing, and PG001 checks type shape rather than information content | Open |
| **B2** | High | A signal is written every 3 s regardless of score — a continuous typing-cadence record | Open |
| **D1** | High | No sensitive-field exclusion: card numbers, one-time codes and search queries are buffered and scored | Open |
| **E2** | High | No abuse/coercion analysis existed anywhere in the repo | Addressed by threat model §4; scope amendments still required |
| **H4** | High | Planned crash-reporting SDK in the keyboard target would be an egress path in the one process holding raw text | Open (design) |
| **L1** | Medium | EU AI Act: Aura is **not** an emotion recognition system (text, not biometrics) — but Art. 50(1)'s AI-disclosure duty applies **2 August 2026**, and one planned feature would reverse the whole analysis | Open |
| **L2** | Medium | GDPR controllership probably does not attach on-device — but the household exemption does not protect Aura, and ePrivacy Art. 5(3) applies to terminal-equipment storage regardless of whether data leaves | Open |
| **L3** | High | Washington MHMD is ~70% likely to apply: "collect" is defined to include **infer** and **derive**, with a private right of action and a standalone-policy requirement | Open |
| **L4** | High | CIPA § 631(a) has **no transmission element** — "it never leaves the device" is not a defence. $5,000/violation, no actual damages. The recipient never consented | Open |
| **L5** | High | MDR qualification and AI Act high-risk status are one decision: Class IIa ⇒ notified body ⇒ automatically high-risk. `claims-language.md` is therefore a regulatory control, not marketing | Open |
| **L6** | High | `04-risk-register.md` R7 recommends adding **typing-speed** signals — which would make Aura a biometric emotion-recognition system and trigger Washington MHMD's biometric clause | Open |
| **L7** | Medium | FTC Health Breach Notification Rule does not reach Aura; FTC Act §5 representational risk does, and burying the disclosure in a privacy policy is itself a theory | Open |
| **L8** | Medium | The Twilio accountability-partner design fails Twilio's own consent policy; sending from the user's phone fixes TCPA, carrier vetting and GDPR controllership at once | Deferred |
| **B3** | Medium | Full-precision timestamps join trivially against on-device message databases | Open |
| **E1** | Medium | Posture contradicted the scope and the marketing claim | Fixed in `pre-flight/03` |
| **F1** | Medium | App Group protection class is the weak one — correctly, but that makes the coarseness of the signal load-bearing | Open (by design) |
| **F3** | Medium | No `PrivacyInfo.xcprivacy`, no declared required-reason APIs — mandatory since 1 May 2024, and the extension needs its own | Open |
| **F4** | Medium | Codebase asserts a keyboard has no App Group access without Full Access; Apple's current docs say **reading is permitted**. Changes the consent model and the review argument | Open (correction) |
| **K3** | Medium | `RequestsOpenAccess` is unavoidable, but its justification must be narrowed and written down for review | Open |
| **H3** | Medium | Uncoordinated cross-process read-modify-write on App Group `UserDefaults` | Open |
| **H7** | Medium | `auraDiag` is an unconstrained `%{public}@` log sink taking an arbitrary `String` | Open — the guard flags it |
| **A1c** | Medium | Host document uses `.completeUnlessOpen` where `.complete` is available and stronger | Open |
| **D2** | Low | Buffer not cleared on memory warning, trait change, or idle TTL | Largely fixed |
| **C2** | Low | Residual unscrubbable text copies; short typed strings are tagged pointers and appear in crash-report registers | Largely fixed |
| **K2** | Low | Nutrition label correctly requires **no** declaration for on-device-only data — but a crash SDK would force declaring "Emails or Text Messages" | Open |
| **H5** | Low | Model download has no integrity pin | Open |
| **H2** | — | Non-deterministic classification via `shuffled()` | **Fixed** during the audit |
| **C3** | — | Ring-buffer memory never zeroed | **Fixed** during the audit |
| **H1** | — | `AuraSignal` declared twice in the keyboard module (build break) | **Fixed** during the audit |

Severity: **Critical** = would end the company or seriously harm a user · **High** = breaks the core
promise or creates real legal exposure · **Medium** = meaningful weakening · **Low** = hygiene.

---

## 1. Data-flow trace: every path a character can take

```
 keypress in any app
   │
   │  Reading the document context does NOT require Full Access. Full Access gates
   │  the network, the shared container, the pasteboard, haptics and clicks.
   │  (FullAccessGate.swift:12-40, citing Apple's App Extension Programming Guide.)
   │  Secure fields (isSecureTextEntry) swap to the system keyboard — never seen.  ✅
   ▼
 textDidChange → syncFromDocument()             [AuraKeyboardController.swift:385]
   │   guard capabilities.performsContentAnalysis  ← Full Access: a POLICY gate (see F4)
   │   buffer.replace(with: before + after)      ← the WHOLE document window, not just
   │                                                what the user typed: pasted text,
   │                                                quoted replies, pre-filled drafts (T11)
   │   ✗ no trait check gates the buffer                                               → D1
   │     (ProxyTraits.keyboardType IS read 130 lines earlier — to draw an `@` key)
   ▼
 TextRingBuffer                                 [TextRingBuffer.swift]
   │   [Character], ≤512, NSLock, synchronous clear(), ZEROISED on trim/clear/deinit   ✅
   │   • iOS has no swap file → never paged to disk                                    ✅
   │   • cleared on viewWillDisappear, viewDidDisappear, and empty document            ✅
   │   • snapshot() hands out a String that cannot be scrubbed  (documented)           → C2
   │   • not cleared on memory warning / trait change / idle TTL                       → D2
   ▼
 sampleOnce() every 3.0 s
   ▼
 AuraClassifier.score(text:)                    [AuraClassifier.swift]
   │   deterministic; model = nb_v0.json, 268 KB, plaintext bundle resource,
   │   vocab_size 6723, per-class log-likelihoods                                      → B1
   │   auraDiag(_:) → os_log("%{public}@", …, message)  — unconstrained sink           → H7
   ▼
 AuraSignal                                     [SignalEmitter.swift:25-60]
   │   schemaVersion: Int
   │   timestamp: Date            ← full precision                                     → B3
   │   escalationScore: Double    ← 64-bit real, content-derived                       → B1
   │   ruleID: String             ← closed set in practice; unenforced
   │   messageLengthSnapshot: Int ← typing-cadence series                              → B2
   │   appBundleID: String?       ← nil today; must stay nil / be removed              → B3
   ▼
 SignalEmitter.emit → batched (8) → flush → UserDefaults(suiteName:)   [SignalEmitter.swift:144]
   │   ring of 64; requires Full Access (correctly gated via isEnabled)                ✅
   │   read-modify-write across processes, uncoordinated                               → H3
   │   emitted on EVERY sample including score 0.0                                     → B2
   ▼
 ~/Library/Group Containers/group.com.jasper.aura/Library/Preferences/…plist  ***ON DISK***
   │   protection class: default = CompleteUntilFirstUserAuthentication                → F1
   │   INCLUDED IN BACKUP — no exclusion anywhere in the codebase                      → F2
   ▼
 Host app  [AuraHost/Core/…]
   │   AppGroupFileStore: deliberate protection classes                                ✅
   │   aura-document.json → .completeUnlessOpen                                        → A1c
   │   ReflectionEntry.digest: SignalDigest { peakScore: Double, messageLengthAtPeak: Int,
   │        hourOfDay: Int }  ← hourOfDay instead of a timestamp is a good choice ✅,
   │        but peakScore persists the full real-valued score permanently              → B1
   │   ReflectionEntry.transcript: [UserAuthoredText]  ← the user's own prose, durable  → A1
   │   maxReflectionEntries = 2_000 — a COUNT cap, not a retention policy              → A1
   │   no isExcludedFromBackup, no LAContext gate, no age-based prune                  → A1, F2

 Parallel paths not drawn in any repo document:
   os_log → unified logging → sysdiagnose / Console / device analytics                 → C1, H7
   crash  → .ips report → Apple analytics                                              → C2
   backup → iTunes / iCloud → Apple, and anyone with legal process                     → F2
```

---

## 2. Findings

### A — Durable storage

#### A1 · **High** · No backup exclusion, no time-based retention, no re-auth on the most sensitive data

The host-app persistence layer is otherwise well built. Three specific gaps, all verified by grep across
`app-host/ios/` on 2026-07-26 (`isExcludedFromBackup`, `LAContext`, `retention|prune|purge` → **zero
matches**):

**A1a — nothing is excluded from backup.** `AppGroupFileStore.write` (`FileStore.swift:97`) writes
`aura-document.json` — containing reflection transcripts, the user's rules and goal text, and preferences
— into the App Group container with no backup exclusion. See **F2** for the consequence.

**A1b — a count cap is not a retention policy.** `AuraDocument.maxReflectionEntries = 2_000`
(`AuraDocument.swift:210`), with the comment *"bounded storage is part of the privacy posture."* Bounded,
yes; short-lived, no. At the intervention rate this product expects — a handful a week — 2 000 entries is
roughly ten years of a person's most difficult moments. Add age-based expiry with a **90-day default**,
user-adjustable including "keep forever", plus a 14-day default for raw signals.

**A1c — the host document should be `.complete`.** `StoreFile.writingOptions` (`FileStore.swift:39`)
selects `.completeFileProtectionUnlessOpen` for `aura-document.json`, justified as *"the host app is only
ever reading them with the device unlocked."* That justification is precisely the argument for Class A
(`.complete`). Class B (`UnlessOpen`) exists so a process can *create and keep writing* a file while the
device is locked; the host app never needs that. The `.completeUntilFirstUserAuthentication` choice for
`sharedState` and `keyboardConfig` **is** correct and well reasoned — Screen Time extensions genuinely
run while locked. Change only the document.

**A1d — no re-authentication gate.** Nothing requires biometric or passcode confirmation before the
reflection history is displayed, and nothing suppresses the App Switcher snapshot of that screen.

**Exploit narrative.** Eight months post-launch, the phone is unlocked on a table. Anyone who picks it up
reads a chronological account, in the user's own words, of every time they nearly sent something they
regretted. No exploit required — nobody specified a gate. If instead the phone is restored from a backup
onto a second device, the same history arrives there.

**Resolution.** `isExcludedFromBackup` on the container and every Aura file; age-based pruners;
`.complete` on the document; `LAContext.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics)` before
the history view, with a short grace period; blur the view in `sceneWillResignActive`. Threat model §7 has
the full proposed retention table, now mirrored in `pre-flight/03` §4.

---

### B — The derived signal is not harmless

#### B1 · **Critical** · `escalationScore` is an invertible function of the words, against a public model

**Evidence.**
- The model ships as a plaintext bundle resource: `app-host/keyboards/ios/nb_v0.json`, 268 725 bytes,
  `vocab_size: 6723`, with per-class log-likelihoods (`fll`: 2 511 / 2 844 / 3 185 entries) and per-class
  OOV fallbacks (`default_ll`, which differ per class and therefore do **not** cancel in the softmax).
  Verified by reading the file. Anyone can read it; App Store IPAs are trivially obtainable.
- `AuraSignal.escalationScore: Double` (`SignalEmitter.swift:35`) is emitted at full 64-bit precision and
  JSON-encoded at ~17 significant digits.
- Sampling is every 3 seconds on a growing buffer, so successive samples score **nested prefixes of the
  same message** until the 512-character cap is reached.
- `ReflectionEntry.digest.peakScore: Double` (`ReflectionEntry.swift`) persists the real-valued score
  **permanently**, for up to 2 000 entries.

**The attack.** An adversary holding the signal ring or the reflection journal has a sequence of scores
over nested prefixes. Inverting score → class posterior is closed-form (the weighting is
`{0, 0.6, 1.0}` scaled by `0.7 + 0.3·confidence`). The difference between consecutive posteriors is the
summed log-likelihood contribution of the features added in that window — typically one to five words,
i.e. a handful of n-grams. Recovering *which* features those were is subset selection over a
6 723-entry dictionary of known contribution vectors, massively over-constrained by feature co-occurrence
structure (a word unigram implies its bigrams and character n-grams) and by an English language model.
The differing per-class `default_ll` values add a further equation per step by leaking the count of
out-of-vocabulary tokens.

**What this yields.** Not clean transcripts. It yields **which of the model's emotionally loaded
vocabulary items the user typed, and when** — which is the sensitive part. The model exists precisely
because its high-weight features are the charged words.

**Why the repo believes otherwise.** `planning/02-architecture.md` §3.2: *"Reconstructing the user's words
from these is impossible."* `planning/archive/00-reconciliation-iotone.md` J2 instructs the team to *"Document privacy
analysis: show why reconstruction is impossible"* — assuming the conclusion. Neither is supported by any
analysis. Both must be retracted. `SignalEmitter.swift`'s own comment is more honest ("a timestamped
length series is a weak side channel") but still under-rates the score itself.

**Resolution — cheap and complete.** The product only ever compares the score to a threshold.
1. Replace `escalationScore: Double` with `level: SignalLevel` — a 3-case enum.
2. Emit **only on level transitions**, not on a timer (fixes B2 too).
3. Keep the precise score in RAM inside the keyboard; never let it cross a process boundary.
4. In `SignalDigest`, replace `peakScore: Double` with the same enum.

Three levels over sparse transitions carries a few bits per event instead of ~50. The inversion collapses;
nothing the product does changes. **This must land before the host app's insights and reflection code
depend on the current shape**, after which it becomes a migration problem.

#### B2 · **High** · A signal is written every 3 seconds regardless of score

`sampleOnce()` calls `emitter.emit(signal)` unconditionally; the threshold governs only the UI card. So a
score of `0.0` is recorded as faithfully as `0.9`, and the stored artefact is not "escalation events" but
**a continuous record of when the user was typing, for how long, in what rhythm, and how charged it was**,
sampled at 0.33 Hz. `messageLengthSnapshot` deltas between consecutive samples give the typing rate over
3-second windows; keystroke-dynamics literature treats that as a biometric.

The recent batching change (`flushThreshold = 8`, ring of 64) reduced *write churn* and *stored history*
— both good — but did not change what is sampled or its resolution.

**Resolution.** Emit on level transition only. Bucket `messageLengthSnapshot` to
`{short, medium, long}` or drop it: `00-v1-scope.md` §A-1 explicitly demotes length to a *contextual
modulator*, so a bucket satisfies the product's own design.

#### B3 · **Medium** · Full-precision timestamps join trivially against on-device message databases

`timestamp: Date()` at emission, and `ReflectionEntry.createdAt: Date` in the journal. An adversary with a
forensic image holds both Aura's data and the device's message stores — they come from the same
extraction. Join on time and every outgoing message the user sent gets labelled with the escalation score
Aura computed while they wrote it. That is exactly the artefact the product promises never to create, and
it requires no cryptanalysis.

`SignalDigest.hourOfDay: Int` is the right instinct and should be the pattern everywhere.
`appBundleID: String?` is `nil` today and correctly documented as unreliable — **it must be removed from
the struct**, not merely left nil, and removed from the inventory table in `pre-flight/03` (done).
Populating it would identify the app and therefore the correspondent.

**Resolution.** Round stored timestamps to 15 minutes. Delete `appBundleID`.

---

### C — Logging and memory

#### C1 · **High** · Spike code logs a hash of typed characters every keystroke — and the guard passes it

**Evidence.** `pre-flight/spike-1-keyboard-read/README.md`:

```swift
let sample = before.suffix(3)
let derivedHash = abs(sample.hashValue % 1000)
os_log("SPIKE: read #%d  beforeLen=%d  afterLen=%d  derivedSig=%d",
       log: log, type: .info, readCount, before.count, after.count, derivedHash)
```

directly below the comment *"Log only length + a derived signal (a hash of last 3 chars) — never the raw
text, to honor the privacy posture even in the spike"*, and followed by *"even in this throwaway spike we
log only lengths + a derived signal, never raw text. Start the discipline now."*

**Why this matters more than a throwaway file.**

1. **It is a text leak.** Integer specifiers are not redacted the way dynamic strings are (§3, "os_log
   semantics, verified" — Apple: *"the system doesn't redact integer, floating-point and Boolean values"*),
   so the value is written to the unified log in the clear, and is extractable from the device by anyone
   who can trigger a `sysdiagnose` — a button chord, no jailbreak, no authentication beyond holding the
   phone. It is a sliding 3-character window over the message with only
   1 000 buckets; consecutive trigrams overlap in two characters, making the emitted sequence a heavily
   over-constrained substitution system that English trigram statistics largely solve. Swift's per-process
   hash seed prevents a precomputed table but not the within-session structure — and the session *is* the
   message. Separately, `beforeLen` per keystroke plus log timestamps is a keystroke-timing trace.
2. **It is the first code a contributor is told to run**, on a real device, with Full Access, against the
   founder's real typing (`pre-flight/README.md`, "Suggested day-1 sequence").
3. **The CI guard endorses it.** Reproduced:

   ```
   $ mkdir -p probe/app-host/keyboards/ios && cp scripts/privacy_guard_config.json probe/
   $ # paste the spike's textDidChange body into probe/app-host/keyboards/ios/Leak.swift
   $ python3 scripts/privacy_guard.py --config probe/privacy_guard_config.json probe
   privacy-guard: scanned 2 files
   privacy-guard: clean
   ```
   See **G2**.

**Resolution.** Delete `derivedHash` from the spike immediately; log a bucketed length or nothing. Then
fix the guard's taint model (CI-2c) so the class of thing cannot return. Add to `pre-flight/03` — done —
the line *"A hash of user text is user text."*

#### C2 · **Low** (was Medium) · Residual unscrubbable copies; crash reports carry short typed strings

`TextRingBuffer` now zeroises on trim, clear and `deinit`, and documents its two non-guarantees honestly
(out-of-line grapheme clusters; the `String` from `snapshot()`). That is better than most production
codebases manage. **iOS has no swap file**, so the buffer cannot reach disk through paging — this is why
Jetsam exists and why the keyboard has a memory cap at all. The "swapped memory pages" concern does not
apply on this platform, and the privacy posture is entitled to say so. *(A well-established platform
property rather than a single documented guarantee — state it as such.)*

What remains:
- **Crash reports.** A keyboard-extension crash produces an `.ips` whose `threadState` is a dump of the
  CPU registers. Short `String`s on 64-bit Apple platforms are **tagged pointers** — up to 7 arbitrary
  characters encoded in the pointer word itself — so typed words in that size class appear as plaintext in
  the register dump. Apple's documented redactions cover thread names and long symbol names, not
  registers. Custom exception reasons and assertion messages are a second channel. See §3.
  **[VERIFY-ON-DEVICE]** — deliberately crash a build mid-typing and inspect the `.ips`. **This gate must
  run before the first TestFlight build**, because TestFlight crash reports are shared with the developer
  regardless of the tester's device settings.
- **Classifier intermediates.** Feature extraction produces a lowercased copy, a word array, and an n-gram
  set per sample, none scrubbed. Minimise copies where the classifier design allows.
- Do not ship a crash-reporting SDK in the keyboard target (**H4**).

*(Former finding C3, "buffer memory never zeroed", was fixed during this audit by
`TextRingBuffer.zeroiseUnlocked`.)*

---

### D — Input handling

#### D1 · **High** · No sensitive-field exclusion: card numbers, one-time codes and search queries are buffered and scored

**Evidence.** `AuraKeyboardController.syncFromDocument()` (line 385) gates only on
`capabilities.performsContentAnalysis`, i.e. on Full Access. It then does:

```swift
let before = textDocumentProxy.documentContextBeforeInput ?? ""
let after  = textDocumentProxy.documentContextAfterInput ?? ""
…
buffer.replace(with: before + after)
```

Two things follow. First, **no trait check gates the buffer.** `ProxyTraits.keyboardType(of:)` *is* called
36 lines earlier (line 258) — but only to decide whether to draw an `@` key
(`layoutContext.isEmailField`, `layoutContext.isURLField`). The mechanism is present, correct, and used
for a cosmetic purpose while the privacy purpose goes unserved.

Second, the buffer now holds `before + after` — **the whole document window the OS will surrender, not
only what the user typed.** That is the right call for classifier accuracy and the wrong default for
exposure: in a reply field it captures quoted inbound text (threat model T11), and in any pre-populated
field it captures content the user never authored.

**What iOS protects and what it does not.** iOS swaps to the system keyboard for `isSecureTextEntry`
fields, so passwords are genuinely out of reach — `planning/02-architecture.md` §2.1 is right about that.
That protection covers *only* secure entry. It does not cover:

| Field | Trait | Buffered today |
|---|---|---|
| Credit card number | `.creditCardNumber` / `keyboardType == .numberPad` | Yes |
| One-time / 2FA code | `.oneTimeCode` | Yes |
| Card security code | `.creditCardSecurityCode` | Yes |
| Name, address, date of birth | `.name`, `.fullStreetAddress`, `.dateTime` | Yes |
| Email, phone, username | `.emailAddress`, `.telephoneNumber`, `.username` | Yes |
| Search fields, URL bars | `keyboardType == .webSearch` / `.URL` | Yes |
| A new password in a *non-secure* "show password" field | `.newPassword` | Yes |

**Exploit narrative.** The user types their card number into a checkout form. Sixteen digits enter the
ring buffer, are lowercased and split into character n-grams by the classifier, and sit in several heap
copies inside the process most likely to be targeted. Nothing exfiltrates them. But the claim is *"Aura
never sees your words,"* and right now Aura sees the user's card number. That is falsifiable by anyone
with a debugger, and it is the demo that ends the company.

**Resolution — the mechanism already exists.** `KeyboardTheme.swift:209` implements
`ProxyTraits.integerTrait(named:of:)`, a defensive KVC read of `UITextInputTraits` properties with a
`responds(to:)` guard, already used for `keyboardType`. Extend it with a string-valued accessor for
`textContentType` and gate buffering on both.

**Prefer an allow-list to a deny-list.** Aura's product concerns free-form interpersonal messages only.
Buffer *only* when `keyboardType ∈ {.default, .alphabet, .twitter}` **and** `textContentType == nil`.
Naming the positive case makes every future iOS field type safe by default. Also: **clear the buffer** on
entering a non-qualifying field (not merely stop appending), and suppress the reflect card there.
**[VERIFY-ON-DEVICE]** — many apps set no traits at all; confirm the real-world hit rate before relying
on the allow-list alone.

#### D2 · **Low** (was Medium; largely fixed) · A few clear-points still missing

The rewritten controller clears on `viewWillDisappear` (line 164), again on `viewDidDisappear` (line 187,
"belt and braces" because the first is not guaranteed to run), and whenever the document goes empty
(line 396 — so sending a message drops the text). `TextRingBuffer` has a zeroising `deinit`.
`replace(with:)` re-derives rather than diffs, which is self-correcting for paste, autocorrect, cursor
moves and deletion. This is good work and the earlier finding is substantially resolved.

**Still missing:**
- `didReceiveMemoryWarning` — the one moment when discarding text is free, and the moment immediately
  before a Jetsam kill in a memory-capped process.
- A clear on **trait change** (entering a non-qualifying field), which is D1's fix and is the same hook.
- An idle TTL: if no `textDidChange` has arrived in 30 seconds, clear regardless. The keyboard can stay
  resident with a full buffer while the user reads.

---

### E — Design and governance

#### E1 · **Medium** (fixed in this revision) · The stated posture contradicted the scope and the claim

| Source | Said |
|---|---|
| `00-v1-scope.md` §D | *"Everything is on-device; **nothing you type ever leaves your phone**."* |
| `00-v1-scope.md` §C | *"Cloud carries only derived signals + Twilio SMS + opt-in aggregate counts."* |
| `pre-flight/03` §3 (old) | Twilio · anonymous crash reporting · opt-in aggregate usage stats |
| `00-v1-scope.md` §B-7, §Pricing | Accountability partner **deferred**; v1 is **free**, so no monetisation-driven analytics need |

`pre-flight/03` built a pillar out of three cloud paths, none of which are in v1. "Opt-in aggregate usage
stats — counts and scores only" is exactly the drift threat model T9 describes. The foothold already
exists in code (`Preferences.aggregateStatsOptIn`, correctly default-off with no endpoint) and in prose
(`docs/iotone-flutter-integration-analysis.md:292`, *"Communicate scores to Flutter app-host via App Groups
… if needed for analytics/training"*).

**Fixed** in the revised `pre-flight/03` §3 and §6. **Still open, owned elsewhere:** remove the
"analytics/training" suggestion from the IoTone document; retract the "reconstruction is impossible" claim
in `planning/02-architecture.md` §3.2; retract "nothing to breach" in `04-risk-register.md` R4.

#### E2 · **High** · No abuse or coercion analysis existed

grep across `planning/`, `pre-flight/`, `docs/` for coercion / abuse / stalkerware / third-party install
returned nothing on 2026-07-26. `04-risk-register.md` R4 models only external breach.

This was the largest conceptual gap in the repo and the one most likely to produce a named victim. Full
analysis and ten binding constraints: [`threat-model.md`](threat-model.md) §4, mirrored in `pre-flight/03`
§5. **Two constraints contradict `00-v1-scope.md` §A-4 and require a scope-owner decision:** AB-3 caps
shield duration at 24 h where §A-4 permits "days"; AB-4 makes the critical-app exemption list
non-removable where §A-4 makes it "user-editable" — i.e. abuser-editable.

---

### G — Enforcement

#### G1 · **Medium** (largely addressed) · Enforcement now exists, but the project scaffolding does not

`scripts/privacy_guard.py` (1 091 lines, 7 rules, pure stdlib, with a fixture test suite) landed during
this audit and is real enforcement. What is still missing: any `.github/workflows/` invocation of it (the
`.github/` directory is empty), any Xcode project, entitlements files, `Info.plist`, or
`PrivacyInfo.xcprivacy`. A guard that is not wired to a required status check is a linter.

#### G2 · **High** · The guard enforces the wrong invariant in two specific ways

This is the most important finding about the enforcement layer, because it produces *false confidence* —
worse than no guard.

**G2a — the taint model treats lossy encodings of text as safe.**
```python
NON_TAINT_SUFFIXES = ("length", "count", "size", "score", "index", "id", "ids",
                      "identifier", "hash", "digest", "offset", "capacity",
                      "limit", "version", "key")

SCALAR_RHS_RE = re.compile(r"\.(?:count|length|isEmpty|hashValue|utf8\s*\.\s*count)\s*$")
```
`scripts/privacy_guard.py:182, 482`. So an identifier ending in `hash`, `digest`, or `score` is declared
untainted, and `.hashValue` is declared a taint-*clearing* operation. The docstring is explicit:
*"`messageLength`, `escalationScore`, `bufferCount` are all derived scalars. Letting taint flow into them
is the main source of false positives."*

That is the **exact reasoning error** behind findings B1 and C1, encoded as policy. A hash of three
characters is not a measurement of text; it is a lossy copy of it. A Naive Bayes posterior is not a
measurement of text; it is a projection of it. The false-positive concern is real, and the correct
resolution is the opposite of the current one: keep the taint, and require an explicit, reviewed
suppression comment for each site — which is machinery the guard already has (PG000).

**G2b — PG001 checks type shape, not information content.** `rule_pg001` errors on `String`-ish types,
warns on opaque types, and is silent on everything else. Therefore it permits, with no diagnostic:
`escalationScore: Double`, `messageLengthSnapshot: Int`, a full-precision `Date`, and — verified by
running the guard against a fixture — a field such as `ngramFingerprint: [Double]`, which would be a
near-complete text fingerprint.

The config compounds it: `allow_string_fields` grandfathers `AuraSignal.appBundleID` with the
justification *"Context, not content"* — which is true about the string and false about what it reveals
(threat model §5.2).

**G2c — markdown is not scanned.** The C1 leak lives in a fenced Swift block in a `README.md` that
contributors are instructed to copy into Xcode. Swift inside markdown fences is code for this purpose.

**Resolution.** §4.1 CI-1 (schema hash + exact field allowlist replacing PG001), CI-2c (invert the
hash/digest assumption), CI-2a (ban all dynamic log arguments in the keyboard target), and extend
`collect_files` to extract ```swift blocks from `*.md`.

---

### H — Engineering defects with privacy or reliability consequence

Reported, not fixed — other workstreams own these files.

| ID | Sev | Defect | Evidence |
|---|---|---|---|
| **H1** | — | **Fixed during the audit.** `struct AuraSignal` was declared twice in the keyboard module (`AuraKeyboardController.swift` and `SignalEmitter.swift`), an invalid redeclaration. Only `SignalEmitter.swift:25` remains. The governance point survives: the type the whole privacy claim rests on must have exactly one declaration, which is why CI-1a exists. | resolved |
| **H3** | Medium | `SignalEmitter.flush()` does decode → append → encode → `set` on shared `UserDefaults` while the host app may be reading or writing the same key. No `NSFileCoordinator`, no atomic append. Lost updates, and under adverse timing a corrupt blob (recovered by the `try?` → `[]` path, i.e. **silent total history loss**). `UserDefaults` is the wrong primitive for a cross-process queue; the file-based `AppGroupFileStore` the host app already has is the right one. | `SignalEmitter.swift:144-175` |
| **H4** | High | `planning/05-stack.md:78` and the old `pre-flight/03` plan **Sentry/OTel crash reporting**. Linked into the *keyboard* target it would (a) create a network egress path in the one process holding raw text, (b) add a third-party supply-chain dependency to the highest-value target on the device, and (c) make "the keyboard cannot reach the network" untestable. Host app only, or nowhere. | design |
| **H5** | Low | `planning/02-architecture.md` §2.2 downloads the reflection LLM at first launch with no stated integrity check. A substituted model can say anything to a distressed user. Pin the expected SHA-256 in the binary. | `02-architecture.md:86` |
| **H7** | Medium | `auraDiag(_:isError:)` forwards an arbitrary `String` parameter to `os_log("%{public}@", …)`. Callers pass constants today; nothing enforces that, and the leak would then live at the call site where the checker cannot see it. The guard already reports this as a blocking PG002. Take a `StaticString` or a closed enum instead. | `AuraClassifier.swift:57-61` |
| **H8** | Low | `ProxyTraits` reads host traits via KVC (`value(forKey:)` + `responds(to:)`). This is public API and defensively written, but it is fragile across iOS releases and the `readsHostTraits` kill switch is the right hedge. No privacy issue; noted so a reviewer does not mistake it for private-API use. | `KeyboardTheme.swift:150-213` |

*(Former H2, non-deterministic classification via `features.shuffled()`, was **fixed** during this audit.
Former H6, the `log` shadowing `Foundation.log()`, was **fixed** — see `AuraClassifier.swift:49-52`.)*

---

## 3. Apple platform verification

Every claim in this section is sourced. Where Apple has published nothing, it says **UNVERIFIED** rather
than guessing — several load-bearing behaviours in this product's design turn out to be undocumented, and
that is itself a finding.

### F1 · **Medium (by design)** · App Group protection class is the weak one — which makes signal coarseness load-bearing

**Verified.** `NSFileProtectionCompleteUntilFirstUserAuthentication` is the default for third-party app
data, and App Group containers are not treated differently.

> "This is the default class for all third-party app data not otherwise assigned to a Data Protection
> class." — [Apple Platform Security, *Data Protection classes*](https://support.apple.com/guide/security/data-protection-classes-secb010e978a/web)

> "User-installed apps that don't opt in to a specific Data Protection class receive Protected Until
> First User Authentication by default." — [Apple Platform Security, *App protection and app groups*](https://support.apple.com/guide/security/app-protection-and-app-groups-sec1a976c067/web)

> "Files written to the shared container are protected by Data Protection according to their file
> protection class, just like files in an app's private container. The default class is
> `NSFileProtectionCompleteUntilFirstUserAuthentication`." — [OWASP MASTG](https://mas.owasp.org/MASTG/knowledge/ios/MASVS-PLATFORM/MASTG-KNOW-0082/)

`UserDefaults(suiteName:)` writes an ordinary plist inside that container
(`.../Library/Preferences/<group-id>.plist`, path **UNVERIFIED at Apple source** — Apple documents the
macOS path only and explicitly declines to guarantee the iOS location), owned by `cfprefsd`, at the
default class.

**Consequence.** In the After-First-Unlock state — booted, unlocked once, then locked, which is the state
commercial forensic tooling primarily wins against — the signal ring is decryptable. Aura's own
`FileStore.swift:33-38` makes exactly the same choice for `sharedState`/`keyboardConfig`, correctly and
with the correct reasoning (Screen Time extensions genuinely run while locked).

**This is why B1/B2's coarseness fix is not optional.** The weak class is forced by the architecture; the
only remaining lever is making the artefact worth less. Note also that `NSFileProtectionComplete` would
*not* help against the backup path (F2) even if it were usable here.

**Do not** apply `com.apple.developer.default-data-protection` process-wide. Apple's documentation of that
entitlement is near-empty, it is **UNVERIFIED** whether it reaches App Group containers or whether the
extension's or the containing app's entitlement governs, there is credible reporting that it applies only
at container creation, and it correlates strongly with post-lock crashes. Set protection per file, as
`FileStore.swift` already does.
**UNVERIFIED:** whether an explicit protection class survives `cfprefsd` rewriting the `UserDefaults`
plist — `cfprefsd` owns that file, not Aura's process. **Assume it does not.** This is a further argument
for moving the signal queue off `UserDefaults` and onto `AppGroupFileStore` (finding **H3**), where the
protection class is under Aura's control.

### F2 · **High** · Nothing is excluded from backup, and iCloud Backup is not end-to-end encrypted by default

**The exposure.** No `isExcludedFromBackup` / `URLResourceKey.isExcludedFromBackupKey` call exists anywhere
in the repository (grep, 2026-07-26). App Group containers are backed up:

> Q: *"could you confirm that app groups are indeed included in the iCloud backup and restore process?"*
> **Apple DTS:** *"That's certainly my understanding. And likewise for iTunes Finder backups. However, if
> you're concerned about this, it's easy enough for you to test."* — [Apple Developer Forums 693766](https://developer.apple.com/forums/thread/693766)

**Honesty note:** Apple has published **no documentation** stating that App Group containers are backed
up. The above is a hedged DTS forum reply that ends by telling the developer to test it. State it that
way, and **run the backup test** in the release checklist rather than citing this as settled.

**Three facts that compound it.**

1. **File protection does not imply backup exclusion.** Setting `NSFileProtectionComplete` does not keep a
   file out of the backup, and does not stop Apple decrypting it:
   > "When files are created in Data Protection classes that aren't accessible when the device is locked,
   > their per-file keys are encrypted, using the class keys from the iCloud Backup keybag and backing the
   > files up to iCloud in their original, encrypted state." … "The iCloud Backup keybag is protected by a
   > random key, **which is also stored with the backup set**."
   > — [Apple Platform Security, *iCloud Backup security*](https://support.apple.com/guide/security/icloud-backup-security-sec2c21e7f49/web)

2. **iCloud Backup is not E2EE under the default configuration.**
   > "Standard data protection is the default setting for your account. Your iCloud data is encrypted, the
   > encryption keys are secured in Apple data centers so we can help you with data recovery, and only
   > certain data is end-to-end encrypted." — [Apple, *iCloud data security overview*](https://support.apple.com/en-us/102651)

   iCloud Backup is E2EE only with Advanced Data Protection. Health data and Keychain are E2EE by default;
   an App Group container is not.

3. **UK users cannot turn on ADP.** Apple's notice (published 2025-09-22, still live and unamended as of
   2026-07-26):
   > "Users in the UK who have not already enabled Advanced Data Protection will no longer have the option
   > to do so. That means the 10 iCloud data categories covered by ADP will be protected by Standard Data
   > Protection … **iCloud Backup**; iCloud Drive; Photos; … Advanced Data Protection continues to be
   > available everywhere else in the world." — [Apple support 122234](https://support.apple.com/en-us/122234)

   **UNVERIFIED:** whether ADP has since been restored in the UK. Apple has published no restoration
   notice. **For audit purposes, assume UK users cannot obtain E2EE iCloud Backup.**

**Exploit narrative.** A UK user enables Aura. Their escalation timeline, their reflection transcripts and
their goal text are written to the App Group container, swept into iCloud Backup, and stored under keys
Apple holds. A family-court disclosure order, a police request, or a compromise of the user's Apple ID
yields a timestamped, machine-generated record of when this person was emotionally escalating. Aura's
marketing said none of it left the phone. Nothing was hacked; the default did the work.

**Resolution.** Apply `isExcludedFromBackup` to every Aura-authored file, **re-applying it on every write**
— Apple: *"Set this property each time you save a file because some common file operations cause this
property to reset to `false`"*
([`isExcludedFromBackupKey`](https://developer.apple.com/documentation/foundation/urlresourcekey/isexcludedfrombackupkey)).
**UNVERIFIED:** whether the flag is honoured on App Group container paths, and whether the `UserDefaults`
plist can be excluded at all (`cfprefsd` owns it). Two consequences: **(a)** verify empirically with the
backup test; **(b)** this is a further reason to move the signal queue to a file Aura controls (**H3**).
The one reliably-excluded location is `Library/Caches` inside the container, which
[Apple auto-creates](https://developer.apple.com/documentation/foundation/filemanager/containerurl(forsecurityapplicationgroupidentifier:))
and [excludes from backup by default](https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup) — a legitimate home for a transient signal queue.

### C1 supplement · os_log semantics, verified

**Your scalars are public. This is the mechanism behind finding C1 and it is worse than assumed.**

> "By default, the system doesn't redact integer, floating-point and Boolean values, but it does redact
> the contents of dynamic strings and complex dynamic objects."
> — [Apple, *Generating log messages from your code*](https://developer.apple.com/documentation/os/generating-log-messages-from-your-code)

> "Because strings and custom objects may contain user-sensitive information, the logging system redacts
> those values by default, however, **it doesn't redact numerical values**."
> — [`OSLogInterpolation`](https://developer.apple.com/documentation/os/oslogInterpolation)

So `derivedHash` (an `Int`), `beforeLen` and `afterLen` are all written in the clear. **A sentiment score
is a `Double`. `logger.log("score \(score)")` publishes it.** For this product that is the single
highest-probability logging leak, and it is invisible to anyone reasoning about `%{public}` on strings.

**Persistence.** Notice/Default, Error and Fault levels are written to disk in `/private/var/db/diagnostics`;
Debug and Info are memory-backed but are captured by `sysdiagnose`.
**`Logger.log(...)` with no level defaults to Notice — i.e. it persists.** Aura's `auraDiag` uses `.error`
for failures, which persists (**H7**).

**Extraction requires no jailbreak.** A `sysdiagnose` is triggered by a button chord and retrieved from
Settings → Privacy & Security → Analytics & Improvements → Analytics Data → Share. It contains the full
unified log *and* all recent crash reports, and it bypasses both the "Share With App Developers" toggle
and the Organizer's redactions. Apple DTS: *"A sysdiagnose log might contain private information. If you
ask a user to send you a log, make sure they understand the privacy impact."*
([Forums 739560](https://developer.apple.com/forums/thread/739560);
[Apple bug-reporting instructions](https://developer.apple.com/bug-reporting/profiles-and-logs/))

**Two traps for the code-review checklist.**
- `OSLogPrivacy.sensitive` is **identical to `.private`** — *"This option behaves identically to the
  `private` option"* ([docs](https://developer.apple.com/documentation/os/oslogprivacy/sensitive)). No
  design may rely on the name.
- `%{private}` protects against casual disclosure via Console and sysdiagnose sharing. Whether private
  values are written to `.tracev3` and redacted at read time, or never written at all, is **UNVERIFIED**
  (`logd` has an `Enable-Private-Data` switch). **The only sound control is not to log the value.** This
  is why CI-2a bans dynamic log arguments in the keyboard target outright rather than mandating `.private`.

### C2 supplement · Crash reports, verified — tagged pointers are the real mechanism

Crash reports contain **no memory dump**, but three channels carry user text.

1. **Registers.** `threadState` is *"a JSON representation of the CPU registers and their values."*
   ([Apple, *Interpreting the JSON format of a crash report*](https://developer.apple.com/documentation/xcode/interpreting-the-json-format-of-a-crash-report))
   On 64-bit Apple platforms a short `NSString` is a **tagged pointer** — the characters are encoded in
   the pointer word itself, up to 7 arbitrary ASCII characters (11 for restricted alphabets)
   ([Mike Ash, *Tagged Pointer Strings*](https://mikeash.com/pyblog/friday-qa-2015-07-31-tagged-pointer-strings.html)).
   **Typed words in that size class appear as recoverable plaintext in the register hex dump.** Apple's
   documented privacy elisions cover thread names and long symbol names — **not registers**
   ([*Examining the fields in a crash report*](https://developer.apple.com/documentation/xcode/examining-the-fields-in-a-crash-report)).
2. **Exception `reason` strings**, which land in Application Specific Information. Apple: *"The crash
   report excludes exception messages for some errors to prevent disclosing private information. However,
   it includes messages for many common language exceptions generated through framework API usage."*
   ([*Addressing language exception crashes*](https://developer.apple.com/documentation/xcode/addressing-language-exception-crashes))
   That is a heuristic allowlist keyed on exception class, not a content scan. **Any custom exception
   reason or assertion message built from typed text is written verbatim.** This is precisely why CI-2b
   bans interpolated `assert`/`precondition`/`fatalError` messages.
3. **sysdiagnose**, as above.

**Sharing.** Reports reach Apple via *Share iPhone Analytics* and reach the developer via a second toggle,
*Share With App Developers* ([Apple, *App Analytics & Privacy*](https://www.apple.com/legal/privacy/data/en/app-analytics/)).
**UNVERIFIED:** the fresh-device default for the first toggle.
**But:** *"TestFlight users of your app automatically share crash reports with you, **regardless of the
device settings** for sharing diagnostic and use data."*
([*Acquiring crash reports and diagnostic logs*](https://developer.apple.com/documentation/xcode/acquiring-crash-reports-and-diagnostic-logs))
**Every beta tester's crash reports come to the founder unconditionally.** The `.ips` inspection gate in
the release checklist must therefore run *before* the first TestFlight build, not before launch.

App extensions produce their own reports — *"Most processes, including app extensions, form their own
coalition."*

### H4 supplement · Why a crash SDK in the keyboard target defeats the whole claim

KSCrash — the engine under several commercial SDKs — advertises exactly what Apple's reporter lacks:
it *"Records lots of information beyond what the Apple crash report can"*, **"Dumps the stack contents"**,
and with memory introspection stores contents of memory *"being referenced by the stack, registers, or
even exception messages"*, including *"C strings and Objective-C objects"*
([KSCrash README](https://github.com/kstenerud/KSCrash)).

**A keyboard extension linking Crashlytics / Sentry / KSCrash is not on-device-only.** It has a documented
mechanism for transmitting typed text off device — which under Apple's own definition (§7 below) is
*collection* of **Other User Content** and **Emails or Text Messages**, data types such apps essentially
never declare. This upgrades H4 from "architectural preference" to "would make the App Store privacy label
false." The rule stands: **no crash SDK in the keyboard target, ever.**

### F4 · **Correction to the codebase** · A keyboard without Full Access has *read* access to the App Group

`FullAccessGate.swift:12-24` states *"Shared container with the app ✗ / ✓"*, and
`SignalEmitter.swift:83-88` says *"without Full Access the write silently fails."* **The write claim is
right; the container claim is too strong.** Apple's current documentation:

> "Custom keyboards operate in a sandboxed environment running in an isolated process. This sandbox's
> default configuration disallows access to the network and **prevents writing to the containing app's
> shared group containers (reading is permitted)**." …
> "No access to the file system apart from the keyboard's own sandbox container, and **read-only access to
> the containing app's shared containers**."
> — [Apple, *Configuring open access for a custom keyboard*](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)

Confirmed by Apple DTS in August 2025: *"not all extensions can write to an App Group container. A
keyboard extension with no full access is an example of that kind."*
([Forums 798397](https://developer.apple.com/forums/thread/798397))

The archived *App Extension Programming Guide* — which Guideline 4.4 still incorporates by reference —
says the opposite (*"No shared container with containing app"*), describing iOS 8-era behaviour. Cite the
UIKit page for runtime behaviour. **UNVERIFIED:** which iOS version changed it; Apple published no note.

**Why this matters for Aura, in three ways.**
1. **`FullAccessGate`'s capability table should be corrected** to `canWriteSharedContainer` (already the
   property name — good) and a new `canReadSharedContainer: Bool { true }`.
2. **A real product simplification.** The keyboard can read `aura-keyboard-config.json` — the user's own
   rule text and thresholds — **without Full Access**. So the offline mode can be genuinely personalised.
   More importantly it weakens `FullAccessGate`'s stated consent rationale (*"without it we cannot even
   read the host app's config"*): that premise is false, so the decision to gate content analysis on Full
   Access must rest on the second reason (usefulness) plus an explicit consent flag the host app writes
   into the readable config. **Recommend: gate on an explicit `contentAnalysisEnabled` flag in the shared
   config, and treat `hasFullAccess` as gating emission only.** That is a cleaner consent model and it is
   honest about what the OS actually enforces.
3. **A data-minimisation argument for App Review.** Guideline 5.1.1(iii) requires requesting only data
   relevant to core functionality. Aura needs Full Access solely to *write* signals out of the keyboard —
   a narrow, articulable reason. Say exactly that in the review notes.

**Also verified and worth keeping:** reading `documentContextBeforeInput` does **not** require Full Access
(`FullAccessGate.swift:28-31` is correct), and Apple's sandbox does block exfiltration without it:
> "custom keyboards run by default in a very restrictive sandbox that blocks access to the network, to
> services that perform network operations on behalf of a process, and to APIs that would allow the
> extension to exfiltrate typing data."
> — [Apple Platform Security, *Supporting extensions*](https://support.apple.com/guide/security/supporting-extensions-secabd3504cd/web)

That sentence is the best possible material for the Full Access onboarding copy, because it is Apple
saying it, not Aura.

### K1 · **Critical** · App Store Guideline 4.4.1 may prohibit Aura's core architecture

**This is the single largest App-Store-facing risk found in this audit, and the repo has never noted it.**

Guideline 4.4.1 (current text, [Last Updated June 8, 2026](https://developer.apple.com/app-store/review/guidelines/)) — keyboard extensions **must**:

> - Provide keyboard input functionality (e.g. typed characters);
> - Follow Sticker guidelines if the keyboard includes images or emoji;
> - Provide a method for progressing to the next keyboard;
> - **Remain functional without full network access and without requiring full access;**
> - **Collect user activity only to enhance the functionality of the user's keyboard extension on the iOS device.**

The fourth bullet, Aura already knows about and satisfies by design (`00-v1-scope.md` §A-0).

**The fifth bullet is the problem.** An inferred escalation score derived from keystrokes *is* "user
activity." Under a strict reading it may be collected only to enhance **the keyboard extension's own**
functionality, on-device. Aura's architecture routes that signal out of the keyboard to power: the host
app's insights screen, the reflection bot's conversation, and Screen Time app shields. **None of those is
the keyboard's functionality.** The in-keyboard reflect card is; everything else in
`00-v1-scope.md` §A-2 through §A-5 arguably is not.

**Why this is not a privacy finding but a product-existence finding.** It cannot be fixed by minimising
the signal, and "it never leaves the device" is not a defence — the guideline says *on the iOS device* and
still restricts the purpose. It is a rejection risk against the wedge itself.

**Arguments in Aura's favour, honestly stated.** "The user's keyboard extension" plausibly means the
keyboard *product* including its containing app, which is how shipping keyboards with companion apps
(writing-assistant keyboards with in-app statistics) are evidently reviewed today. The rule's evident
target is server-side collection and profiling, which Aura does not do. And 4.4 requires extensions to be
hosted in an app with "help screens and settings interfaces," implying an intended app↔extension
relationship.

**Resolution — treat as a pre-flight gate, not a submission-day surprise.**
1. Add to `pre-flight/` a request for **App Review guidance** (App Store Connect → Contact Us → App
   Review → pre-submission question) stating the architecture plainly and asking whether 4.4.1's collection
   clause permits a derived, on-device signal to drive the containing app's features. Do this in the same
   batch as the Family Controls entitlement request (`pre-flight/01`) — both are long-lead.
2. Put the question to the lawyer consult (`pre-flight/02`) alongside the SaMD question.
3. Prepare the fallback now: if 4.4.1 is read strictly, the signal cannot cross the boundary, and the
   product becomes keyboard-only (card + in-keyboard reflection) with the host app used solely for
   configuration. Decide whether that product is worth building **before** Phase 1 completes.

Two adjacent guidelines to keep in the same file:
- **5.1.1(ii)**: consent required for collection *"even if such data is considered to be anonymous."*
  App Review's "collect" is broader than the nutrition label's.
- **5.1.2(iii)**: *"Apps should not attempt to surreptitiously build a user profile based on collected
  data."* Aura builds a user profile — non-surreptitiously, which is the whole defence. That defence
  lives entirely in the onboarding copy, which makes the copy a compliance artefact, not marketing.
- **5.1.2(i)**, amended [13 Nov 2025](https://developer.apple.com/news/?id=ey6d8onl): *"You must clearly
  disclose where personal data will be shared with third parties, **including with third-party AI**, and
  obtain explicit permission before doing so."* Aura's LLM is on-device, so this does not bite today — it
  is the rule that would bite the instant anyone proposes a cloud model. Worth quoting in `pre-flight/03`
  §6 as a precondition.

**Verified: no changes to 4.4 or 4.4.1 in 2025 or 2026.** (The 8 June 2026 update touched the
Introduction, 1.2, 4.3(a), 4.3(b) and 4.5.3 — [Apple developer news](https://developer.apple.com/news/?id=a233fmpw).)
Note that the commonly cited third-party guideline diff tracker is stale past 2024-09-18; do not rely on it.

### F3 · **Medium** · Privacy Manifest and required-reason declarations do not exist

No `PrivacyInfo.xcprivacy` exists in the repository. Required since **1 May 2024**:

> "Starting May 1, 2024, apps that don't describe their use of required reason API in their privacy
> manifest file aren't accepted by App Store Connect."
> — [Apple, *Describing use of required reason API*](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)

**Every bundle with its own executable needs its own manifest**, so the keyboard extension needs one
separately from the host app:

> "For each executable or dynamic library in an app that uses a required reason API, the bundle that
> includes the executable or dynamic library needs to include a privacy manifest file that reports the
> API." — same source

So ship `Aura.app/PrivacyInfo.xcprivacy` **and** `Aura.app/PlugIns/AuraKeyboard.appex/PrivacyInfo.xcprivacy`.
**UNVERIFIED:** whether `NSPrivacyCollectedDataTypes` (as opposed to required-reason APIs) must also be
declared per-extension — Apple's per-bundle statement appears only in the required-reason article.
Declare it in both; there is no penalty for over-declaring.

**What Aura must declare today.** Reason strings are verbatim from
[Apple's `NSPrivacyAccessedAPIType` reference](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype).

| Category | Reason | Why Aura needs it |
|---|---|---|
| `NSPrivacyAccessedAPICategoryUserDefaults` | **`1C8F.1`** — *"read and write information that is only accessible to the apps, app extensions, and App Clips that are members of the same App Group as the app itself"* | `SignalEmitter` and `AppGroup.sharedDefaults()` |
| `NSPrivacyAccessedAPICategoryUserDefaults` | **`CA92.1`** — *"information that is only accessible to the app itself"* | Declare **as well** if any target touches `UserDefaults.standard`, directly or through a linked library. `1C8F.1` does **not** subsume `CA92.1`. |
| `NSPrivacyAccessedAPICategoryFileTimestamp` | **`C617.1`** — *"timestamps, size, or other metadata of files inside the app container, app group container, or the app's CloudKit container"* | `AppGroupFileStore` calls `fileExists(atPath:)`; note the scanner flags **symbol references, not runtime calls**, so `stat`/`lstat` reached transitively will trip ITMS-91053 |
| `NSPrivacyAccessedAPICategoryActiveKeyboards` | **`3EC4.1`** | Only if Aura ever calls `UITextInputMode.activeInputModes`. Read the reason text first — it requires that *"Providing a systemwide custom keyboard to the user must be the primary functionality of the app"* and forbids sending derived information off-device. |

Validate with `plutil -lint PrivacyInfo.xcprivacy`. Failure codes: ITMS-91053 (missing declaration,
per-binary), 91056 (invalid manifest), 91061 (missing third-party SDK manifest). Add both files to the CI
existence check (CI-4f).

**Verified: no new required-reason categories or reason codes in 2025 or 2026.** Apple reserves the right
to change the list silently, so re-check before each submission.

### K2 · **Low, but the answer is counter-intuitive** · The App Privacy nutrition label

**Aura, as designed, declares nothing — and that is correct.** Apple's definition:

> "**'Collect' refers to transmitting data off the device** in a way that allows you and/or your
> third-party partners to access it for a period longer than what is necessary to service the transmitted
> request in real time." — [Apple, *App privacy details*](https://developer.apple.com/app-store/app-privacy-details/)

and, decisively:

> "**Data that is processed only on device is not 'collected' and does not need to be disclosed in your
> answers. If you derive anything from that data and send it off device, the resulting data should be
> considered separately.**" — same source

"Data Linked to You" is a second-order attribute *of collected data* — Apple's own phrasing is "before
collection" / "after collection" / "data **collected** from an app" — so local linkage to an on-device
profile creates no label obligation, and no ATT obligation. Explicitly not tracking: *"When the data is
linked solely on the end-user's device and is not sent off the device in a way that can identify the
end-user or device."*

**Where the design would force an uncomfortable disclosure.** Three places, all avoidable, and one of
them is currently planned:

| Trigger | Forced declaration |
|---|---|
| **A crash SDK in any target** (planned — `planning/05-stack.md:78`) | `CrashData` at minimum. And per H4, a KSCrash-class SDK in the *keyboard* can transmit stack contents and register-resident tagged-pointer strings — i.e. **`OtherUserContent` and `EmailsOrTextMessages`** ("including … **contents** of the email or message"). That is the disclosure that would end the marketing claim, and it would be *accurate*. |
| **Opt-in aggregate stats** (deferred — `pre-flight/03` §6) | The score is not "user-provided health data" and is not in Apple's `SensitiveInfo` enumeration (racial/ethnic, sexual orientation, pregnancy, disability, religious belief, union membership, political opinion, genetic, biometric — **no mental-health or emotional-state entry**). The honest home is `OtherDataTypes` ("Any other data types not mentioned"), with `Health` + `SensitiveInfo` as conservative over-declarations. **UNVERIFIED — Apple has published no rule that resolves where inferred emotional state belongs.** There is no penalty for over-declaring, and Guideline 5.1.3's health-data restrictions bind regardless of which box is ticked. |
| **Twilio accountability partner** (deferred) | Contact info + `OtherUserContent`, plus a controller relationship under GDPR (§5). |

**The label is not where the pressure is.** Guidelines 4.4.1, 5.1.1(ii) and 5.1.2(iii) bind regardless of
what the label says, and none of them is satisfied by "it stays on device." See **K1**.

### K3 · **Medium** · `RequestsOpenAccess`: yes, but the justification must be narrow and written down

**Should the keyboard declare `RequestsOpenAccess`? Yes — there is no alternative.** Writing to the App
Group requires it (F4), and emission is the whole integration.

**What Aura must be able to say at review, in one sentence:** *"Full Access is requested solely so the
keyboard can write a three-level, text-free signal into our own App Group container. The keyboard links no
networking framework and makes no network request; here is the source and here is the linked-framework
list."* That maps directly to 5.1.1(iii)'s minimisation requirement, and F4 means it is now *literally*
true that reading config does not need the permission.

**Review expectations to prepare for.** 4.4.1's "remain functional … without requiring full access" is
already designed for. Beyond that: no marketing, advertising or IAP inside the extension (4.4); a globe
key; no launching apps other than Settings; a privacy policy linked in App Store Connect **and reachable
inside the app** (5.1.1(i)) that identifies what is collected, all uses, retention and deletion. Aura's
`pre-flight/03` §4 inventory table is the right source for that policy — keep them generated from one
place.

**One thing not to do:** do not use "can I read the App Group container?" as a Full Access probe. Per F4,
reads succeed without it, so the probe returns false positives. Use `UIInputViewController.hasFullAccess`,
which is what `FullAccessGate` already does — correctly.

---

## 4. Making the claim enforceable

### 4.1 CI rules — exact specification

**Owner:** whoever owns `.github/` and `scripts/`. This is a build spec, not a suggestion.

**Read this first: `scripts/privacy_guard.py` already exists** (1 091 lines, 7 rules PG000–PG006, pure
stdlib, with a fixture suite in `scripts/tests/`). It is real enforcement and most of what follows is a
**delta against it**, not a greenfield design. Three things are true simultaneously: it is good work, it
is not wired to any CI workflow (`.github/` is empty), and **it currently enforces the wrong invariant in
the two places that matter most** — see finding **G2**, including a reproduced case where it passes a real
text leak clean. Fix the guard before adding to it.

**Nothing here requires a Swift toolchain** except CI-3b, which is explicitly gated to a macOS runner —
the rest are text/plist checks that run on `ubuntu-latest`, which matters because the primary dev
environment is Linux.

**Priority order.** CI-2c and CI-1c first (they close the demonstrated holes), then CI-3b (the check that
actually proves the network claim), then the rest.

> **Status at time of writing (2026-07-26, 10:00 MDT).** The CI workstream implemented part of this spec
> while the audit was being written. `privacy_guard.py` now carries **PG007** (hash/digest/encoding of
> typed text — CI-2c), **PG008** (keyboard target logs a runtime value — CI-2a/2b) and **PG009** (more
> than one `struct AuraSignal` — CI-1a), and now scans Swift inside markdown fences (CI-2e). Running it
> against the tree returns **13 blocking findings**, including the spike leak at
> `pre-flight/spike-1-keyboard-read/README.md:111-112` that it previously passed clean. Finding **C1** is
> now caught by the guard; it is still present in the file.
>
> **The remaining gap is the important one: CI-1c.** All three `AuraSignal` declarations still carry
> `escalationScore: Double` and `messageLengthSnapshot: Int`. No rule yet constrains the *fields*, only
> their types and count — so finding **B1** is still unguarded, and a future `[Double]` feature vector
> would still pass. Implement CI-1b/CI-1c next.

**Shared conventions.**
- Implement as `scripts/privacy/check_*.py` (Python 3.13 stdlib only — no deps available) plus one
  workflow `.github/workflows/privacy-guard.yml` that runs them on every PR and push, **required** for merge.
- Every failure must print: the rule ID, the offending `file:line`, the offending text, and the line
  *"This is a privacy boundary. See docs/audits/privacy-security-audit.md §4.1 <rule>. Do not silence this
  check; change the design or get an explicit privacy review."*
- Define `KEYBOARD_TARGET_PATHS = ["app-host/keyboards/ios/**"]`. When the Xcode project lands, derive
  this from the target's source-file list instead of the path glob, and fail if any source file in the
  keyboard target is outside the declared paths.
- Escape hatch: a single `// aura:privacy-allow <RULE-ID> — <reason>` comment on the *preceding* line
  suppresses one occurrence, **and** the check emits it to the job summary so every suppression is visible
  in the PR. Suppressions in `KEYBOARD_TARGET_PATHS` additionally require the PR to carry the
  `privacy-reviewed` label (enforced by a second job).

---

#### **CI-1 — App Group boundary schema lock** *(replaces PG001)*

*Rationale: findings B1, B2, B3, H1, G2b. The obvious rule — "fail if a type crossing the App Group
boundary gains a `String` field" — is what PG001 already implements, and it is the wrong shape. It is
already worked around by `allow_string_fields` for `ruleID` and `appBundleID`; it would not have caught
`escalationScore: Double`, which is the actual leak; and a fixture run confirmed it silently permits
`ngramFingerprint: [Double]`, which would be a near-complete text fingerprint. **Lock the exact schema
instead** — any change to what crosses the boundary fails, and a human decides.*

**CI-1a — one canonical declaration.**
Exactly one `struct AuraSignal` may exist in the repository, in `Shared/AuraSignalKit/AuraSignal.swift`.
```
FAIL if count(regex `^\s*(public\s+)?struct\s+AuraSignal\b`, all *.swift) != 1
FAIL if that declaration is not in app-host/keyboards/ios/AuraSignal.swift
```
*(This is the invariant that H1 violated before it was fixed mid-audit; the rule keeps it fixed.)*

**CI-1b — schema hash.**
Extract the body of `struct AuraSignal` (from the `{` to the matching `}`), strip comments and collapse
whitespace, SHA-256 it, compare against `scripts/privacy/AuraSignal.sha256`.
```
FAIL if sha256(normalized body) != contents of AuraSignal.sha256
      message: "The App Group signal schema changed. Update the hash ONLY in a PR that also
                updates pre-flight/03-privacy-posture.md's inventory table and carries the
                `privacy-reviewed` label."
```

**CI-1c — field allowlist (defence in depth against a lazy hash bump).**
Parse `let <name>: <type>` declarations inside the struct. Assert the set is **exactly**:

| Field | Permitted type | Why this type |
|---|---|---|
| `schemaVersion` | `Int` | migration only; never derived from text |
| `timestamp` | `Date` | must be rounded to 15 min at the *write site*, see CI-1d |
| `level` | `SignalLevel` | 3-case enum. **`Double` is forbidden** — B1 |
| `ruleID` | `SignalRuleID` | enum, not `String`. `allow_string_fields` currently grandfathers the `String`; that entry should be retired rather than renewed |
| `lengthBucket` | `LengthBucket` | 3-case enum. **`Int` is forbidden** — B2 |

The corresponding entries in `scripts/privacy_guard_config.json` (`AuraSignal.ruleID`,
`AuraSignal.source`, `AuraSignal.appBundleID`) should be deleted, not re-justified. The
`appBundleID` justification — *"Context, not content"* — is true about the string and false about what it
reveals (threat model §5.2).

```
FAIL if any field name not in the allowlist
FAIL if any field type not exactly the permitted type
FAIL if any of `String`, `Data`, `[UInt8]`, `Array`, `Dictionary`, `Any`, `AnyCodable`,
        `URL`, `UUID`, `Double`, `Float`, `Int`, `[Character]` appears anywhere in the struct body
FAIL if `appBundleID` appears anywhere in the repository's Swift sources   ← B3
```

**CI-1d — write-site hygiene.**
```
FAIL if the AuraSignal initialiser call site passes `Date()` directly
      (require an explicit rounding helper, e.g. Date().roundedTo(minutes: 15))
```

**CI-1e — nothing else crosses the boundary.**
```
Allowlist:
  app-host/keyboards/ios/SignalEmitter.swift
  app-host/ios/AuraHost/Core/Bridge/AppGroup.swift
  app-host/ios/AuraHost/Core/Persistence/FileStore.swift
FAIL if `UserDefaults(suiteName:` appears in any other file
FAIL if `containerURL(forSecurityApplicationGroupIdentifier:` appears in any other file
FAIL if the literal `group.com.jasper.aura` appears in any Swift file other than
        AppGroup.swift and SignalEmitter.swift (it belongs in one constant per module;
        SignalEmitter.appGroupID and AppGroup.identifier are currently duplicated —
        acceptable only because they are in different modules, and a test must assert
        they are equal)
FAIL if any new StoreFile case is added to FileStore.swift without a corresponding row
        in pre-flight/03-privacy-posture.md §4
```

---

#### **CI-2 — Log hygiene: nothing derived from typed text may be logged** *(extends PG002)*

*Rationale: findings C1, G2a, H7. The obvious rule — "fail if `os_log` uses `%{public}` on anything derived
from typed text" — misses the actual leak in this repo, which used `%d` on an `Int`. Apple confirms
scalars are public by default: "the system doesn't redact integer, floating-point and Boolean values, but
it does redact the contents of dynamic strings and complex dynamic objects"
([docs](https://developer.apple.com/documentation/os/generating-log-messages-from-your-code)). **An
escalation score is a `Double`, so the most sensitive value in the product is the one the default does not
protect.** Taint-tracking a grep is not reliable either. **The dependable rule is to forbid the keyboard
target from logging anything dynamic at all.** The keyboard has no legitimate need — it should log
lifecycle constants and nothing else. Note also that `.sensitive` is
[documented as identical to `.private`](https://developer.apple.com/documentation/os/oslogprivacy/sensitive),
so no rule may accept it as stronger.*

**CI-2a — constant-only logging in the keyboard target.**
```
Within KEYBOARD_TARGET_PATHS:
FAIL if any os_log(...) / Logger.<level>(...) format string contains
      a printf specifier  (regex `%(\{[^}]*\})?[-+ #0-9.]*[@diouxXeEfgGcspa]`)
FAIL if any Logger call's message literal contains `\(`   (Swift interpolation)
FAIL if any os_log/Logger call has more than the (message, log:, type:) arguments
```
Net effect: the keyboard may write `os_log("Full Access enabled", ...)` but cannot write a single runtime
value. This is a real constraint and it is the correct one — the keyboard's log is for "did it load,"
not for data.

**CI-2b — no other output channels in the keyboard target.**
```
Within KEYBOARD_TARGET_PATHS:
FAIL on: print(  |  NSLog(  |  debugPrint(  |  dump(  |  FileHandle.standardOutput
         |  os_signpost(  with any dynamic argument
         |  fatalError(  / precondition( / assert(  with an interpolated message
```
*(Assertion messages end up in crash reports. An `assert(text.count > 0, "buffer was \(text)")` is a text
leak that ships in TestFlight builds.)*

**CI-2c — a hash of user text is user text.** *(highest priority — this is the demonstrated hole)*

Three concrete edits to `scripts/privacy_guard.py`:

```python
# 1. scripts/privacy_guard.py:182 — REMOVE the taint-clearing suffixes that are
#    lossy encodings rather than measurements.
NON_TAINT_SUFFIXES = ("count", "size", "index", "id", "ids", "identifier",
                      "offset", "capacity", "limit", "version")
#    Removed: "hash", "digest", "score", "length", "key".
#    "hash"/"digest" are lossy copies of text, not measurements of it (finding C1).
#    "score" is a projection of the text through a model shipped in the bundle (B1).
#    "length" over time is a typing-cadence series (B2).

# 2. scripts/privacy_guard.py:482 — hashing does not launder taint.
SCALAR_RHS_RE = re.compile(r"\.(?:count|isEmpty|utf8\s*\.\s*count)\s*$")
#    Removed: .length, .hashValue.
```
```
# 3. Within KEYBOARD_TARGET_PATHS, FAIL on:
     .hashValue | hash(into: | Hasher( | CC_MD5 | CC_SHA | Insecure. | SHA256.hash
     | .base64EncodedString | .data(using:
   applied to any expression — allow none; use the PG000 suppression with a written reason.
```

**On the false-positive objection**, which the guard's own docstring raises (*"a checker that cries wolf
about `os_log("len=%{public}d", …, messageLength)` is one everybody learns to ignore"*): that objection is
correct about the *cost* and wrong about the *direction*. The guard already has a per-site suppression
mechanism with a mandatory reason (PG000) and surfaces suppressions in the job summary. Keep the taint,
require the suppression, and let the reason be reviewed. Under CI-2a there should be *zero* such sites in
the keyboard target anyway.

**Regression fixture.** Add `scripts/tests/fixtures/pg002_trigram_hash.swift` containing the exact body
from `pre-flight/spike-1-keyboard-read/README.md`, asserting it now **fails**. That fixture is the
permanent record of this finding.

**CI-2e — scan Swift inside markdown.** Extend `collect_files` to extract ```swift fenced blocks from
`*.md` and run PG002/PG003/PG006 over them. The C1 leak lives in a README that contributors are instructed
to copy into Xcode; code in a code fence is code (finding G2c).

**CI-2d — host app.** The host app may log dynamic values, but:
```
FAIL if `%{public}` appears anywhere in the host app applied to a value whose
     identifier matches (?i)(text|reflection|goal|rule|message|note|transcript|prompt|response)
FAIL if any Logger interpolation in the host app omits an explicit `privacy:` argument
```

---

#### **CI-3 — The keyboard target cannot reach the network** *(extends PG003)*

*Rationale: T5, finding H4. This is the rule with the highest value per line of implementation, because it
converts "we promise not to upload" into "the binary is incapable of uploading." PG003 already implements
a denylist of networking modules, networking symbols and 38 analytics SDKs — good, and the denylist should
stay. The two additions that matter are an **allowlist** (a denylist can only ever catch what someone
thought of) and the **binary check** (the only one that is not defeated by a transitive dependency).*

**CI-3a — source-level (Linux, every PR).**
```
Within KEYBOARD_TARGET_PATHS:

IMPORT ALLOWLIST — FAIL on any `import X` where X ∉
   { Foundation, UIKit, SwiftUI, OSLog, os, CoreGraphics, QuartzCore, Darwin, Combine }

SYMBOL DENYLIST — FAIL on any occurrence of:
   URLSession | URLRequest | NSURLConnection | NSURLSession | URLProtocol
   | NWConnection | NWListener | NWBrowser | nw_connection
   | CFSocket | CFStream | CFReadStream | CFWriteStream
   | socket( | connect( | sendto( | getaddrinfo | gethostbyname | bind(
   | WKWebView | UIWebView | SFSafariViewController
   | CKContainer | CKDatabase | NSUbiquitousKeyValueStore
   | MFMailComposeViewController | MFMessageComposeViewController
   | UIApplication.shared.open | extensionContext?.open

VENDOR SDK DENYLIST — FAIL on any occurrence of:
   Sentry | Firebase | FIRApp | Crashlytics | Bugsnag | Amplitude | Mixpanel
   | PostHog | Segment | Analytics | OpenTelemetry | OTel | Datadog | AppsFlyer
   | Adjust | Branch | Alamofire | Moya | Starscream | SocketRocket
```

**CI-3b — binary-level (macOS runner, release gate — the check that actually counts).**
```
Build the AuraKeyboard.appex, then:
FAIL if `otool -L AuraKeyboard.appex/AuraKeyboard` lists any dylib/framework outside
     { libSystem.B.dylib, libobjc.A.dylib, libswiftCore + libswift* , Foundation,
       UIKit, CoreFoundation, CoreGraphics, QuartzCore, os/liboslog, CoreText,
       ImageIO, CoreServices }
   — in particular FAIL on: CFNetwork, Network.framework, WebKit, Security (unless
     justified), CoreTelephony, SystemConfiguration, CloudKit
FAIL if `nm -u AuraKeyboard.appex/AuraKeyboard` contains any of:
     _CFURLRequest* _NSURLSession* _nw_* _socket _connect _getaddrinfo _SSLHandshake
FAIL if the .appex bundle contains any embedded framework or dylib at all
     (find AuraKeyboard.appex -name '*.framework' -o -name '*.dylib' → must be empty)
```

**CI-3c — entitlements and dependency graph.**
```
FAIL if the keyboard target's .entitlements contains any key other than
     com.apple.security.application-groups  (and, if and only if Keychain sharing is
     ever justified, keychain-access-groups — which today it is not)
FAIL if any com.apple.developer.networking.* entitlement is present on the keyboard target
FAIL if Package.swift / Podfile / Cartfile attaches ANY dependency to the keyboard target
FAIL if the keyboard target's PBXFrameworksBuildPhase in project.pbxproj is non-empty
     beyond the allowlisted system frameworks
```

**CI-3d — manual gate, not automatable, must be in the release checklist.**
Run a release build on a device behind a proxy that logs *all* egress (e.g. a Wi-Fi hotspot with
`mitmproxy` + a DNS sinkhole), type for ten minutes across five apps, and confirm **zero** packets
attributable to the keyboard extension's process. Record the result in `notes/`. Repeat every release.
This is the evidence you show a journalist.

---

#### **CI-4 — Anti-drift rules**

```
CI-4a  Within KEYBOARD_TARGET_PATHS, FAIL on any persistence primitive:
       FileManager | .write(to: | Data(contentsOf: | NSKeyedArchiver | NSKeyedUnarchiver
       | SecItemAdd | SecItemCopyMatching | sqlite3_ | NSPersistentContainer
       | NSManagedObject | UserDefaults.standard
       EXCEPT one allowlisted line: the bundle model load in AuraClassifier.init?(bundle:)

CI-4b  Anywhere in the repo, FAIL on `requestAuthorization(for: .child`
       or on the literal `.child` within 3 lines of `AuthorizationCenter`.
       (Threat model AB-5 — this single rule prevents Aura becoming a supervision product.)

CI-4c  Anywhere, FAIL if a shield-duration constant exceeds 86_400 seconds.
       (Threat model AB-3.)

CI-4d  FAIL if any Swift file declares a type conforming to Codable inside
       KEYBOARD_TARGET_PATHS other than AuraSignal and the model-loading DTOs.
       (Prevents a second, unreviewed boundary type appearing.)

CI-4e  FAIL if app-host/keyboards/ios/AuraSignal.swift changed in a PR that does not
       also change pre-flight/03-privacy-posture.md.
       (Documentation is part of the boundary; drift between them is how the label
        stops matching reality.)

CI-4f  FAIL if PrivacyInfo.xcprivacy is missing from EITHER target once the Xcode project
       exists (the extension needs its own — finding F3), or if `plutil -lint` rejects it,
       or if either manifest's NSPrivacyCollectedDataTypes array is non-empty,
       or if NSPrivacyAccessedAPICategoryUserDefaults is declared without reason 1C8F.1.

CI-4g  FAIL if any `data.write(to:` / `Data.WritingOptions` site in the host app is not
       accompanied, within the same function, by a call that sets
       `URLResourceValues.isExcludedFromBackup = true`.
       Apple: "Set this property each time you save a file because some common file
       operations cause this property to reset to false." A one-shot exclusion at
       creation time is a bug, not a control (finding F2).

CI-4h  FAIL if any Swift file outside a documented allowlist references
       `OSLogPrivacy.sensitive` or `%{sensitive}` — it is documented as behaving
       identically to `.private` and its name invites false confidence.
```

#### **CI-5 — Claim hygiene in documentation**

*Rationale: the repo currently contains a provably false privacy claim (`02-architecture.md` §3.2,
"reconstructing the user's words from these is impossible") and `docs/claims-language.md` already forbids
absolute claims but has nothing enforcing it.*
```
Across all *.md and any user-facing string files, FAIL on (case-insensitive):
   "100% secure" | "unhackable" | "impossible to reconstruct" | "cannot be reconstructed"
   | "military-grade" | "zero-knowledge" (unless a cryptographic proof is cited)
   | "we never see" combined with "anonymous"
WARN on: "never" within 10 words of "data" in marketing copy paths — human must confirm
   the sentence is literally true.
```

---

### 4.2 Privacy code-review checklist (PR template)

Put this in `.github/pull_request_template.md` as a **required, non-deletable** section. A PR touching
`app-host/keyboards/**` cannot merge without every box ticked or explicitly N/A with a reason.

```markdown
## Privacy review (required — see docs/audits/privacy-security-audit.md)

**Boundary**
- [ ] This PR does not change `AuraSignal`. (If it does: schema hash updated, inventory table in
      `pre-flight/03-privacy-posture.md` §4 updated, `privacy-reviewed` label applied, and the change is
      justified below.)
- [ ] Nothing new is written to the App Group container.
- [ ] No new file, database, cache, or keychain item is created anywhere.
- [ ] Any new file declares an explicit data-protection class, with the reason written in the
      `StoreFile` enum, and sets `isExcludedFromBackup` **on every write** — not once at creation.
- [ ] `scripts/privacy_guard_config.json` is unchanged. (Every diff to it loosens a check; if this PR
      changes it, say which check and why, and expect pushback.)

**Text handling**
- [ ] No new code path retains typed text beyond the ring buffer.
- [ ] Any new copy of buffer contents is scoped as tightly as possible and not stored in a property.
- [ ] The sensitive-field deny/allow-list still gates every write into the buffer.
- [ ] Buffer clearing still happens on: dismiss, field change, background, memory warning, TTL.

**Derived values — the question that catches real leaks**
- [ ] For every value this PR sends across a process, file, or log boundary, I have asked:
      *if an adversary had a long sequence of these, what could they infer?* Answer written below.
- [ ] No hash, digest, checksum, encoding, or length of typed text crosses any boundary.
      (A hash of user text is user text — finding C1.)
- [ ] No new real-valued or high-cardinality quantity derived from text crosses a boundary.
      (Finding B1: three buckets, not a float.)
- [ ] Timestamps that are stored are rounded; nothing stores a precise typing time.

**Logging**
- [ ] No `os_log`/`Logger` call in the keyboard target takes any runtime argument.
- [ ] No `print`, `NSLog`, `dump`, or interpolated `assert`/`fatalError` message added.

**Network & dependencies**
- [ ] The keyboard target links no new framework and no third-party dependency.
- [ ] No networking symbol appears in the keyboard target.

**Safety**
- [ ] This PR does not add any credential, PIN, or lock that gates Aura's own controls
      (threat model AB-1).
- [ ] Shield durations remain capped at 24 h; critical-app exemptions remain non-removable
      (AB-3, AB-4).
- [ ] No third party gains read access to signals, reflections, or goals (AB-6).

**Inference risk answer (required, one paragraph):**
> …
```

The single most valuable line is the inference-risk paragraph. Checkboxes get ticked reflexively; a
required paragraph forces the author to actually think, and it creates a written record of the reasoning
for the next auditor.

---

### 4.3 Responsible disclosure and bug bounty

Aura's threat surface is small and its promise is large — that is exactly the profile where a public
disclosure policy buys disproportionate credibility, and where the *absence* of one looks evasive.

**Ship at launch (all of it fits on one page):**

1. **`SECURITY.md` in the repo and `/.well-known/security.txt` on the landing page.** Contact address
   (`security@<domain>`), PGP key, preferred language, and the promise: acknowledge within 72 hours,
   triage within 7 days, fix or explain within 90 days.
2. **Safe-harbour clause.** Explicit: good-faith research on your own device, with your own data, will not
   be pursued legally. Without this, nobody will look — and for a keylogger-adjacent product, "nobody
   independent has ever looked" is the worst possible answer to a journalist.
3. **In scope:** the keyboard extension binary, the App Group contents, the host app's local storage, the
   model download path, the privacy claims themselves ("show us a case where 'nothing you type leaves your
   phone' is false" is an explicitly in-scope finding, and should pay the top reward).
   **Out of scope:** anything requiring a jailbreak, physical access with the passcode (documented as
   accepted residual risk — see threat model §8), and social engineering.
4. **Bounty:** a solo founder with no revenue cannot run a Bugcrowd programme. Ship a **credit-and-swag
   programme at v1** with a published hall of fame, and a stated intent to add cash rewards at first
   revenue. State the numbers you *will* pay rather than implying a programme that does not exist.
5. **The high-leverage move: publish the keyboard target's source.** `02-architecture.md` §3.5 already
   proposes it. It is the only mechanism that simultaneously addresses T5 (supply chain), T8 (acquirer),
   T9 (founder drift) and the entire trust problem behind R5 (Full Access conversion). Publish the
   extension source plus the SHA-256 of `nb_v0.json` per release. The host app can stay closed.

**Do not** commission the "$5–15k third-party privacy audit" (`pre-flight/03`) before the CI rules and the
signal-schema fix land. An audit of the current design would produce this document at ten times the cost.
Sequence it as a *verification* of a fixed design, immediately pre-launch.

---

### 4.4 Breach response outline

"Breach" for Aura means something unusual, and the plan has to reflect that: **there is no server to
breach.** The realistic incidents are (1) a malicious or compromised release, (2) a discovered leak in a
shipped version, (3) a third-party dependency compromise, (4) loss of the signing identity.

| Phase | Target | Actions |
|---|---|---|
| **Detect** | — | Sources: bug-bounty report; App Store Connect security notice; Apple developer-account alert; CI-3 failure on a release build; a user report. Nominate a single monitored inbox and check it daily. |
| **Contain** | ≤ 4 h | Revoke the signing certificate and App Store Connect API keys. Pull the app from sale (App Store Connect → Pricing → Remove from Sale) — this stops new installs immediately even though it does not reach installed copies. Rotate the Apple ID password and re-enrol 2FA on new hardware keys. |
| **Assess** | ≤ 24 h | Which versions are affected. What could have left a device (be specific: buffer text? signal timeline? reflections?). How many installs on affected versions (App Store Connect). Whether the App Group container was written by the affected code. |
| **Notify** | ≤ 72 h | **GDPR Art. 33** requires notification to the lead supervisory authority within 72 hours of becoming aware, where the breach is likely to result in a risk. Given that Aura's data is health-adjacent inference (finding L3), assume **Art. 34** — direct notification of affected data subjects "without undue delay" — also applies. US: state AG notification per the applicable state breach statutes; **Washington MHMD-covered data has its own exposure and a private right of action** (L3). Draft the notification templates *now*, while calm. |
| **Communicate** | ≤ 72 h | One post, plain language, on the landing page and in-app: what happened, what data, what you did, what the user should do, what changes. No "we take your privacy seriously." Publish the timeline including the parts that look bad. |
| **Remediate** | ≤ 7 d | Ship the fix. Force-migrate or purge affected local data on next launch. Add the CI rule that would have caught it — every incident must produce a new rule in §4.1 or an explicit note that no rule could have. |
| **Post-mortem** | ≤ 14 d | Public write-up. Update this audit and the threat model. |

**Pre-write these three artefacts before launch, not during an incident:** the user-facing notification
template, the supervisory-authority notification template, and a "kill switch" plan — because Aura has no
server, there is no remote disable, so the only lever is an expedited App Store update plus a local
version check the host app performs against a static, signed JSON file. Decide now whether to build that
version-check (it is the only remote control that exists, and it is itself a network call from the host
app — which is acceptable, but must be declared).

---

## 5. Legal and regulatory posture

**Not legal advice.** This is research to brief a lawyer with, and it should be attached to
`pre-flight/02-fda-lawyer-consult-briefing.md` — which currently asks about FDA/SaMD and says nothing
about any of the below.

**Two findings up front, because they invert assumptions the repo is built on.**

1. **"It never leaves the device" is not a legal defence under California's wiretap statute.** CIPA
   § 631(a) reaches anyone who *"attempts to read, or to learn the contents or meaning"* of a
   communication in transit. There is no transmission element to defeat. **L4.**
2. **The FDA/SaMD question and the EU AI Act question are the same question.** Under
   MDCG 2025-6 / AIB 2025-1, an app that qualifies as a medical device under MDR lands in Class IIa,
   which requires a notified body, which makes it automatically high-risk under AI Act Art. 6(1). The
   wellness/medical line therefore governs two regimes at once, and crossing it once is business-ending
   for a solo founder. **L5.**

**Division of labour.** A parallel workstream produced
[`docs/compliance/regulatory-landscape.md`](../compliance/regulatory-landscape.md) while this audit was
running, and it covers the AI Act, GDPR and US state health-privacy law in more depth than is reproduced
here. **That document is the reference for L1–L3.** This section records the short version, my own
additions, and — importantly — the two places where the two documents **disagree**, which a human needs
to resolve rather than average.

### L1 · EU AI Act — the answer is better than feared, and it is one product decision from reversing

**Aura is not an "emotion recognition system."** Art. 3(39) requires inference *"on the basis of their
**biometric data**"*, and the Commission's *Guidelines on Prohibited AI Practices* (Feb 2025) settle it
with a paradigm example at ¶251: an AI system inferring emotions **from written text** is *"not based on
biometric data and therefore does not fall within the scope of the prohibition"*, whereas one inferring
emotions **from keystroke (way of typing)** *is*. Aura reads *what* is typed, not *how*. That single
distinction defeats Art. 5(1)(f), Art. 50(3) and Annex III 1(c) at once. Detail and sourcing:
`regulatory-landscape.md` §3.2.

**The obligation that does bite: Art. 50(1)**, the "you are talking to an AI" disclosure, which applies
from **2 August 2026** — one week from this audit. It is a *provider* obligation, it reaches non-EU
developers under Art. 2(1)(a), and it costs one line of UI in the reflection chat. It must be in the chat
UI, not only the terms, because Art. 50(5) requires it *"at the latest at the time of the first
interaction."* `regulatory-landscape.md` §3.4.

**My addition — the thing that makes this section urgent rather than reassuring.** The AI Act's answer
and this audit's finding **L6** are the same fact seen from two sides: the *only* thing keeping Aura out
of the AI Act's most dangerous category is that it does not use typing dynamics — and
`04-risk-register.md` R7 currently recommends adding typing speed. The regulatory conclusion above has a
one-line expiry date sitting in a planning document. That is why L6 is rated High and why it belongs in
`00-v1-scope.md` §C as an anti-goal, not in a risk register as a mitigation.

### L2 · GDPR and ePrivacy — on-device is probably out of scope, but not for the reason the repo assumes

**Controllership.** The strong argument is that a developer who never receives, transmits, or can access
the data does not "determine the purposes and means" of any processing *it performs*. The honest caveat is
*Fashion ID* (C-40/17) and *Wirtschaftsakademie* (C-210/16), where the CJEU stretched joint controllership
to parties that benefited from processing they did not perform — though in every such case data actually
flowed to someone. Unsettled, low risk, and the correct architecture regardless.
`regulatory-landscape.md` §4.

Two consequences worth stating plainly, because they are load-bearing for decisions elsewhere in this
audit:
- **The household exemption (Art. 2(2)(c)) protects the user, not Aura.** *Lindqvist* and *Ryneš* read it
  narrowly. Do not lean on it.
- **Controllership begins the instant anything leaves the device.** That is the real cost of the
  accountability-partner SMS and of "opt-in aggregate stats" — not the bandwidth, the status change. It
  is also why the `MFMessageComposeViewController` design in **L8** is worth more than it looks: it keeps
  Aura outside controllership entirely.

**My addition — one hook neither document has closed: ePrivacy Art. 5(3).** The Directive covers *"the
storing of information, or the gaining of access to information already stored, in the terminal equipment
of a subscriber or user"*, and EDPB Guidelines 2/2023 read that scope well beyond cookies, into
application-level storage. It applies **independently of whether any personal data leaves the device**,
which is exactly the assumption Aura's whole posture rests on. The likely answer is that Aura falls within
the *"strictly necessary in order to provide an information society service explicitly requested by the
user"* exemption — writing your own app's state for the feature the user asked for. **UNVERIFIED: I was
not able to confirm this against the EDPB text within this audit.** It is cheap to ask and expensive to
discover late, so it is item 19 in §8 and belongs in the `pre-flight/02` brief.

### L3 · Inferred emotional state — the EU answer and the US answer diverge sharply

**EU: probably not Art. 9 special-category data.** The Art. 9(1) list is exhaustive and "emotion" is not
on it. The biometric route fails because GDPR's Art. 4(14) definition is *narrower* than the AI Act's —
it requires data "which allow or confirm the unique identification". The live route is Art. 4(15) "data
concerning health", which expressly includes mental health, and it is genuinely unsettled: academic
consensus places text-derived emotion outside Art. 9, but **a persistent, longitudinal profile of
emotional dysregulation, marketed as a wellness product, starts to look like it reveals mental-health
status.** `regulatory-landscape.md` §4.

**Note how neatly that converges with findings B1, B2 and A1.** The recommended mitigation — *keep scores
ephemeral and per-message; do not compute long-term mental-state trend metrics* — is the same change this
audit recommends on purely technical grounds. Coarse levels, transition-only emission and 14-day retention
are simultaneously the privacy fix, the forensic-exposure fix, and the Art. 9 argument. **That is the
strongest possible reason to do it: four independent lines of reasoning arrive at one design.**

**US: Washington's My Health My Data Act is the real exposure, and it is rated ~70% likely to apply.**
"Collect" is statutorily defined to include **"infer"** and **"derive"**, and the Act expressly covers
data *"derived or extrapolated from nonhealth information … by algorithms or machine learning."* That
language was drafted for exactly what Aura does. It carries a **private right of action** with
fee-shifting via the Consumer Protection Act, and it requires a **standalone** consumer-health-data
privacy policy behind its own distinct link — which cannot be satisfied by a section inside the general
policy. `regulatory-landscape.md` §6.1 has the compliance checklist; treat it as the highest-priority
legal item after the lawyer consult.

**And the same trap again:** MHMD's definition of biometric data at RCW 19.373.010(4)(b) expressly
includes *"keystroke patterns or rhythms."* Finding **L6**, third time.

### Two disagreements between this audit and `regulatory-landscape.md` — do not average them

| Question | `regulatory-landscape.md` | This audit | Who decides |
|---|---|---|---|
| **California SB 690** — the bill that would add a "commercial business purpose" exemption to CIPA §§ 631/632/632.7 | "Watch SB 690 (Aug 2026)" — treated as a live prospect | **It was gutted on 2 July 2026.** Its scope was amended down to § 637.2 alone; the exemption was deleted. It sits in Assembly Appropriations ([leginfo](https://leginfo.legislature.ca.gov/faces/billStatusClient.xhtml?bill_id=202520260SB690)). Any plan that relies on it is wrong. Whether it revives before the session ends 31 Aug 2026 is **UNVERIFIED** | Check the bill status directly; it is a one-minute lookup and it changes the CIPA risk rating |
| **FTC Health Breach Notification Rule** | "Probably yes (~50%)" | **Probably no.** A "personal health record" requires *"technical capacity to draw information from multiple sources"* — Aura draws from one — and "breach of security" means acquisition *"without the authorization of the individual."* The rule as amended: [89 FR 47028](https://www.federalregister.gov/documents/2024/05/30/2024-11868/health-breach-notification-rule), effective 29 July 2024. **But any cloud sync, analytics SDK, or crash log carrying scores flips it** | Counsel. Note both documents agree on the *action* — scrub crash reports, do not ship the Twilio path — so the disagreement does not block anything |

Both documents also **independently reach the same conclusion on keystroke dynamics** (`§9.1` there,
**L6** here) from different starting points. When two separate analyses converge on one prohibition, that
is the one to write into scope first.

### L4 · **High** · The person being messaged never consented — and CIPA has no transmission element

**Federal exposure is low, and for a reason worth knowing.** The Wiretap Act's definition of "electronic
communication" (18 U.S.C. § 2510(12)) carries an interstate-commerce element, and courts have held that
keystrokes captured before transmission fall outside it:

> "use of a keylogger will not violate the Wiretap Act if the signal or information captured from the
> keystrokes is not at that time being transmitted beyond the computer on which the keylogger is
> installed" — *United States v. Barrington*, 648 F.3d 1178 (11th Cir. 2011)
> ([PDF](https://media.ca11.uscourts.gov/opinions/pub/files/200915295.pdf)); accord *United States v.
> Ropp*, 347 F. Supp. 2d 831 (C.D. Cal. 2004); *Rene v. G.F. Fishers*, 817 F. Supp. 2d 1090 (S.D. Ind.
> 2011) ([PDF](https://www.govinfo.gov/content/pkg/USCOURTS-insd-1_11-cv-00514/pdf/USCOURTS-insd-1_11-cv-00514-0.pdf)).

Note precisely *why* this works, because the repo's instinct is wrong about it: **contemporaneity is not
the defence** — a keyboard captures in real time, so contemporaneity is satisfied. The commerce element is
what saves you. And § 2511(2)(d)'s one-party consent covers the user's own side.

**State exposure is the real problem, and California is the worst of it.** *Rene* is the warning: the
federal claim failed and the **state** claim proceeded, precisely because the state statute lacked the
commerce clause. Pennsylvania (18 Pa. C.S. § 5703) and Washington (RCW 9.73.030) have the same gap.
Under California's CIPA § 631(a):

| Element | Aura's position |
|---|---|
| *"attempts to read, or to learn the contents or meaning"* | **No transmission required.** Reading `documentContextBeforeInput` and scoring it is squarely within the verb. "Nothing leaves the phone" answers a question the statute does not ask. |
| Consent | The user consents. **The recipient does not** — and under *Javier v. Assurance IQ* (9th Cir. 2022) consent must be **prior**. Since D1's fix now buffers `before + after`, Aura also ingests the *inbound* side of a thread. |
| *"aids, agrees with, employs, or conspires"* | Reaches the vendor supplying the apparatus, not only the eavesdropper. |
| § 632.7(d)(3) | Expressly defines "communication" to include *"voice, data, or image"* between two cellular phones. This is the sleeper provision for a phone-to-phone messaging context. |
| Remedy | § 637.2: **$5,000 per violation, no actual damages required.** Suits can be brought in California Superior Court, where the Article III standing defence in *In re BPS Direct* (3d Cir., 11 May 2026, [PDF](https://www2.ca3.uscourts.gov/opinarch/233235p.pdf)) — mere capability is not injury — does not apply. |

**Correction to a common assumption:** California **SB 690**, widely expected to add a "commercial
business purpose" exemption to §§ 631/632/632.7, **has not passed and was gutted on 2 July 2026** — its
scope was amended down to § 637.2 alone, deleting the exemption
([leginfo](https://leginfo.legislature.ca.gov/faces/billStatusClient.xhtml?bill_id=202520260SB690)).
Any plan that relies on SB 690 rescuing § 631 defendants is wrong. Whether it revives before the session
ends 31 August 2026 is **UNVERIFIED**.

**Clean wins worth recording** so nobody re-litigates them: § 638.51 trap-and-trace does not fit (pen
registers capture routing information *"but not the contents"*; Aura does the opposite). Massachusetts
ch. 272 § 99 has no "electronic communication" category at all. Illinois 720 ILCS 5/14-2(a)(3) reaches
electronic communications only against **non-parties**, and Aura's user is a party. **BIPA does not reach
a semantic text classifier** — 740 ILCS 14/10's list is closed and expressly excludes *"writing samples."*

**Best available defence, and it is temporal, not architectural.** Aura reads a *draft* — text that is not
yet, and may never be, a communication. That argument is strongest when the buffer holds only what the
user is composing, and weakest now that `syncFromDocument` captures `documentContextAfterInput` as well.

**Resolution.**
1. **Do not buffer `after`.** Reverting to `before` only costs some classifier context and materially
   strengthens the "this is a draft, not a communication" position. Raise it with counsel before
   accepting the accuracy trade.
2. Put CIPA § 631(a) / § 632.7 explicitly in the `pre-flight/02` brief. It is currently absent, and it is
   a larger near-term exposure than FDA.
3. Do not rely on the privacy policy to cure it. *Javier* requires prior consent, and *Calhoun v. Google*,
   113 F.4th 1141 (9th Cir. 2024) applies an objective reasonable-user standard to what disclosure
   achieves.

### L5 · **High** · MDR qualification and AI Act high-risk are one decision, not two

`04-risk-register.md` R2 and `pre-flight/02` treat medical-device risk as an FDA question. In the EU it is
the same question *and* it is the gate to the AI Act's high-risk regime.

**MDR Art. 2(1)** defines a medical device to include **software** *"intended by the manufacturer"* for
*"diagnosis, prevention, monitoring, **prediction, prognosis**, treatment or alleviation of disease"*
([text](https://www.medical-device-regulation.eu/mdr-article-2-definitions/)).

**Annex VIII Rule 11**, quoted in **MDCG 2019-11 Rev.1** (June 2025 — note there *is* a revision;
[PDF](https://health.ec.europa.eu/document/download/b45335c5-1679-4c71-a91c-fc7a4d37f12b_en?filename=mdcg_2019_11_en.pdf)):

> "Software intended to provide information which is used to take decisions with diagnosis or therapeutic
> purposes is classified as **class IIa** … Software intended to monitor physiological processes is
> classified as class IIa … All other software is classified as class I."

MDCG confirms sub-rule 11a *"is generally applicable to all MDSW"* — so qualification almost always means
Class IIa, not Class I.

**The linkage.** AI Act Art. 6(1) makes a system high-risk where it is a product covered by Annex I
harmonisation legislation **and** is required to undergo third-party conformity assessment.
**MDCG 2025-6 / AIB 2025-1** (June 2025, joint AI Board + MDCG,
[PDF](https://health.ec.europa.eu/document/download/b78a17d7-e3cd-4943-851d-e02a2f22bbb4_en?filename=mdcg_2025-6_en.pdf))
maps it directly:

| MDR class | Notified body? | AI Act Art. 6(1) high-risk? |
|---|---|---|
| Class I (non-sterile, non-measuring, non-reusable surgical) | No | **No** |
| Class I (sterile / measuring / reusable surgical) | Yes | **Yes** |
| **Class IIa, IIb, III** | **Yes** | **Yes** |

and states that *"most MDAI are classified as Class IIa (MDR), B (IVDR), or above, meaning that they
require a notified body."*

**So the entire regulatory fate of Aura in the EU turns on one binary:** stay outside MDR qualification,
or become a Class IIa device requiring a notified body **and simultaneously** a high-risk AI system. The
second branch is not a cost line for a solo founder; it is a different company.

**Intended purpose governs, not technology.** MDCG 2019-11 Rev.1 §3.1: *"the intended purpose, as
described by the manufacturer of the software is relevant for the qualification and classification of any
device."* **This means `docs/claims-language.md` is not a marketing document — it is the primary
regulatory control in the product.** That reframing should be written into the top of that file.

The RED list there is already well drawn. Two additions the research supports: avoid **any disease name**
(BPD, anxiety, depression, bipolar, TLE) even in founder-story context, and avoid **any "detects" or
"predicts" verb applied to a mental state**, because "prediction, prognosis" is in the Art. 2(1) verb list
verbatim. "Reduces impulsive messaging", "digital wellbeing", "helps you pause" sit outside.

**UNVERIFIED:** MDR Recital 19 (the "software intended for lifestyle and well-being purposes is not a
medical device" sentence) could not be retrieved verbatim — EUR-Lex blocks automated access. Its substance
is well established and consistent with the above, but get the exact wording from counsel.

### L6 · **High** · Keystroke-dynamics signals are an architectural prohibition, on both continents

`04-risk-register.md` R7 currently recommends, as the mitigation for classifier quality:

> *"combine linguistic score with behavioral signals (**typing speed**, length, time-of-day) rather than
> text alone"*

**Do not do this.** Adding keystroke dynamics would, in one change:
- make Aura an **emotion recognition system** under the AI Act on the biometric limb, rather than
  arguing about whether text inference qualifies (see L1);
- create a live claim under Washington MHMD's *"other unique biological patterns or characteristics"*
  clause (RCW 19.375.010), which carries a private right of action (see L3);
- strengthen every wiretap theory in L4 by making the capture behavioural rather than semantic.

Treat it as a hard prohibition in `00-v1-scope.md` §C, and **amend R7's mitigation text**, which currently
points the project at it.

**This is not hypothetical for the current code.** `AuraSignal.messageLengthSnapshot`, sampled every 3
seconds (finding **B2**), *is* a coarse typing-cadence series. Bucketing it — already recommended on
privacy grounds — also removes this exposure. That is now two independent reasons for the same one-line
change.

### L7 · **Medium** · The FTC Health Breach Notification Rule does not reach Aura — but §5 does

The HBNR (as amended, [89 FR 47028](https://www.federalregister.gov/documents/2024/05/30/2024-11868/health-breach-notification-rule), 30 May 2024, effective 29 July 2024) does not apply, on independent
grounds: "breach of security" means *"acquisition … without the authorization of the individual"*, and a
"personal health record" requires *"technical capacity to draw information from multiple sources"*.
Aura draws from one.

**What flips it:** any cloud sync, any crash log carrying scores, any analytics SDK. Every FTC health
enforcement action of the last five years — GoodRx, BetterHelp, Cerebral, Monument — is a
**disclosure-to-third-parties** case. The deferred items in `pre-flight/03` §6 are precisely the ones that
would convert this from "does not apply" to "applies."

**The live risk is FTC Act §5, and it is representational.** If Aura claims "nothing leaves your device,"
that must be literally true — which is the whole subject of this audit. Note also the *Cerebral* order's
specific count for *"buried disclaimers about its data sharing practices in dense privacy policies."*
**Disclosing the classifier only in the privacy policy is itself an FTC theory**, and it independently
fails *Javier* (prior consent) and *Calhoun v. Google*, 113 F.4th 1141 (9th Cir. 2024) (objective
reasonable-user standard). The disclosure has to be in the onboarding flow, in plain language, before the
permission — which is what `pre-flight/03` §8 now specifies.

### L8 · **Medium** · The Twilio accountability-partner feature fails on consent — and there is a clean fix

Deferred (`00-v1-scope.md` §B-7), but the design as sketched in `planning/02-architecture.md` §2.6 would
not survive contact with either the law or the carriers.

**TCPA § 227(b) statutory exposure is probably low** — *Facebook v. Duguid*, 592 U.S. 395 (2021) requires
an ATDS to have *"the capacity to use a random or sequential number generator"*, which a single stored
number does not. **But the consent problem is structural and the user cannot cure it:** § 227(b) requires
the consent of *"the called party"*, which *ACA Int'l v. FCC*, 885 F.3d 687 (D.C. Cir. 2018) confirms is
the current subscriber. There is no third-party or intermediary consent doctrine.

**The binding constraint is Twilio's own policy, not a lawsuit.** Twilio's Messaging Policy requires that
*"all consent must be freely given by each recipient to each sender for each message subject"* and that
*"blanket consents or consents provided on behalf of a third party are not acceptable."* Aura's design —
the user types their friend's number — **is** third-party consent. A truthful A2P 10DLC campaign
registration describing that flow is likely to fail carrier vetting outright.

**Status corrections as of July 2026, because the commonly cited rules have moved:**
- The FCC's **one-to-one consent rule was vacated** — *Insurance Marketing Coalition Ltd. v. FCC*,
  127 F.4th 303 (11th Cir., 24 Jan 2025)
  ([PDF](https://media.ca11.uscourts.gov/opinions/pub/files/202410277.pdf)).
- The **revocation rule is partly waived**: **DA 26-12** (6 Jan 2026,
  [PDF](https://docs.fcc.gov/public/attachments/DA-26-12A1.pdf)) extends the waiver of the
  "unrelated matters" component of § 64.1200(a)(10) to 31 January 2027. The rest is in force — honour
  STOP/QUIT/END/REVOKE/OPT OUT/CANCEL/UNSUBSCRIBE within ten business days, and no exclusive revocation
  channel.

**The fix, and it is the single most valuable design recommendation in this section: send the SMS from the
user's own phone via `MFMessageComposeViewController`, not from a server via Twilio.** One change:
- removes the TCPA "maker of the call" exposure — under FCC 15-72 this moves Aura from the *Glide* fact
  pattern (app provider is the maker) to better than *TextMe* (the user is the maker);
- removes the carrier/A2P registration problem entirely;
- keeps the message off Aura's infrastructure, so no controller relationship arises in the EU (see L2);
- and preserves the "no servers" claim, which is Aura's strongest asset.

The cost is that the message requires a tap. For a product whose entire thesis is *deliberate friction
before you send something*, that is not a cost.

**If it is ever built anyway:** do not brand the message. No app name, no link, no "sent via Aura."
Washington's CEMA reaches *commercial* texts and plugs into the Consumer Protection Act (treble damages
plus fees); Florida's FTSA is limited to "telephonic sales calls". A genuinely non-commercial,
user-composed message stays outside both. Branding it does not.

---

## 6. The claim, rewritten

The brief for this audit asked for a direct answer: if *"nothing you type ever leaves your phone"* is
unsupportable as written, say so and say what wording would be true.

### 6.1 The verdict

**About the text itself, the claim is true today and defensible.** No code path writes typed text to disk
or to a network. The keyboard links no networking framework. iOS has no swap file, so the buffer cannot
reach disk through paging. `TextRingBuffer` zeroises. Apple's own sandbox blocks exfiltration when Full
Access is off. That is a genuinely strong position.

**As a statement about the product, the claim is misleading**, because a reasonable reader hears "Aura
keeps nothing," and Aura keeps:

- a psychological-state time series, currently at full floating-point precision, sampled every 3 seconds
  and derived from the words themselves;
- the user's reflection transcripts and goal text, for up to 2 000 entries and effectively forever;
- all of it in a container that is included in device backups, which are not end-to-end encrypted by
  default and cannot be made so at all by a user in the UK.

The sentence is doing work it has not earned. It is also, right now, contradicted by a checked-in file
that logs a hash of the user's characters (C1) and by a design document that plans a crash SDK (H4) whose
documented behaviour is to transmit register contents in which short typed strings are recoverable.

### 6.2 Wording that is true today

Safe to use immediately, with no code changes:

> **Aura has no servers and no account. What you type is analysed on your phone, in memory, and is never
> written to disk or sent anywhere. The keyboard has no networking code in it at all.**

Each clause maps to a mechanism: no servers (architecture), analysed on-device (the classifier is in the
extension), never written or sent (PG004/PG006 + the network-egress test), no networking code (PG003 +
`otool -L` at release).

**Do not append "so there's nothing to lose"** or any variant. There is.

### 6.3 Wording that becomes true after four changes

Once B1/B2/B3 land (3-level enum, transition-only emission, rounded timestamps, `appBundleID` removed),
F2 lands (backup exclusion, verified), A1 lands (retention + `.complete` + re-auth), and C1/H4 are closed:

> **Nothing you type ever leaves your phone — and nothing you type is ever written down, even on your
> phone. Aura keeps only a coarse note of when it stepped in, plus whatever you chose to write in Aura
> itself. It's not in your iCloud backup. You can delete all of it in one tap.**

That is a stronger claim than the original *and* it is checkable line by line, which is the point.

### 6.4 The three sentences to retract now

| Where | Text | Why |
|---|---|---|
| `planning/02-architecture.md` §3.2 | *"Reconstructing the user's words from these is impossible."* | False as written (**B1**). It is the load-bearing sentence of the whole posture and it has never been analysed. |
| `planning/04-risk-register.md` R4 | *"Nothing to breach — no text stored to steal."* | There is something to steal, and it is health-adjacent. |
| `planning/archive/00-reconciliation-iotone.md` J2 | *"Document privacy analysis: show why reconstruction is impossible."* | Instructs the team to justify a predetermined conclusion. Replace with "quantify what the signal leaks and reduce it until the answer is acceptable." |

`pre-flight/03-privacy-posture.md` has been revised in this pass; the three above are owned elsewhere and
are reported rather than edited.

---

## 7. What was not verified

Stated explicitly so nobody mistakes this document for a clean bill of health.

**Not verified because it cannot be, here.** No Swift was compiled or run; no iPhone was involved. Every
runtime claim is source-derived. In particular, none of the following has been observed: the actual
protection class of the App Group plist on device; whether `isExcludedFromBackup` is honoured on an App
Group path; what a real Aura crash report contains; whether real apps set the text traits that finding
D1's fix depends on; the true keyboard memory footprint; or whether the keyboard extension in fact makes
zero network requests. All are in the release checklist in `pre-flight/03` §7.

**Not verified because Apple has published nothing.** Flagged inline as UNVERIFIED, collected here:

| Question | Status |
|---|---|
| Are App Group containers included in iCloud / iTunes backups? | Only an Apple DTS forum reply, hedged, ending "it's easy enough for you to test." No documentation. **Test it.** |
| Is `isExcludedFromBackup` honoured on App Group container paths? | Undocumented. Apple describes it for the app container. |
| Can the App Group `UserDefaults` plist be excluded from backup, or given a protection class that survives? | Undocumented; `cfprefsd` owns the file. Assume no — another reason to move off `UserDefaults` (**H3**). |
| Does `com.apple.developer.default-data-protection` reach App Group containers, and does the extension's or the containing app's entitlement govern? | Undocumented. Do not use it. |
| Has Advanced Data Protection been restored in the UK? | Apple's unavailability notice (Sept 2025) is still live and unamended. **Assume unavailable.** |
| Are `%{private}` values written to `.tracev3` and redacted at read time, or never written? | Undocumented. Treat `%{private}` as protecting against casual disclosure only. |
| Fresh-device default for "Share iPhone Analytics" | Undocumented. TestFlight crash sharing is unconditional either way. |
| Must `NSPrivacyCollectedDataTypes` (not just required-reason APIs) be declared per-extension? | Apple's per-bundle statement covers only required-reason APIs. Declare in both. |
| Where does an inferred emotional state belong in Apple's data-type taxonomy? | No Apple rule resolves it. `SensitiveInfo` does not enumerate mental health; `Health` is defined as user-provided. Over-declare if it is ever transmitted. |
| Which iOS version granted keyboards read access to App Group containers? | Apple published no release note. Cite the behaviour, not a version. |
| Can a keyboard without Full Access read a shared **keychain** access group? | Undocumented, and plausible given that App Group reads are permitted. **Test before putting anything in a shared keychain group.** |
| Does the iOS keyboard sandbox still block `UIPasteboard` without Full Access on iOS 17–26? | Last independent testing found is from 2022, before the system paste-permission changes. |

**Not covered by this audit at all.** Android (out of v1 scope). The classifier's accuracy, bias, and
threshold behaviour — `planning/06-classifier-design.md` and `docs/KNOWN-ISSUES.md` KNOWN-4 own that, and
it is a safety question in its own right: a stored escalation label that is wrong 37% of the time
(reported macro-F1 0.626) is a defamation-of-self risk, and it is another argument for short retention.
The Screen Time / `FamilyControls` implementation, which did not exist at audit time beyond identifiers.
The reflection LLM's outputs, which are a distinct safety surface (what the bot says to a distressed
person) and need their own review.

---

## 8. Prioritised remediation

Ordered by (blast radius × how cheap the fix is), not by severity alone. Items marked **↯** get more
expensive the longer they wait, because other code is about to depend on them.

### Do before any more host-app code is written

| # | Action | Finding | Owner |
|---|---|---|---|
| 1 ↯ | **Reduce the signal to a 3-level enum + rounded timestamp + length bucket; emit on transition only; delete `appBundleID`.** Mirror the change in `SignalDigest.peakScore`. | B1, B2, B3 | keyboard + host |
| 2 | Move `AuraSignal` out of `SignalEmitter.swift` into its own `AuraSignal.swift`, and add CI-1a so it can never be duplicated again. | H1 | keyboard |
| 3 | Delete `derivedHash` from `pre-flight/spike-1-keyboard-read/README.md`. One line. | C1 | pre-flight |
| 4 | Fix the two `privacy_guard.py` constants (CI-2c) and add the trigram-hash regression fixture. Wire the guard into a required GitHub Actions check. | G1, G2 | ci |

### Do before the first TestFlight build

| # | Action | Finding | Owner |
|---|---|---|---|
| 5 | Sensitive-field allow-list on the buffering path, using the existing `ProxyTraits`. Add a `textContentType` accessor. | D1 | keyboard |
| 6 | Clear the buffer on trait change, memory warning, and a 30 s idle TTL (the dismiss paths are already done). | D2 | keyboard |
| 7 | `isExcludedFromBackup` on every Aura file, re-applied on every write; verify with the backup test. | F2 | host |
| 8 | Age-based retention pruners: 14 days for signals, 90 days for reflections. Change the host document to `.complete`. | A1 | host |
| 9 | Crash-report inspection gate — **TestFlight shares crash reports unconditionally**, so this cannot wait for launch. | C2 | release |
| 10 | Replace `auraDiag`'s `String` parameter with `StaticString` or a closed enum. | H7 | keyboard |
| 11 | `PrivacyInfo.xcprivacy` in **both** targets, with `1C8F.1` + `CA92.1` + `C617.1`. Submission is rejected without it. | F3 | ios |

### Do before submission

| # | Action | Finding | Owner |
|---|---|---|---|
| 12 ↯ | **Ask App Review about Guideline 4.4.1** in the same batch as the Family Controls request. Long lead; the answer can invalidate the architecture. | K1 | pre-flight |
| 13 | AB-1…AB-10: the "Is Aura yours?" screen, the 24 h cap, the non-removable critical-app exemptions, the unconditional shield release. Amend `00-v1-scope.md` §A-4 and §C. | E2 | scope + host |
| 14 | Retract the three false claims in §6.4. | — | planning |
| 15 | Move the signal queue off `UserDefaults` onto `AppGroupFileStore` (`Library/Caches/`) so the protection class and backup flag are under Aura's control. | H3, F1, F2 | keyboard + host |
| 16 | `SECURITY.md` + `security.txt` + safe-harbour clause. | — | repo |
| 17 | Binary-level `otool -L` / `nm -u` check on the built `.appex`, plus the proxy egress test. This is the evidence for the central claim. | CI-3b | ci + release |
| 18 | Correct `FullAccessGate`'s capability table for read access, and decide the consent model that follows from it. | F4 | keyboard |

### Legal items — none of these are engineering work, and all of them are cheap now and expensive later

| # | Action | Finding | Owner |
|---|---|---|---|
| 19 ↯ | **Add the AI Act Art. 50(1) disclosure line to the reflection chat UI. It applies 2 August 2026 — one week away.** One line of UI, in the chat itself, not the terms (Art. 50(5) requires it at first interaction). | L1 | host |
| 20 ↯ | **Rewrite `pre-flight/02-fda-lawyer-consult-briefing.md`.** It asks only about FDA/SaMD. Add: CIPA § 631(a) and § 632.7 (the recipient's non-consent); the MDR Rule 11 × AI Act Art. 6(1) linkage; Washington MHMD regulated-entity status; and whether ePrivacy Art. 5(3) reaches on-device storage. One consult, four questions, instead of four consults. | L4, L5, L3, L2 | pre-flight |
| 21 | **Resolve the two disagreements with `docs/compliance/regulatory-landscape.md`** (SB 690 status; FTC HBNR applicability). The SB 690 one is a one-minute bill-status lookup and changes the CIPA rating. | §5 | founder |
| 22 | **Amend `04-risk-register.md` R7.** Its mitigation currently points the project at typing-speed signals, which is the one addition that would make the regulatory position materially worse on both continents. | L6 | planning |
| 23 | **Reframe `docs/claims-language.md`** as the primary regulatory control, not marketing copy — MDR qualification turns on stated intended purpose. Add: no disease names anywhere, and no "detects"/"predicts" verb applied to a mental state ("prediction, prognosis" is in MDR Art. 2(1) verbatim). | L5 | docs |
| 24 | **Decide whether to keep buffering `documentContextAfterInput`.** Dropping it costs classifier context and materially strengthens the "this is a draft, not a communication" position under CIPA. Founder + counsel decision, not an engineering one. | L4, D1 | scope |
| 25 | If the accountability partner is ever built: `MFMessageComposeViewController` from the user's own device, never Twilio. Record the reasoning now so it is not re-litigated. | L8 | scope |
