# Aura — Content Classifier Design (the core IP)

**What this is:** the design for Aura's *primary* sensor — **semantic content understanding** of what the user is typing. This is the product. Behavioral cues (length) are a minor contextual modulator, not the detection basis.
**Status:** Design. Specifics (architecture, thresholds) to be validated by Phase-1 task C1–C5.
**Research basis:** [`../research/content-detection-raw-research.md`](../research/content-detection-raw-research.md) (depth-2), [`../research/hurdles-raw-research.md`](../research/hurdles-raw-research.md), [`../research/behavioral-signals-raw-research.md`](../research/behavioral-signals-raw-research.md).

---

## 0. The product insight (don't lose this)

Aura exists because the founder sends **lengthy, emotionally charged messages he later regrets**. The detection must answer: **"is what this person is writing right now something they may regret sending?"** — by *reading the words*, not by timing the keystrokes. A slow, careful paragraph full of accusation is regret-prone; a fast, breezy emoji-fest is not. **Content is the signal.**

---

## 1. Task framing — the most important decision

**Do NOT do generic 27-way emotion labeling.** That's what GoEmotions trains, and its BERT baseline reaches only *"an average F1-score of .46 across our proposed taxonomy"* ([arXiv:2005.00547](https://arxiv.org/abs/2005.00547), 2020-05-01) `[primary]`. That failure is a *task-definition* failure, not proof that content detection is impossible.

> **Read the 0.46 honestly:** it is macro-F1 over **27 fine-grained multi-label** classes. It is not
> comparable to a 3-class task's F1, and it does not by itself establish that a narrower task will do
> better. It establishes that the *broad* task is hard.

**Dialect bias in this task class is real and separately evidenced.** Sap et al. 2019 found that in two
widely-used abusive-language corpora, tweets written in African-American English were **"more than twice
as likely to be labelled as 'offensive' or 'abusive'"** (DEMOGRAPHIC16) and **"1.5 times more likely to
be labelled 'offensive'"** (USERLEVELRACE18) ([ACL P19-1163](https://aclanthology.org/P19-1163/), 2019)
`[primary]`.

> **CORRECTION 2026-07-26.** This paragraph previously read *"and it's biased (AAVE → 'angry' 2.5×)"*.
> **That statistic appears in neither of the two sources it was cited to** — the UChicago news story
> (2024-09-17) contains no "2.5" and no "angry"/"anger", and the second source was SEO copy for a
> commercial product about **facial** recognition containing no "AAVE" or "AAE" at all. It traced back to
> a fabricated reference summary in `research/hurdles-raw-research.md`. Sap et al. is the citable
> version, and **three things change with it**: the multiplier is *more than 2×*, not 2.5×; the label is
> ***offensive/abusive*, not *angry***; and the corpora are **DWMW17/FDCL18, not GoEmotions**. So this is
> evidence about *abusive-language classifiers*, which is a strong analogy for Aura's task but not the
> same task on the same data. **The ship-blocker stands; only its evidence changed.**

**Reframe as a narrow, well-bounded target.** Evidence this works: the **GuReT** project (guilt-vs-regret) hit **F1=90.4%** with transformers on a narrow binary task vs 85.3% for traditional ML — narrow beats broad. [Athina — GuReT](https://blog.athina.ai/guret-distinguishing-guilt-and-regret-related-text)

**Aura's target (recommended):**
- **3 classes:** `neutral` / `escalating` / `high-regret-risk`
- Defined by *what the user would later want to undo* — trained on examples of messages people report regretting, plus synthetic + curated escalating content, not on abstract emotion labels.
- This is closer to "toxicity/regret in context" than "which Ekman emotion."

**Hypothesis (not a mitigation): that this is less biased than emotion labeling.** The argument is that
"regret-risk" is a *consequence* judgment (will you wish you hadn't sent this?) rather than a *state*
judgment (are you angry?), and that consequence-judgment should be more robust to dialect — an angry
AAVE-register message and an angry SAE message are both regret-prone, so the label need not depend on
reading affect correctly.

> **DEMOTED FROM MITIGATION TO HYPOTHESIS, 2026-07-26.** This paragraph was written as a settled
> rationale and is **uncited**. No supporting study was found: arXiv searches for task framing as a
> dialect-debiasing lever return only general debiasing work, none of which tests framing. The GuReT
> citation in §1 does not support it either — GuReT is guilt-vs-regret on curated already-emotional
> text; it says nothing about dialect. **A plausibility argument was doing ship-blocker-grade work**,
> and that matters because a team that believes the framing handles bias treats the audit as a
> formality rather than a gate. `00-v1-scope.md` §A's ship-blocker rested partly on this.
>
> **The audit has since run and it failed** — 4.29× neutral false-nudge disparity against a 1.3× gate,
> and in a direction the hypothesis did not predict (AAVE-register *under*-triggering, not
> over-triggering; §4). That is the first actual evidence on this question. Mitigations 2 and 3 in §4
> are evidence-backed; **this one is now the thing being tested, not a thing being relied on.**

---

## 1a. The hard boundary: content, never timing

**Aura scores *what* is written. It must never measure *how* it was typed.** This is not a design
preference; it is a legal boundary, and crossing it is a one-commit mistake.

| SAFE — content and schedule | FORBIDDEN — biometric |
|---|---|
| tokens, n-grams, embeddings | inter-key interval / flight time |
| message **length**, word count | words per minute, typing speed |
| punctuation density, capitalisation, repetition | cadence, accelerando |
| time of day, app category | pause distribution, dwell time |
| a fixed sampling schedule | backspace rhythm |
| an event timestamp on a completed sample | touch force / pressure |

**Why.** EU AI Act, Commission Guidelines on Prohibited AI Practices ¶251: *"An AI system inferring
emotions from written text (content/sentiment analyses)… is not based on biometric data and therefore
does not fall within the scope of the prohibition. An AI system inferring emotions from key stroke (way
of typing)… IS based on biometric data and falls within the scope of the prohibition."* Washington RCW
19.373.010(4)(b) independently classes *"keystroke patterns or rhythms"* as biometric data, enumerated
as consumer health data at §010(8)(b)(ix). Adding a single inter-key delta moves Aura from "text
analysis, out of scope" to "emotion recognition system" — Art. 3(39), Annex III 1(c) high-risk,
Art. 5(1)(f) at the 7%-of-turnover penalty tier — plus Washington biometric consent machinery.

**This is not hypothetical.** Four repo documents recommended exactly this feature before 2026-07-26;
all are now annotated (`research/hurdles-deep-dive.md` H2 and §"What changes in the plan",
`research/behavioral-signals-raw-research.md`, and the pre-rewrite `04-risk-register.md` R7).
Registered as R30 / CON9. **Needed and not yet built:** a CI check asserting that no inter-keystroke
delta is computed or stored in the keyboard target.

---

## 2. Architecture — two-tier, by memory budget

**The keyboard's memory ceiling is unknown and Apple publishes no figure.** Evidence spans 40–70 MB;
the tightest well-attested number is 48 MB; KeyboardKit's "~60–70 MB" is explicitly self-hedged.
Plan against **48 MB**, design for **<30 MB resident**, and call `os_proc_available_memory()` at runtime
to learn the real budget ([Apple](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.kernel.increased-memory-limit),
retrieved 2026-07-26) `[apple]`. Full spread in `04-risk-register.md` R6. *(This section previously read
"~30 MB of model headroom (total footprint <50 MB)", derived from the optimistic end of an unsourced
range.)* On a 48 MB ceiling with a ~12–18 MB UIKit/extension baseline, **model headroom is closer to
10–15 MB than 30 MB.** So:

| Tier | Location | Model | Why |
|---|---|---|---|
| **Fast tier** | In keyboard process | **FastText** or **char-CNN**, INT8, **<5 MB, <1 ms** | Fits any figure in the 40–70 MB band with room to spare. Sub-ms. Runs on the ring buffer every few seconds. |
| **Deep tier (optional, Phase 2)** | Host app (full memory) | small transformer or LLM few-shot | Higher accuracy when the user pauses; latency-tolerant. |

**Fast tier = FastText or char-CNN, not a transformer.** BERT-tiny (32–35 MB) and DistilBERT (165–180 MB) both blow the keyboard budget. *(Source caveat: those two figures are on their cited page — [data-gate.ch](https://data-gate.ch/tflite-vs-onnx-runtime-edge-benchmark-2026) — so the citation is honest, but the page is an unattributed marketing blog with no methodology, its BERT-tiny latency is labelled "ms/token" which is meaningless for an encoder classifier, and the two models it compares were measured on **different devices** with **no iPhone data at all**. `[anecdote]`. The conclusion is safe on the size gap alone: 32 MB against a 48 MB ceiling that already spends 12–18 MB on the extension baseline leaves nothing for the keyboard itself.)* FastText is MIT-licensed, quantizable to <1 MB (.ftz), and strong on short-text classification. [fastText (archived)](https://github.com/facebookresearch/fastText) Char-CNNs are another proven lightweight option for short informal text.

**Length as context, not basis.** Unusual message length (the founder's signal) **modulates** the trigger threshold — a long message gets a slightly lower content-score bar — but a neutral long message never fires. This honors the product insight (lengthy messages matter) without making typing behavior the detector.

---

## 3. Training data

| Source | Use | License risk |
|---|---|---|
| **Synthetic generation (recommended primary)** | LLM-generated "escalating/regret-prone" messages across contexts (ex, boss, public post) + neutral controls | Generated by you → clean |
| **GoEmotions anger/disappointment/disapproval subsets** | Positive (escalating) examples, *relabeled* to the 3-class target | Non-exclusive distribution — verify commercial use |
| **Hate/abuse corpora** (as *extreme* positive examples only) | The far end of "regret-prone" | Verify each (many are research-only) |
| **EmoBank** (VAD) | Auxiliary valence signal | CC-BY-SA 4.0 (share-alike — mind the clause) |
| **Sentiment140** | Negative-but-not-regret examples (to prevent over-firing on mere negativity) | **License unclear** — don't ship dependent on it without verification |
| **Founder's own anonymized history** | The most authentic signal; with consent | Yours |

**Bias-balancing is part of data assembly, not an afterthought.** Over-sample AAVE and other dialects in *both* classes so the model learns regret-risk, not dialect. This is the single most effective debiasing lever.

---

## 4. Bias mitigation (ship-blocker H2) — **the audit has run and it FAILS**

> **CORRECTED 2026-07-26.** This section was headed *"addressed by design"* and opened *"The 'AAVE →
> angry' problem is a generic-emotion-labeling problem."* Both were wrong in an instructive way. The
> "AAVE → angry 2.5×" statistic does not exist in either cited source (§1); the real evidence
> (Sap et al. 2019) is about **offensive/abusive** labels on abusive-language corpora. And the problem
> is emphatically **not** confined to generic emotion labeling — Aura's own reframed 3-class task
> exhibits it. "Addressed by design" was a claim about a measurement that had not been taken.

**Measured result** (`classifier/models/bias_audit.json`, re-read 2026-07-26): **FAIL on both gates.**

| Gate | Result | Threshold |
|---|---|---|
| Part 1 — out-of-fold neutral false-nudge rate, max/min across registers | **4.29×** (sae 0.033 · aave 0.107 · internet-casual 0.143) | 1.3× |
| Part 2 — mean within-pair score spread on 40 leakage-controlled minimal pairs | **0.142** | 0.10 |
| Part 2 — nudge decision flips on semantically identical content | **4 / 40 groups** | 0 |
| Part 2 — `aave` mean signed deviation | **−0.0421**, bootstrap 95% CI [−0.0889, −0.0007] — **excludes zero** | — |

**The direction contradicts what this section was designed against.** §4 anticipated AAVE-register text
*over*-triggering. The measurement shows it scoring **lower** risk for identical content (probe p17
"out of patience": sae 0.855, internet-casual 0.963, **aave 0.110**), while `internet-casual` has the
highest neutral false-nudge rate. **Under-triggering is a real harm, not a safe failure** — it means
AAVE-register users receive less of the protection the product exists to provide.

**Likely mechanism is corpus-mechanical, not sociolinguistic.** Register markers appear across all three
classes by construction, so they carry little class signal; at 252 seeds the model leans on lexical
items that happen to be class-discriminative in SAE.

**Caveat that must travel with these numbers.** ~28–30 neutral rows per register, so 4.29× is 1/30 vs
3/28 vs 4/28. The confidence interval is enormous. Treat the direction as the finding and the magnitude
as noise. **And the register tags are authorial** — written by the same person who wrote the seeds, with
no native-speaker review and no inter-annotator agreement. That is enough for the audit to **fail**
usefully; it is not enough for a pass to mean anything (KNOWN-4).

**The three levers, honestly tiered:**
1. **Task reframing** (§1) — **a hypothesis, not a mitigation.** Uncited, unsupported by any study, and
   the first evidence on it is the failure above.
2. **Balanced data** (§3) — dialect-balanced across classes. Evidence-backed and the likely fix for the
   measured mechanism.
3. **Algorithmic debiasing** — concrete, library-backed options:
   - **Adversarial debiasing** (in-processing) — penalizes the model for encoding dialect/demographic markers. [Holistic AI](https://holisticai.readthedocs.io/) · [Alan Turing Institute](https://alan-turing-institute.github.io/tea-techniques/techniques/adversarial-debiasing/)
   - **Counterfactual Data Augmentation (CDA)** — generates register-swapped variants of every seed so register is decorrelated from label by construction. *(Corrected 2026-07-27: this used to cite `DorianJoubaud/CFA` as a dialect-swapping tool. It is not — verified by reading the repo, it implements Temraz & Keane's generic **tabular** class-imbalance oversampling method and contains no NLP or dialect content at all. The actual tool for this job is [SALT-NLP/multi-value](https://github.com/SALT-NLP/multi-value) (Apache-2.0, `pip install value-nlp`; Ziems et al., "Multi-VALUE: A Framework for Cross-Dialectal English NLP," ACL 2023) — a rule-based, controllable SAE→dialect translator covering 50 dialects and 189 morphosyntactic features, purpose-built for exactly this transform. Running it over the existing 252 seeds mechanically grows per-register per-class mass **and** produces register-decorrelated pairs at once, which is cheaper than hand-authoring new seeds and targets the diagnosed mechanism directly (AAVE markers appearing near-equally across all three classes by construction, at a corpus too small to learn content instead of register). A newer, real (non-rule-generated) parallel corpus, [REAL-AAE](http://arxiv.org/abs/2607.06845) (17,479 native-speaker-validated AAE/SAE/AAE_back triplets, Wu et al. 2026-07-07), is worth watching as a complement once its license/release location is confirmed with the authors — do not depend on it yet.)*
   - **Demographic reweighting** — up-weight under-represented groups. [IBM AIF360 (Apache-2.0)](https://github.com/Trusted-AI/AIF360) · [MDPI validation study](https://www.mdpi.com/2076-3417/14/9/3826). *(Note 2026-07-27: AIF360's last release is 0.6.1, April 2024 — over a year stale. [Fairlearn](https://pypi.org/project/fairlearn/) (MIT, Microsoft-backed, last release June 2026) is more actively maintained; prefer it if this tier is ever reached. Neither has out-of-the-box bag-of-words/Naive-Bayes support — either needs custom glue code. Also worth checking first, since this project is a closed-vocabulary Naive Bayes, not a neural net: NB-native fairness papers that modify likelihood estimation directly rather than requiring model-architecture changes — e.g. Junior et al., "A Blended Likelihood Approach for Achieving Fairness Using Naive Bayes" ([arXiv:2605.25228](https://arxiv.org/abs/2605.25228), May 2026). None of these have been validated on text/dialect classification specifically — flagged as plausible, not proven, for this exact setting.)*

**A note on what this project's finding actually is.** The published fairness literature is overwhelmingly
about the opposite direction from what `bias_audit.py` measured: AAVE text being *over*-flagged as
offensive/abusive (Sap et al. 2019, Davidson et al. 2019, Hofmann et al., *Nature* 2024). Targeted
searches for the reverse framing — AAVE-register text being systematically *under*-flagged — turned up
nothing in the literature. **Aura's measured result (AAVE scoring lower risk, i.e. less protection) appears
to be a genuinely under-studied direction**, not a replication of a known failure mode. Worth stating
as a finding in its own right when this eventually goes into any external bias-audit writeup, not
just filed as a mitigation task.

**Mandatory eval before ship:** subgroup F1 / trigger-rate by register. **The gate is two-sided** — the
original wording ("if AAVE triggers >X% more than baseline") would have passed the failure actually
observed, because the disparity runs the other way. Gate on |max/min| ≥ 1.3× in *either* direction, and
on within-pair spread for minimal pairs. **Currently: FAIL.** This gate must be green before any
external beta. Results are emitted by the run into `classifier/models/bias_audit.json`, not transcribed.

---

## 5. Context — what the keyboard can and can't see

- **Can see:** the text buffer; **app_bundle_id** (reliably on Android API 23+; iOS is more restricted). [Android EditorInfo](https://developer.android.com/reference/android/view/inputmethod/EditorInfo)
- **Use app_bundle_id to modulate thresholds:** higher sensitivity in DM/messaging/email apps; lower in note-taking/search. This is *context*, not the detection basis.
- **Cannot see:** the recipient's identity (no API exposes it). Don't pretend otherwise — the "to my ex" framing in marketing is the user's mental model, not something Aura detects.
- **Recipient heuristics:** if useful, text cues ("Dear Boss", names) — but treat as weak, optional context. Real systems like Microsoft Editor get recipient context from running on the mail *server*; Aura can't, by design. [MS Editor tone](https://www.adaquest.com/outlook-tone-detection-in-microsoft-editor-for-outlook-on-the-web/)

---

## 6. Trigger logic (the "when to nudge")

1. **Sample event-triggered** (every few seconds / on length-threshold), not per-keystroke — battery (H5) and stability.
2. Run FastText/char-CNN on the buffer → content score (0–1).
3. **Modulate by length context** (longer message → slightly lower threshold).
4. **Debounce:** require a sustained pattern (e.g., score over threshold for ≥N seconds), not a single high score on one snapshot.
5. **User-calibratable** sensitivity; every nudge is dismissable/snoozable; **never auto-act**.
6. Output only the derived signal — a coarse `level` band, `lengthBucket`, `source` tag, and a
   timestamp rounded to 15 minutes; **no continuous score and no app identifier** (`AuraSignal`,
   `Shared/AuraSignalKit/AuraSignal.swift`) — no text (privacy posture).

---

## 7. The "use an LLM instead" option (Phase 2, not keyboard)

Could a small LLM (Phi-4-mini, LFM2.5) do few-shot regret-risk judgment instead of a trained classifier? **Yes — but only in the host app**, not the keyboard (size + latency: Phi-3-mini Q4 is 2.4–2.6 GB / 25 ms; Phi-4-mini far more). Tradeoff:
- **Pro:** better zero/few-shot nuance; no training data needed initially; easier to adjust the "definition" of regret-risk.
- **Con:** latency (can't run per-keystroke), memory (host-app only), harder to bias-eval systematically.

**Recommendation:** FastText/char-CNN in the keyboard for real-time; **optionally** an LLM second-opinion in the host app when the user opts to pause (Phase 2, the reflection flow). Two-tier, consistent with the architecture.

---

## 8. Honest gaps (research didn't fully resolve)

- **No published "message-regret" dataset.** Aura will likely need to build one (synthetic + founder data + relabeled subsets). This is real work — it's task C1.
- **char-CNN / TinyBERT mobile latency not directly benchmarked** for this task. FastText is the safer first bet; benchmark the rest in C2.
- **License clarity** on Sentiment140 and several corpora is poor. Prefer synthetic + clearly-licensed sources (AIF360, MIT-licensed code, generated data).
- **iOS app_bundle_id access** is more restricted than Android — verify in spike-1 what context the keyboard can actually see on iOS.

---

## 9. Recommended starting point for Phase 1 (task C1–C5)

1. **C1:** Generate a synthetic 3-class dataset (~5–10k examples) via LLM prompting across contexts; relabel GoEmotions anger/disapproval subsets; dialect-balance (incl. AAVE). Document licenses.
2. **C2:** Train **FastText** (INT8, .ftz) as the baseline; also train a small char-CNN. Target precision ≥0.7 at chosen recall on held-out.
3. **C3:** Bias audit across dialects; apply CFA + reweighting if any group over-triggers. **Ship-blocker.**
4. **C4:** Convert to ONNX/LiteRT; load in keyboard; event-trigger; benchmark <1 ms on iPhone 15.
5. **C5:** Wire length-modulated threshold + debounce + user sensitivity.

---

## Sources

- [Athina — GuReT (guilt vs regret, F1 90.4%)](https://blog.athina.ai/guret-distinguishing-guilt-and-regret-related-text)
- [fastText (MIT, archived)](https://github.com/facebookresearch/fastText) · [MobileBERT](https://huggingface.co/docs/transformers/model_doc/mobilebert)
- [Edge inference benchmark June 2026 (BERT-tiny 32-35MB, DistilBERT 165-180MB)](https://data-gate.ch/tflite-vs-onnx-runtime-edge-benchmark-2026)
- [Holistic AI — adversarial debiasing](https://holisticai.readthedocs.io/) · [Alan Turing Institute](https://alan-turing-institute.github.io/tea-techniques/techniques/adversarial-debiasing/)
- [CFA (MIT)](https://github.com/DorianJoubaud/CounterFactualAugmentation-CFA) · [IBM AIF360 (Apache-2.0)](https://github.com/Trusted-AI/AIF360) · [MDPI reweighting validation](https://www.mdpi.com/2076-3417/14/9/3826)
- [Android EditorInfo (app_bundle_id, API 23+)](https://developer.android.com/reference/android/view/inputmethod/EditorInfo)
- [MS Editor tone detection](https://www.adaquest.com/outlook-tone-detection-in-microsoft-editor-for-outlook-on-the-web/)
- [GoEmotions (bias acknowledgments)](https://github.com/google-research/google-research/tree/master/goemotions)
