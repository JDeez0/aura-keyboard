# 16 — Keyboard quality: state & plan (2026-08-13)

The consolidated record of the 2026-08-12/13 quality push and the standing plan.
Investigation details live in `docs/research/` (nine cited docs); tracking in
GitHub issues #214–#219. This file is the map, not the territory.

## The one open P0: touch delivery (issue #219)

**Proven**: every touch that enters the keyboard process is typed (verified at
three independent depths, repeatedly 100%). Hard slow presses in inter-key gaps
never enter the process; stock registers everything; Gboard (2022 binary) is
clean. Ruled out by experiment: our hit-testing (views tile 100%, Linux-gated),
system recognizer delays (neutralized + vetoed), pixel alpha, our per-keystroke
load, the appex `UIDesignRequiresCompatibility` flag.

**Working model** (sole survivor): since iOS 17 a system process intercepts all
keyboard-area touches (WWDC23 10281); for hosted keyboards it forwards by the
STOCK layout's key frames and drops gutter touches. Fix: make our caps coincide
with stock's frames exactly.

**Stock geometry — pixel-measured, the reference numbers** (393 pt iPhone):
container 611.5→852 on screen (240.5 pt); cap rows top 622.3 / 676.3 / 730.3 /
784.3 → cap 43.2, row gap 10.8, pitch 54.0; bottom row ends 24.5 pt above the
container bottom (system dock strip); key pitch 38.66, cap ≈31, first cap 7.5
from the edge. Notes hosts show NO QuickType bar on stock.

**State**: B11 installed — two-sided measured alignment (B10 rendered 20.8 pt
high; corrected height-invariantly). Verdict pending. If B11 still drops
gap presses at stock-exact coordinates → run the local old-SDK build test
(hypothesis killer), then file the prepared Feedback Assistant report
(`docs/research/hosted-touch-consumption.md` §6). The compat flag expires with
the Xcode 27 mandate (~Apr 2027), so an Apple fix is the only fully durable
path; geometry alignment is the shippable mitigation either way.

**Verification protocol** (standing): the bar shows `B<n> · presses N` in
diagnostic mode — build identity and per-press delivery are visible on-device
with no logs. All temporary instrumentation is gated on
`SuggestionBarView.diagnosticTint` and must be removed together when #219
closes: red/blue tint, press counter, window probe, sendEvent swizzle,
recognizer census, zone logs, jump detector.

## Shipped this push (device-confirmed or structurally guaranteed)

- **Absolute autocorrect rule**: a real word is NEVER auto-corrected (witty,
  Fable). Structural clamp + tests; supersedes the earlier mire→more behavior.
- **Zero-calibrated spatial scorer** (perfect tap = cost 0; killed the
  awsome→some / thier→the "short common word steals" class), first-char
  preservation, lmWeight 3.0. Harness: 23/31 in-context fixed, 0/43 broken.
- **Suggestion bar**: prediction + correction modes, per-keystroke updates via
  self-driven sync (host callbacks are unreliable — likely also #209's cause),
  wider-net space commit (non-words only, distance ≤2), revert chip,
  64 texting acronyms as protected vocabulary, collapse in no-assist fields.
- **Touch architecture**: unified container dispatch (same-key rollover fix),
  100%-coverage tiled hit targets (Linux-gated), Bayesian arbitration retained.
- **Latency**: background asset loading + process-wide cache (instant reopen),
  sync coalescing, release-fade removal, haptics prepared/ordered.
- **Chrome**: clear-on-glass verified good across apps incl. Spotify (founder).

## Next, in order

1. **#219 endgame** (B11 verdict → old-SDK test → FB filing).
2. **Remove all diagnostics** (one commit, gated set above).
3. **Chrome C top bar** (#216): geometry unblocked by the measurements; needs
   the Spotify dark/light screenshot pair for the non-glass chrome colors.
4. **Autocorrect error model** (#218): weighted position-aware edit costs +
   bounded LM influence + length-relative gate; blueprint complete with
   starting cost table and tuning protocol.
5. **Touch-accuracy roadmap** (#217): per-row offsets, anchored LM prior in
   hit targets, per-user adaptation.
6. **Key popup balloon** (#214, founder taste pass) and **latency round 2**
   (#215).
7. Standing founder asks not yet delivered: Notes-vs-Spotify fox outputs
   (glass A/B), Touch Accommodations / Low Power Mode confirmation, B9 chrome
   observation (square vs glass — tells whether the compat flag was consulted).
