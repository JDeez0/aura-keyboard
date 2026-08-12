# Conversational onboarding & keyboard-craft vision (founder, 2026-08-11)

Status: **founder vision, captured verbatim below; comprehensive plan + research in
progress.** This supersedes nothing yet — the existing onboarding content is explicitly
"good (and mostly necessary) so it should be kept but reformatted." Planning workstream
tracked in the issues referenced at the bottom.

## Founder's words (2026-08-11, verbatim)

> we have a good amount of work to regarding the onboarding experience, from a brand
> design, uxui, customizability perspective, etc. Ultimately this app will really feel
> like a custom experience in the way that the user will be able to converse with it
> verbally or through typing to describe their needs/wants/stories and have the bot
> (minimally characterized, clean) provide various suggestions for custom sliders for
> analyzing and flagging/dealing with the user for tone, intent, etc. For instance (just
> one example): if i tell a story to the bot about how i send horny texts i later feel
> uncomfortable with/regret, the bot can program itself to specifically look out for
> that. or just grammar errors, if my goal is just to look smart. or to activate when a
> user types porn a porn query, if that is something the user has expressed that it is
> their goal to quit. basically, our app's goal is to make it as easy as possible for the
> user to onboard themselves into an experience that is accurately personalized for their
> needs. we will need to provide an onboarding experience that can adapt to the varying
> levels of customizability that users may actually want, able to configure the app to
> understand them and moderate/counsel them with any amount of specificity towards the
> users needs. users should be encouraged to speak into their phones and prompted
> iteritavely through a friendly yet down-to-earth minimalist personality to provide
> simple directions/options or share in any level(s) of detail etc. of course all of the
> stuff in there right now is good (and mostly necessary) so it should be kept but
> reformmatted into to most modern, minimalist, aesthetic onboarding design possible.
>
> on another note, we will also need to continue refining the look and feel of the
> keyboard itself. it is functional right now but it will need to be wayyy cleaner and by
> 'cleaner' i mean the buttons easier to press using industry-leading practices for that,
> better looking keys, making sure haptics etc work, adding emojis, etc etc.
>
> [on the plan:] you will need to make an extremely comprehensive plan and research
> everything relevant in as many critical angles as possible … be ultra detailed and
> critical and ask me for input when crucial … at the end of the day we are trying to
> turn this aura app onboarding from feeling like a purely pragmatic tool to the state of
> the art experience it has, and it can take inspiration from other chatbot like branding
> icons like spotify dj x etc (but needs to be matched only to our vibe and not take
> direct inspiration from that; im just giving an example.)

## Faithful decomposition (no design decisions made here)

1. **Conversational self-onboarding**: user converses (voice or typing) with a minimally
   characterized, clean bot; describes needs/wants/stories at whatever depth they choose;
   the bot iteratively proposes **custom sliders** (tone/intent analysis + flagging
   targets) and configures the product to the user's stated goals. Examples given:
   regret-texting stories → watch for that pattern; "look smart" → grammar; quitting porn
   → flag porn queries.
2. **Adaptive customizability depth**: the flow must serve users who want one-tap
   simplicity AND users who want high-specificity configuration — "any amount of
   specificity."
3. **Voice-forward**: users encouraged to speak; iterative friendly prompting;
   personality is "friendly yet down-to-earth minimalist."
4. **Keep existing onboarding substance** (permissions, safety screens, legal content —
   "mostly necessary") but reformat into the most modern, minimalist, aesthetic design
   possible.
5. **Keyboard craft**: industry-leading key-press accuracy (easier to press), better key
   visuals, working haptics, emoji support, "etc etc" — general fit-and-finish to
   top-tier standard. (Per standing founder guidance: judge typing/decoding UX purely on
   typing quality.)
6. **Brand north star**: state-of-the-art experience; branded-assistant inspiration class
   (e.g. Spotify DJ) as a *category* reference only — Aura's own vibe, no direct
   imitation.

## Founder direction decisions (2026-08-11, Q&A pass)

1. **Voice**: design the whole experience voice-ready; ship voice in v1 only if research
   confirms the iOS 26 on-device speech stack is genuinely smooth — otherwise voice lands
   in the first update. ("Voice if it's easy.")
2. **Bot brain**: lean "smart interview first" (conversational-feeling guided setup that
   maps free text + tappable suggestions onto goal templates, custom keywords, and
   sliders; the on-device AI brain slots in later) — but held open pending extensive
   research on Apple's on-device model before locking. ("1 but also 3, do extensive
   research.")
3. **Brand vibe**: **Sleek & premium** (darker, glassy, glowing accent, quietly
   futuristic) × **Clean & typographic** (white space, type-led, no decoration).
   Explicitly NOT warm/cozy, NOT playful.
4. **Sequencing**: **keyboard craft ships first**; onboarding overhaul is planned in
   parallel and executes second.

## Keyboard visual design direction (founder, 2026-08-11)

Verbatim intent: the current key design is **not** what the founder wants. Two horizons:

**Near-term, concrete (act now):** the biggest problem is **keys are too small with too
much space between them** — the gaps make it feel like you must be precise. Make the keys
**bigger with much tighter inter-key spacing** (visual coverage → psychological ease, less
precision anxiety). The layout/keys should end up **closer to the current iOS keyboard**
than Aura is now. (Root cause found: Aura had a double gap — layout slot spacing PLUS a
large cap inset — making the visible gap ~2× iOS. First fix: shrink the cap inset so caps
nearly fill their slots; hit targets unchanged. Ship-and-eyeball, iterate on magnitude.)

**Later, deferred (not now — its own dedicated track):** the founder wants us to
eventually **present options for the best keyboard design possible**, including
**avant-garde / boundary-pushing designs** that push how *easily* a keyboard can be typed
on and how *aesthetic and usable* it can feel. This is an explicit future exploration —
capture it, bring back researched options with mockups when we get there; do not spec it
unilaterally now. Fits the K4 visual track in `14-experience-plan.md`.

## Interactions with existing decisions (flags, not conclusions)

- OD-1 (deterministic Tier-0 composer, LLM demoted to Phase 3) predates this vision; the
  "bot programs itself from stories" capability likely pressures that decision — research
  will size on-device options (incl. Apple Foundation Models, iOS 26) before reopening
  anything.
- R31 (companion-chatbot statutes) and the voice-input privacy surface both grow with a
  conversational onboarding bot; deltas routed to the legal question set (#104 / lawyer
  consult).
- Classifier scope (OD-5: narrow high-precision) vs user-defined arbitrary targets —
  research question, not yet a decision.
