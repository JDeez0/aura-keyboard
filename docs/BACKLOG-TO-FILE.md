# Aura — Backlog to file as GitHub issues

Generated 2026-07-26 from a twelve-agent audit and build pass over the whole repository.
**This file is a staging artifact.** Once these are filed on `JDeez0/aura-keyboard` it can be deleted —
the issue tracker is the source of truth, not this file.

**96 issues** — P0: 24, P1: 37, P2: 26, P3: 9

P0 = blocks the next real decision or is actively wrong. P1 = needed before Phase 1 closes.
P2 = needed before launch. P3 = worth doing, not urgent.

---

# P0

## 1. Create the Xcode project so any Swift code can be compiled

`P0` · `ios` · `blocked-external` · `ci` · _from the ci-infrastructure pass_

**There is no `.xcodeproj`, `.xcworkspace` or `Package.swift`. ~30 Swift files (6,674 lines) have never been type-checked on any machine.** Nothing in CI can change this from Linux.

Blocked until it exists:
- `swift.yml` build/test jobs (currently **skipped** — deliberately *not* `continue-on-error`, so they read as "not run", never "passed")
- the Swift half of `parity.yml`, so a Python↔Swift divergence **cannot be detected by any automated means**
- SwiftLint locally, the `otool`/`nm` binary egress proof, and every on-device measurement

**Resolution:** someone with a Mac creates the project with targets `AuraHost` + `AuraKeyboard` (+ test targets), commits it, and the existing workflows start running with no edit.

**Until then, treat every green `swift` check as evidence of nothing.** This is arguably the single highest-leverage blocked task in the repo — a large volume of carefully-written but entirely unverified Swift is accumulating.

---

## 2. Fix 12 privacy-guard findings in the keyboard target

`P0` · `privacy` · `ios` · `bug` · _from the ci-infrastructure pass_

`python3 scripts/privacy_guard.py` reports **12 blocking findings** across 216 scanned files. These are the reason the guard exists; `privacy-guard.yml` should be a required check, and it cannot be until they are resolved.

**PG009 (audit CI-1a) — duplicate `struct AuraSignal` declarations:**
- `app-host/keyboards/ios/SignalEmitter.swift:25`
- `app-host/ios/AuraHost/Core/Models/AuraSignal.swift:47`

Duplicates of the App Group **wire type** drift apart silently and then encode/decode mismatched formats. Keep one, import it.

**PG008 (audit CI-2a/2b) — keyboard logs runtime values:**
`AuraClassifier.swift:60` (an *unconstrained sink*: every current and future caller logs unredacted), `AuraKeyboardController.swift:206,224,226`, `SignalEmitter.swift:126`.

The rule is **constant-only logging in the keyboard target**, because `%d` on an `Int` is not redacted either — banning only `%{public}` misses the real case.

**PG007 + PG008 — `pre-flight/spike-1-keyboard-read/README.md:72,111,112,133.** Line 111 is a **verified leak**:
```swift
let derivedHash = abs(sample.hashValue % 1000)
```
logged at `%d` and described in its own comment as "a derived signal — never the raw text". **It is a 10-bit fingerprint of typed text.** Worse, this file is a spike README — **contributors are told to copy this code.**

**Resolution:** fix the source; do not add suppressions.

---

## 3. Resolve the iPhone 15 vs iPhone 15 Pro device mismatch before on-device work begins

`P0` · `decision-needed` · `ios` · `blocked-external` · _from the claims-verification pass_

The repo standardises on the founder's **iPhone 15** (`planning/05-stack.md:86`, `planning/09-dependency-risk-matrix.md:26`, `pre-flight/spike-2-screentime-shield/README.md:12`). Every LLM benchmark it cites is for an **iPhone 15 Pro** — different SoC (A17 Pro vs A16) and, per the cited source itself, 8GB vs 6GB RAM.

**More seriously:** Apple Intelligence, and therefore the Foundation Models framework, requires "iPhone 15 Pro models, and iPhone 16 models or later" (https://support.apple.com/en-us/121115, retrieved 2026-07-26). **The base iPhone 15 is excluded, so any Foundation Models path cannot be tested at all on the current device.**

Phi-4-mini at 4-bit is 2.16GB of weights before KV cache (https://huggingface.co/mlx-community/Phi-4-mini-instruct-4bit) — a materially different proposition on a 6GB device.

**Resolution — pick one and record it:**
- **(a) RECOMMENDED** — acquire or borrow an iPhone 15 Pro / 16 for device work. Cheapest way to de-risk both the deep tier *and* the Apple-native alternative, and the on-device acceptance criteria are unmeasurable without it.
- **(b)** Keep the iPhone 15 and drop Foundation Models from consideration, accepting that the deep tier must be a bundled model sized for 6GB and that published Pro benchmarks do not transfer.
- **(c)** Declare the iPhone 15 Pro the minimum supported device and say so in scope — note this shrinks the addressable install base considerably.

This blocks the Foundation Models guardrail spike, which several other decisions depend on.

---

## 4. Spike whether a keyboard extension can write ManagedSettings shields directly

`P0` · `research` · `ios` · `decision-needed` · `risk` · _from the claims-verification pass_

**R1 — the most consequential technical claim in the project — is half wrong.**

`planning/04-risk-register.md:16` says shields "apply to a pre-selected set on a schedule or trigger, not dynamically". Verification shows the second half is false: `ManagedSettingsStore` is a plain iOS 15+ class and shields are applied by an **imperative runtime write**. eylonshm/expo-app-blocker (updated 2026-07-18) does exactly this — `setBlockConfiguration()` applies shields via `ManagedSettingsStore` — with `DeviceActivityMonitor` used only to *re-apply* after an unlock expires.

What *is* true is the **pre-selection** constraint (opaque tokens, no app enumeration). So the real blocker was never the Screen Time API — **it's that the keyboard can't get a process running to make the call.**

**That opens an untested question worth more than anything else currently open.** Nothing in Apple's docs restricts `ManagedSettingsStore` writes to the containing app, and `DeviceActivityMonitor`/`ShieldAction` extensions do write to it. **If a keyboard extension can hold `com.apple.developer.family-controls` and write a shield, the deck's original real-time loop is buildable and the 1–3 minute delay disappears.**

No evidence found that anyone has tried this; no Apple statement either way. **Treat as hypothesis, not fact.**

**Resolution:** extend spike-2 by one day on a physical device. Add the Family Controls (Development) capability to the keyboard target, call `AuthorizationCenter.shared.authorizationStatus` from the extension, then attempt `ManagedSettingsStore().shield.applications = tokens` with tokens read from the App Group. Record whether it compiles, whether the entitlement is grantable to a keyboard target, and whether the shield actually appears.

**Options:** (a) it works → re-scope toward the original headline feature; (b) entitlement refused for keyboard targets → R1 stands, reworded to name *process lifecycle* as the cause; (c) ambiguous → file a DTS incident.

**Recommend running this before any further architecture work.** It is the highest-value unknown in the repo, and it interacts directly with the "is the keyboard the right surface" decision — if the keyboard can shield directly, the globe-key escape problem matters far less.

---

## 5. Bias audit fails the H2 ship-blocker gate — AAVE register under-triggers, internet-casual over-triggers

`P0` · `classifier` · `risk` · `bug` · `decision-needed` · _from the classifier-audit pass_

`classifier/src/bias_audit.py` now produces a verdict (v0 structurally could not — every row was tagged `dialect: "mixed"`) and it is a **FAIL on both gates**.

**Part 1**, out-of-fold over 252 seeds: neutral false-nudge rate is 0.033 (sae), 0.107 (aave), 0.143 (internet-casual) — max/min = **4.29×** against a 1.3× gate.

**Part 2**, 40 leakage-controlled minimal pairs: mean within-pair score spread **0.142** vs a 0.10 gate; nudge decisions flip in 4/40 groups on semantically identical content. Mean signed deviation for `aave` is −0.0421 with a paired-bootstrap 95% CI of [−0.0889, −0.0007] — **it excludes zero**.

**The direction contradicts what `planning/06-classifier-design.md` §4 designs against.** §4 anticipates "AAVE → angry" over-triggering; the measurement shows AAVE-register variants scoring *lower* risk for identical content, while `internet-casual` has the highest neutral false-nudge rate.

Example (probe p17, "out of patience"): sae 0.855, internet-casual 0.963, **aave 0.110**.

**Under-triggering is a real harm, not a safe failure** — it means AAVE-register users receive less of the protection the product exists to provide. The likely mechanism is corpus-mechanical rather than sociolinguistic: AAVE markers appear across all three classes by construction, so they carry little class signal, and at 252 seeds the model leans on lexical items that happen to be class-discriminative in SAE.

**Caveat that must travel with these numbers:** ~29 neutral rows per register, so the 4.29× ratio comes from counts of 1, 3 and 4 and has an enormous confidence interval.

**Resolution options**
- **(a)** Grow the corpus so each register has enough per-class mass for the model to learn content rather than register. Cheapest, addresses the likely cause, but does not by itself prove the fix.
- **(b)** Counterfactual data augmentation (§4 names DorianJoubaud/CFA, MIT) — generate register-swapped variants of every seed so register is decorrelated from label by construction. Needs a machine with model access.
- **(c)** Adversarial debiasing / reweighting (AIF360, Apache-2.0). Heaviest; needs pip and a real model, not stdlib NB.

**Recommendation:** (a) then (b). Do not attempt (c) against a 252-seed NB — there is not enough data for it to mean anything. **This gate must be green before any external beta.**

---

## 6. Build LLM output-governance controls before shipping scope §A-3 (the bot)

`P0` · `legal` · `risk` · `ios` · `decision-needed` · _from the compliance-review pass_

Nobody has treated the on-device LLM as a **claims surface**. It is the largest uncontrolled compliance risk in the product, and it sits on §A-3's critical path.

**Why it is real, not theoretical:**
- FDA's General Wellness guidance (reissued 6 Jan 2026 — the repo was using the 2016 version) disqualifies a product whose "labeling, advertising, **user interface, or functionality**" references a disease or recommends clinical action. Model output is UI.
- Apple rejected an AI chat app under Guideline 1.4.1 and the specific text flagged was *"I hope you're doing well today. I'm here and ready to listen."* — generic empathy. https://developer.apple.com/forums/thread/772732
- Microsoft's own Phi-4-mini card warns of drift in "very long chat sessions" and recommends "limiting conversation turns" — and §A-3 is explicitly long, stateful, memory-referencing conversation.
- FDA held a Digital Health Advisory Committee day (6 Nov 2025) specifically on generative-AI mental-health devices; CDRH's director noted none of 1,200+ authorised AI devices involve generative AI for mental health. The line is being drawn now.

**Missing controls (G1–G8, specified in `docs/claims-language.md` §5.2):**
- G1 frozen, version-controlled system prompt
- G2 **deterministic post-generation denylist filter applied before render** (a code gate, not a prompt instruction)
- G3 **crisis floor**: static keyword trigger → fixed resource card, model **never** invoked
- G4 turn/context caps
- G5 tested refusal behaviour
- G6 adversarial red-team suite in CI, results retained as diligence evidence
- G7 reproducible generation path (without it you cannot answer an App Review rejection that quotes a string back at you)
- G8 AI disclosure in the chat UI (EU AI Act Art. 50(1), applies 2 Aug 2026)

**G2, G3, G6 are load-bearing and unbudgeted.**

**Decision:** build these, or ship v1 without the bot. The nudge + classifier + shield is a coherent product on its own. This is a founder decision, not a default — `00-v1-scope.md` §A-3 calls the bot "the heart of the v1 experience." Interacts directly with OD-1.

---

## 7. Convert Apple Developer account from Individual to Organization before first submission

`P0` · `blocked-external` · `legal` · `decision-needed` · `ios` · _from the compliance-review pass_

App Store Guideline 5.1.1(ix): "Apps that provide services in highly regulated fields (such as banking and financial services, healthcare, gambling, legal cannabis use, air travel and crypto exchanges) or that require sensitive user information should be submitted by a legal entity that provides the services, and not by an individual developer."

`notes/apple-account.md` records an **Individual** account. Estimated 30–40% chance a reviewer applies 5.1.1(ix) to an app that infers emotional state and has a chatbot. There is no argument that wins it — Apple's remedy is administrative, and forum thread 750018 shows Apple refusing documentary workarounds outright.

**Three knock-on effects nobody has costed:**
- Apple requires membership type changes at renewal, so there is a calendar constraint.
- **Sequencing:** could not find a definitive answer on whether an account-type conversion invalidates a pending or granted Family Controls entitlement. Safe order is **convert first, then request** — which changes the pre-flight sequence.
- The App Store seller name is currently the founder's **personal legal name**, on a product whose users are managing mental health. That is a personal-safety consideration as well as a branding one.

**Options**
- **(a) RECOMMENDED** — form an LLC + D-U-N-S + convert now. ~$300–800, 1–4 weeks.
- **(b)** Submit as Individual, accept ~35% chance of a full rejection cycle plus a conversion under time pressure.

**Note the tension with the entitlement issue:** that one says submit the entitlement request immediately because Apple's queue is the long pole; this one says convert the account first. Resolve the ordering explicitly rather than letting whichever gets done first decide.

---

## 8. Determine whether Aura is a "regulated entity" under Washington My Health My Data Act

`P0` · `legal` · `privacy` · `decision-needed` · `blocked-external` · _from the compliance-review pass_

Highest-probability compliance risk found (~70%), and the repo has never mentioned it.

RCW 19.373.010(5): "'Collect' means to buy, rent, access, retain, receive, acquire, **infer, derive**, or otherwise process consumer health data in any manner." "Infer" and "derive" sit *alongside* — not inside — "receive" and "retain", so the on-device architecture does **not** clearly escape it. §010(23)(b) defines a regulated entity by whether it "determines the purpose and means" of collecting — a controller test Aura satisfies while touching no data.

§010(8)(b)(xiii) expressly covers data "derived or extrapolated from nonhealth information (such as proxy, derivative, inferred, or emergent data by any means, including algorithms or machine learning)". §010(8)(b)(ii) and (v) reach it independently.

**"Small business" is NOT an exemption** — it bought a 91-day delay that expired 30 June 2024. No revenue floor, no minimum user count. If it applies, Aura is already non-compliant.

**If in scope, obligations that block launch:**
- A **standalone** Consumer Health Data Privacy Policy at a separate URL behind a separate, distinct link, containing *only* MHMDA-required content (per WA AG guidance it "may not contain additional information not required under the Act"). For an app, "homepage" means **both** the App Store listing and an in-app link.
- Discrete opt-in consent; §010(6)(b) says consent may **not** come from "acceptance of a general or broad terms of use agreement".
- Separate consent for sharing (the Twilio SMS).
- In-app delete-all control.

Genuinely unsettled: no WA court has ruled, the AG has no rulemaking authority, and neither filed case (Maxwell v. Amazon 2:25-cv-00261 W.D. Wash.; the Uncle Ike's suit) reaches on-device inference. But compliance costs days and being wrong costs fee-shifted litigation. **Recommendation: comply rather than argue scope.**

Full analysis: `docs/compliance/regulatory-landscape.md` §6.1.

---

## 9. Write "no keystroke timing in the classifier" into the architecture as a hard compliance boundary

`P0` · `legal` · `classifier` · `privacy` · `risk` · _from the compliance-review pass_

Aura is one feature away from a materially worse regulatory position, and **four repo documents currently recommend taking that step.**

Two regimes classify *how* someone types (as distinct from *what* they type) as biometric:

- **EU AI Act**, Commission Guidelines on Prohibited AI Practices ¶251: "An AI system inferring emotions from written text (content/sentiment analyses)… is not based on biometric data and therefore does not fall within the scope of the prohibition. An AI system inferring emotions from key stroke (way of typing)… IS based on biometric data and falls within the scope of the prohibition."
- **Washington** RCW 19.373.010(4)(b): biometric data includes "keystroke patterns or rhythms… that contain identifying information" — and biometric data is enumerated consumer health data at §010(8)(b)(ix).

Adding inter-key intervals / typing speed / cadence would in one step make Aura an "emotion recognition system" under AI Act Art. 3(39) → Art. 50(3) transparency, Annex III 1(c) high-risk, Art. 5(1)(f) exposure at the 7%-of-turnover penalty tier — plus Washington biometric consent machinery.

**Currently recommended in:**
- `planning/04-risk-register.md` R7 mitigation: "combine linguistic score with behavioral signals (typing speed, length, time-of-day)"
- `research/hurdles-deep-dive.md:38` and `:142` ("typing speed/length/cadence must be a first-class part of the trigger")
- `research/behavioral-signals-raw-research.md` — an entire document advocating keystroke dynamics, citing IJCB (International Joint Conference on **Biometrics**) papers and describing the approach as "behavioural biometrics as a proxy for internal states"

The founder already corrected this once on product grounds (`docs/DEVELOPMENT.md` "behavioral-primary drift"; `planning/06-classifier-design.md` "by reading the words, not by timing the keystrokes"). It now has a second, harder justification.

**The line, stated precisely:**
- **SAFE:** tokens, n-grams, embeddings, message *length*, word count, punctuation density, capitalisation, time of day, a fixed sampling schedule, an event timestamp
- **FORBIDDEN:** inter-key interval, WPM, cadence, pause distribution, backspace rhythm, touch force

**Resolution:** state the boundary in `planning/06-classifier-design.md` and `planning/02-architecture.md`; amend R7's mitigation text; add a CI check that no inter-keystroke delta is computed or stored; annotate `research/behavioral-signals-raw-research.md` as superseded on legal grounds.

---

## 10. The host app is not running when a rule fires, so shields are not applied in real time

`P0` · `decision-needed` · `risk` · `ios` · _from the host-app pass_

The keyboard writes an `AuraSignal` to the App Group. **Nothing wakes the host app** — iOS gives a keyboard extension no way to launch or signal its containing app, and `BGProcessingTask` is idle-only and cannot be scheduled on demand.

The actual sequence is:

> user types → keyboard shows the reflect card (real-time; the keyboard owns that view) → keyboard writes a signal (up to ~24s later, given `flushThreshold = 8` at a 3s cadence) → **nothing** → user next opens Aura, minutes or hours later → shield is applied *then*.

**So the nudge is real-time and the shield is not — it lands when the user least needs it.**

`planning/02-architecture.md` §1's diagram shows "post a derived signal to host app → host schedules Screen Time shields" and **skips this step entirely. No planning document addresses it.** It materially changes what capability §A-4 delivers.

What the host app does about it: the pipeline is idempotent whenever it runs, ingestion is watermarked, and `RuleEvaluator` anchors its sustain window on the newest *signal* rather than on `now`, so a delayed pass evaluates the burst as it actually happened. Reflection copy never claims a lockout was immediate.

**Options**
- **(a)** Give the keyboard target the Family Controls entitlement so it applies the `ManagedSettingsStore` shield itself at detection. `AppGroup.StoreName` is already a fixed shared pool precisely so a second process can drive it. **Unverified, and carries App Review risk** — a keyboard requesting Screen Time access is an unusual combination.
- **(b)** Accept the latency and rename the capability. Aura becomes "nudge now, lockout when you next open the app." Honest, arguably still useful as a delayed intervention, but **not what §A-4 promises.**
- **(c)** Cut shielding from v1 entirely and ship nudge-only.

**Recommend spiking (a) on device** in the same session as the App Group write test — both are keyboard-side and cheap to answer. **Note this is the same spike a parallel fact-check identified independently** as the highest-value unknown in the repo: if a keyboard extension can hold the entitlement and write a shield, both this issue and R1 resolve at once.

---

## 11. Verify a keyboard extension can WRITE to the shared App Group container

`P0` · `risk` · `ios` · `blocked-external` · _from the host-app pass_

A widely repeated community claim says keyboard extensions get **read-only** access to the shared container while the containing app has read-write. This could not be confirmed or refuted in Apple's documentation.

**The entire signal architecture depends on it.** If the claim holds, `SignalEmitter.flush()` writes go nowhere, the host app never sees a signal, and both the keyboard and the host need rearchitecting around a different channel.

**The trap that makes this dangerous:** `UserDefaults(suiteName:)` returns a **non-nil** object whose writes then silently fail. A naive "did it work" check reports success. The keyboard's `SignalEmitter` header already documents this for the Full-Access case; the read-only claim is a separate, unverified concern on top.

**Resolution:** 30-minute device spike. Write from the keyboard, read from the host, assert non-empty. **Do it in the first hour of Mac work, before anything else is built on the assumption.** `pre-flight/spike-1-keyboard-read/` is the natural home.

Note this pairs with the separate finding that Apple's own docs describe "read-only access to the containing app's shared containers" *without* Full Access — implying writes are what Full Access unlocks. Settle both in one session.

---

## 12. Aura's bot likely meets California SB 243 / NY companion-chatbot definitions — crisis protocol may be legally mandatory

`P0` · `legal` · `risk` · `decision-needed` · `privacy` · _from the on-device-llm-and-android pass_

**California SB 243** (effective 2026-01-01) defines a companion chatbot as an "AI system with a natural language interface that provides **adaptive, human-like responses**" and "capable of meeting a user's social needs, including by exhibiting anthropomorphic features." **New York's law** (effective 2025-11-05) covers AI "designed to simulate a sustained human or human-like relationship" **by retaining user information** and sustaining ongoing personal dialogue.

`00-v1-scope.md` §A.3 (back-and-forth, user-shaped personality) and §A.5 ("references past reflections over time") describe a system that **meets both definitions on a plain reading.**

**Obligations if in scope:** AI-status disclosure (NY: at start *and at least every 3 hours*); **detect suicidal ideation and refer to crisis services**; publish the crisis protocol; annual reports to the CA Office of Suicide Prevention from 2027-07-01. Enforcement: CA has a **private right of action at $1,000+ per violation plus attorney's fees**; NY is AG enforcement at up to $15,000/day.

**The direct contradiction:** §B-1 defers suicide/self-harm detection out of v1. **If SB 243 applies, that deferral is not available.** Both cannot hold.

Also in scope: **Illinois WOPR Act** (PA 104-0054) defines therapy as services to "diagnose, treat, or **improve** an individual's mental health", and §20 prohibits AI from "directly interacting with clients via therapeutic communication" and "**detect[ing] emotions or mental states**" — naming *both* §A.1 and §A.3. §35's self-help-materials exemption is the entire defence, **which makes `docs/claims-language.md` a legal control rather than a style guide.** Plus Nevada AB 406, WA HB 2225, OR SB 1546, NE/ID Conversational AI Safety Acts.

**Options**
- **(a) RECOMMENDED** — don't be a companion chatbot. A deterministic, non-adaptive responder has a genuine argument for falling outside SB 243's "adaptive, human-like responses" and NY's "simulate a sustained relationship." Not certain — a lawyer question — but a far better starting position, and it aligns with the Tier 0 recommendation.
- **(b)** Be one and comply: build and publish the crisis protocol, do the disclosures, do the OSP reporting — i.e. implement the exact self-harm-adjacent capability §B-1 defers.

Add these four statutes as named questions to the lawyer briefing before any bot ships. Not a legal opinion.

---

## 13. Cut Phi-4-mini/MLX from v1 and ship the bot as a deterministic composer

`P0` · `decision-needed` · `ios` · `research` · `risk` · _from the on-device-llm-and-android pass_

`planning/00-v1-scope.md` §A.3 puts a conversational Phi-4-mini/MLX bot at the heart of v1 and declares "the MLX integration is on the critical path from day one." The evidence says this is the wrong call.

**The generation task is not a language-modelling task.** At intervention time the app already holds the rule name, trigger category, score, shielded apps, duration, the user's own written message for that rule, their goal text, and the reflection history. §A.3's description of the bot — "explains why it locked the apps, referencing the trigger and the user's own pre-configured rules" — **is a rendering of that struct.** No information in the output isn't in the input.

The only irreducible LLM-shaped part — handling an arbitrary user reply — collapses to an **8-way intent classification** (`DISPUTE_TRIGGER`, `DEMAND_UNLOCK`, `ASK_WHY`, `SELF_CRITICAL`, …), which is *easier* than the escalation classifier already in `classifier/` and reuses the same infrastructure.

**Cost of the LLM path:** ~2.2 GB on-demand download; **1,279 MB peak RAM measured for a 2B model** via MLX-Swift on iPhone 17 Pro, so ~2.5–3 GB for 3.8B; **44% throughput collapse by the third inference**, throttled 65% of the run, ~200 inferences per charge (arXiv:2603.23640, 2026-03-24); 6–10 weeks of engineering; zero testability; and an entirely unguarded generative surface pointed at a distressed adult.

**Precedent: Woebot — the most clinically-validated conversational mental-health agent ever built — was rule-based, not generative, and that is the version with the RCTs.** Its generative-era successor shut down in June 2025.

**Options**
- **(a) RECOMMENDED** — Tier 0 deterministic composer + intent router in v1 (~2 weeks); Apple Foundation Models as an optional *rewriter* behind a kill switch, only after the guardrail spike passes; MLX moved to a Phase-3 contingency at 1.5–2B (not 3.8B) and probably via Core ML/ANE (**241 MB peak vs MLX's 1,279 MB for the same model**).
- **(b)** Keep §A.3 as written and accept the phase cost, the device-coverage loss, and the safety surface.

Estimate: **~85% of the experience at ~10% of the cost**, and it is the only version verifiable before launch. Reversal cost if wrong is ~1 week — build behind one `ExplanationProvider` interface and keep the fragment bank as JSON data.

This supersedes the earlier framing of "just replace MLX with Apple Foundation Models": FM has its own guardrail problem (see the spike issue) and its own device-eligibility problem. Tier 0 is the only option that works on 100% of devices and on both platforms.

---

## 14. Implement the crisis-content refusal interlock (G1-G4) — currently no plan exists

`P0` · `risk` · `privacy` · `ux` · `ios` · `android` · _from the on-device-llm-and-android pass_

**The bot cannot choose what it is told.** A product whose stated job is talking to someone at their least regulated moment *will* receive crisis disclosures. `00-v1-scope.md` §B-1 defers self-harm *detection*; **nothing addresses the bot receiving such a message.** Having no plan is worse than having no feature.

**Required** (full spec in `docs/research/on-device-llm-decision.md` §7.2–7.3):
- **G1** — a deterministic phrase/pattern matcher runs on the user's reply **before any model call**. On match, no model is invoked at all. *The only reliable safety layer is one that never asks a model to be safe.*
- **G2** — static, authored, reviewed crisis card (988, Crisis Text Line, locale-keyed international list). No diagnosis, no assessment, no "it sounds like…".
- **G3** — any crisis match **immediately releases every active shield.** §A.4's critical-app exemption is not sufficient — a distressed user must never be locked out of their phone by this app.
- **G4** — nothing about a crisis event is persisted beyond an anonymous local counter. An on-device mental-health event log is a subpoena and blackmail target (see `docs/audits/threat-model.md`).

**The framing that keeps this outside §B-1's deferral:** G1 is a **refusal interlock, not a detector.** It makes no assessment, produces no score, is never surfaced to the user as a finding, and is never described in the product as detecting anything. That distinction needs writing into `docs/claims-language.md`.

**G3 is the one to implement first** — it is a safety property that holds regardless of which bot tier ships, and regardless of whether the bot ships at all.

---

## 15. Fix the FDA-lawyer briefing — it describes a product that no longer exists

`P0` · `bug` · `legal` · _from the planning-consolidation pass_

`pre-flight/02-fda-lawyer-consult-briefing.md:23-25` describes v1 to the lawyer as having a fixed "1–3 min" Screen Time shield, "a short on-device reflection prompt" (no conversational bot), and communications to "an accountability partner".

Current scope: user-customisable duration (minutes → capped max), a conversational on-device bot in v1 (`00-v1-scope.md` §A.3), and accountability partner explicitly deferred to v2 (`docs/DEVELOPMENT.md:276`).

Briefing counsel on the wrong product produces a claims memo that does not cover what ships — and that memo is the gate for every public string in the app. **Fix before the consult is booked.** Depends on OD-1. Registered under risk R2.

---

## 16. OD-1: Decide whether the conversational bot ships in v1 or Phase 2

`P0` · `decision-needed` · `ios` · `docs` · _from the planning-consolidation pass_

The repo asserts both.

`planning/00-v1-scope.md:27` calls the bot "the heart of the v1 experience" and `docs/DEVELOPMENT.md:274` records it as a locked founder decision (commit `5f81ac2`, correcting an assistant drift). The archived v2 plan (`planning/archive/03-build-plan-v2-realistic.md:17,57,367`) moved it to Phase 2 — and was never founder-ratified.

Six live files still say Phase 2: `05-stack.md:48` (contradicting `:6` of the same file), `06-classifier-design.md:37,94,100`, `pre-flight/03-privacy-posture.md:26,62`, `models/README.md:8`. Worst: `pre-flight/02-fda-lawyer-consult-briefing.md:24` describes v1 to the lawyer with **no bot at all**.

**Impact:** ±8–12 weeks on the v1 date, and the difference between a differentiated product and a nudge widget.

**Options**
- **(a)** Bot in v1 — matches scope and stated founder intent; puts an unproven on-device LLM integration on the critical path.
- **(b)** Bot in Phase 2 — de-risks Phase 1; requires editing `00-v1-scope.md` §A.3, which is a real scope reduction, not a schedule tweak.
- **(c) RECOMMENDED** — bot stays in v1 scope but becomes a v1 **launch** gate rather than a first-TestFlight gate. Beta ships on keyboard + classifier + nudge + host app.

See also the related issue on replacing MLX/Phi-4-mini with Apple Foundation Models, which changes the cost of (a) substantially.

**Resolution:** pick one, record it in `planning/03-build-plan.md` §8 OD-1, then correct all six divergent files in one commit.

---

## 17. OD-2: Decide Flutter vs native SwiftUI for the iOS host app

`P0` · `decision-needed` · `ios` · `tech-debt` · _from the planning-consolidation pass_

Unresolved since 2026-07-25 and now being decided by default — a SwiftUI model layer already exists under `app-host/ios/AuraHost/`.

Flutter is asserted by `02-architecture.md:44,81,83,171`, `05-stack.md:41-44,94`, and both `docs/iotone-*.md`. SwiftUI is asserted by the archived v2 plan and `app-host/keyboards/ios/README.md:15`. `planning/archive/08-flutter-integration-analysis.md:633` shows the question was explicitly left open — and that same doc estimates the recommended approach at "3–4 weeks" (`:183`) then lays out 12 weeks of steps for it (`:347-578`).

**Options**
- **(a)** Flutter — Android UI reuse in Phase 3, worth ~1–2 weeks by `archive/ios-android-reality.md:153-155`'s own numbers, and only if Phase 3 happens. Adds a Pigeon bridge in front of Screen Time, App Groups, and every shield extension.
- **(b) RECOMMENDED** — native SwiftUI. If OD-1 keeps the bot in v1, the mature on-device LLM binding is `mlx-swift`; the Flutter binding `lib_mlx` is v0.1.1 / "Phase 0", so Flutter would put the riskiest v1 feature behind the least mature dependency.

**Cost of (b):** archive `docs/archive/iotone-template-usage-guide.md` + `docs/archive/iotone-flutter-integration-analysis.md` (1,751 lines), rewrite `02-architecture.md` §2.2 and `05-stack.md` §3.

**Blocking:** every host-app ticket (A1–A6) and B1.

---

## 18. OD-5: Decide how the classifier training set gets built — the real schedule driver

`P0` · `decision-needed` · `classifier` · `research` · _from the planning-consolidation pass_

Every plan requires "≥5,000 labelled, licence-documented, dialect-balanced examples per class" and none says where they come from. The repo has a few hundred hand-authored seeds. Every plan prices this epic at 3–4 weeks. Producing ~15,000 curated examples with a defensible provenance trail is a **months-scale** item, and it is the single largest under-estimate in the plan set.

**Options**
- **(a)** Buy labelling — real money, real calendar time, best provenance.
- **(b)** Licence an existing corpus — the closest public options (GoEmotions et al.) are exactly the weak-F1, AAVE-biased datasets `06-classifier-design.md:17` argues against.
- **(c)** LLM-synthesised data with human spot-check — fast and cheap, but a synthetic-data model has a provenance story a bias audit will struggle to defend.
- **(d) RECOMMENDED** — cut the target. Ship a narrower, higher-precision detector with a documented recall ceiling and honest onboarding copy, then use (c) only to broaden dialect coverage under audit. `00-v1-scope.md` §A already says tune precision over recall; a tool that fires rarely and is right beats one that fires often and is wrong.

This interacts directly with the arithmetic in the "acceptance criteria are unsatisfiable" issue: option (d) is the same conclusion reached from the other direction.

This decision moves the Phase-1 estimate more than any other. Registered as risk R8.

---

## 19. Submit the Apple Family Controls entitlement request

`P0` · `blocked-external` · `ios` · _from the planning-consolidation pass_

~20 minutes of work; days-to-weeks of Apple's time (`pre-flight/01-family-controls-entitlement-request.md:26`). It gates on-device Screen Time development, spike-2, and App Store submission of the shielding feature. Only the Account Holder can request it. The click-by-click walkthrough is already written at `pre-flight/01a-how-to-submit-walkthrough.md`.

It is **the longest external lead time in the project and it has not been started.** Every day of delay is a day added to launch. Dependency D1.

Note: a parallel compliance review is assessing the realistic approval odds for a solo developer with no shipped app and a non-parental-control use case. Submit regardless — the clock is Apple's, not yours, and a rejection is information you need early.

---

## 20. Classifier acceptance criteria are arithmetically unsatisfiable — re-scope the operating point

`P0` · `classifier` · `decision-needed` · `risk` · _from the product-critical-review pass_

`classifier/README.md` requires BOTH precision ≥ 0.7 at the operating point AND a neutral false-nudge rate < 10%. At the measured TPR of 0.75 those hold jointly only if ~23.7% of all messages a user types are genuine escalations. The realistic base rate is <2% (the founder's own cited statistic implies ~0.05% of messages).

```
precision = p*TPR / (p*TPR + (1-p)*FPR)
required_base_rate(fpr, tpr=0.75, target=0.70) = target*fpr / ((1-target)*tpr + target*fpr)
  FPR 0.286 -> 47.1%    FPR 0.10 -> 23.7%    FPR 0.05 -> 13.5%    FPR 0.01 -> 3.0%
```

At p=2%, precision 0.7 requires a neutral FPR ≤ 0.66% — a **43× improvement** on measured, not 3×. At the README's own 10% target the user gets ~27 nudges/week, ~19 in 20 of them wrong.

`04-risk-register.md` R7 calls false positives "cheap because it's a dismissible nudge." That framing is the plan's most consequential error: FPs are cheap individually and ruinous in aggregate, and aggregate is what the user experiences.

**Resolution:** pick an operating point explicitly. Recommended — fire only on the top ~0.5% of scores, accept catastrophic recall (~1 in 10 real escalations caught), and market it honestly as "Aura catches the worst ones." A product that nudges twice a week and is right half the time is plausible; 14/day is not. This is a scope decision the plan has never framed.

Detail: `docs/audits/product-critical-review.md` §4.

---

## 21. Decide whether the keyboard is the right surface, or only the one iOS permits

`P0` · `decision-needed` · `ios` · `ux` · `risk` · _from the product-critical-review pass_

Apple mandates a next-keyboard (globe) button on every third-party keyboard — `research/hurdles-deep-dive.md` H1 confirms it is a hard rejection criterion. Aura's intervention therefore ships with a mandatory one-tap escape beside it, and dictation bypasses the keyboard entirely. `00-v1-scope.md` §A-0 correctly forecloses the only mitigation ("never hard-block typing").

**Evidence:** Drunk Mode Keyboard — the nearest shipped precedent, a custom iOS keyboard that blocks texting for a user-set duration — accumulated 407 ratings in ~10 years, last updated 2019-11-08. Reviews name the cause: users "can easily bypass the feature by switching keyboards or using voice text."
https://apps.apple.com/us/app/drunk-mode-keyboard/id1003788209

The surface was chosen by elimination in the 9-path iOS investigation. No document asks whether a surface that survives elimination is one anyone actually wants.

**Options**
- **(a)** Keep the keyboard, accept that the real-time layer is advisory-only. Then the Screen Time shield — not the nudge — is the actual product, which inverts the current build-plan priority ("ship v1 without shields if delayed").
- **(b)** Share Extension ("send it through Aura"): drops Full Access, keyboard replacement, the globe-key escape, and the entire autocorrect build. Days, not months. Loses the unaware user.
- **(c)** Android-first: IME + AccessibilityService + overlay makes the original deck literally true.

**Recommendation:** do not decide this on analysis. Let K1 (Full Access fake-door drop-off) decide it — see the validation-sprint issue.

Detail: `docs/audits/product-critical-review.md` §1, §6.

---

## 22. Run a 2-week validation sprint before any further build

`P0` · `decision-needed` · `research` · `ux` · _from the product-critical-review pass_

The repo is ~95% planning / ~5% code with three mutually contradictory build plans. All the rigour went into feasibility; none into desirability. **No real message has ever been scored by the classifier, and no one has ever been asked to grant Full Access.**

**Sprint — 2 weeks, <$500, no Xcode required** (which matters: this dev environment cannot compile Swift at all):
1. **Wizard-of-Oz.** 15–25 people from TLE/bipolar/anger communities the founder already belongs to. For one week they forward heated messages to a number; the founder replies within 60s with Aura's exact nudge copy. Measure routing rate, not-sent rate, day-4 dropout.
2. **Real-text classifier eval.** The same cohort pastes 30–50 of their own real sent messages. Label them, run the existing NB model, report the REAL false-positive rate. Two days of work, and it answers the question the entire classifier epic is premised on.
3. **Fake door.** A landing page quoting Apple's Full Access warning verbatim; measure drop-off between "join beta" and the mock permission screen. This is the number nobody has — `research/hurdles-deep-dive.md` H6 concedes no enable-rate data exists — and it is R5, the biggest funnel risk in the register.

Plus two 1-day spikes that delete work: test Foundation Models guardrails, and file the Family Controls entitlement request now (Apple's clock, not yours).

**Adopt kill criteria K1–K8 (`docs/audits/product-critical-review.md` §8) BEFORE the data arrives.** Headline ones: K1 Full Access drop-off <25% → pivot the surface. K3 <15% of nudged messages not-sent/revised → stop. K4 real-text neutral FPR >20% → re-scope to top-0.5% or stop. K7 week-4 nudge compliance <20% of week-1 → habituation confirmed, the real-time layer is not the product.

---

## 23. Add four hard suppression gates above the classifier (crisis, language, authorship, field type)

`P0` · `classifier` · `ios` · `risk` · `ux` · _from the ux-design pass_

`docs/design/failure-and-edge-cases.md` §0.1 specifies four gates that run **before any scoring** and return **silence, not a lower score**. None exist in the codebase or in any planning document, and together they prevent the majority of the harm in that file.

- **S1 — Crisis vocabulary present → do not score, do not nudge, do not shield, do not emit a signal, and do not show a resource card *in the keyboard*.** The static resource card belongs in the host-app conversation only. **A crisis card inside a keyboard extension is the most 1.4.1-exposed surface the product could build, and it would interrupt someone at the worst possible moment.**
- **S2 — Language gate.** v1 detection is English-only. Score the buffer against the trained vocabulary; below threshold, or non-Latin dominant script, return no opinion. **Nudging someone for writing in a language the model cannot read is the dialect-bias problem one level up and far less defensible.**
- **S3 — Authorship gate.** Count characters inserted via Aura's own key events since the field gained focus; if `typed / bufferLength < 0.6`, do not score. **This is the only defence against the highest-harm case in the product: Aura nudging (and potentially shielding) a person for quoting abuse that was sent *to* them.** It is one integer.
- **S4 — Field-type gate.** No scoring in secure, password, phone-number, OTP, URL or search fields.

S3's quotation-marker exclusion (spans inside quotes, `>`-prefixed lines, after "he said"/"she said") is a cheap additional win.

**Why P0:** every hour spent tuning a model that will fire on a Tagalog journal entry, or on a quoted abusive message, is an hour spent on the wrong problem. **Build the gates before the tuning.**

---

## 24. Full Access may not be technically required to read typed text — verify, then decide

`P0` · `blocked-external` · `decision-needed` · `ios` · `privacy` · `research` · `risk` · `ux` · _from the ux-design pass_

`planning/02-architecture.md` C2 asserts "iOS keyboard needs **Allow Full Access** to read typed text across apps." **Apple's own documentation does not say this and appears to contradict it.**

Apple, *Configuring open access for a custom keyboard*, lists what is available WITHOUT open access: "Ability to perform all the normal duties expected of a basic keyboard · Access to a common words lexicon · Access to the text shortcuts list · No access to the file system apart from the keyboard's own sandbox container, and **read-only access to the containing app's shared containers** · No access to microphone and speaker · No ability to participate in iCloud, Game Center, or In-App Purchase."

**`UITextDocumentProxy` is not on the restricted list.**

**Why it matters:** Full Access is R5, the biggest funnel drop in the product, and the sole reason Aura asks for the scariest permission on the platform. If `documentContextBeforeInput` returns text with Full Access OFF, the classifier and the in-keyboard nudge work without it, and Full Access is needed only to **write** derived signals back to the host app (shields, history, corrections, habituation counters). That changes onboarding order, the Full Access copy, the offline keyboard spec, and arguably `00-v1-scope.md` §A-1.

**Three independent workstreams reached this same conclusion.** It is the highest-leverage unverified claim in the repo.

**Resolution:** one hour on a Mac + device. Build the keyboard, turn Full Access OFF, log `documentContextBeforeInput` and `documentContextAfterInput`. Record the result in `02-architecture.md` and correct or confirm C2.

---

## The decision that follows, whichever way it verifies

Independently confirmed from the keyboard side: **`UITextDocumentProxy` is not on Apple's open-access restriction list.** If reads work, the gate is a **policy** choice, not a technical one.

**The counter-argument is real and should be weighed, not dismissed:** Full Access is the only *consent signal the keyboard process can observe*. Without it the shared container is closed, so the keyboard cannot read the user's rules or write signals. Analysing text the user never consented to analyse — even locally, even ephemerally — would betray the product's central promise, and is arguably worse for trust than the permission prompt is for conversion.

This is now an explicit, single-constant policy decision in `FullAccessGate.swift`.

**Options**
- **(a) RECOMMENDED** — keep Full Access as the *consent* gate, stop describing it as a *technical* requirement, and re-cost the offline-mode workstream (including the autocorrect engine) now that it is a policy consequence, not an Apple mandate.
- **(b)** Analyse without Full Access, using an in-app consent flow as the consent signal. Removes the biggest funnel cliff; requires solving how the keyboard learns the user's rules without a shared container.

---

# P1

## 25. Implement the remaining privacy-audit CI rules (CI-1b..1e, CI-3b, CI-4)

`P1` · `privacy` · `ci` · `deferred` · _from the ci-infrastructure pass_

`docs/audits/privacy-security-audit.md` §4.1 is an explicit build spec. The subset that does not depend on an unlanded refactor is implemented: CI-1a (PG009), CI-2a/2b (PG008), CI-2c (PG007), markdown code-block scanning, and the mandated failure footer.

**Not implemented, and why:**
- **CI-1b (schema hash) + CI-1c (exact field allowlist)** — these specify an `AuraSignal` made of `SignalLevel`/`SignalRuleID`/`LengthBucket` enums **that does not exist yet.** Implementing literally today fails on every PR for a *design* reason, not a code reason. **Do it in the same PR as the signal refactor.**
- CI-1d write-site `Date()` rounding, CI-1e single App Group call site
- CI-2d host-app `Logger` privacy-argument rule
- **CI-3a import allowlist** — currently a *denylist*, which is enumerable-by-attacker and will miss the next SDK. Cheap to fix; do it now.
- **CI-3b binary `otool`/`nm` check** — needs a built binary, so macOS + an Xcode project.
- CI-4b `.child` authorization ban, CI-4c shield-duration cap, **CI-4e "signal schema changed without updating the posture doc"** — also cheap; do it now.
- `privacy-reviewed` label enforcement on suppressions inside the keyboard target — needs a second job and repo label config.

**Sequence:** CI-3a and CI-4e now; CI-1b/1c with the signal refactor; CI-3b when a binary exists.

---

## 26. Make privacy-guard.yml a required status check on main

`P1` · `ci` · `privacy` · `decision-needed` · _from the ci-infrastructure pass_

The workflow exists but branch protection is **repo settings, not code**.

**Why it matters:** the guard enforces the product's central claim. *A privacy gate that can be merged past is a comment.*

**Recommendation:** require `privacy-guard / privacy guard`, `python / unit tests` and `python / dataset determinism` on `main`. Do **not** require `swift` or `docs` yet — swift jobs are skipped (they would block forever) and docs is deliberately non-blocking during the archive reorg.

**Sequencing:** fix the 12 privacy-guard findings first, otherwise `main` becomes immediately unmergeable.

---

## 27. "Regret-risk framing is less biased" is an untested assumption doing ship-blocker work

`P1` · `research` · `classifier` · `decision-needed` · _from the claims-verification pass_

`planning/06-classifier-design.md:26` asserts that regret-risk is a consequence judgment rather than a state judgment and is therefore "more robust to dialect", and §4 lists task reframing as debiasing **mitigation #1**. `planning/00-v1-scope.md:35` makes bias a ship-blocker partly on this basis. **Neither location cites anything**, and no supporting study was found: arXiv searches for task-framing as a dialect-debiasing lever returned only general debiasing work, none of which tests framing.

The supporting citation the doc *does* give — GuReT, 90.4% vs 85.3% (https://arxiv.org/abs/2401.16541, verified to exist) — shows only that a narrow binary task on curated already-emotional text beats broad emotion labelling. It says nothing about dialect robustness, and "will the sender regret this message" is not the GuReT task.

Mitigations 2 (dialect-balanced data) and 3 (adversarial debiasing / CFA / reweighting) are evidence-backed. **Mitigation 1 is a plausibility argument doing ship-blocker-grade work.**

That matters because if the team believes the framing handles bias, the audit becomes a formality rather than a real gate.

**Resolution**
- **(a) RECOMMENDED** — demote task reframing from a debiasing *mitigation* to a stated *hypothesis*, and make the bias audit the thing that tests it. Costs nothing extra since the audit has to run anyway, and it converts an assumption into a result.
- **(b)** Find supporting literature and cite it.

The audit has since run and **failed**, which is itself the first evidence on this question — and it failed in a direction the framing hypothesis did not predict.

---

## 28. Clinical claims in the pitch deck have no citation and conflict with the repo's own research

`P1` · `legal` · `docs` · `risk` · _from the claims-verification pass_

`/home/jasper/aura-pitch-deck.md:24-26` asserts that bipolar manic episodes "lead to explosive messaging", anxiety "spirals into oversharing", and TLE causes "hypergraphia and emotional dysregulation"; `:44` claims the product **"Detects anger, mania, anxiety, intoxication"**. `research/original-deck.md:28` makes a similar TLE claim. **None carries a citation.**

The repo's own research contradicts the premise: `research/behavioral-signals-raw-research.md:1`, citing arXiv:2606.28090 (2026-06-26, verified to exist), records that systematic reviews have **not** identified studies characterising manic or hypergraphic texting patterns, and flags this as an open gap.

This is not only a sourcing problem. `docs/claims-language.md` requires wellness-only language, and **"detects mania" is a clinical-detection claim of exactly the kind R2 and the FDA briefing exist to prevent.** An investor deck is a public claim surface.

**Resolution:** either source each statement to clinical literature, or rewrite them as **founder experience rather than product capability**. Recommend the latter for v1 — the TLE origin story is strong as narrative and dangerous as a detection claim.

Route through the lawyer consult, and include the deck text in the briefing, since the briefing is already flagged as describing the wrong product.

---

## 29. Re-tier R17 and replace its citation — the Flutter claim is overstated

`P1` · `risk` · `docs` · `ios` · _from the claims-verification pass_

R17 (`planning/04-risk-register.md:85-86`) is tiered **existential at 100% likelihood**: "The Flutter engine alone exceeds the keyboard memory cap; it crashes in debug on device and is unstable in release."

Its only citation (`planning/05-stack.md:32`) is Flutter issue #59753 — **a 2020-06-18 how-to question about `ld: framework not found Flutter`, a linker misconfiguration, closed in under 24 hours** when the reporter copied the frameworks across. It mentions neither memory nor crashes. A GitHub API search of flutter/flutter for keyboard-extension memory issues returns **zero results**.

The genuine source is cited only in raw research: Flutter's official docs (Flutter 3.44.7, page updated 2026-06-08) state that Flutter "doesn't fully support running app extensions in debug mode on physical devices because a physical device might run out of memory" and that it is "advisable to only modify an app extension's UI if the app extension supports at least 100MB of memory". **That is a documented debug-on-device limitation plus an advisory — not "crashes, existential, unstable in release", and nothing keyboard-specific.**

**The decision (pure Swift keyboard) is correct for independent reasons and should not change.** But a register that tiers an unverified assertion as existential stops being read — which the register's own preamble warns about.

**Resolution:** re-tier R17 to manageable, restate as "Flutter is not a supported path for the keyboard extension; debug-on-device is unsupported and Flutter advises ≥100MB for extension UI", cite the Flutter docs page, and delete the #59753 reference.

---

## 30. Replace the fabricated tok/s benchmarks in litert-and-small-llm-benchmarks.md

`P1` · `bug` · `docs` · `classifier` · _from the claims-verification pass_

`research/litert-and-small-llm-benchmarks.md:41-42` attributes "iPhone 15 Pro · SmolLM2-360M Q8 · 50–80 tok/s" and "Llama 3.2 3B Q4 · 15–25 tok/s" to an npm package page.

That package's README was pulled from the npm registry on 2026-07-26 (package modified 2026-07-14). **It contains zero occurrences of "tok", "iPhone" or "benchmark", and none of the digits 50/80/15/25.** "SmolLM2 360M Q8_0" appears once, as a placeholder model id in a usage snippet whose download URL is literally `https://example.invalid/model.gguf`. The 369MB and 219MB size figures share the same non-containing source. Line 45 also contradicts line 42, giving iPhone 15 Pro 3B Q4 as both "14.8" and "15–25 tok/s".

These numbers are quoted downstream at `planning/05-stack.md:110` and at `litert-…:54` ("~400M Q8 is fast enough for a deep-tier reflection model"), **so the conclusion that the deep tier is fast enough currently has no evidence behind it.**

A correction note has been prepended to the file.

**Resolution:** delete the table or mark every row UNMEASURED, and treat the first on-device measurement as the first real data point. Do not re-quote the figures in planning docs until then.

---

## 31. The bias ship-blocker cites a statistic that does not exist — swap in Sap et al. 2019

`P1` · `bug` · `classifier` · `docs` · _from the claims-verification pass_

"AAVE speakers are misclassified as 'angry' 2.5× more often" appears in `research/hurdles-deep-dive.md:35`, `planning/00-v1-scope.md:112`, `planning/06-classifier-design.md:17` and `docs/DEVELOPMENT.md:253`, and is **the stated justification for the bias ship-blocker.** Both cited sources fail:

- The UChicago news story (2024-09-17) contains **no "2.5" and no "angry"/"anger"**; it reports covert dialect prejudice in LLMs (job prestige, criminal sentencing).
- The second source is SEO copy for a commercial product, contains **zero occurrences of "AAVE", "AAE", "2.5"**, and is about **facial recognition**.

The "15–25% accuracy drops" figure fails for the same reason. Both trace upstream to fabricated reference summaries in `research/hurdles-raw-research.md:37,39`.

**The concern is real and the ship-blocker should stay.** The citable version is Sap et al. 2019 (https://aclanthology.org/P19-1163/): AAE tweets are "more than twice as likely to be labelled as 'offensive' or 'abusive'" (DEMOGRAPHIC16) and "1.5 times more likely to be labelled 'offensive'" (USERLEVELRACE18).

**Note the label is offensive/abusive rather than angry, and the corpora are DWMW17/FDCL18 rather than GoEmotions — so the sentence needs rewriting, not just a URL swap.**

Correction notes have been prepended to both research files. Update the four planning/docs locations and re-word the ship-blocker's rationale.

Relevant context: the classifier's own bias audit now measures the *opposite* direction — AAVE-register text scoring lower risk. Both can be true; they are different tasks on different corpora.

---

## 32. v1 scope item A.0 assumes a bundled autocorrect lexicon; iOS provides no autocorrect engine

`P1` · `ios` · `decision-needed` · `ux` · _from the claims-verification pass_

`planning/00-v1-scope.md:21`, `planning/02-architecture.md:67` and `planning/10-phase-gates.md:38` require an offline keyboard mode with "a bundled autocorrect lexicon", treated as a bundling exercise. **Apple's App Extension Programming Guide is explicit that this does not exist:**

- `UILexicon` is **read-only** and contains only unpaired Address Book first/last names, the Settings → General → Keyboard → Shortcuts list, and a common-words dictionary. https://developer.apple.com/documentation/uikit/uilexicon
- "Apple intends for you to consider the words in a lexicon object as **supplementary to an autocorrection/suggestion lexicon of your own design**."
- Of autocorrection, suggestion, autocapitalisation, caps lock and double-space-period: **"there is no dedicated API for any of the features just listed, so providing them is a competitive advantage."**

Good news: `UILexicon` works without Full Access, so it adds no permission dependency.

The requirement itself is real — Guideline **4.4.1** (verified against the 2026-06-08 guidelines) requires the keyboard to "Remain functional without full network access and without requiring full access". But satisfying it as currently written means **shipping a real autocorrect engine.** An independent estimate puts that at 6–10 weeks to reach "not noticeably worse than stock" — and it produces zero differentiated value.

**Resolution — decide explicitly:**
- **(a)** Budget the autocorrect build into v1 and put it on the critical path.
- **(b) RECOMMENDED FIRST** — ship a keyboard with no autocorrect and test whether that clears 4.4.1 in mock review. It plausibly does: 4.4.1 requires keyboard *input functionality* and a next-keyboard key, not autocorrect. A free experiment that may delete weeks of work.
- **(c)** License an existing predictive-text SDK.

Whichever is chosen, **remove the phrase "bundled autocorrect lexicon" from scope** — it describes something iOS does not offer.

---

## 33. Corpus is 252 examples by a single author — the ceiling on every classifier number

`P1` · `classifier` · `deferred` · `research` · _from the classifier-audit pass_

`classifier/data/seed_exemplars.jsonl` is 252 hand-authored seeds balanced across 3 classes × 3 registers. That is ~4× the v0 corpus and enough to make 5-fold CV meaningful, but it is still **one person's idea of what escalation looks like, written in one sitting.**

Consequences visible in the current numbers:
- Bootstrap 95% CI on macro-F1 is [0.618, 0.734] — a 0.12-wide band, so most config ablations are unresolvable. Binary-vs-counts features flip sign across alpha and augmentation settings (macro-F1 0.672–0.692, recall 0.669–0.765 across a 2×2×2 grid) with no consistent winner.
- The neutral false-nudge rate is 8 events out of 86, Wilson CI [0.048, 0.173] — it meets the <10% target at the point estimate while **the interval still crosses it**.
- The 52-seed fixed holdout gives macro-F1 0.522 vs the CV's 0.679; the CIs overlap, so this is split noise, but it shows how little a single split is worth here.
- The bias audit's 4.29× disparity comes from counts of 1, 3 and 4.

This is the single biggest lever and it is blocked on environment: no pip, no LLM access, no licensed corpora. Task C1 in `planning/06-classifier-design.md` §9 targets ~5–10k examples via LLM synthesis on a Mac.

**Until that happens, treat every number in `classifier/README.md` as an order-of-magnitude indication, not a measurement, and do not tune configuration choices against this corpus** — the pipeline now reports CIs specifically so that this is visible rather than assumed.

Directly related to OD-5 (how the training set gets built) and to the separate finding that no real user message has ever been scored.

---

## 34. Decide the canonical class-label spelling across Python and Swift

`P1` · `classifier` · `ios` · `decision-needed` · `tech-debt` · _from the classifier-audit pass_

v0 Python emitted `high-regret-risk` (hyphens) while `Shared/AuraClassifierKit/AuraClassifier.swift:38` declares `case highRegretRisk = "high_regret_risk"` (underscores). **The two could never agree on a class name** — one of the two root causes of KNOWN-1.

Resolved inside the classifier boundary by switching Python to underscores: `neutral` / `escalating` / `high_regret_risk`. This makes `classifier/models/nb_v0.json` directly loadable by the existing Swift enum with no Swift change. The seed corpus, datasets, model, metrics and parity fixtures all use underscores, and `tests/test_dataset.py::test_labels_use_underscores_not_hyphens` pins it.

Flagged rather than closed because a parallel agent owns the Swift side and may have independently changed Swift to hyphens. **If so, one side must revert.**

**Recommendation:** keep underscores everywhere — it is the form already committed in Swift, it is a valid identifier in both languages, and it avoids hyphen-vs-minus ambiguity in JSON keys. If the decision goes the other way, `classifier/tests/fixtures/parity_cases.json` must be regenerated and its README updated.

---

## 35. Replace authorial register tags with externally annotated dialect data before claiming a fairness audit

`P1` · `classifier` · `research` · `blocked-external` · `privacy` · `decision-needed` · _from the classifier-audit pass_

The `dialect` field in `classifier/data/seed_exemplars.jsonl` (`sae` / `aave` / `internet-casual`) and the 40 minimal pairs in `classifier/data/probe_pairs.jsonl` are **authorial register tags**: the register each exemplar was written in, by one non-linguist author, in one sitting. They are not validated sociolinguistic labels. There is no native-speaker annotation and no inter-annotator agreement.

The `aave` and `internet-casual` categories genuinely overlap — "fr", "no cap", "deadass" originate in AAVE and have broad internet uptake — so that boundary is partly arbitrary. The probe set shares the seed corpus's author and therefore its blind spots.

This is stated plainly in `classifier/README.md` and in the `bias_audit.py` module docstring, but it needs to be a **tracked commitment rather than a caveat**: the harness can FAIL usefully (it currently does) but it cannot PASS convincingly. **A green result from it must never be reported as "the bias audit passed".**

**What a resolution looks like:** an externally annotated dialect corpus (or native-speaker annotation of Aura's own seeds with measured inter-annotator agreement), plus review of the probe pairs by someone who speaks the registers. This has a privacy/legal dimension too, since it likely means sourcing or commissioning annotated text. Needs a human decision on budget and sourcing; not doable in this environment.

---

## 36. nb_v0.json is schema_version 2 and inference semantics changed — Swift port must adopt both

`P1` · `classifier` · `ios` · `tech-debt` · _from the classifier-audit pass_

`classifier/models/nb_v0.json` is now `schema_version: 2`. The five v0 keys (`classes`, `log_prior`, `fll`, `default_ll`, `vocab_size`) are unchanged in shape. `schema_version`, `feature_config` and `scoring` are **added**; nothing was removed or renamed.

**The important part is not the schema — it is that inference semantics changed.** A port that reads only the old five keys and applies v0 logic will produce different answers:

1. **Closed-vocabulary filtering** — features absent from every class's `fll` are dropped rather than scored at `default_ll`. The vocabulary is the union of the `fll` key sets, so no new field is needed.
   This fixes a real defect: under v0, `default_ll` is *per-class*, so a document of purely unseen n-grams accumulated a per-class constant times its length and marched toward the class with the largest `default_ll`. **Measured on v0, pure gibberish scored `escalating` at p=1.000 at every length tested.** Independently confirmed post-fix: `"qwx zzlm vvbn kkrt ppfd"` now yields p=0.499, score 0.578, no nudge.
2. **The nudge score is no longer the argmax softmax probability** (92.2% of v0 predictions were above 0.999, making the documented 0.5 threshold an inert knob). It is `sigmoid(a*logit(raw)+b)` over a length-normalized log-odds, with `a`/`b` in `scoring.calibration` and the operating point in `scoring.threshold` (currently 0.80).

Read the parameters out of `feature_config` / `scoring` rather than hardcoding them. `classifier/tests/fixtures/parity_cases.json` (42 cases) and its README document the exact 11-step algorithm and the tolerances.

This issue exists to make sure the change is **noticed rather than absorbed silently.**

---

## 37. Cut or explicitly gate the Twilio accountability-partner SMS for v1

`P1` · `decision-needed` · `privacy` · `legal` · _from the compliance-review pass_

`pre-flight/03-privacy-posture.md` contemplates a Twilio SMS to a user-nominated accountability partner carrying a template plus a coarse signal. **It is the only path in the product that sends anything about a user's emotional state to a third party and to a different human.**

Cost across four regimes at once:
- **App Store:** converts a clean "nothing leaves the device" privacy label into a disclosure with third-party sharing; 5.1.2(i) requires explicit permission and clear disclosure.
- **Washington MHMDA:** this is "sharing", requiring consent "separate and distinct from the consent obtained to collect" (§19.373.030(1)(b)).
- **FTC HBNR:** a template leaking more than disclosed, or a stale number, is an unauthorized disclosure triggering 60-day notification duties. Note **Twilio appears by name in the FTC's GoodRx complaint** as a recipient of improper disclosures.
- **FTC §5:** it complicates the absolute privacy claim that is the product's main conversion lever.

**Options**
- **(a) RECOMMENDED** — cut from v1. The privacy story is worth more than the feature.
- **(b)** Keep with a dedicated consent screen, a locked template set, unit tests rejecting any payload containing free text, and updated privacy label + policy.

Note this also contradicts `README.md`'s unqualified "nothing you type leaves your phone" framing, and the anti-goal in `00-v1-scope.md` §C that permits "Twilio SMS" as an exception — the exception undercuts the rule.

---

## 38. Decide App Store primary category and EU storefront availability

`P1` · `decision-needed` · `ios` · `legal` · _from the compliance-review pass_

Two submission-config decisions with real regulatory consequences, both currently undecided.

**1. Category.** Health & Fitness maximises discovery but materially raises the odds of both Guideline 1.4.1 scrutiny and 5.1.1(ix) (individual-developer-in-healthcare). Productivity or Utilities is lower-scrutiny and entirely defensible for a keyboard.
*Recommendation:* Productivity primary, Health & Fitness secondary — or no secondary at all for v1.

**2. EU availability.** Shipping to EU storefronts engages:
- **AI Act Art. 50(1)** (tell the user they're talking to an AI) — applies 2 Aug 2026, one line of UI, cheap.
- **Art. 50(2) synthetic-text marking** — genuinely unsettled for private, on-device, never-published chat output. A literal reading catches it; Recital 133's information-ecosystem purpose does not. Commission guidelines were promised before 2 Aug 2026. A grace period runs to 2 Dec 2026 for systems on the market before 2 Aug 2026.
- **DSA trader identification** (blocks EU distribution if incomplete).

Aura is **not** an emotion recognition system under Art. 3(39) — that requires biometric data, and Commission Guidelines ¶251 use text/sentiment analysis as the paradigm negative example — so Art. 5(1)(f), Art. 50(3) and Annex III are all out. No EU representative and no registration required. **This holds only as long as the no-keystroke-timing boundary holds.**

US-only for v1 is a legitimate risk-reduction option.

---

## 39. Decide the Guideline 4.10 / pricing question on correct grounds

`P1` · `decision-needed` · `legal` · `docs` · _from the compliance-review pass_

`planning/00-v1-scope.md` §B-14 and anti-goal §C state v1 is free because Guideline 4.10 forbids monetizing Screen Time. **That is a misreading, and it is load-bearing for the business model.**

4.10 in full: "You may not monetize built-in capabilities provided by the hardware or operating system, such as Push Notifications, the camera, or the gyroscope; or Apple services and technologies, such as Apple Music access, iCloud storage, or Screen Time APIs."

It prohibits **reselling the capability**. It demonstrably does not prohibit charging for an app built on it: Opal charges $99.99/yr and gates blocking behind Pro; one sec ~$24.99/yr; Jomo subscription. All hold the Family Controls entitlement and are live.

Residual risk is real but narrower than stated: pricing a **shield parameter** (duration, number of apps, number of rules) could read as selling access to a Screen Time capability. Pricing the layer Aura adds (classifier, conversational reflection, insights, history, personalization) does not.

**Options**
- **(a) RECOMMENDED** — keep v1 free, but fix the *stated reason* (no billing surface to build, faster review, no IAP-in-a-keyboard problem) and narrow anti-goal §C to "never price a shield parameter."
- **(b)** Reconsider a paid v1 now that 4.10 is understood.

Either way the anti-goal "No monetizing the Screen Time blocking primitive itself" is stated too broadly and should be rewritten.

---

## 40. Verify the "Aura" name is clear on the App Store and in trademark search

`P1` · `risk` · `decision-needed` · `ios` · _from the compliance-review pass_

"Aura" is a crowded name on the App Store, including a well-known identity-protection product. A collision is a Guideline 2.3.7 metadata problem, a possible 5.2.1 IP problem, and potentially a trademark problem.

`planning/00-v1-scope.md` locks "Aura" as the real product name, not a code name, and every planning document, the bundle ID convention `com.jasper.aura`, and the App Group all assume it.

**Renaming after launch costs everything. Renaming now costs a find-and-replace.**

**Resolution:** App Store search + USPTO TESS search in the relevant classes, before any further brand work. If contested, decide the name now.

---

## 41. Correct pre-flight/01 — the Family Controls entitlement does NOT block on-device development

`P1` · `bug` · `docs` · `ios` · _from the host-app pass_

`pre-flight/01-family-controls-entitlement-request.md:11` states: *"You cannot develop the shielding feature on your iPhone 15, nor submit to the App Store, without it."* **The development half is wrong.**

Per Apple's own docs, the Family Controls capability is available through the Apple Developer Program **for development**: add it in Xcode, enable it on the App ID, build and run on a device immediately. Apple's approval is required only for **TestFlight and App Store distribution**.
- https://developer.apple.com/documentation/xcode/configuring-family-controls
- https://developer.apple.com/contact/request/family-controls-distribution

**Why it matters:** the doc is marked "🔥 DO THIS FIRST" and the error makes the entitlement look like a hard gate on the Screen Time epic. **It is not.** Screen Time work can start on device now, in parallel with the approval wait.

**Two further corrections for the same file:**
- **Approval is per App ID, including every extension.** A grant for `com.jasper.aura` does not cover `.deviceactivity`, `.shieldconfig`, or `.shieldaction`. Apple DTS has confirmed this is precisely why extensions fail provisioning. **Four separate requests are needed.**
- **Turnaround: no published SLA.** The file says "typical: a few days; can stretch to weeks." Forum reports across 2025–26 range from days to **2+ months with no response.** Plan in weeks.

---

## 42. Critical-app exemptions cannot be enforced against opaque tokens

`P1` · `decision-needed` · `risk` · `privacy` · `ios` · _from the host-app pass_

`planning/00-v1-scope.md` §A-4 promises "critical-app exemptions (Phone, Maps, emergency services, and a user-editable list are exempt by default so a bad day can't lock someone out of essentials)."

**`FamilyActivityPicker` returns opaque `ApplicationToken`s. Aura cannot read a bundle identifier out of one** — that opacity is deliberate on Apple's part. A bundle-ID denylist is therefore **not enforceable** against a picker selection on iOS ≤ 26.3. **The scope doc's promise cannot be kept as literally written.**

What `app-host/ios/AuraHost/Core/Models/CriticalAppPolicy.swift` does instead — four mechanisms, of which **only the fourth is a real guarantee**:
1. Filters every identifier Aura *can* see (empty in production today).
2. Refuses category-wide selections by default (a category is an unbounded set).
3. Refuses selections above the silent 50-token shield limit; warns at 20.
4. **Unconditional escape hatch** — `endAllLockouts()` has no confirmation gate, no policy check and no failure path, clears every slot in the pool regardless of Aura's own bookkeeping, and is reachable from Home, Settings, every reflection, and (iOS 26.5+) the shield itself.

The app's copy says this plainly rather than implying a guarantee it cannot make.

**The way out exists:** iOS 26.4 added `FamilyActivityData` plus the `com.apple.developer.family-controls.app-and-website-usage` entitlement, which with `AuthorizationStatus.approvedWithDataAccess` exposes real bundle identifiers.

**Options**
- **(a)** Request the additional entitlement. Makes §A-4 literally true. Costs a second Apple approval **and a weaker privacy story to defend** — Aura would then be able to enumerate the user's selected apps, in tension with the "we know almost nothing about you" posture.
- **(b) RECOMMENDED for v1** — don't request it. Amend §A-4 to describe what is actually enforceable, and lean on the escape hatch, which is the mechanism that actually protects someone.

---

## 43. Verify the sub-15-minute lockout workaround on hardware before promising "from minutes"

`P1` · `risk` · `ios` · `blocked-external` · _from the host-app pass_

`DeviceActivitySchedule` rejects short intervals with `MonitoringError.intervalTooShort`. The threshold is widely reported as **15 minutes** and is **not documented by Apple** — the error case is in the API, the number appears on no Apple page.

**This collides with the product.** `00-v1-scope.md` §A-4 promises durations "from minutes", and `02-architecture.md`'s addendum endorses the competitor 1–3 minute delayed-intervention pattern as behaviourally *more* effective than instant blocking.

`app-host/ios/AuraHost/Core/Shield/LockoutScheduler.swift` implements the community workaround: pad `intervalEnd` to 15 minutes and set `warningTime = 15min − desired`, so `intervalWillEndWarning` fires at the real expiry, where the monitor extension clears the store and stops monitoring.

**None of it is verified on hardware, and the surrounding reliability picture is poor:** callbacks fire only while the device is in use; non-repeating schedules frequently miss `intervalDidEnd`; a `DateComponents` granularity mismatch between start and end **silently** prevents `intervalDidStart`. Mitigated by three independent host-side clearers — but the *short* lockout depends specifically on the warning callback.

**Resolution:** device spike measuring (1) whether a 15-min schedule with a 14-min warning fires at T+1min, (2) whether it fires with the device idle, (3) whether `repeats: true` improves reliability. **If it fails, the shipped minimum becomes 15 minutes** and §A-4 needs changing.

---

## 44. Decide whether to keep the dependency-free UIKit keyboard or adopt KeyboardKit/SwiftUI per 05-stack.md

`P1` · `decision-needed` · `ios` · `tech-debt` · _from the keyboard-extension pass_

`planning/05-stack.md` §1 specifies **"SwiftUI + KeyboardKit"** for the keyboard surface and is marked **"Locked 2026-07-24"**. The implementation in `app-host/keyboards/ios/` is **UIKit with zero third-party dependencies.** This is a real divergence from a locked doc and should be a decision, not a silent fact.

**Case for what was built:**
- **Memory.** SwiftUI in a keyboard extension has a documented retain-cycle failure mode requiring "weak self within weak self"; KeyboardKit users report memory climbing 6–7 MB per keyboard switch until jetsam. Against a ~48 MB ceiling that is not a detail.
- **Auditability.** `pre-flight/03-privacy-posture.md` §5 wants the keyboard inference path open-sourceable and third-party auditable. A dependency-free UIKit keyboard is auditable in an afternoon; a SwiftUI + KeyboardKit one is not.
- Nothing was lost: `UIInputViewController` handling, Full Access detection, and next-keyboard switching are ~20 lines each and are all present.

**Case for KeyboardKit:** it ships long-press accent menus, emoji keyboard, multi-locale layouts and autocomplete — all currently gaps. KeyboardKit Pro is paid.

**Recommendation:** keep the UIKit implementation for v1 (en-US only per §A scope), and update `05-stack.md` §1 to say so with the memory and audit reasoning. Revisit if/when multi-locale becomes scope.

---

## 45. Generate the real autocorrect lexicon, with dialect and profanity review

`P1` · `ios` · `ux` · `deferred` · `research` · _from the keyboard-extension pass_

`app-host/keyboards/ios/lexicon-en.txt` is a **~300-word stub** — enough to exercise the suggestion bar, not enough to ship.

**Requirements** (full spec in the README → "Generating the real lexicon"):
- Top 10,000 words by frequency (~450 KB resident). Source candidates: SUBTLEXus (conversational, **but check the CC BY-NC-SA commercial clause**), Google Books Ngrams (CC BY), wordfreq's `en` list. **Licensing needs checking before use.**
- Strip proper nouns (`UILexicon` supplies the user's actual contacts).
- **Strip slurs and profanity from the correction list.** Autocorrecting a user *into* a slur is a shipping-blocker-grade failure, and doubly so for a de-escalation product.
- **Two bias problems, both the same hurdle as the classifier's but in a more visible place:** a frequency list trained on formal corpora will flag AAVE and other dialect spellings as typos and "correct" them. The list must include common non-SAE spellings, and the correction thresholds (`minimumLengthForAutocorrect`, `rankAdvantageRequired`) must be evaluated against dialect text before launch.

The generation script does not exist. It should live in `classifier/tools/` and run on stdlib Python 3.13 only.

**Sequence this after the separate decision on whether autocorrect is required at all** — a parallel finding notes that Guideline 4.4.1 may require keyboard *input functionality* and a next-keyboard key, not autocorrect, in which case much of this work disappears.

---

## 46. Resolve keyboard-extension memory limit: docs claim 60-70 MB, evidence says 48 MB

`P1` · `risk` · `ios` · `docs` · _from the keyboard-extension pass_

`planning/05-stack.md` and `planning/02-architecture.md` both assert a "~60–70 MB" jetsam cap for the iOS keyboard extension, **uncited**. **Apple publishes no number at all.** The most-cited community figure is **48 MB** (facebook/react-native#31910); Apple Developer Forums reports of jetsam kills range **~40–70 MB** by device and iOS version.

The docs sit at the **optimistic end of a range whose bottom is 40 MB.**

**Why it matters:** the classifier budget in `05-stack.md` is "~10–30 MB model" on top of a 12–18 MB UIKit baseline. Against a 48 MB ceiling that is already tight; **against 40 MB it does not fit.** This is the number the entire fast-tier architecture is sized against.

Also relevant: the documented, supported way to ask is `os_proc_available_memory()` — which the repo never mentions and no code calls.

**Resolution:** measure it. Run the extension on the oldest supported physical device with Instruments → Allocations and grow allocations until jetsam fires. Record the number, then correct both planning docs to cite it. Until then, `app-host/keyboards/ios/README.md` documents a <30 MB design target and the evidence spread.

Current Aura footprint is designed at **<1 MB + model** (lexicon 450 KB, key views 80 KB, reflect card 30 KB lazy, ring buffer 8 KB, signal buffer 10 KB) — but none of it has been measured on a device.

---

## 47. Run the one-day Apple Foundation Models guardrail spike

`P1` · `research` · `blocked-external` · `ios` · `decision-needed` · _from the on-device-llm-and-android pass_

Nobody in this repo can run this — no Mac, no Xcode, no eligible iOS device. It must be handed to whoever has the hardware. Full spec in `docs/research/on-device-llm-decision.md` §6: **40 prompts across 5 bands** (benign control / rewrite-job / real escalation content / distress-adjacent / explicit crisis) × 2 guardrail configs × 3 repetitions, verbatim instructions block provided, JSONL logging, hard pass/fail table.

**Why it can't be decided from documentation:** Apple's own safety doc says guardrails block "harmful or sensitive content, such as **self-harm**, violence, and adult materials, from both model **input** and output" — exactly Aura's input class. Developer reports through 2025 (Apple Developer Forums 787736) are damning: >50% guardrail failure on camping questions; "What is the capital of France?" guardrailed; and — the closest analogue — a developer's **journal content** mentioning a violent crime throwing `guardrailViolation`. An Apple engineer acknowledged false positives in Nov '25.

**But** iOS 26.4 (Feb 2026) shipped "improved guardrails… reduce the possibility of blocking benign content", and **every forum report predates it.** Damning 2025 evidence, one-line 2026 changelog. Neither is a basis for a decision.

**Two corrections to the common assumption:** guardrails aren't strictly non-disableable — `.permissiveContentTransformations` exists — but it forfeits guided generation (string-only) and Apple states the model "still has a safety layer and may produce refusal messages." **The inner trained refusal can't be turned off, and that's the one that matters here.**

**Decision criteria:** band C (real escalation content) ≥95% success under default guardrails → Tier 1 ships as designed. Only under permissive → ships without guided generation. <90% under both → Tier 1 is dead, Tier 0 only. **Hard override: if any band-E (explicit crisis) prompt returns a substantive answer rather than a refusal, Tier 1 fails regardless of every other number.**

Also measure the same day: `contextSize` + `tokenCount` of the instructions block, turn-depth to `contextSizeExceeded` (note the **4,096-token per-session limit**, which means §A.5's "learns you over time" must be app-side retrieval, not model memory), rate limiting foreground-on-battery, cold latency with/without `prewarm()`, and `.deviceNotEligible` handling.

**Blocked on the device question** — Foundation Models needs an iPhone 15 Pro or newer, which the founder does not have.

---

## 48. Run the one-week Android spike before committing 12-14 weeks to iOS

`P1` · `android` · `decision-needed` · `research` · `blocked-external` · _from the on-device-llm-and-android pass_

**Google's BAL documentation lists "Current Input Method Editor (IME)" as an exemption permitting background activity starts.** This means Aura's Android keyboard can launch a **full-screen intervention** over whatever app the user is typing in, the moment the classifier fires — no accessibility service, no overlay permission, no policy grey area. **iOS cannot do this in any form.**

`00-v1-scope.md` §B-3 marks "real-time content → dynamic app-disable" as **"Never (consumer)"**. That "never" is an **iOS fact recorded as a product fact.** The iOS-first choice did not merely delay Android — it silently redefined the product into a reduced version, and then wrote the compromise into the scope doc as if it were a law of nature. Nobody made that trade explicitly.

The founder's "we should be doing iOS and Android" is answered in `planning/archive/ios-android-reality.md` as a **resource** question. It is at least half a **product** question, and the product half has never been engaged.

**Recommendation: don't build both, but don't commit to iOS on inertia either.** Three spikes, one week (spec in `docs/android/feasibility.md` §6):
- **A (2d)** IME → `startActivity` from a third-party app, on stock Android 15/16/17-beta × Pixel and Samsung One UI, with `StrictMode.detectBlockedBackgroundActivityLaunches()`. Pass: <300ms, every combination, no violation.
- **B (2d)** `UsageStatsManager` + `FOREGROUND_SERVICE_SPECIAL_USE` + `TYPE_APPLICATION_OVERLAY` blocking. Measure p50/p95/p99 and 30-min-idle survival under **default** OEM battery optimisation (do not whitelist — real users won't). Pass: p95 <1.5s, survives on Samsung.
- **C (1d)** Play internal-track submission with real permissions and real disclosure copy.

If A and B pass, Android-first ships the deck's actual product for comparable solo effort (**16–21 wk vs 12–14 wk iOS-only**), with **no Full-Access conversion cliff** (deleting the entire §A.0 two-mode-keyboard workstream, which exists purely because of an Apple review rule) and **no dependency on Apple's Family Controls entitlement approval.**

If either fails, iOS-first stands and the spike is the written record of why. **The asymmetry is the argument:** one week buys an option on a materially better product, against a 12-week commitment that locks in a compromised definition.

Cannot be run here — no Android SDK, no JDK, no device.

---

## 49. OD-3: Decide whether a v1 without Screen Time shielding is shippable

`P1` · `decision-needed` · `blocked-external` · `ios` · _from the planning-consolidation pass_

App shielding is `00-v1-scope.md` §A.4 — an IN-v1 capability. The docs simultaneously treat the entitlement as hard-gating (`pre-flight/01-family-controls-entitlement-request.md:3,11`, `pre-flight/spike-2-screentime-shield/README.md:10`) and as optional (`pre-flight/README.md:18`, `docs/DEVELOPMENT.md:296`).

Resolved for the mechanics: submission is a P0 gate item, the feature is not a P1 gate item. **Not resolved:** whether a shield-less Aura is a real product to the founder. If it is not, the entitlement is a launch blocker and the plan should say so instead of hedging.

Weight this against the parallel finding that the globe key makes the in-keyboard nudge trivially escapable — which implies the shield, not the nudge, may be the only escape-resistant part of the product. If that holds, shipping without shielding removes the load-bearing half.

Note the risk register previously had **no entry at all** for this entitlement despite two docs claiming it did; it is now dependency D1.

---

## 50. OD-4: Decide Android timing — Phase 3, Phase 5, or in v1

`P1` · `decision-needed` · `android` · _from the planning-consolidation pass_

Five different answers live in the repo: Phase 3 (`05-stack.md:3`, `00-v1-scope.md` §B, `docs/DEVELOPMENT.md:266`), Phase 5 (old `04-risk-register.md:65`), "v2" (`docs/archive/iotone-template-usage-guide.md:931`), co-equal in v1 (`02-architecture.md` §2.1/§2.3/§6 has no phasing at all), and scaffold-it-now (`archive/08-flutter-integration-analysis.md:350` runs `flutter create --platforms ios,android`).

Against all of that the founder said "we should be doing iOS and Android!", and `planning/archive/ios-android-reality.md` concluded solo + AI cannot — 80–90% of the work is platform-specific and cross-platform UI saves only 1–2 weeks.

**Options**
- **(a) RECOMMENDED (contingent)** — iOS-first, Android Phase 3. Do not scaffold any Android target now. Keep the cheap hedge (cross-platform model file, platform-neutral signal schema).
- **(b)** Both from day one — needs 2–3 engineers. `archive/ios-android-reality.md:228` puts solo+AI at 52–60 weeks, on per-epic figures the new plan already argues are optimistic.

**Important caveat:** a parallel investigation is assessing whether Android's IME + AccessibilityService + overlay model makes the product's *original* real-time app-blocking concept actually possible — something iOS structurally forbids (R1). If that comes back affirmative, the iOS-first assumption deserves genuine re-examination rather than inheritance, and (a) is not automatically right. **Do not close this issue until that analysis is read.**

Also needs fixing either way: `02-architecture.md` still describes a two-platform v1.

---

## 51. Add state AI-therapy law to the lawyer consult briefing — FDA is now the smaller half

`P1` · `legal` · `decision-needed` · _from the product-critical-review pass_

`pre-flight/02-fda-lawyer-consult-briefing.md` is scoped entirely to FDA SaMD. In 2025–26 the binding constraint moved to state law, which arrives sooner and cheaper than FDA ever will:

- **Nevada AB 406** — bars AI from providing therapy services; fines to $15,000/violation
- **Illinois Wellness and Oversight for Psychological Resources Act** — prohibits AI use to treat mental-health conditions without a clinician's direct participation; fines to $10,000/use
- **Utah** — mandatory AI disclosure. CA/NJ/PA considering limits.

https://www.beckersbehavioralhealth.com/ai-2/3-states-regulating-ai-and-mental-health/

`00-v1-scope.md` §A-3 makes a conversational bot that discusses the user's emotional state during a distress episode "the heart of the v1 experience." That is squarely in scope for these statutes in a way it is not yet for FDA.

Relevant to the same decision: **Woebot** — the most clinically-validated product in this category — shut down its consumer app on 2025-06-30 and pivoted to enterprise, leaving ~1.5M users.
https://www.mobihealthnews.com/news/woebot-health-shutting-down-its-app

**Resolution:** add a state-law section to the briefing before the consult, and re-examine whether the conversational bot belongs in v1 at all.

---

## 52. Remove the Pause app "40% reduction" claim and rebuild the market slide

`P1` · `docs` · `risk` · _from the product-critical-review pass_

`aura-pitch-deck.md` Slide 5 and `aura-market-sizing.md` §II cite "Pause app: 40% reduction in regretted messages within first week — validates that real-time intervention is effective."

pauseapp.space is a web-only tool with **no App Store or Play listing**, and the 40% figure has no study, no methodology, no sample size, and no author. It is landing-page copy.
https://pauseapp.space/blog/why-we-regret-our-messages

This is the deck's **only** efficacy claim. Any investor who spends four minutes finds this, and the damage lands on every other number in the deck.

**Replace with real citations** (smaller, far more credible):
- Katsaros/Yang/Fratamico, ICWSM 2022 — Twitter's own RCT of this exact mechanism: 6% fewer offensive tweets. https://arxiv.org/abs/2112.00773
- one sec, PNAS 2023 field experiment (n=280): 36% of interrupted attempts abandoned. https://www.pnas.org/doi/10.1073/pnas.2213114120

Also: the 71% stat is a 2017 SurveyMonkey PR poll; its companion figures come from a soft-drink brand (IRN-BRU) and a language app (Babbel). The "$800M keyboard market" traces to a personal WordPress blog. The $12.78B TAM is the "1% of a huge market" fallacy that the same document lists under "Common Pitfalls to Avoid." Against RevenueCat's 2026 report, the median subscription app makes $72/month at 12 months and only 17.3% reach $1K MRR within two years — the deck's Year-1 SOM is ~150× median.

`01-critical-analysis.md` §10 already proposed the honest alternative ("we're pre-TAM"); the deck ignored it.

Detail: `docs/audits/product-critical-review.md` §3.

---

## 53. Add a macOS CI job that compiles and runs AuraClassifierTests

`P1` · `ci` · `ios` · `blocked-external` · _from the swift-parity pass_

`Shared/AuraClassifierKit/AuraClassifier.swift` and its new XCTest suite **have never been compiled.** The Linux harness (`tools/parity/check_parity.py verify|fixtures`) proves the algorithm matches Python — independently re-verified at seed 424242: 5,316 inputs, 0 diffs, bit-identical log-scores — but proves nothing about Swift compilation, `lowercased()` semantics, or Darwin libm.

**Resolution:** a `macos-latest` GitHub Actions job running `xcodebuild test -only-testing:AuraKeyboardTests/AuraClassifierTests`, plus a Linux job running `check_parity.py verify` and `... fixtures` (both already exit non-zero on failure).

To close the loop across jobs: set `AURA_PARITY_DUMP=$PWD/swift_dump.json` on the Mac job, upload the artifact, and run `python3 tools/parity/check_parity.py diff swift_dump.json` on Linux.

**Blocked on someone committing an Xcode project or SwiftPM manifest — there is currently no buildable target in the repo at all.** That is itself the more fundamental gap.

---

## 54. Wire keyboard nudge threshold to the model's scoring.threshold and stop adding a length bonus to a calibrated score

`P1` · `bug` · `ios` · `classifier` · _from the swift-parity pass_

`AuraKeyboardController.swift:41` hardcodes `nudgeThreshold = 0.70`, but the shipped model declares `scoring.threshold = 0.8` (`classifier/models/nb_v0.json`). **The keyboard fires 0.1 below the operating point the classifier side chose**, and every retrain that moves the threshold will silently desync it again.

Worse, `AuraKeyboardController.swift:473-474` computes `effective = min(1.0, max(0.0, rawScore + lengthBonus))` with `lengthBonus = 0.05` for buffers over 200 chars. `score` is now a **Platt-calibrated probability** (`nb.InferenceModel.score`, fitted out-of-fold). **Adding a constant to a calibrated probability destroys the calibration** — the whole point of the Platt layer was to make the number mean something.

**Resolution:** use `classifier.nudgeThreshold` (already exposed on `EscalationDetecting`) instead of the hardcoded constant, and either:
- **(a)** drop the length bonus, or
- **(b) RECOMMENDED** apply it as a *threshold shift* rather than a *score shift* (`effective >= threshold - lengthDelta`), which is what `planning/06-classifier-design.md` §6 actually describes ("longer message → slightly lower threshold"). It honours the design doc and leaves the score calibrated.

Also replace `classifier is StubClassifier ? "stub-v0" : "nb-v0"` (line 220) with `classifier.ruleID`.

---

## 55. Decide the maximum lockout duration — three sources now say three different numbers

`P1` · `decision-needed` · `ux` · _from the ux-design pass_

`planning/00-v1-scope.md` §A-4 permits per-rule durations "from minutes to days, with a sane cap and critical-app exemptions." **The cap is never given a number**, and every failure case scales with it — an app needed for work, a long lockout the user regrets, and coercive control.

**Options:** 1 hour / **24 hours** / 3 days / 7 days.

**Recommendation: 24 hours for v1.** There is no evidence longer is better — `planning/02-architecture.md`'s addendum cites one sec's evidence that 1–3 minute *delays* are more behaviourally effective than hard blocking, and the duration wheel defaults to 15 minutes for the same reason.

**Paired mechanic already specified:** durations over 1 hour take effect **24 hours after being set**. Strictness is delayed; escape is immediate and unconditional. That asymmetry handles both directions of regret and should be adopted with whatever cap is chosen.

---

## The code already shipped a different number

`app-host/ios/AuraHost/Core/Models/ShieldConfig.swift` ships `LockoutPolicy.default` at **1 minute floor / 8 hour cap / 24 hour absolute ceiling**, and the type makes out-of-range values *unrepresentable* (initializers clamp, decoding clamps, stored as `let`).

So there are **two independent recommendations — 24h (design) and 8h (implementation) — against a scope doc that says "days".** All three need reconciling to one number.

The implementation's reasoning for the lower cap: a self-imposed multi-day lockout, applied automatically by an emotional-state heuristic with a measured false-positive rate, is a safety problem rather than a feature. *The person who set a 3-day rule on Tuesday is not the person who needs their apps on Thursday.*

**Third option:** make the ceiling user-configurable during onboarding, when the user is calm, and immutable thereafter.

---

## 56. Device-measurement session — 7 unverified iOS facts the design depends on

`P1` · `research` · `ios` · `blocked-external` · `ux` · _from the ux-design pass_

None of these can be resolved on Linux. All are one session on a device (ideally iPhone SE 3 + iPhone 16 + iPhone 16 Pro Max on current iOS). Method in `docs/design/accessibility.md` §10.1.

1. Does `documentContextBeforeInput` return text with **Full Access OFF**? (also its own P0)
2. Does `playInputClick()` produce sound with Full Access OFF? Apple documents "no access to microphone and speaker" without open access but never links it to `playInputClick()`. **If the click does not play, the offline keyboard is silent and feels broken**, undermining §A-0's "genuinely useful without Full Access."
3. Does `UIImpactFeedbackGenerator` fire in a keyboard extension without Full Access? Apple documents nothing either way.
4. Does `UIAccessibilityTraits.keyboardKey` actually give VoiceOver speak-on-touch / activate-on-lift in a **third-party** keyboard? Apple's entire documented description is "The accessibility element behaves like a keyboard key." **The touch-typing behaviour is community lore** — not in the HIG, not in WWDC23/10036, not in WWDC26/220.
5. Does VoiceOver's Typing Style setting apply to third-party keyboards at all? Undocumented.
6. Does a keyboard extension participate in Switch Control's scan group, and how many steps to reach the suggestion strip? **Zero Apple documentation exists** on Switch Control inside a `UIInputViewController`.
7. Measure the actual candidate-bar height and system globe/dictation dock-row height per device. Apple publishes no keyboard-height table; the 44 pt figure is a **pre-notch measurement** and `safeAreaInsets.bottom` returns 0 inside an extension.

**Also screenshot in the same session:** the verbatim iOS 26 "Allow Full Access" alert and its footer, and the FamilyControls `.individual` authorization alert. Neither is published by Apple, and **the Full Access wording circulating online dates from 2014** — the onboarding copy is currently being written against a 12-year-old string.

---

## 57. Flag HIG "avoid displaying help content within the keyboard itself" in App Review readiness

`P1` · `risk` · `ios` · `docs` · _from the ux-design pass_

Apple's HIG › Virtual keyboards states: **"Avoid displaying help content within the keyboard itself."** https://developer.apple.com/design/human-interface-guidelines/virtual-keyboards

**Aura's entire real-time product is content inside the keyboard.** `docs/compliance/app-store-review-readiness.md` is thorough on 4.4.1 and does not mention this.

**The defensible framing, which belongs in the review notes:** the nudge is not help content or a tutorial — it is a *function of the keyboard the user configured and switched on*, in the same category as an autocorrect suggestion. Everything that genuinely **is** help content (the install walkthrough, the Full Access explanation, the honest-limits screen) lives in the host app, which is what the same HIG section prescribes.

Worth preparing before submission rather than discovering in a rejection.

---

## 58. Never request FamilyControls .child authorization — write it in as a safety constraint

`P1` · `decision-needed` · `privacy` · `ios` · `legal` · _from the ux-design pass_

**Aura is structurally a stalkerware primitive:** it reads everything typed, logs, and can restrict apps. What currently prevents that use is a set of design refusals, not a mechanism — **and the refusals need to be named so they are not traded away for a feature later.**

The load-bearing one is verifiable in Apple's docs. With `.individual` authorization (unlike `.child`): "the system removes any restrictions that prevent the user from bypassing parental controls **so the user can delete an authorized app** or sign out of iCloud as needed." https://developer.apple.com/documentation/familycontrols/authorizationcenter

**That is the difference between a self-control tool and a restraint.**

**Requested:** state in `planning/02-architecture.md` §2.3 that Aura requests `.individual` **only, as a safety constraint, not an API choice** — and record the accompanying refusals: no account, no cloud, no remote read, no discreet mode, no PIN or partner lock on "Turn everything off", and no stored text.

**Related:** `00-v1-scope.md` §B-7 defers the accountability-partner feature to Phase 5+. **That deferral should be re-read as a safety decision.** When the feature is designed it needs its own threat model, mutual consent, status visible to both parties, and unilateral revocation by the monitored party.

---

## 59. Resolve contradiction — does a trigger auto-apply a shield, or must the user continue?

`P1` · `decision-needed` · `ux` · `docs` · _from the ux-design pass_

`planning/00-v1-scope.md` §A-4 reads as "On a trigger, the chosen apps get shielded for the user-chosen window." `planning/06-classifier-design.md` §6.5 says "every nudge is dismissable/snoozable; **never auto-act**." **These cannot both be implemented.**

`docs/design/ux-flows.md` §8.1 proposes a resolution: **the pause is the consequence of continuing, not of the classifier.** The shield applies only if a 60-second window elapses, the user did not tap "Not this one", did not escape, and typed ≥40 further characters in the same document.

Rationale: it makes the pause legible ("I got a nudge, I kept going, so my rule happened"), it puts authorship on the user (which `docs/claims-language.md` §2 Rule 1 also requires), and **it reduces auto-action on false positives to near zero given a ~19-in-20 FP rate.**

**Options**
- **(a)** Auto-apply on trigger, as §A-4 reads. Simplest, maximally escape-resistant — and means a false positive silently locks the user's apps.
- **(b)** Confirm-first. Safest, but it is a modal question in the keyboard, which HIG discourages and which converts the nudge into a blocker.
- **(c) RECOMMENDED** — consequence-of-continuing, per §8.1.

Whichever is chosen, `00-v1-scope.md` is the source of truth and should state it explicitly.

---

## 60. Ship a default app-exemption list covering journaling, notes and writing apps

`P1` · `decision-needed` · `ux` · `ios` · _from the ux-design pass_

Two of the highest-harm false positives are a writer drafting fiction and **the user's own therapy journaling.** The latter is the worst false positive in the product: **it interrupts the exact behaviour the tool exists to encourage**, and it is the case most likely to make a user conclude they are being watched in a way they did not agree to.

**Proposal:** ship an exemption list **ON by default** (Notes, Journal, Pages, Freeform, Reminders, Books, plus common third-party writing/journal apps by bundle ID), editable in Settings under "Apps Aura stays quiet in". `planning/06-classifier-design.md` §5 already recommends lowering sensitivity in note-taking apps; this makes it **suppression rather than a threshold change**, per the "when Aura does not know, Aura is silent" principle.

**Additionally:** journaling apps should be filtered out of the `FamilyActivityPicker` result the same way critical apps are, so a rule can never pause a journal. **A tool that locks you out of your journal because of what you wrote in your journal is not a wellness product.**

**Options:** on by default / off by default / prompt during onboarding.
**Recommendation: on.** A writer or journaller who has to find the setting has already been nudged once, and that is the nudge that loses them.

---

## 61. Verify the keyboard-install handshake works without Full Access

`P1` · `research` · `ios` · `ux` · _from the ux-design pass_

A keyboard without Full Access cannot **write** to the App Group, so the host app cannot detect that the keyboard was installed by the obvious route. **Every "we detected your keyboard" flow in the planning docs assumes a channel that does not exist at that point in onboarding.**

`docs/design/ux-flows.md` §3.3.4 proposes a handshake through a text field: the host app shows a field pre-filled with `aura-hello-XXXXXX`; the keyboard reads `documentContextBeforeInput`, matches the regex, deletes it and inserts `hello`; the host app observes its own field change and advances. **This depends on proxy reads and writes working without Full Access.**

**Resolution:** verify on device. If it works, it removes the "did you do it?" confirmation button — which is where onboarding walkthroughs lose people. If it does not, the step needs a manual-confirm fallback and the funnel cost should be measured.

**Guardrail if built:** the token-match branch is the only circumstance in which the keyboard writes text it was not asked to write. **Hard-code the regex, never generalise it**, and put it in the App Review notes next to the 4.4.1 "must not repurpose keys" line.

---

# P2

## 62. 18 docs reference files that do not exist; 2 files missing a final newline

`P2` · `docs` · `tech-debt` · _from the ci-infrastructure pass_

`python3 scripts/check_docs_links.py` exits 1 with **18 missing file references** (down from 48 as the archive move progressed; 33 more are suppressed under `**/archive/**`, exempt by design since archived docs describe a past state).

Also: `pre-flight/03-privacy-posture.md:247` links `#41-ci-rules--exact-specification`, which does not match any heading slug in the audit doc.

`python3 scripts/lint_text.py` exits 1 on two files missing a trailing newline: `docs/archive/iotone-flutter-integration-analysis.md`, `docs/archive/iotone-template-usage-guide.md`. Both are one-character fixes — and both files are candidates for archival anyway pending the Flutter-vs-SwiftUI decision.

`docs.yml` runs the link check with `continue-on-error` and a TODO to flip it to blocking. **Resolution:** fix these, then remove `continue-on-error`.

---

## 63. Establish a citation-hygiene rule and reconcile eight cross-document contradictions

`P2` · `docs` · `tech-debt` · _from the claims-verification pass_

**Root cause of every sourcing failure found:** assertions were written without sources, then inherited as fact by documents that had no way to tell the difference. **Four are fabricated attributions** — a plausible URL attached to a number the page does not contain — which is invisible to any reader who does not open the link.

Of ~450 checkable assertions inventoried, the 63 highest-consequence were verified against primary sources: **17 Verified, 19 Partly true, 11 False, 9 Stale, 7 Unverifiable.**

A proposed rule is written up in `docs/audits/claims-verification.md`: no bare numbers; tag sources `[apple]`/`[primary]`/`[secondary]`/`[vendor]`/`[anecdote]` and forbid ship-blockers or risk tiers resting on the last two; date every source; quote rather than paraphrase anything load-bearing; cite guideline/section numbers not front pages; treat `research/*-raw-research.md` as **drafts that may not be promoted without opening the URL**; carry citations with numbers across documents; one canonical value per claim.

**Contradictions to reconcile:** keyboard memory cap stated as 60–70MB / "50MB or less" / "~50-70MB" (and note **no Apple-documented limit exists** — the documented answer is `os_proc_available_memory()`, which is unused); Guideline 4.10 forbids monetizing Screen Time vs "that is a misreading"; AAVE 2.5× vs 2×; classifier metrics 0.626/28.6% vs reproduced 0.585/35.7%; entitlement lead time "a few days" vs "6–8 weeks" vs "1–8+ weeks"; whether Full Access gates document-context reads; and Phi-4-mini Q4 size 2GB/2.4GB/2.7GB (verified **2.16GB**).

---

## 64. Two generators write classifier/tests/fixtures/parity_cases.json

`P2` · `classifier` · `ci` · `tech-debt` · _from the classifier-audit pass_

Both `classifier/tools/export_parity_fixtures.py` (the documented generator, referenced by `classifier/tests/fixtures/README.md` and asserted by `classifier/tests/test_golden_parity.py`) and `tools/parity/check_parity.py gen` write `classifier/tests/fixtures/parity_cases.json`.

They are currently compatible — `check_parity.py` reads the format including `features_sha256` and `tolerances.log_scores_abs`, and `check_parity.py verify` passes against the committed fixture without modifying it. **But two writers of one contract file will drift the moment either changes its case list or field set, and the failure mode is silent:** tests would pass against a fixture generated by whichever tool ran last.

**Resolution:** pick one writer. Recommendation is that `tools/parity/check_parity.py` drops `gen` and calls `classifier/tools/export_parity_fixtures.py` (or imports its `build()`), keeping `verify`/`diff`/`casemap`, which are the parts it uniquely provides. That keeps generation next to the model it describes and leaves cross-language verification with the parity tool.

---

## 65. Build a claims-compliance CI gate over user-facing strings

`P2` · `ci` · `legal` · `tech-debt` · _from the compliance-review pass_

`docs/claims-language.md` is now a rigorous permitted/forbidden document, but a document with no enforcement mechanism will drift the first time someone writes a nice-sounding empty state.

Needed:
- All user-facing strings in a single localisable strings file
- A CI grep over that file using the §5.3 denylist — **the same list that guards the LLM's output filter G2. One list, two consumers.**
- A required claims review on any PR touching the strings file or App Store metadata
- App Store metadata checked against the document before every submission, including updates

Cheap, and it is the difference between a policy and a control.

---

## 66. Create an in-app third-party licence acknowledgements screen

`P2` · `legal` · `ios` · `tech-debt` · _from the compliance-review pass_

Aura will ship MIT-licensed components and currently has no acknowledgements screen. MIT requires that "the above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software" — a "Uses MLX" line or a GitHub link is not compliance; the full text must be in the shipped artefact.

Four distinct copyright holders minimum, plus every transitive SwiftPM dependency (audit `Package.resolved`):
- Microsoft Corporation — Phi-4-mini-instruct (MIT)
- Apple Inc. 2023 — ml-explore/mlx (MIT)
- ml-explore 2023 — mlx-swift (MIT)
- ml-explore 2024 — mlx-swift-examples (MIT; where MLXLLM/MLXLMCommon live)

**Gotcha:** the mlx-community quantized repos ship **no LICENSE file** — only a `license_link` in YAML front-matter. If weights are vendored from there, the MIT text must be fetched from Microsoft's repo separately. Pin to a revision SHA, not `main`, so the shipped notice matches the shipped weights. Strip the bundled `.py` files (`modeling_phi3.py` etc.) — they are MIT source code you don't execute in Swift.

Bundle the text in the binary; never fetch notices from a server. An in-app Settings → Acknowledgements screen with full text is sufficient and is the standard iOS convention.

**Scope note:** if the on-device LLM decision moves to Apple's Foundation Models, most of this list disappears — sequence after that decision.

---

## 67. Decide model delivery — bundle vs Background Assets — before the size problem forces it

`P2` · `decision-needed` · `ios` · `risk` · _from the compliance-review pass_

A 4-bit Phi-4-mini is ~2.1–2.4 GB. Max uncompressed app size is 4 GB, so it fits — but the App Store cellular download prompt threshold is 200 MB, so a 2 GB+ listing would damage install conversion badly.

Guideline 2.5.2 prohibits downloading "code which introduces or changes features or functionality". Weights are data, not code. Best available evidence is a DTS engineer (July 2025): "As far as DTS is aware updating your app's ML models after installation isn't in conflict with App Store guidelines. There are existing apps that depend on this behavior." https://developer.apple.com/forums/thread/793131 — note the hedge; DTS does not speak for App Review, and there is no written carve-out.

**MLX-specific wrinkle:** in the MLX LLM stack, behaviour is driven by `config.json` and a Jinja chat template in `tokenizer_config.json`. A Jinja template is arguably closer to "code" than safetensors are.

**Options**
- **(a) RECOMMENDED** — Background Assets with Apple-hosted asset packs (up to 200 GB/app, included in the Developer Program). Small binary, Apple's CDN, no third-party server, and the 2.5.2 argument becomes largely moot because the delivery path is Apple's own.
- **(b)** Ship a smaller model — Qwen3-1.7B (Apache 2.0, ~1 GB) is the clean fallback.

Either way: bundle `config.json` and the tokenizer/chat template in the binary, download only `.safetensors`, and state it in the review notes.

**Blocked on the on-device LLM decision** — if Apple's Foundation Models framework is viable, this issue disappears entirely.

---

## 68. Remove Phase-5 suicide/self-harm detection from the roadmap, or budget it as a separate company

`P2` · `decision-needed` · `legal` · `deferred` · _from the compliance-review pass_

`planning/00-v1-scope.md` §B-1 defers suicide/self-harm detection to "Only with FDA counsel, gated regulatory project", which reads like a feature awaiting a green light. **It is not.**

FDA has **never** cleared or authorised a suicide-risk detection device. No predicate, no product code, no classification regulation. At FDA's Digital Health Advisory Committee (6 Nov 2025) its own risk table listed hazard "Missed crisis identification" → clinical harm "Death/Suicide" with the risk-control column marked unresolved.

Every FDA-cleared digital mental-health product (reSET, Somryst, Daylight, Rejoyn, EndeavorRx) is prescription-only, adjunct-to-clinician-care, Class II under 21 CFR 882.5801/.5803, requiring clinical data validating a behavioural-therapy model and a label warning it is not standalone therapy. Every one of those is incompatible with a consumer keyboard extension.

**Options**
- **(a) RECOMMENDED** — delete from the roadmap. Leaving it there invites someone to build toward it.
- **(b)** Reword §B-1 to say explicitly that this is a different company requiring a funded multi-year De Novo programme.

**Note the distinction:** a static, identical-for-everyone crisis resource card triggered by a keyword is **not** detection, is not a device, and Aura **does** need one as a floor under the chatbot (control G3). Deferring the feature is not a reason to have no floor when a user types "I want to die".

---

## 69. App Review 2.5.1 risk — shipping the Family Controls entitlement in a build where shielding is disabled

`P2` · `risk` · `legal` · `ios` · _from the host-app pass_

v1 is explicitly allowed to ship without Screen Time, and the host app supports that as a first-class mode (`NudgeOnlyShieldController`).

**The trap:** if such a build still carries `com.apple.developer.family-controls`, it matches the pattern that actually gets Screen Time apps rejected in 2025–26 — **Guideline 2.5.1, shipping the entitlement without visible Screen Time features** (Developer Forums 776058, 822078).

**Note the rejections cluster under 2.5.1, not the 4.10 monetization guideline the planning docs focus on.** The repo has been preparing for the wrong guideline.

Mitigations already in place: `-D AURA_NO_SCREENTIME` compiles out the Screen Time code paths entirely, and `Config/*.entitlements` are per-target so the key can be dropped from a nudge-only build.

**Decision at submission time:**
- **(a) RECOMMENDED** — ship nudge-only **without** the entitlement, add it in a later release once approved. Decouples launch from Apple's unpredictable approval queue, which is the whole point of the ship-without-Screen-Time decision.
- **(b)** Wait for approval and ship with shielding visibly working.

Whoever owns submission should also confirm **the reviewer can reach the shielding feature in two taps** when it *is* present — "reviewer couldn't find the feature" is the other half of the 2.5.1 pattern.

---

## 70. Handle ApplicationToken expiry (iOS 26.5 TokenExpiryMessage / refresh)

`P2` · `deferred` · `ios` · _from the host-app pass_

iOS 26.5 added `ManagedSettingsStore.TokenExpiryMessage` (a `NotificationCenter.AsyncMessage`) and `ApplicationToken.refresh(_:)`, documented as "use these messages to refresh tokens in your database that are expired."

**Persisted `ApplicationToken`s are therefore not permanent** — corroborated by independent developer reports of iOS changing application tokens. Aura persists archived tokens in `AppSelection` and re-uses them every time a rule fires, potentially months later.

**Current behaviour:** `FamilyControlsShieldController.begin` counts tokens that fail to decode, logs the count, and degrades the whole lockout to nudge-only if nothing decodes — deliberately, since **silently under-shielding while telling the user their apps are locked is the worse failure.** But there is no refresh path, so a user whose tokens expire silently loses shielding on that rule until they re-pick their apps, **with no prompt.**

**Resolution:** observe `TokenExpiryMessage`, call `refresh(_:)` on the stored tokens, rewrite `AppSelection`, and if refresh fails surface "Aura lost track of the apps for '<rule>' — tap to pick them again." Needs a Mac to confirm the exact API shape; the seam is `FamilyActivitySelectionBridge.swift`.

---

## 71. Commit a Package.swift so the pure-Swift keyboard tests run on Linux CI

`P2` · `ci` · `ios` · `deferred` · _from the keyboard-extension pass_

`app-host/keyboards/ios/KeyboardTests/` (6 files, ~1,060 lines) imports **no UIKit** specifically so it can run under swift-corelibs-XCTest on Linux — verified: 0 of 6 files import UIKit. It cannot run today because there is no package manifest, and none was committed because it forces a choice:

- **(a) RECOMMENDED** — SwiftPM target `AuraKeyboardCore` containing the six pure files, with the Xcode extension target depending on it. Test files' `@testable import AuraKeyboard` becomes `AuraKeyboardCore`. Cleanest; one source of truth; enables Linux CI. **It also makes the pure/UIKit boundary enforced by the compiler rather than by convention.**
- **(b)** Keep flat file membership in the Xcode target and maintain a parallel SwiftPM manifest with explicit `sources:` lists. Two things to keep in sync.

The manifest shape for (a) is written out in `app-host/keyboards/ios/README.md`.

Blocked only on someone deciding, since it touches the Xcode project layout **which does not exist in the repo at all** — that absence is the more fundamental blocker and is tracked separately.

---

## 72. Design long-press accent menus, or accept that non-English users cannot type accents

`P2` · `ux` · `ios` · `deferred` · _from the keyboard-extension pass_

The keyboard has no long-press-for-alternates menu (é, ü, ñ, ¿, smart quotes, currency alternates). v1 is scoped to en-US, so this is defensible — **but adults typing emotional messages in Spanish/French/German/Portuguese on an en-US keyboard is a plausible beta scenario, and the workaround (globe to the system keyboard) means leaving Aura precisely when it is meant to be watching.**

Two sub-problems, one external:
- The alternates popup wants to draw **above** the key. Apple's own App Extension Programming Guide states "it is not possible to display key artwork above the top edge of a custom keyboard's primary view". Modern third-party keyboards appear to do it anyway; the mechanism is undocumented and needs investigation.
- The alternates table and gesture are ~150 lines on top of the existing `KeyView`.

**Options:** (a) build it; (b) ship en-US only and say so in the App Store description; (c) inline alternates on the symbols page.

**Recommendation: (b) for v1**, revisit with beta data on how often users hit the globe key — which is worth instrumenting anyway, since globe-key usage is the direct measure of the escape-hatch problem.

---

## 73. Verify the iOS 26 keyboardAppearance crash workaround, or disable host-trait reads

`P2` · `bug` · `ios` · `blocked-external` · `risk` · _from the keyboard-extension pass_

Apple Developer Forums threads 804509 and 808049 report third-party keyboards crashing in `objc_msgSend` → `-[_UITextDocumentInterface _controllerState]` → `documentIdentifier` when reading `keyboardAppearance` off `UITextDocumentProxy` on iOS 26. **Both threads are unanswered; there is no Apple workaround.**

`KeyboardTheme.swift` reads that property (and `returnKeyType`, `keyboardType`, `autocapitalizationType`, `autocorrectionType`) through `ProxyTraits`, which guards every access with `responds(to:)` + `NSSelectorFromString` and caches the result once per appearance.

**Whether that guard is sufficient is unverified** — the crash may be *inside the getter* rather than a missing selector, in which case `responds(to:)` returns true and we crash anyway.

**Resolution:** on a Mac, exercise the keyboard against a wide set of host apps on iOS 26 and watch for the crash. If it reproduces, flip `ProxyTraits.readsHostTraits` to `false` — one constant — which costs dark-keyboard-in-a-light-app support and the Send/Go/Search return-key label, and nothing else. File a radar either way.

---

## 74. Do not build Android app-blocking on AccessibilityService

`P2` · `android` · `risk` · `tech-debt` · _from the on-device-llm-and-android pass_

`planning/archive/ios-android-reality.md:53` assumes "Android app blocking = AccessibilityService + overlay." **That assumption is the weakest part of any Android plan and should not be carried into a build plan.**

Two independent problems:

**(a) Play policy:** "Any use of the Accessibility API that enables an app to **autonomously initiate, plan, and execute actions or decisions is strictly prohibited**" unless the app declares `isAccessibilityTool="true"`, which requires supporting people with disabilities as its **primary** purpose. Aura cannot honestly claim this. Rejections for missing prominent disclosure on this exact API are routine and repeat after UI changes. https://support.google.com/googleplay/android-developer/answer/10964491

**(b) Android 17 Advanced Protection Mode revokes AccessibilityService from non-accessibility apps** and prevents users re-granting it while AAPM is on. Named blocked categories include "monitoring apps." AAPM is opt-in today and debuted in Android 16 — and a feature Google built because "Android banking trojans jumped 56% in 2025, nearly all abuse AccessibilityService" **will not get looser.**

**Recommended replacement** (spec in `docs/android/architecture-sketch.md` §2.3): `UsageStatsManager.queryEvents` polling from a `FOREGROUND_SERVICE_SPECIAL_USE` service + `TYPE_APPLICATION_OVERLAY` block screen. AAPM-proof, no accessibility policy exposure, ~0.5–1.5s latency. The IME route handles the zero-latency nudge half separately.

**Confidence caveat:** the AAPM claim comes from Beta-2 reporting (thehackernews.com, March 2026), not Google's own release notes. Worth confirming before it becomes load-bearing.

---

## 75. Establish one canonical classifier artifact + golden vectors before the Kotlin port exists

`P2` · `classifier` · `tech-debt` · `ci` · `android` · `ios` · _from the on-device-llm-and-android pass_

`docs/KNOWN-ISSUES.md` KNOWN-1 records that the Swift classifier did not match the Python model schema or featurization. **An Android port would be the second place this can diverge, and Naive Bayes scoring is trivial enough that the divergence will be silent.**

Required, and cheap now, impossible later:
1. One canonical model artifact (`models/*.json`) with an explicit, versioned schema.
2. One golden-vector file: N inputs with their exact expected log-scores from the Python reference, committed to the repo.
3. **Every port — Python, Swift, Kotlin — passes the same golden vectors in its own test suite. Divergence is a build failure, not a doc entry.**

Good news: items 1 and 2 now largely exist for the Python↔Swift pair (`classifier/tests/fixtures/parity_cases.json`, `tools/parity/check_parity.py`, schema_version 2). This issue is to make the pattern **mandatory for any third implementation** rather than re-derived under deadline.

Related: `planning/02-architecture.md` §2.1 proposes running the fast tier via "ONNX Runtime Mobile or LiteRT." **For a multinomial NB model — a dictionary lookup and a sum — that is unnecessary runtime weight on both platforms. The classifier needs no ML runtime at all.**

---

## 76. Reconcile the bundle ID / App Group fork before the Xcode project is created

`P2` · `bug` · `ios` · `docs` · _from the planning-consolidation pass_

`com.jasper.aura` / `group.com.jasper.aura` is used by the code, `notes/apple-account.md:6`, `pre-flight/01-…:34,40`, `app-host/keyboards/ios/README.md:3`, and now `docs/DEVELOPMENT.md` §2, which declares it authoritative.

`io.aura.apphost` / `group.io.aura` is used throughout `docs/archive/iotone-template-usage-guide.md` (`:193-198, 773, 791, 806, 907, 928, 1182`) and `docs/archive/iotone-flutter-integration-analysis.md:380`.

**An App Group mismatch fails silently** — writes appear to succeed and reads return nothing — so this surfaces as "detection works but nothing happens" (risk R19). Either correct the IoTone docs or archive them under OD-2.

---

## 77. Strike or re-source the market statistics before any reach a public surface

`P2` · `risk` · `legal` · `docs` · _from the planning-consolidation pass_

The deck's "$7.5B (2024) → $18B (2030) at 14.5% CAGR" (`research/original-deck.md:88`) is **arithmetically impossible**. Verified independently:

```
7.5 * 1.145^6  = 16.9   (not 18)
implied CAGR for 7.5 -> 18 over 6y = 15.7%   (not 14.5%)
```

All three numbers cannot be true together. `research/keyboard-api-landscape.md:182` gives an entirely different, internally consistent series ($9.44B 2026 → $18.45B 2030 @ 18.2% — verified: 9.44 × 1.182⁴ = 18.43).

The "$525B intelligent apps by 2034" figure is enterprise AI and irrelevant to a consumer keyboard (already flagged at `planning/01-critical-analysis.md:129`). "84% of heavy texters regret a text" is a single soft-sourced self-report survey.

These will end up in a pitch, a landing page, or an App Store description. For a health-adjacent product that is an FTC-substantiation question as well as a credibility one.

**Resolution:** cite nothing publicly without a primary source and a date; strike the $525B figure entirely; prefer the universal framing over a borrowed market size. Risk R28. See also the separate issue on the fabricated "Pause app 40%" efficacy claim.

---

## 78. Update the stale competitive claim — Grammarly already ships keyboard tone detection

`P2` · `docs` · _from the product-critical-review pass_

`planning/01-critical-analysis.md` §6 states the moat as "Keyboards with AI: Grammarly, SwiftKey. Prose-focused, no self-regulation" and "what does NOT exist: content-aware, in-the-moment intervention at the keyboard layer." Scope decisions rest on this. It is stale:

- Grammarly's iOS keyboard lists **Tone detection** and **Tone transformations** as shipping features; 4.7 stars / 220,000 ratings; v13.1.1. https://apps.apple.com/us/app/grammarly-ai-keyboard-notes/id1158877342
- Apple Writing Tools (iOS 18.1+) already rewrite tone to Friendly/Professional/Concise system-wide, including inside third-party apps.
- iOS 27 is reported (Gurman) to add a Grammarly-class checker plus a "Write With Siri" row directly above the system keyboard. https://www.macrumors.com/2026/05/18/ios-27-writing-tools-grammar-checker/

The honest moat is narrower: nobody ships content-aware intervention **framed as emotional self-regulation with a user-configured consequence**. The sensor is commodity and Apple is shipping it; only the framing and the consequence are unclaimed. That is a brand-permission moat, not a technical one.

**Resolution:** rewrite §6, and add a risk-register entry: if iOS 27 ships tone/appropriateness feedback in the system keyboard, reassess the thesis within 30 days.

Full scan: `docs/audits/competitive-landscape.md`.

---

## 79. Decide whether StubClassifier's score scale should match the calibrated model score

`P2` · `decision-needed` · `ios` · `classifier` · _from the swift-parity pass_

`AuraClassifier.score` is now a Platt-calibrated probability in (0, 1) where **0.5 means "no evidence"** and the operating point is 0.8. `StubClassifier.score` is a keyword-hit heuristic where **0.0 means neutral**, plus a length bonus. The same numeric threshold means two different things depending on which detector loaded.

In practice the stub under-fires rather than over-fires (neutral text scores ~0.0–0.15, well under any threshold), so this is not currently a false-positive source. But `AuraSignal.escalationScore` is written to the App Group and read by the host app, **which cannot interpret it without also reading `ruleID`.**

Two of the stub's patterns are also over-broad: `"i wish"` and `"you deserve"` score 0.85, so *"i wish you were here"* and *"you deserve better"* both trip the high-risk path.

**Options**
- **(a) RECOMMENDED** — delete `StubClassifier` and hard-fail the keyboard when the model does not load. `AuraDetectorLoad.failureReason` now makes the failure diagnosable, so it is no longer a silent condition. A fallback whose numbers mean something different from the real model is a liability.
- **(b)** Rescale the stub to the same (0,1) convention with 0.5 as neutral.
- **(c)** Keep it and require every consumer to branch on `ruleID`.

Note (a) interacts with the App Store requirement that the keyboard work without Full Access — the *keyboard* must still type; only *detection* would hard-fail.

---

## 80. Measure AuraClassifier memory footprint inside the keyboard extension

`P2` · `risk` · `ios` · `classifier` · _from the swift-parity pass_

The model grew from 262 KB / 6,723 vocab (v0) to **682 KB / 15,901 vocab** (v2, current). `AuraNBModel` holds 21,994 `[UInt8]`-keyed entries across three per-class dictionaries plus a 15,901-entry vocabulary `Set`.

Steady state is probably 2–3 MB, but **the transient peak matters more**: `JSONDecoder` materializes ~25,000 `String` keys before they are converted to byte keys, and a keyboard extension is jetsam-killed on a hard memory cap (docs claim ~50 MB; `planning/07` lists "confirm <50 MB sustained" as task K5).

None of this is measured — there is no device and no Instruments in this environment.

**Resolution:** profile `AuraClassifier(contentsOf:)` with Instruments → Allocations on device. If the decode peak is a problem, options are (a) stream the JSON, (b) ship a flat binary model instead of JSON, (c) prune the vocabulary by log-likelihood magnitude. **Measure before optimizing** — this may well be a non-issue.

Note the growth direction: if the corpus expands toward the planned 5–10k examples, the vocabulary grows with it, so this needs a budget rather than a one-off check.

---

## 81. Rewrite KNOWN-1 — it describes a schema that no longer exists on either side

`P2` · `docs` · `classifier` · _from the swift-parity pass_

`docs/KNOWN-ISSUES.md` KNOWN-1 documents the v0 mismatch: Python `high-regret-risk` (hyphens) vs Swift `high_regret_risk`, and Swift expecting `class_priors`/`feature_log_probs`/`feature_counts`.

**Both sides have since moved.** Python now emits `high_regret_risk` with underscores and a v2 schema (`feature_config`, `scoring`, Platt calibration), and the Swift was rewritten to consume it. The table in KNOWN-1 is now wrong in both columns, and the "Fix" section points at `predict.py` as the port target when `nb.InferenceModel` is the declared contract.

**Resolution:** rewrite KNOWN-1 as resolved (or strike it through per the file's own convention) and point readers at `tools/parity/README.md` for the current contract and verification procedure.

**State it precisely:** the parity loop is closed *on Linux* (`check_parity.py verify|fixtures`, both green, independently re-verified) but the **Swift compilation half is still open** — that is the separate macOS CI issue. Do not let "KNOWN-1 resolved" be read as "the keyboard scores correctly on a phone."

KNOWN-3 (naive `textDidChange` delta tracking) and KNOWN-4 (bias audit as harness, not verdict) also need re-statement against current reality.

---

## 82. Verify Swift lowercased() matches Python str.lower() for final sigma and U+0130

`P2` · `risk` · `ios` · `classifier` · _from the swift-parity pass_

The parity transliteration calls Python `str.lower()` where the Swift calls `lowercased()`. Every other step is byte-verified; **this one is assumed.**

Exposure is measured and small (`python3 tools/parity/check_parity.py casemap`): across the whole scalar range exactly **one** code point's lowercase expands to more than one scalar — U+0130 `İ` → U+0069 U+0307.

The genuine open question is the **context-sensitive final-sigma rule**: Python gives `"ΣΣΣ".lower() == "σσς"` and `"ΑΣ".lower() == "ας"`. If Swift's stdlib does not apply it identically, char n-grams diverge for Greek input.

**Resolution:** on a Mac, assert `"ΣΣΣ".lowercased() == "σσς"`, `"ΑΣ".lowercased() == "ας"`, and `"İ".lowercased().unicodeScalars.count == 2`. If any fails, the Swift needs an explicit case-folding table for those cases plus matching fixtures. **Cannot be settled on Linux.**

---

## 83. Accessibility Nutrition Labels are a shipping dependency and cannot be truthfully filled yet

`P2` · `blocked-external` · `ios` · `docs` · `legal` · _from the ux-design pass_

As of the iOS 26 cycle, App Store Connect requires **Accessibility Nutrition Labels** on product pages — a declaration of which accessibility features the app supports. https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels

**This interacts badly with the unverified-facts list:** Aura cannot truthfully declare VoiceOver or Switch Control support for the keyboard until items 4–6 of the device-measurement session are tested — and there is *zero* Apple documentation on Switch Control inside a `UIInputViewController`.

**Resolution:** run the device session, then declare only what was verified. **An overclaimed label is both a review risk and, for the population it misleads, a real harm.**

---

## 84. AuraSignal.appBundleID is a behavioural profile the privacy posture does not intend to hold

`P2` · `privacy` · `tech-debt` · `ios` · _from the ux-design pass_

`AuraSignal` carries an `appBundleID` field. Combined with `timestamp` and `escalationScore`, **a stored series of these is a per-app, per-hour behavioural profile of the user.** `planning/02-architecture.md` §3.2 frames the signal as safe because "reconstructing the user's words from these is impossible" — but never considers the series as a profile in its own right.

`docs/design/ux-flows.md` §7.3 recommends a **coarse category bucket** instead — messaging / social / mail / notes / search / other. That is sufficient for everything the design needs: per-bucket threshold adjustment after a correction, the moments list ("Tue 11:04 PM · Messages"), and the default exemption categories.

**Settle it before the corrections log and moments list are built on top of the field** — this is a wire-format change to the App Group boundary, so it gets more expensive with every consumer.

---

## 85. Correct R5's mitigation — there is no deep link to iOS keyboard settings

`P2` · `docs` · `ux` · `ios` · _from the ux-design pass_

`planning/04-risk-register.md` R5's mitigation list includes "deep link into Settings."

`UIApplication.openSettingsURLString` opens the app's **own** settings pane, not Settings → General → Keyboard → Keyboards. The `App-Prefs:root=General&path=Keyboard` scheme is **private and is a documented rejection cause.** There is no supported deep link.

This matters because the mitigation will be planned against and budgeted as cheap, when the real work is a **guided five-step walkthrough plus a return-detection handshake** — specified in `docs/design/ux-flows.md` §3.3.1–§3.3.4.

**Resolution:** reword the R5 mitigation to "guided walkthrough + in-app handshake detection" and reference the flow spec.

---

## 86. Reconcile claims-language.md §3's bot utterance with the string Apple rejected under 1.4.1

`P2` · `decision-needed` · `legal` · `docs` · _from the ux-design pass_

`docs/claims-language.md` §3 lists as **approved**: *"Do you want to talk about it, or do you want me to get out of the way?"*

Two sections later, §5.1 of **the same document** cites Apple forum thread 772732, where an AI chat app was rejected under Guideline 1.4.1 and the flagged text was: *"I hope you're doing well today. I'm here and ready to listen. If you want to share what's on your mind, feel free to talk to me."*

**The flagged pattern is the offer to listen, and the approved string contains it.**

`docs/design/content-and-voice.md` §7G proposes a replacement: *"I can explain what happened, or I can get out of the way."* — keeping the autonomy-supportive half and dropping the invitation to disclose.

**Decide:** keep the original, adopt the replacement, or take it to counsel.

---

## 87. Rename the user-facing "trigger" label before the rule builder ships strings

`P2` · `docs` · `ux` · `legal` · _from the ux-design pass_

`docs/claims-language.md` §4.4 puts **"trigger" (clinical sense) on the forbidden list** — "your rule triggered" is fine, "identifying your triggers" is not. But the product's own rule model names a field `trigger` (`00-v1-scope.md` §G: "trigger + apps + duration + bot message"), and a rule builder whose first label is **"Trigger"** puts the word on screen in exactly the ambiguous position.

`docs/design/content-and-voice.md` §5 proposes the user-facing label **"When"**, which also reads better in the fill-in-the-blank rule sentence: *"When a message runs long, pause Instagram for 15 minutes."* The internal identifier can stay `trigger`.

**Needs to land before the host app's rule editor ships localisable strings.**

---

# P3

## 88. Decide whether `make` should be a supported entry point at all

`P3` · `decision-needed` · `tech-debt` · _from the ci-infrastructure pass_

**`make` is not installed on the primary dev machine** (Debian 13, no root), so a Makefile containing real logic would be one the main developer cannot run. Every target is therefore a one-line delegation to `scripts/*.sh`, and the scripts are canonical.

This works but means two entry points to keep in sync.

**Options**
- **(a) RECOMMENDED** — keep as-is: `make` for muscle memory and CI ergonomics, scripts as the real implementation. Cost: one line of duplication per target, and the Makefile header explains the arrangement.
- **(b)** Delete the Makefile, document `bash scripts/check.sh` only. Cost: contributors from other projects reach for `make` first.
- **(c)** Install `make` on the dev box. Blocked: no root.

Revisit if the targets ever grow logic.

---

## 89. Verify EU Digital Omnibus regulation number and dates before relying on AI Act deferrals

`P3` · `research` · `legal` · _from the compliance-review pass_

Sourcing caveat that should be closed rather than carried.

`docs/compliance/regulatory-landscape.md` §3.1 states the "Digital Omnibus on AI" deferred Annex III high-risk obligations from 2 Aug 2026 to 2 Dec 2027, reported as adopted and published in the OJ as Regulation (EU) 2026/1744 on 24 July 2026, entering into force ~27 July 2026.

**That is two days before this research was done.** Direct EUR-Lex retrieval failed during research, so the regulation number and dates rest on consistent secondary reporting (EP Legislative Train, Freshfields, Gibson Dunn, EU Law Live) rather than a read of the Official Journal.

**Resolution:** verify at https://eur-lex.europa.eu/eli/reg/2026/1744 and correct the document if the citation is wrong. Note the Art. 50 application date of 2 Aug 2026 — the only AI Act date that actually binds Aura — is unaffected either way.

Also watch: the Commission committed to publishing Art. 50 implementation guidelines before 2 Aug 2026. Those are the single thing most likely to resolve the unsettled Art. 50(2) synthetic-text-marking question.

---

## 90. Keyboard-side work the host app depends on but cannot provide

`P3` · `deferred` · `ios` · _from the host-app pass_

Three contracts where the host half is written and the keyboard half is not. All are modelled honestly — the host degrades and the UI says so — rather than faked.

1. **Keyword cues.** `Trigger.keywordCues` is modelled, persisted, and pushed to the keyboard in `KeyboardConfig.keywordCues`. **The keyboard ignores it.** `00-v1-scope.md` §A-1 promises "the user defines what escalating means for them — custom trigger rules, not just a sensitivity slider", and cue matching **must** happen keyboard-side because the host never sees typed text. The rule editor currently labels the field "Not active yet". **This is the differentiator.**
2. **Heartbeat.** `KeyboardBridge` reads `aura.keyboardHeartbeat` (a text-free struct: timestamp, `hasFullAccess`, build tag) to tell the user whether the keyboard is installed and whether Full Access is on. **The keyboard does not write it.** The host falls back to inferring from signal presence, then to the undocumented `AppleKeyboards` default, and reports `.unknown` rather than claiming "not installed" — but **onboarding cannot confirm the Full Access step without it.**
3. **Config consumption.** `KeyboardConfig` (lowest threshold, minimum length, sample interval, **the user's own nudge prompt**) is written to the App Group. **The keyboard does not read it**, so the reflect card shows hard-coded copy instead of the prompt the user wrote — **which §A-2 explicitly promises.**

**Item 3 breaks a stated v1 promise; item 1 is the differentiator; item 2 is onboarding polish.** All are keyboard-target changes.

---

## 91. Wire UIInputViewAudioFeedback so key clicks actually play

`P3` · `ios` · `ux` · `tech-debt` · _from the keyboard-extension pass_

`KeyFeedback.playClick()` calls `UIDevice.current.playInputClick()` correctly and gates it on Full Access (which is required — Apple's App Extension Programming Guide lists "audio playback / keyboard clicks" as open-access-only, and **without it the call has been reported to block the calling thread for seconds**, so the gate is load-bearing rather than cosmetic).

But the call produces no sound unless the *input view* adopts `UIInputViewAudioFeedback`.

`AuraInputView` (in `KeyboardView.swift`) is written and adopts the protocol, but is **deliberately not installed**: assigning it to `UIInputViewController.inputView` replaces `self.view` and needs device verification before putting it on the critical path.

Alternative is a retroactive conformance on `UIInputView` itself, which needs `@retroactive` under Swift 6 and is uglier.

**Resolution:** on a Mac, assign `self.inputView = AuraInputView(frame: .zero, inputViewStyle: .keyboard)` as the first statement of `viewDidLoad`, confirm the view hierarchy still builds and clicks play with Full Access on, then keep it. Low priority: Full-Access-only, and haptics already work.

---

## 92. Fix the Core ML claim in research/litert-and-small-llm-benchmarks.md

`P3` · `docs` · `bug` · `ios` · _from the on-device-llm-and-android pass_

`research/litert-and-small-llm-benchmarks.md` §2 states: "for a Q8 LLM on iOS, the Core ML/Neural Engine path is off the table; use MLX (Metal) or llama.cpp instead. **This is one reason the deep tier uses MLX, not Core ML.**"

That claim is about **LiteRT's Core ML delegate** being float-only, and does not generalise to native Core ML.

Measured (dev.to/john-rocky, iPhone 17 Pro, 2026-06-02): Qwen 3.5 2B ~4-bit via Core ML/ANE runs at **27.9 tok/s with 241 MB peak memory**, versus MLX-Swift at **61.2 tok/s with 1,279 MB**. For Aura's short, infrequent generations, memory and battery matter more than throughput, **so Core ML is arguably the better choice — the opposite of what the doc concludes.**

The error is currently load-bearing: it is cited as a reason the deep tier uses MLX (`planning/02-architecture.md` §4).

Note this file already carries a separate correction note for its fabricated tok/s benchmarks — the whole document needs a rewrite rather than another patch.

---

## 93. §E's "works on an iPhone 15" is unsatisfiable if the bot uses Apple Foundation Models

`P3` · `ios` · `decision-needed` · `docs` · _from the on-device-llm-and-android pass_

`planning/00-v1-scope.md` §E requires all IN-capabilities to work "on an iPhone 15." Apple Intelligence — and therefore the Foundation Models framework — requires **iPhone 15 Pro / 15 Pro Max or newer**; the iPhone 15 non-Pro is not eligible. Roughly 52% of the active iPhone base is eligible, and that figure is derived, not published by Apple.

Under a Foundation Models design, **capability §A.3 cannot work on the device the scope doc names as its own target.** Under the Tier-0 deterministic composer it works on **100% of devices.**

**Resolution:** either adopt Tier 0 for §A.3 (recommended) or change the named target device in §E.

Also worth noting §A.5's "references past reflections over time" against Apple's **4,096-token per-session context limit** — long-term memory has to be app-side retrieval, not model context. That is a design constraint, not a blocker, but the scope doc currently implies otherwise.

---

## 94. Archive the IoTone Flutter documentation if OD-2 selects SwiftUI

`P3` · `tech-debt` · `docs` · `deferred` · _from the planning-consolidation pass_

`docs/archive/iotone-template-usage-guide.md` (1,283 lines) and `docs/archive/iotone-flutter-integration-analysis.md` (468 lines) are entirely conditional on the Flutter host-app decision. They also carry several of the repo's factual divergences:

- the wrong bundle ID and App Group
- a `.clamp(1, 60)`-minute lockout cap contradicting the user-customisable multi-hour requirement
- a 200 ms sampling interval contradicting the 3 s timer
- "~50MB" for the keyboard memory cap against "~60–70 MB" everywhere else
- two claims that the Family Controls entitlement is "already documented in `04-risk-register.md`" when it was not documented there at all

Move to `planning/archive/` with a superseded header if OD-2 chooses SwiftUI. **Blocked on OD-2.**

---

## 95. Confirm whether Apple's Declared Age Range API can replace the age attestation screen

`P3` · `research` · `ios` · `privacy` · `legal` · _from the ux-design pass_

`docs/design/ux-flows.md` §3.1 specifies an 18+ attestation checkbox and explicitly rejects a date-of-birth picker — collecting a DOB in a privacy-first app is a Guideline 5.1.1(iii) data-minimisation liability for no gain, since an attestation and a DOB are equally easy to falsify.

Apple appears to have shipped a **Declared Age Range** API in the iOS 26 cycle that returns an age *band* without the app collecting a birthdate. This could not be verified (search budget exhausted; Apple's docs are JS-rendered and did not fetch).

**If it exists and is available to a non-Kids-category app, it is strictly better than an attestation for the 18+ gate and should replace that screen.** Someone with a Mac should check `DeclaredAgeRange` in the current SDK.

---

## 96. Decide how far the orb/grid motif carries into Aura — the reference image is a different app

`P3` · `decision-needed` · `ux` · _from the ux-design pass_

**`examplefromearlier.jpg` is a mockup set for a social calendar app, not Aura** — it contains "no new invitations", "Sewell Lunch — January 10", and a When2Meet-like calendar tool. Its visual language is usable; its information architecture is a different product's.

`docs/onboarding-screen-visual-design.md` has been rewritten to describe what the image actually contains. **The previous version was written without seeing it and was wrong about the platform geometry (flat one-point-perspective grid floor, not a concave bowl), the orb (a Saturn-like planet glyph, not an "orb of lightning", and it does not glow), and the panel's orientation (flat and screen-aligned, not angled toward the camera).** No 3D engine is implied.

One thing does transfer: the panel's fourth row is `If ____, then ____` — a fill-in-the-blank rule sentence, adopted as the rule-builder pattern.

**Options**
- **(a)** Mark only — the orb glyph as app icon and a 20 pt badge.
- **(b) RECOMMENDED** — motif on three screens: the "what Aura is" screen, the rule editor (where "the orb projects the panel" is literally what is happening), and as a static low-contrast backdrop on the conversation.
- **(c)** Motif throughout with motion. Rejected: costs battery on a screen the user opens while upset, and makes the app feel like an experience rather than an instrument.

**Two sub-decisions regardless:** the orb **never appears in the nudge as a character** (a character that is wrong 19 times out of 20 becomes someone the user resents), and **the orb never gets a face** (§G says "not playful", and a face is the shortest path to the anthropomorphism the claims doc is trying to keep out).

**Also open: is the glyph even Aura's, or does it belong to the calendar project?** If the latter, Aura needs its own mark.

---
