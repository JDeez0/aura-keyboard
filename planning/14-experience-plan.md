# Aura experience plan — keyboard craft + conversational onboarding

Comprehensive plan for the founder's 2026-08-11 vision
(`13-conversational-onboarding-vision.md`). Grounded in three research reports:
`docs/research/keyboard-craft.md`, `onboarding-experience-sota.md`,
`on-device-personalization.md`. Sequencing per founder direction: **keyboard craft ships
first; onboarding executes in parallel and lands second.** This is a living plan; nothing
here overrides locked v1 scope (`00-v1-scope.md`) or the safety/legal decision process.

Nothing in this plan is on the critical path to the *current* launch blockers (the two
Apple-policy questions, the bias-audit gate, the store path). It is the
quality/differentiation layer that turns a working product into the intended one, and it
should run alongside — not instead of — that gate-clearing work.

---

## Part I — Keyboard craft (Track K, ships first)

Goal: from "functional" to top-tier typing feel. The research is unambiguous that **touch
accuracy, not visuals, is the biggest lever** — real keys are ~half the research-safe
size, so probabilistic decoding carries the experience. Ordered by impact.

### K1 — Touch model (highest impact) 🔴
The current keyboard uses geometric hit-testing (issue #189: each KeyView decides
independently via `point(inside:)`, no cross-key arbitration). Replace with noisy-channel
decoding:
- **K1a — Full-surface hit tiling + edge extension.** Touch cells tile the whole surface
  (visual key inset, hitbox spans the cell); edge keys extend to screen edges, bottom row
  to screen bottom. No dead zones. Directly closes #189. *Self-contained, no ML, biggest
  single accuracy win per hour — do first.*
- **K1b — Probabilistic key scoring.** Clamped normalized Gaussian (σ ≈ 0.45–0.55
  key-widths) over candidate keys, combined with a character/word language model; keep an
  **anchor zone** (radius ≈ 0.15× key diagonal) so a centered tap always types the literal
  key. Reuse/extend the existing on-device n-gram assets where possible.
- **K1c — Vertical offset compensation.** Shift effective key centers downward on lower
  rows (start +3.8% / +8.8% of key height for rows 2/3). Backspace stays deterministic
  nearest-key, never probabilistic.
- **K1d — Commit & gesture mechanics.** Commit on touch-**up** using the touch-**down**
  coordinate for decoding; slide-to-adjust with asymmetric slop (~10% W / ~35% H);
  multi-touch rollover with phantom-up commit ordering (fixes dropped letters in fast
  two-thumb typing); noise filter (<40ms & ~2mm from last touch-up).
- Interacts with existing autocorrect/revert (KNOWN-9, #193): the decoder feeds
  autocorrect; verify revert-on-backspace still holds. VelociTap's "revise only the last
  ~5 characters" bounds the compute.

### K2 — Haptics & sound (closes the silent-clicks bug) 🔴
Research strongly implies the root cause: `playInputClick` requires a **mounted
`UIInputViewAudioFeedback`-conforming input view**, and this codebase's `AuraInputView`
was built for exactly that but **never installed** (see KNOWN-ISSUES key-click history).
Two-part fix:
- **K2a — Sound via `AudioServicesPlaySystemSound`** (1104 letters / 1155 delete / 1156
  modifiers) on touch-down, main thread — needs no Full Access, respects the silent
  switch. Gate behind Aura's own sound setting (the system call ignores the user's
  Keyboard-Feedback Sound toggle, so we replicate that respect).
- **K2b — Haptics** via long-lived prepared generators: `UISelectionFeedbackGenerator
  .selectionChanged()` per keypress, `.medium` on long-press, a tick per delete event;
  own settings toggle. **Verify on-device** whether haptics still need Full Access (2026
  source disputes the historical requirement).
- Fire both from the press gesture, <50ms, haptic within ~40ms of audio.

### K3 — Fit-and-finish behaviors 🟠
Delete repeat (500ms/100ms, word-chunk after ~2.5–3s); double-space period (AOSP
prev-char conditions, ~1.1s window); full shift/caps state machine (0.5s double-tap lock,
shift-slide-to-capital, sentence auto-shift); return-key type/tint/auto-disable. Several
may already be partially present — audit `KeyboardView`/behavior code first, close gaps.
Ties off KNOWN-9's ordering assumptions with real device verification.

### K3b — Space-bar cursor navigation + text selection/highlighting 🟠 (founder-requested)
Aura currently has **none** of this (no `adjustTextPosition` anywhere) — a real gap vs
every major keyboard. Founder (2026-08-11): research how the space bar drives cursor
navigation and highlighting on iOS *and* the other major platforms, and implement the same
best practices. Scope to research + build: (1) **long-press space → trackpad mode** —
drag the space bar to move the cursor (iOS convention: ~0.5s long-press, keys blank/dim,
KeyboardKit uses ~5pt drag per character step), via `adjustTextPosition(byCharacterOffset:)`;
(2) **selection/highlighting** — how iOS extends this to select text (e.g. long-press again
while in trackpad mode to start a selection, or a modifier), and the hard constraint that a
keyboard *extension* has very limited selection API through `UITextDocumentProxy` (can move
the cursor, `selectedText` is readable, but there's no direct "select range" call — the
system-keyboard trick uses `UITextInput` the extension doesn't get); (3) haptics/visual
feedback conventions during navigation. Research report → `docs/research/` → implement
behind a toggle → device-verify. Dispatched 2026-08-11.

### K4 — iOS 26 visual pass 🟠
Floating rounded panel, ~9pt key radius, shadowless, translucent Liquid Glass material
with an opaque fallback (documented color tokens in the research); pressed = invert
(special keys) / 0.6-opacity (Liquid Glass); ⏎ return glyph, blank spacebar, lowercase
keycaps; respect Clear/Tinted + Reduce Transparency. Character-preview balloon **off by
default** with a toggle (iOS 26 convention), instant, kept inside bounds (extensions can't
draw above their primary view); 0.5s long-press accent callouts. **This is where the
"sleek & premium × clean typographic" brand direction first shows up in the product** —
the keyboard is the most-seen surface. Folds in KNOWN-11's unverified visual changes and
the design-system row-height contradiction.
Depends on the iOS 26 SDK build path (#203) for the *real* Liquid Glass material; the
layout/geometry work is SDK-independent and can proceed now.

### K5 — Emoji plane 🟠
Build-time CLDR table + `#available` version ladder (E17→26.4, E16→18.4); render text
glyphs (Apple Color Emoji) at final size, recycled `UICollectionView` cells, lazy
per-category, **<50MB footprint** (the emoji memory trap is a known jetsam cause);
recents (frecency), skin-tone popovers (FE0F/ZWJ-aware insertion), search; bottom bar
ABC-left / category-tabs / delete-right; globe key whenever `needsInputModeSwitchKey`.
New surface, mostly independent of K1–K4.

**Track-K order:** K1a → K2a → K1b/K1c/K1d → K3 → K2b → K4 → K5. K1a and K2a are the
cheapest high-value wins and are worth doing first for immediate daily-use and demo
payoff.

---

## Part II — Conversational onboarding (Track O, parallel, ships second)

Goal: turn onboarding from a pragmatic permissions gate into a state-of-the-art
self-personalizing conversation, while KEEPING all existing necessary content
(permissions, safety screens, legal). Brand: **sleek & premium × clean typographic**;
persona minimal, non-gendered, visibly AI, calibrated-warm (never cheerful). Voice-ready,
voice shipped in v1 only if the speech stack proves smooth.

### The spine (from the SOTA research)
Two framing questions → conversation → **visible-inference confirmation** (the bot
proposes the user's custom sliders in-conversation, user tightens/loosens) → primed
permissions at the moment of need → done. Depth is user-controlled: every prompt
answerable with one tap (chips) or one paragraph (free text/voice); "that's enough for
now" always visible. Jumpstart chips beside the input solve the blank-page problem and
signal that intimate goals ("I send texts I regret," "I'm quitting porn") are welcome.

### O1 — Flow & interaction architecture 🔴
Design the conversation graph: entry → modality choice (implicit) → framing Qs → open
dialogue with chips + free text (+ voice) → per-goal slider proposals → permission arcs →
completion. Progressive disclosure = one short default path with optional depth, not two
separate tracks. Reformat existing screens (permissions, safety, legal) as
conversationally-primed steps rather than modal walls. Instrument the funnel from day one
(no public Full Access conversion data exists — we measure our own).

### O2 — The personalization engine (architecture A) 🔴
Per `on-device-personalization.md`, recommended architecture **"LLM authors, statics
execute"**:
- **Host app** runs the onboarding bot (Foundation Models on Apple-Intelligence devices;
  guided generation via `DynamicGenerationSchema` into a `DetectionTarget` schema). It
  turns a user story into structured targets (type: topic/intent/tone/grammar, ~20
  exemplar phrases, keyword/domain seeds, arming windows, default threshold), embeds the
  exemplars with a **static potion-class encoder**, and writes centroids + keyword packs
  to the app group.
- **Keyboard** scores typed text in real time against those targets entirely in-process
  (mmap'd int8 static-embedding table 8–32MB + stdlib cosine + existing Naive Bayes +
  keyword/regex + time-window arming). Real-time scoring **must** live in the extension
  (the host isn't running while you type; raw text can't leave the keyboard).
- **Sliders** = calibrated per-target thresholds. Calibration (percentile vs a background
  corpus embedded at config time) is genuinely novel — no prior art — and is the single
  hardest build item.
- **Fallback tiers** for devices without Apple Intelligence: choice-chip + template
  interview (a library of goal templates each shipping exemplars + keyword packs), the
  story embedded host-side to auto-pick the nearest template. Everything below the LLM
  line runs identically on 100% of the iOS 17+ fleet — the LLM only *authors* config,
  never *executes* detection.

### O3 — Voice input 🟠
iOS 26 `SpeechAnalyzer`/`SpeechTranscriber`, on-device confirmed by Apple, live transcript
in-conversation (volatile→solid), push-to-talk with explicit start, typed path always
equal. `isAvailable`-gated; `SFSpeechRecognizer` with `requiresOnDeviceRecognition` on
older iOS; typing-only floor. **Never a cloud fallback** (exclude DictationTranscriber —
Apple docs say it may go server-side). Ship in v1 only if the on-device stack proves
smooth in testing (founder direction).

### O4 — Brand & motion system 🟠
Persona visual: abstract gradient form (not a face), breathing/lava-lamp motion keyed to
idle/listening/thinking, light/dark adaptive, one expressive element over a typographic
base. Reference class to map (not copy): Headspace Ebb (deepest public case study), Spotify
DJ (category), Apple Intelligence sheen. Define the design tokens that then flow into the
keyboard visual pass (K4) and the whole host app, so the product reads as one system.

### O5 — Permission priming arcs 🟠
Conversationally-primed, at the moment of need, native prompt only after assent, re-offer
if declined, never block: keyboard install → Full Access (the on-device story is the best
priming asset for the scariest ask) → optional Screen Time (Opal-style FAQ + passcode
prerequisite warning) → optional microphone (privacy string doubles as priming). Folds in
existing issues #82 (Full Access necessity), #179 (safety screen — keep, reformat).

---

## Part III — Decisions, questions, and dependencies

### Resolved by founder (2026-08-11)
Voice-if-easy · smart-interview-first with the AI brain held open pending this research
(now delivered — see Open Decisions below) · sleek-premium × clean-typographic ·
keyboard-first sequencing.

### New open decisions surfaced by the research (need founder or a spike)
- **NOD-1 (bot brain, was held open):** the research resolves the earlier OD-1 tension.
  Recommendation: **build architecture A** — the "smart interview + LLM-authors-config" is
  not a compromise, it IS the state-of-the-art path (the LLM authoring targets from a
  story is exactly Foundation Models' headline use case, and it degrades cleanly to a
  template interview on older devices). The generative-LLM-in-v1 question (old OD-1) can
  stay deferred; this uses the LLM for *configuration*, not runtime chat. Founder confirm.
- **NOD-2 (FM-in-keyboard spike):** whether the keyboard extension itself can call
  Foundation Models (for architecture B's debounced high-stakes judgments) is publicly
  untested and needs a **one-day on-device experiment**, not research. Cheap, decisive,
  schedulable now that device access is restored.
- **NOD-3 (scope of "any target"):** the vision promises detection of *any* user-described
  target (tone, intent, topic, grammar, porn-queries). Research shows topics are strong,
  intent passable, **tone genuinely hard** (needs trained heads + context features), and
  grammar unserved on iOS (UITextChecker is spelling-only; Harper is a real Rust-FFI
  port). Decision: which target *types* are in-scope for v1 vs later, and honest
  per-type capability expectations set in the UI. Interacts with OD-5 (narrow
  high-precision classifier) — founder input.
- **NOD-4 (legal delta):** a conversational bot + a microphone permission both grow
  existing risks R31 (companion-chatbot statutes — the #1 register risk) and the
  emotion-recognition/biometric boundary (R30). Route into the lawyer-consult question set
  (#104) and the AI-disclosure work (#180). Not a blocker for building; a blocker for
  shipping.

### Hard dependencies
- The real iOS 26 Liquid Glass look (K4) and any FM feature (O2/O3 on-device) need the
  **iOS 26 SDK build path** (#203) — the gating VM/CI issue. Layout, decoder, and template
  fallback work do not.
- Slider calibration (O2) and the tone/intent quality ceiling (NOD-3) are the two
  research-flagged "invention, not integration" items — budget real iteration.

### Tracking
Track-K and Track-O epics + the NOD decisions to be filed as GitHub issues after founder
review of this plan (not filed pre-emptively, to avoid a decision-needed pile before the
plan is agreed).
