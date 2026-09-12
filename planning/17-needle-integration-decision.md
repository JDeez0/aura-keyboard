# Aura — Needle (on-device memory model): Integration Decision

**Status:** RECOMMENDATION — decision brief for the founder. Input to a future open decision (proposed **OD-11**). No scope change without founder sign-off.
**Purpose:** decide **whether**, **for what**, and **how** Aura integrates the Cactus needle model. One decision, options, a recommendation, and the defensible evidence chain — not an engineering survey.
**References:** [`00-v1-scope.md`](00-v1-scope.md) (§A.5, §C, §F) · [`03-build-plan.md`](03-build-plan.md) (§8 OD-1, "Also unresolved") · [`06-classifier-design.md`](06-classifier-design.md) · [`10-phase-gates.md`](10-phase-gates.md) · technical appendix `~/needle_in_aura_FINAL.md` (supersedes `~/needle_in_aura_ios_path.md`, `~/needle_in_aura_deep_analysis.md` — not in repo, kept deliberately out of `planning/`).

---

## 1. What needle is (one paragraph)

needle is a small on-device foundation model (35 MB weights + a 1.5 MB C static library) with three capabilities: **structured extraction** (text → typed fields), **tool calling**, and — the one relevant to Aura — **text embedding** (a sentence → a currency vector, for "is this similar to past reflections"). It is **not a chat model**; it is not a conversational bot. It ships an Apache-2.0 iOS static library that links directly into the host app from Swift, with no Python, no ctypes, no cloud.

**The whole question is narrow:** does Aura want to give its bot the ability to *find a past reflection that resembles the current one*? (§A.5.) That is the only needle capability Aura needs, and it is the only one that survives Aura's own gates.

---

## 2. Why this is a decision, not a build ticket

- **§A.5 is in scope** ("a bot that references past reflections over time"), but SQL/lexicon matching already covers *some* of it. needle would upgrade it from "structural match on rule/count" to "semantic similarity." That is a **quality-of-feature upgrade**, not a missing capability — so it is discretionary, and §F's default answer to discretionary is **no unless it serves the one-line v1**.
- **It collides with a load-bearing Aura principle.** `InsightsCalculator` and the LockoutPolicy explicitly refuse *inferred narrative* in v1 (28.6% classifier false-positive rate ⇒ "you seem X on Tuesdays" is dishonest). "Similar past reflection" is exactly an inferred relationship. **How** it ships (see §5) decides whether it's a scope addition or a scope violation.
- **Every other needle capability fails an Aura gate** (see §7), so deciding "adopt needle" without deciding **what for** would import a 35 MB model for nothing.

---

## 3. Options

| # | Option | What it means | Verdict |
|---|---|---|---|
| **A** | **Integrate needle for reflection-memory retrieval only** | Embed each reflection once, store the vector, retrieve "N most similar past reflections" beside the current one | ✅ **Recommended** |
| B | Integrate needle for the bottleneck bedrock | ...nothing else survives vetting | ❌ |
| C | Do **not** integrate needle in v1; revisit | Keep §A.5 as structural/count matching; low cost, low risk, deferred | 🟡 Legitimate alternative |
| D | Adopt the **Cactus engine** instead of just needle | Prebuilt Swift bindings + vector DB (RAG) | ❌ **License disqualifies** — see §6 |

---

## 4. The recommendation (Option A), in one flow

```
Founder: approve §A.5 as "semantic retrieval", not "narrative"
   │
   ▼
Half-day spike (P0-5-style): static-link libneedle.a into AuraHost,
   run needle_init + needle_embed on a physical iPhone 15,
   record phys_footprint + latency           → GATE: spike passes or reject
   │
   ▼
Build (1–2 wks): Swift NeedleEngine (actor), vectors as a 5th StoreFile,
   cosine retrieval surfaced beside the current reflection card
   │
   ▼
Measure (Aura's own eval, not needle's): do the embeddings actually
   group reflections Aura's users consider related?  → GATE
   │
   ▼
Phase 2 (optional, founder-gated): richer markers from the user's own
   reflection notes — still non-predictive
```

The spike is **the only genuinely open engineering question** left. Everything else is plumbing.

---

## 5. The one founder decision that gates the feature

**How does the memory feature speak?** Aura's count-only insight rule (documented, citing the 28.6% false-positive rate) forbids *inferred narrative* in v1.

- **(a) Retrieval (ship, no scope change).** Show "This resembles the one from [date] about [rule]" as a card **beside** the current reflection; the user draws the conclusion. This is §A.5 implemented honestly — surfacing, not diagnosing.
- **(b) Narrative ("you're more frustrated on Sundays").** Requires the founder to explicitly relax the count-only rule, plus a classifier far stronger than today's failing bias audit. Defer; it is a v2 conversation.

**Recommendation: (a).**

---

## 6. The licensing finding (why only needle, never the engine)

There are **two** Cactus codebases with different licenses:

| Artifact | License | Aura-safe? |
|---|---|---|
| `Cactus-Compute/needle3` → `ios-arm64/libneedle.a`, `needle.h`, `needle3.cact` | **Apache-2.0** | ✅ clean at any size |
| `cactus-compute/cactus` engine (prebuilt Swift XCFramework, `cactus_index` vector DB, RAG) | Source-available, **cap: <$2M funding AND <$2M revenue**; paid commercial license above | ❌ disqualifying for a funded product |

The engine's ready-made vector index is the legal trap under the convenience. **Link only `libneedle.a`.**

---

## 7. What needle is NOT for Aura (rejected on evidence, each with the gate it fails)

| Capability | Rejected because |
|---|---|
| **Conversational bot / replacing Phi-4-mini** | needle is not a chat model; violates OD-1's deterministic-composer decision |
| **Real-time escalation classifier** | The keyboard can't host it (<30 MB budget, <1 ms/job vs seconds); the host never sees raw text (`RuleEvaluator` is enum-only, privacy audit B1/B2) — a text classifier has no input to run on |
| **Deterministic intent classifier (misfire/asksWhy/…)** | OD-1 requires enumerable, testable, deterministic reflection responses |
| **Cactus engine / vector DB** | License cap (§6) |
| **Speech / whistle (16.9 MB STT)** | Out of v1 scope |

---

## 8. Evidence chain (each claim traces to something checkable)

- **needle is not a chat model:** needle README ("we trade general chat capacity …"); `AuraHost` `MLXReflectionEngine` seam exists precisely because the generative path is separate.
- **Real-time path has no raw text:** `app-host/ios/AuraHost/Core/Rules/RuleEvaluator.swift` consumes only `SignalLevel`/`LengthBucket` enums; wire-signal privacy audit B1/B2 stripped scores and lengths (`Shared/AuraSignalKit/AuraSignal.swift`).
- **No Core Data exists:** `app-host/ios/AuraHost/Core/Persistence/AuraDocument.swift` "why a plain file and not SwiftData / Core Data"; one auditable JSON `AuraDocument`, atomic App-Group file. Any vector store must be a **5th `StoreFile`** wired into `erase()` (delete-all-data) and `exportJSON()` (exact-bytes transparency), or tolerant + `DocumentMigration`.
- **Insights are count-only by design:** `InsightsCalculator.swift` header + LockoutPolicy citation of the 28.6% figure.
- **License:** needle3 HF repo `LICENSE` = Apache-2.0; `cactus-compute/cactus` `LICENSE` = source-available $2M/$2M cap (both fetched, October 2026).
- **Artifacts verified in `~/needle_in_aura_FINAL.md`:** `ios-arm64/libneedle.a` size, `needle.h` C ABI (process-global, non-thread-safe, text+speech), `config.json` geometry (embedding is a single forward pass, 256-token KV window).

---

## 9. What adopting needle does NOT change

- The keyboard process — unchanged; real-time nudge stays Naive Bayes.
- The bot — unchanged; `ScriptedReflectionEngine` (and the future MLX/Phi-4-mini seam) stays.
- The shield, the privacy posture (raw text never persists; embeddings are the reverse-isomorphic non-goal), the phase gates.

---

## 10. Proposed next step (founder signs this, then I file it)

> **Decision preview (proposed OD-11):** *"Adopt needle, in scope, for reflection-memory retrieval only (§A.5 as retrieval, not narrative). Ship the 'resembles a past reflection' card; defer any narrative to a founder-gated Phase 2. Half-day link spike first."*

On approval I will: (1) record it in `03-build-plan.md` §8 as OD-11 with a date; (2) add the risk (`R-n`: needle embedding quality untested / ordering with `InsightsCalculator`) to `04-risk-register.md`; (3) leave the technical appendix out of `planning/` per the folder's readability rule, with a one-line pointer. **Not editing `03-build-plan.md` or `04-risk-register.md` until you approve — those are the load-bearing decision records and R15 says the current file is edited, not duplicated.**
