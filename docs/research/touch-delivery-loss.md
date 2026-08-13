# Touch-delivery loss at speed — fresh-eyes research (iOS 26 keyboard extension)

**Date:** 2026-08-12
**Evidence being explained:** at fast typing speed only ~73/~176 touch-downs reach the container view's
`touchesBegan`; losses come in bursts of consecutive characters; zero `touchesCancelled`; zero touches on
siblings; slow/moderate typing = 100%; same speed works on Apple keyboard and Gboard.

---

## Headline finding: the on-device evidence does NOT yet prove "never arrived at the process"

There is a documented UIKit mechanism that produces **exactly** the observed signature — touches that
never generate `touchesBegan` on the hit-tested view, never generate `touchesCancelled`, and disappear in
bursts — while the touches **did** arrive at the process:

> **`delaysTouchesBegan`** (UIGestureRecognizer): "As long as a gesture recognizer, when analyzing touch
> events, hasn't failed recognition of its gesture, the window **withholds delivery of touch objects in the
> `.began` phase to the attached view**. If the gesture recognizer subsequently recognizes its gesture,
> **the view doesn't receive these touch objects** [they are discarded]. If the gesture recognizer doesn't
> recognize its gesture, the window delivers these objects in an invocation of the view's
> `touchesBegan(_:with:)`."
> [verified: Apple docs, UIGestureRecognizer class overview + `delaysTouchesBegan` property,
> https://developer.apple.com/documentation/uikit/uigesturerecognizer/delaystouchesbegan]

Key implications:

- Discard-on-recognition delivers **no `touchesBegan` and no `touchesCancelled`** to the view. A
  container-view instrument cannot distinguish this from "the event never entered the process."
  [verified: same doc — cancellation messaging is only specified for touches *already delivered*
  (`cancelsTouchesInView`, `delaysTouchesEnded` paths); the `delaysTouchesBegan`-recognized path
  states the view "doesn't receive these touch objects" at all]
- The recognizer doing this can be attached to **any superview or the window** — including system-owned
  views the extension did not create. Recognizers get the touch stream **before** the hit-tested view:
  "A window delivers touch events to a gesture recognizer before it delivers them to the hit-tested view."
  [verified: Apple docs, UIGestureRecognizer overview]
- The burst pattern fits: while a foreign recognizer is in its analyzing window (touch stream continuous —
  exactly what fast alternating thumbs produce, where thumb N+1 lands before thumb N lifts), **every new
  touch-down is withheld**; one recognition event discards the whole withheld run. Slow typing gives the
  recognizer time to fail/reset between taps → 100% delivery. [reasoned — mechanism verified, applicability
  to our hierarchy unverified until the diagnostics below run]

So the first job is a **three-tier accounting** (sendEvent → probe recognizer → view) that actually
localizes the loss. See Action plan.

---

## Q1. What can consume touch-downs before the extension's view?

### 1a. System gesture recognizers on superviews / the window (in-process)

- Precedent, keyboard-extension-specific: Apple Developer Forums thread on custom-keyboard
  unresponsiveness ("I feel I have to mash down the keys and… when typing quickly the touch will skip a
  letter or two") was root-caused by community to **system gesture recognizers on parent views stealing
  touches**, plus screen-edge gesture deferral. [verified: https://developer.apple.com/forums/thread/128501]
- Second thread: `touchesBegan` delayed ~1s at the screen's left edge in a keyboard extension —
  `UIScreenEdgePanGestureRecognizer` interception. [verified: https://developer.apple.com/forums/thread/654645]
- The community fix that reportedly makes "edge keys respond instantly — as fast as the native iOS
  keyboard" has three mandatory parts (any one alone fails):
  1. `preferredScreenEdgesDeferringSystemGestures = [.left, .right]` on the input VC;
  2. `setNeedsUpdateOfScreenEdgesDeferringSystemGestures()` called in BOTH `viewDidLoad` and
     `viewWillAppear` ("iOS resets edge ownership during view transitions");
  3. walk the **entire** hierarchy — view, superview chain, window, window's rootVC — and on every
     recognizer set `delaysTouchesBegan = false`, `delaysTouchesEnded = false`,
     `cancelsTouchesInView = false`; disable `UIScreenEdgePanGestureRecognizer` outright.
  [verified: https://gist.github.com/hamdiqbal/f642e2d73d58e76f65a76dc10b44e725, linked from thread 128501;
  author reports testing on iOS 16–18, iPhone 12–15]
- Flipping `delaysTouchesBegan` etc. on foreign recognizers is legal — they are ordinary read-write
  properties on whatever recognizer object you can reach; no delegate access needed. [verified: Apple docs
  property declarations; the gist does exactly this in shipped keyboards]
- **iOS 26 specifics:** the Liquid Glass wrapper around keyboard extensions is confirmed as a real,
  system-owned enclosure ("in apps that support liquid glass… Apple forces a bottom view with a liquid
  glass effect to wrap around it"; extra grey margins on top/left/right in native apps — Messages, Notes,
  Safari — that the extension "cannot render over", absent in third-party apps like Instagram).
  [verified: https://developer.apple.com/forums/thread/793686,
  https://developer.apple.com/forums/thread/800838]
  **Neither thread mentions touch delivery or gesture recognizers** — the wrapper is only documented as a
  visual issue so far. Whether it (or its host-process counterpart) carries touch-consuming recognizers is
  **unverified**; no primary source found either way. [verified absence: both threads read in full]
- Counter-datapoint: a KeyboardKit user's probe recognizer (a `UIGestureRecognizer` subclass that never
  leaves `.possible`, added to the input VC's root view) "receives `touchesBegan` **immediately on every
  key**" on an iOS-26-era device while diagnosing a ~95 ms *latency* (not loss) inside KeyboardKit's own
  gesture code. So at least one iOS 26 extension setup gets reliable recognizer-stage delivery.
  [verified: https://github.com/KeyboardKit/KeyboardKit/issues/1063, filed 2026-08-08]

### 1b. Cross-process routing (host app side) — the true "never arrives at the process" scenario

- Custom keyboards run out-of-process; the host app shows a system-owned keyboard window, and touch events
  in the keyboard region are deferred/forwarded to the extension process by the system (BackBoard "event
  deferring" plumbing; visible in reverse-engineering dumps as `BKSHIDEventDeferringEnvironment` /
  remote-view hosting). If iOS 26's glass wrapper changed the hit-test/deferring region host-side, touches
  landing there would be consumed in the **host** process and the extension would see nothing at any layer.
  [reasoned — architecture is well established (extensions are separate processes; the host displays a
  remote view), but the iOS 26 deferring-region behavior is not publicly documented; no primary source]
- The 800838 thread's detail that the wrapper margins exist **only in native apps** gives a clean A/B
  experiment: if per-app loss rates differ (Messages vs Instagram), host-side wrapper involvement is
  implicated. [reasoned, from verified per-app wrapper difference]

### 1c. `isExclusiveTouch` / `isMultipleTouchEnabled` (in-process, silent)

- A view with `isExclusiveTouch = true` anywhere in the window "blocks the delivery of touch events to
  other views in the same window" while its touch is down — silent, burst-shaped loss during overlapped
  thumb presses. Container has `isMultipleTouchEnabled = true` (good — the default is false, and a false
  value silently ignores the second concurrent touch), but exclusiveTouch on any *other* view, including
  system-added ones, would still gate. [verified mechanism: Apple docs UIView.isExclusiveTouch /
  isMultipleTouchEnabled; applicability unverified — inventory it in diagnostics]

## Q2. Digitizer merging / multi-touch limits / palm rejection

- iPhone digitizers track ~5 simultaneous touches (iPads more); exceeding the limit historically cancels
  **all** touches — which would fire `touchesCancelled` (observed: zero) and needs ≥6 fingers. Fast
  two-thumb typing peaks at 2–3 concurrent touches. **Not the mechanism.** [reasoned; the 5-touch limit is
  widely reported in community sources but not in Apple docs]
- No public documentation exists of a rule suppressing a new touch-down within N ms / M pt of a still-down
  touch on iPhone (palm rejection at that granularity is documented only for Apple Pencil contexts).
  [verified absence: no primary source found in this pass]
- `coalescedTouches(for:)` returns extra **samples of the same touch** gathered between event deliveries
  (up to 240 Hz digitizers) — it recovers intra-touch movement fidelity, not separate suppressed
  touch-downs. `predictedTouches` likewise. These APIs cannot recover a missing key press, so their absence
  in our code is not the cause. [verified: Apple docs, UIEvent.coalescedTouches(for:)]

## Q3. Main-thread stalls, buffering, extension process priority

- Apple's hang guidance describes buffered-and-late delivery, not drops: input made during a hang queues
  and lands after the main thread unblocks. No documented threshold at which UIKit *drops* buffered
  touch-began events in-process. [reasoned from documented behavior; no drop path found in primary sources]
- Our evidence argues against a stall anyway: during loss bursts the container kept receiving *some*
  touches and the UI stayed live, and the KeyboardKit probe datapoint shows recognizer-stage delivery can
  be immediate in an extension under load. A hang long enough to overflow kernel-side queues would be
  visually obvious. [reasoned]
- Keyboard extensions do run with tighter memory (jetsam ~60–70 MB class) and lower scheduling priority
  than foreground apps; this plausibly widens event *latency* jitter but there is no primary source tying
  it to *dropped* HID events. [reasoned; constraints direction verified in community engineering writeups,
  e.g. https://douhouse.com/engineering/ios-keyboard-extension-three-hard-constraints/]

## Q4. How reliable keyboards take input, and the sendEvent hook

- No engineering publication from Gboard/SwiftKey/Fleksy/Typewise detailing their iOS touch pipeline was
  found in this pass. [verified absence]
- KeyboardKit: SwiftUI per-key gestures via its `GestureButton` package — currently exhibiting ~95 ms
  median press-render latency (loss not reported). Its diagnosis probe (raw recognizer on the root view)
  is independently useful to us. [verified: KeyboardKit#1063]
- tasty-imitation-keyboard (the classic OSS keyboard): container-level touch handling with custom hit
  testing — same family as ours; its tracker has perf complaints but no burst-loss reports matching ours.
  [verified: repo issues scanned]
- **`UIWindow.sendEvent(_:)` is public API**: "The UIApplication object calls this method to dispatch
  events to the window… You can call this method as needed." Overriding requires owning the window class;
  in an extension the window is system-created, but **swizzling** `sendEvent` on `UIWindow` (or
  `UIApplication`) catches every event entering the process regardless of who made the window.
  [verified: Apple docs UIWindow.sendEvent]
- App-Store safety precedent: Sentry's shipped iOS SDK swizzles `-[UIApplication sendEvent:]` for user-
  interaction tracing (`SentrySwizzleWrapperHelper.m`, `swizzleSendEvent:` calls the callback then the
  original). Analytics SDKs have shipped this for years in App Store apps. Swizzling public UIKit methods
  is not among App Review's private-API rejections. [verified: getsentry/sentry-cocoa source; App Review
  outcome for *our* use reasoned, not guaranteed]
- Note for hierarchy walking: from the extension process we can only see our own process's views; a
  host-side wrapper is invisible to us. A clean in-process inventory + still-missing touches in
  `sendEvent` = the loss is upstream. [reasoned from extension process isolation]

## Q5. iOS 26-specific regression reports

- No report was found of *extension* keyboards losing bursts of rapid keystrokes on iOS 26 — not in
  KeyboardKit issues (searched "touch", "iOS 26"), tasty-imitation-keyboard, or Apple forums in this pass.
  [verified absence as of 2026-08-12]
- However, iOS 26 has a widely-reported general keyboard-reliability regression affecting even **Apple's
  own keyboard**: viral Reddit thread "It's not just you, the iOS keyboard is broken" (600+ comments);
  TechRadar (2025-11-19) lists "missed taps", lag, letters changing after typing; still unfixed in the
  26.2 betas per the article. MacRumors forum thread (2025-10-22) reports wrong characters despite the
  correct key visually highlighting. [verified:
  https://tech.yahoo.com/ai/apple-intelligence/articles/ios-26-keyboard-still-broken-111311597.html,
  https://forums.macrumors.com/threads/is-there-a-keyboard-bug-in-ios26.2469577]
  This weakens "Apple keyboard is fine ⇒ our code is at fault" as a hard baseline, though our user's
  device-level comparison still stands as evidence. [reasoned]
- The Liquid Glass wrapper existence and its native-apps-only footprint are the confirmed iOS 26 deltas
  relevant to us (see Q1). [verified: threads 793686, 800838]

---

## Ranked action plan

### Phase 1 — localize the loss (one instrumented build, one fast-typing session)

Three counters, same session, per burst. Compare: **A** = physical presses (screen-record and count),
**B** = sendEvent-level began-touches, **C** = probe-recognizer began-touches, **D** = container
`touchesBegan` (existing instrument).

**1. sendEvent tap (process-entry truth).** Swizzle once at extension launch:

```swift
enum TouchAudit {
    static var sendEventBegan = 0, probeBegan = 0, viewBegan = 0
    static func log(_ tag: String, _ t: UITouch, _ w: UIWindow?) {
        print("AUDIT \(tag) #\(sendEventBegan)/\(probeBegan)/\(viewBegan)",
              t.location(in: nil), String(format: "%.3f", t.timestamp))
    }
}

extension UIWindow {
    static let installAudit: Void = {
        let orig = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sendEvent(_:)))!
        let hook = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.aura_sendEvent(_:)))!
        method_exchangeImplementations(orig, hook)
    }()
    @objc private func aura_sendEvent(_ event: UIEvent) {
        if event.type == .touches, let all = event.allTouches {
            for t in all where t.phase == .began {
                TouchAudit.sendEventBegan += 1; TouchAudit.log("sendEvent", t, self)
            }
        }
        aura_sendEvent(event) // exchanged: calls original
    }
}
```

**2. Probe recognizer (recognizer-stage truth — sees touches even when a foreign
`delaysTouchesBegan` recognizer is withholding them from the view).** Never leaves `.possible`:

```swift
final class ProbeRecognizer: UIGestureRecognizer {
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for t in touches { TouchAudit.probeBegan += 1; TouchAudit.log("probe", t, view?.window) }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {}
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        print("AUDIT probe CANCELLED — another recognizer recognized") // fingerprint of the thief
    }
}
// setup: probe.cancelsTouchesInView = false; probe.delaysTouchesBegan = false
// containerView.addGestureRecognizer(probe)
```

**3. Recognizer + touch-gating inventory** — run in `viewDidAppear`, again 1 s later, and again on first
loss (system may attach late):

```swift
func dumpTouchPlumbing() {
    var v: UIView? = view
    while let cur = v {
        print("VIEW \(type(of: cur)) excl=\(cur.isExclusiveTouch) multi=\(cur.isMultipleTouchEnabled)")
        for gr in cur.gestureRecognizers ?? [] {
            print("  GR \(type(of: gr)) enabled=\(gr.isEnabled) delaysBegan=\(gr.delaysTouchesBegan)",
                  "delaysEnded=\(gr.delaysTouchesEnded) cancels=\(gr.cancelsTouchesInView)")
        }
        v = cur.superview   // walks into system-owned wrappers inside our process
    }
    print("WINDOW \(type(of: view.window)) GRs:", view.window?.gestureRecognizers ?? [])
}
```

**Reading the result:**
- **B ≈ A, C ≈ B, D < C** → in-process withholding by a foreign recognizer (Q1a). Fix path 2a/2b below.
- **B ≈ A, C < B** → inter-recognizer suppression (probe getting cancelled tells us which class won).
- **B < A** → genuine upstream loss: host-process wrapper / event-deferring / digitizer (Q1b). Fix path 2c.

### Phase 2 — candidate fixes, ordered by likelihood given the burst signature

**2a. Neutralize foreign recognizers + claim edges** (cheap, shipped precedent in other keyboards; do it
even if Phase 1 is pending) — the three-part gist recipe: `preferredScreenEdgesDeferringSystemGestures`
override + `setNeedsUpdateOfScreenEdgesDeferringSystemGestures()` in `viewDidLoad` AND `viewWillAppear`,
plus the full-hierarchy walk (through the window) setting `delaysTouchesBegan/Ended = false`,
`cancelsTouchesInView = false`, disabling any `UIScreenEdgePanGestureRecognizer`. Re-run the walk after
appearance transitions since the system re-attaches. [verified recipe: gist + threads 128501/654645]

**2b. Commit keys from a stage that cannot be withheld.** Move key-commit from the container's
`touchesBegan` to our own recognizer's `touchesBegan` (the probe pattern — recognizers receive touches
before views and are not subject to other recognizers' `delaysTouchesBegan`), or all the way up to the
sendEvent hook (hit-test the point → key). The sendEvent path sees literally every touch the process
receives; Sentry-class precedent says it's App-Store-viable. This is both the diagnostic and, if 2a is
insufficient or the system re-attaches recognizers unpredictably, the durable fix. [verified mechanism:
Apple docs delivery order; verified precedent: sentry-cocoa]

**2c. If touches never reach sendEvent (upstream loss):**
- A/B the host app: loss rate in Messages/Notes/Safari (glass wrapper present) vs Instagram or another
  pre-glass app (wrapper absent) — direct test of the wrapper's involvement. [design follows verified
  per-app wrapper footprint, thread 800838]
- A/B Settings → Accessibility → Reduce Transparency (changes glass rendering path), and check the
  extension view's frame/insets inside the wrapper for hit-region mismatch at the top edge where the
  wrapper strip sits.
- File Feedback with the sendEvent-level evidence (counts + screen recording + sysdiagnose right after a
  burst); reference threads 793686/800838 so it lands with the Liquid Glass keyboard context. DTS
  engagement got a same-area iOS 26 input bug FB-tracked in thread 801726. [verified: thread 801726 shows
  DTS requesting an FB for an iOS 26 input-view bug]

### Explicitly de-prioritized (evidence-based)
- Digitizer 5-touch limit, coalesced/predicted touch adoption, main-thread-stall event drops: mechanisms
  don't match zero-cancel burst loss at 2–3 concurrent touches (Q2/Q3).
- Any auto-switch/safety-valve behavior: out of scope by project decision.

## Sources
- Apple docs: UIGestureRecognizer (overview; delaysTouchesBegan; delaysTouchesEnded; cancelsTouchesInView), UIWindow.sendEvent(_:), UIEvent.coalescedTouches(for:)
- Apple Developer Forums: 128501, 654645, 793686, 800838, 801726
- gist.github.com/hamdiqbal/f642e2d73d58e76f65a76dc10b44e725 (keyboard-extension touch-steal fix)
- KeyboardKit/KeyboardKit#1063 (probe methodology; latency data), #992 (bounding-box reports, iOS 18)
- getsentry/sentry-cocoa `Sources/Sentry/SentrySwizzleWrapperHelper.m` (sendEvent swizzle precedent)
- TechRadar 2025-11-19 iOS 26 keyboard reliability; MacRumors thread 2469577
- pi-research synthesis run 2026-08-12 (report in session scratchpad, `pi_research_touch.md`)
