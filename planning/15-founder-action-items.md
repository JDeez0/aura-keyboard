# Founder action items — grouped to do in one sitting (2026-08-11)

What needs YOU (device, comparison, decision, external). Ordered best-first. Everything
else I'm building autonomously. Keep this updated as items clear.

## GROUP 1 — Quick device checks (~5 min, the build already on your phone)

Type in any normal field and confirm each; tell me "good" or exactly what's off:
1. **Onboarding resume** — start onboarding, at the Install-Keyboard or Full-Access step
   tap "Open Settings", do something, come back. Does it resume on the SAME step (not the
   welcome screen)? [fix shipped, needs your confirm]
2. **Full Access "continue"** — on the Full Access step, is there now an **"I've turned on
   Full Access"** button that moves you forward (separate from "Open Settings" and from the
   "use without it" decline)? [shipped, needs confirm]
3. **Square Go key** — in Safari's address bar (or any Go/Search field), is the "Go" key
   now square (like backspace) with a wider space bar and the period nudged right? [shipped]
4. **Light-mode keys** — in a light app, do the keys look right now (no hard dark line
   under them)? [shipped]
5. **Bigger keys** — do the keys feel the right size / gaps tight enough, or should I push
   further (bigger / tighter) or ease off? [first pass — your taste call]

## GROUP 2 — Two comparison screenshots (~3 min, unblocks the color fixes)

These let me fix the color mismatches to the EXACT right target instead of guessing:
6. **System keyboard in dark iMessage** — switch to Apple's own keyboard (globe key) in the
   same dark iMessage, screenshot it. I'll sample its exact key colors and match Aura to
   them. (My analysis of your Aura screenshot: Aura's keys are opaque #6b6b6b; iOS 26's are
   likely translucent glass — this screenshot confirms the target.)
7. **Aura in Gemini + light/dark** — screenshot Aura's keyboard open in Gemini, and tell me
   whether Gemini was in light or dark mode. This tells me if the Gemini mismatch is the
   inherent legacy-host look (nothing to fix) or a real theme bug I can fix.

## GROUP 3 — Decisions when you have a moment (no rush)

8. **Autocorrect ambition** — I'm building the context-aware, all-length engine (respects
   your "don't grammar-police" rule). No decision needed to proceed; flag if you want it
   more/less aggressive once you can type on it.
9. The "reasoned-but-unverified" fixes (onboarding/shadow) — you said touch on later; no
   action now.

## GROUP 4 — Bigger, external (schedule these; they gate shipping, long lead times)

10. **iOS 26 SDK build path (#203)** — mandatory for the App Store since 2026-04-28, and it
    may also shift the keyboard's system rendering (relevant to the color fixes). Needs
    EITHER upgrading the Mac VM's macOS to Sequoia 15.6+ (to run Xcode 26) OR re-enabling
    GitHub Actions with billing fixed (for release builds only). Pick one when you aim for
    a first TestFlight.
11. **Family Controls entitlement request** — ~20 min of your time, days-to-weeks of
    Apple's. Not started; gates the Screen Time shielding feature for distribution. Worth
    filing early.
12. **Legal/FDA consult** — gates public health claims; the briefing doc needs updating
    first (it describes an old version of the product). Long lead; worth scheduling.

## What I'm doing autonomously (no action from you)

- Building the context-aware all-length autocorrect engine (spatial scorer, eval harness,
  context LM, fused decider — all done + tested; next: source the real dictionary, wire
  into the live keyboard, then a device test).
- Wiring space-bar cursor navigation into the keyboard (core math done + tested).
- Holding the chrome/key-color code steady until Group-2 screenshots confirm the target
  (not guessing).
- Tracking the flagging/classifier bug (#209) for a dedicated debug session, likely with
  the onboarding work.
