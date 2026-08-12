# Aura stack build-vs-buy evaluation (2026-08-11)

Founder directive: be smart about build-vs-buy; **prefer open-source when feasible, buy
only if necessary ("frfr")**; hard constraint everywhere = **on-device / no user text or
audio leaves the device**; solo founder → cost + maintenance decisive; GPL/LGPL disqualify
a closed App Store app. Autocorrect + the decoder are covered separately
(`autocorrect-*.md` + the pending autocorrect build-vs-buy pass). Tags VERIFIED / REPORTED
/ INFERENCE.

## Two factual corrections to the repo's own locked assumptions

1. **KeyboardKit is CLOSED-SOURCE, not "MIT".** `planning/05-stack.md` locks "UI:
   KeyboardKit" calling it an "open-source core (MIT)". VERIFIED wrong: KeyboardKit's LICENSE
   reads "Closed Source License… the Software is closed-source" (`gh api
   repos/KeyboardKit/KeyboardKit/license` → SPDX NOASSERTION, 2026-08-11). Pro pricing:
   **$600/yr (1 lang) min, Silver $1,800, Gold $6,000/yr (emoji tier), Business once app
   >$1M rev.** The "MIT" belief is from stale CocoaPods/blog mirrors. → **Keep the
   hand-rolled keyboard; delete the KeyboardKit lock.** (Reject on the corrected facts AND
   the open-source-first preference.)
2. **Apple Foundation Models is NOT a viable reflection-bot option** (repo lists it as a
   future option). Three independent disqualifiers (REPORTED): A17 Pro+ only (base iPhone 15
   excluded — verify the founder's device, HardwareModel D37AP, when reconnected);
   always-on guardrails throw `guardRailViolationError` on exactly the charged content Aura
   handles; rate-limited in background/extensions.

## Component-by-component (everything except autocorrect/decoder)

| Component | Verdict | Choice | License | Cost | Notes |
|---|---|---|---|---|---|
| Keyboard UI/layout/gesture | **KEEP hand-rolled** | Aura's own | own | $0 | Hard-won (KNOWN-12, hit-arbitration, chrome); migrating onto a closed paid dep is negative ROI. Cherry-pick ideas, not the dep. |
| Emoji keyboard | **Adopt OSS data + thin UI** | `danielsaidi/EmojiKit` (MIT) or `Finalet/Elegant-Emoji-Picker` (MIT) for Unicode/skin-tone/search data; build the keyboard-styled grid | MIT | $0 | iOS exposes no emoji-picker API to extensions; the Unicode data is the real work — don't hand-maintain it. |
| Swipe typing (future) | **Build on open weights** | seed from **FUTO Swipe** (MIT corpus 1M+ swipes + layout-agnostic neural decoder, arXiv 2606.25247) | MIT | $0 | No off-the-shelf iOS swipe SDK exists. Genuine custom work but don't start from zero. |
| On-device classifier | **Apple ML plumbing; DATA stays custom** | retrain the hand-rolled NB as **Create ML `MLTextClassifier` → Core ML/`NLModel`** (iOS 17+, ANE) | Apple | $0 | Apple's built-in sentiment is valence-only (no intent/toxicity). The labeled regret-risk dataset + thresholds are the irreducible moat. Cloud moderation APIs (Perspective/OpenAI/Azure) are privacy-disqualified. |
| Reflection bot | **Deterministic composer (build); LLM opt-in later** | v1 composer (own); if LLM: **MLX/Core ML + Phi-4-mini (MIT)** or **Qwen3 (Apache-2.0)** — self-hosted OSS, NOT Apple FM | MIT/Apache | $0 + ~2GB model | Health-adjacent → need full copy control; Apple FM refuses the content class + excludes base devices. |
| Speech-to-text | **Apple framework, don't build** | **SFSpeechRecognizer** (`requiresOnDeviceRecognition=true`) iOS-17 floor; **SpeechAnalyzer** iOS 26 | Apple | $0 | Must set the on-device flag (defaults to server). WhisperKit (MIT) only if Apple accuracy insufficient — unnecessary for short onboarding. |
| Screen Time shield | **Apple framework, build directly** | FamilyControls + DeviceActivity + ManagedSettings + shield extensions | Apple | $0 | No production wrapper worth adopting. Real risk is the Distribution entitlement, not code. |
| Crash reporting | **MetricKit baseline (+ optional OSS SDK)** | **MetricKit** (Apple, on-device); Sentry Cocoa SDK (MIT) w/ `beforeSend` PII scrub only if needed | Apple / MIT | free | Avoid Firebase/Crashlytics (Google data, dirties privacy labels). |
| Analytics | **On-device aggregates or privacy-first OSS** | on-device counts; TelemetryDeck if a service is needed | — | ~free | Never emit content. |
| Persistence | **No DB** | App Group UserDefaults + Keychain (already in stack); GRDB (SQLite, MIT) only if a relational need appears | Apple/MIT | $0 | Product persists no text; a DB is over-engineering for now. |
| On-device model runtime | **Standardize on Core ML for iOS** | Core ML (Create ML exports straight to it; ANE; lowest RAM). Export to LiteRT/ONNX only for Android later. | Apple/OSS | $0 | Repo picks LiteRT for the iOS classifier for hypothetical Android reuse — but LiteRT's Core ML delegate is float-only (int8 can't reach ANE) + a Google dep. Measured: Core ML LLM 241MB vs MLX 1,279MB (5.3× less RAM). |
| n-gram/trie, edit-distance | **Build (trivial)** | own | own | $0 | ~20-line keyboard-tuned algorithms; a dep is pure risk. |

## Prioritized changes (open-source-first)

**Stop building / correct the locked choice:**
1. Reopen KeyboardKit — it's closed-source + paywalled; keep hand-rolled (fix `05-stack.md`
   §1 + D14).
2. Move the classifier's ML plumbing to Create ML → Core ML/NLModel (OSS-adjacent Apple
   framework, free, better, ANE); keep only dataset + thresholds custom.
3. Adopt EmojiKit (MIT) for emoji data; build only the grid.
4. Standardize iOS on Core ML; drop LiteRT-for-iOS (defer cross-platform runtime to Android).
5. Don't build speech-to-text — Apple's on-device recognizers cover onboarding free.

**Genuinely stays custom (and why):** the keyboard surface (built, hard-won); the
regret-risk dataset + thresholds (the product); the deterministic reflection composer
(copy control; Apple FM refuses the content); trivial algorithms (edit-distance, trie).

**Privacy kills the obvious commercial option for:** content moderation (all cloud →
on-device Create ML only), analytics (→ on-device/TelemetryDeck), reflection LLM (Apple FM
disqualified → self-hosted MIT/Apache model).

Key sources: KeyboardKit LICENSE + keyboardkit.com/pricing; danielsaidi/EmojiKit,
Finalet/Elegant-Emoji-Picker (MIT); FUTO Swipe arXiv:2606.25247; Apple FM device
restriction support.apple.com/121115 + guardrail forum 789788; model licenses (Phi-4 MIT,
Qwen3 Apache-2.0).
