# Conversational onboarding — state-of-the-art research (2026-08-11)

Research pass for the founder's conversational-onboarding vision
(`planning/13-conversational-onboarding-vision.md`). Tags: VERIFIED = primary source
read directly · REPORTED = secondary/snippet · INFERENCE = synthesis. Companion reports:
`on-device-personalization.md` (tech), `keyboard-craft.md` (keyboard track).

## Angle 1 — State of the art: conversational/personalized onboarding

**Headspace Ebb** (best-documented wellness AI companion). VERIFIED via Figma's design
case study (figma.com/blog/headspace-ebb-ai-companion/): a "friendly blob" with gradient
coloring and lava-lamp-inspired motion — "supportive, but gives you space." Principles:
AI always visibly AI; differentiate from human care; reinforce privacy constantly; honor
user agency (exit/delete conversations anytime). Deliberately avoided cheerful affect
(users arrive heavy) and feminine names, choosing a non-gendered "human-adjacent" name.
Multiple ways to open up: talk aloud, guided prompts, or a simple check-in. REPORTED
(hlth.com, 2025-12-09): Voice Mode shipped with "jumpstart prompts" ("I need a pep
talk"); 7M+ messages since launch. *Aura: the strongest single reference — same
category, same privacy stakes, same minimal-blob positioning. Jumpstart chips solve the
blank-mic problem.*

**Ash by Slingshot AI** (voice-first therapy; designer's case study). VERIFIED
(gabrielvaldivia.com/work/slingshot): tested long conversational intake vs short survey;
landed on "a small survey that quickly jumped users into the first session" — the
conversation itself is the onboarding. Three modalities (text, tap-to-speak, hands-free)
behind one button with three states (idle/listening/thinking); light/dark states for
speaking vs listening; rejected countdown clocks as anxiety-inducing. REPORTED
(bhbusiness.com): asks "what brings you in and how you prefer to talk," then drops into
conversation. *Aura: don't make setup long — 2–3 framing questions, then let the first
real conversation personalize, surfacing sliders as it goes.*

**Dot by New Computer** (high-craft, now the cautionary reference). VERIFIED via Dave
Klein's critique (diklein.com/on-the-design-of-dot): paced multi-screen onboarding,
serif typography, sunset gradients, and a "magic moment" where free-text answers
auto-validate (turn green) with no submit button. Critiques: too many screens before
value; permission requests lacked contextual justification. *Steal the auto-acknowledge
free-text pattern; avoid the un-primed permissions.*

**Duolingo** (personalization-interview gold standard). REPORTED (tasu.ai/library/
duolingo; goodux.appcues.com): ~38 screens but each one effortless tap-choice; mascot
reacts to answers (some screens exist purely for relationship-building); first lesson
before paywall; notification permission re-asked later once a streak exists. *Length is
survivable if each step is one effortless choice and the bot visibly reacts; ask scary
permissions after value.*

**Quittr** (directly relevant audience: quitting porn). REPORTED (startupspells.com;
screensdesign.com): 12-page introspective quiz culminating in a personalized "dependency
score"; self-reported 99% onboarding completion, 25% download-to-paid (low confidence).
*Motivated users with a painful problem go deep if questions feel like
self-confrontation, not form-filling. The tangible personalized output ("your score" →
for Aura, "your custom sliders") is the payoff mechanic.*

**Spotify AI DJ** (branded-assistant category reference). REPORTED (musically.com
2025-05-14; techcrunch.com 2025-10-15): voice requests via press-and-hold with a beep
confirm (push-to-talk, not open mic); typed requests added later because voice-only
excluded contexts/users. *Even the biggest consumer voice deployment chose push-to-talk
+ audio confirm, then added typing as an equal path.*

**ChatGPT voice mode** (the orb, and its retreat). REPORTED (justainews.com;
phonearena.com): the full-screen orb defined the genre, but OpenAI moved voice *into*
the chat view — live transcript visible, seamless talk/type switching, orb-only mode now
optional. *The 2026 convention is voice-in-conversation with visible transcript, not a
separate orb temple.*

**Dia (The Browser Company)** — closest existing "talk to it and it configures itself."
REPORTED (medium.com/@theo-james; supasidebar.com): onboarding asks personal questions
conversationally; you customize tone/settings by talking to the chatbot.

**Others.** Replika: quiz-as-conversation, modality preference asked up front, length
criticized (REPORTED, theappfuel.com). Tolan: voice "Oracle" interviews you — the
maximal-character pole (REPORTED, geekwire.com). Calm: "What brings you to Calm?" goal
chips + explicit personalization promise (REPORTED, userjourneys.blog). Industry
framing: "AI-native onboarding" = conversational intake replacing forms (REPORTED,
getperspective.ai).

**Cross-cutting patterns:** mixed modality everywhere (chips for cold start, free text
for depth, voice for lowest friction); iterative confirmation ("here's what I heard —
edit it") as the payoff moment; progressive disclosure = short default path with
optional depth; time-to-value guarded jealously.

## Angle 2 — Voice input on iOS

**iOS 26 API.** VERIFIED (Apple docs: developer.apple.com/documentation/speech/
speechanalyzer, /speechtranscriber): `SpeechAnalyzer` (actor, AsyncSequence) + modules
`SpeechTranscriber` and `SpeechDetector` (VAD), iOS 26.0+. VERIFIED (WWDC25 session
277): "The model operates entirely on-device, ensuring privacy and efficiency" —
Apple's explicit statement satisfying the audio-never-leaves-device requirement. Model
assets via `AssetInventory` (system-managed, outside app bundle); volatile (provisional)
vs finalized results built in for live-transcript UI; no dependence on Siri/dictation
settings. Session notes "certain hardware requirements" (unspecified);
`DictationTranscriber` fallback "may use server-based processing" (VERIFIED docs) — so
it must be EXCLUDED from any no-cloud guarantee. Check `SpeechTranscriber.isAvailable`.
~34+ locales (REPORTED, antongubarenko.substack.com). Reportedly ~2× faster than
Whisper Large V3 Turbo (REPORTED, get-inscribe.com).

**Pre-iOS-26 fallback.** VERIFIED (docs, sfspeechrecognizer/supportsondevicerecognition):
`SFSpeechRecognizer` honors `requiresOnDeviceRecognition = true` only when
`supportsOnDeviceRecognition` is true — otherwise network is mandatory. Strict no-cloud
on older devices = check the flag, degrade to typing-only if false. Legacy limits:
~1-minute sessions, 1,000 req/device/hour (REPORTED, picovoice.ai).

**Permissions.** Microphone + `NSMicrophoneUsageDescription` required (VERIFIED WWDC).
Whether SpeechAnalyzer ALSO needs `NSSpeechRecognitionUsageDescription`/
`SFSpeechRecognizer.requestAuthorization` is UNRESOLVED — verify empirically. INFERENCE:
budget both strings; the privacy string ("transcribed entirely on your iPhone") doubles
as priming copy. Keyboard extensions have no microphone access — voice lives in the
container app (which is where onboarding happens anyway).

**Design conventions.** Push-to-talk with explicit confirm is mainstream (Spotify DJ,
Ash). Live transcript in-conversation, volatile text styled lighter and solidifying when
finalized (maps 1:1 to the API's volatile/final split). Clear active-mic indicator is a
non-negotiable trust signal (REPORTED, uxplanet.org); iOS adds the system orange dot.

## Angle 3 — Persona & brand for "minimally characterized, clean"

**Characterization spectrum** (INFERENCE): Tolan (full character) → Duolingo (mascot) →
Dot (strong personality, no face, typography-led) → Ebb (abstract blob, restrained
affect) → Ash (nearly identity-less; states as light/dark). Aura's brief sits between
Ebb and Ash.

Concrete best thinking (primary sources): naming — short, non-gendered, nature/state
metaphor; avoid feminine-assistant coding (VERIFIED, Figma blog; "Aura" already fits).
Form — abstract gradient shape over face; slow lava-lamp/breathing motion responsive to
conversation state (VERIFIED, Figma). Ash expresses speaking/listening via light/dark
shifts, not character animation (VERIFIED, Valdivia). Affect — calibrated warmth, never
cheerful-by-default; the bot listens more than it performs (VERIFIED, Figma).
Transparency as brand — always visibly AI; privacy reinforcement woven into the
conversation; exit/delete anytime (VERIFIED, Figma). Typography-led minimalism with one
expressive element reads premium; over-polish that hides affordances is the failure
mode (VERIFIED, Klein).

**References to map (not copy):** Headspace/Ebb (deepest public documentation); Finch
(no punishment for missed days, soft paywall after personalization quiz — REPORTED);
Opal (quiz → personalized "Focus Report" → commitment screen; contextual tooltips —
REPORTED). Apple Design Awards 2025 finalists: Pawz, Evolve, Opal (VERIFIED list,
apple.com newsroom). 2026: Harvee (finalist) praised by Apple for using on-device
foundation models specifically as a privacy design feature (REPORTED).

## Angle 4 — Conversion/abandonment evidence (weakest data quality — flagged)

- Global onboarding completion ~8.4% 30-day cross-category; top apps 40–80% (REPORTED,
  businessofapps — page 403'd, unverified).
- "Completion drops ~15% per screen beyond five" is unsourced blogware; counter-evidence:
  Duolingo's 38 screens, Quittr's 12 pages at claimed 99%. INFERENCE: effort-per-screen
  and unclear payoff kill completion, not screen count; introspective questions about a
  problem the user cares about INCREASE investment.
- Permission priming: custom pre-permission screens lift opt-in from ~25–35% to ~50–70%
  (ATT context; REPORTED, purchasely.com, playwire.com). Hard rule: fire the native
  prompt only after the user accepts the explainer. Duolingo re-asks post-streak.
  Opal's Screen Time flow: plain-language FAQ on why, passcode prerequisite warning,
  momentum arc (quiz → report → commitment).
- Keyboard Full Access: **no published conversion data exists anywhere** — instrument our
  own funnel from day one. INFERENCE: Full Access is the highest-fear ask; the on-device
  architecture is the single best priming asset, delivered conversationally by the bot
  before the Settings deep-link.
- Voice acceptance: ~29% of ChatGPT app users enable voice (REPORTED,
  aggregator-quality). "54–70% prefer voice" marketing stats are recycled junk.
  INFERENCE from Spotify/OpenAI/Headspace all shipping typed paths: a majority will
  type; voice is a delight multiplier for a large minority, never the sole path.

## Top 10 patterns to adopt

1. Two questions, then conversation (Ash) — personalization happens inside the dialogue.
2. Jumpstart chips beside the open input ("I send texts I regret," "I want to sound
   smarter," "I'm quitting porn") — solves blank-page, signals permissible depth.
3. Voice in the conversation, not a separate orb screen; live transcript inline,
   volatile→solid.
4. Push-to-talk with explicit start signal; typed path always equal.
5. Visible-inference confirmation as the payoff: bot proposes the sliders
   in-conversation ("Here's what I'd set up — tighten or loosen anything").
6. Ebb-style persona spec: abstract gradient form, breathing motion keyed to
   idle/listening/thinking, calibrated non-cheerful warmth, non-gendered, visibly AI.
7. Conversationally primed permissions at the moment of need; native prompt only after
   assent; re-offer later; never block the flow.
8. Depth is user-controlled: every question answerable in one tap or one paragraph;
   "that's enough for now" always visible.
9. Privacy reinforcement inside the conversation, plus visible mic state and
   delete-conversation agency.
10. SpeechAnalyzer/SpeechTranscriber on iOS 26+ (`isAvailable`-gated), SFSpeechRecognizer
    flag-checked on older iOS, typing-only as final fallback — never a cloud fallback.

## 5 traps to avoid

1. Voice-only or orb-theater onboarding (the market leader retreated; ~70% will type;
   open-mic defaults read as surveillance — in a keyboard app of all things).
2. Un-primed scary permissions (Dot's documented failure); Screen Time needs a device
   passcode set (Opal's stuck-screen support burden).
3. Over-characterizing the bot; equally avoid perky-coach affect during shameful
   admissions (Ebb's anti-cheerfulness rationale).
4. Silent inference — configuring sliders without showing what was inferred and letting
   the user edit. The confirmation step is where trust is won or lost.
5. Trusting folklore metrics ("five screens max," "54% prefer voice") — instrument our
   own funnel. And exclude DictationTranscriber from any no-cloud guarantee.

## Open items

1. Whether SpeechAnalyzer needs speech-recognition authorization in addition to mic —
   verify in Xcode. 2. Exact hardware floor for SpeechTranscriber — verify on-device.
3. No Full Access conversion benchmarks exist — A/B our own priming screen from day one.
