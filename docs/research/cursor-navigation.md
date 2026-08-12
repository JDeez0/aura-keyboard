# Space-bar cursor navigation + selection for an iOS keyboard extension (2026-08-11)

Research for #210 / K3b. Tags: VERIFIED (read KeyboardKit 9.9.1 source at tag `9.9.1`) /
REPORTED (established knowledge; live web run lost to a session interruption) / INFERENCE.

## The hard constraint (VERIFIED by API): selection is impossible from an extension

`UITextDocumentProxy` is deliberately narrow. Read: `documentContextBeforeInput`,
`documentContextAfterInput`, `selectedText` (get-only, iOS 11+). Write: `insertText`,
`deleteBackward`, `adjustTextPosition(byCharacterOffset:)`, marked text. **There is NO
selection setter** — no `setSelectedRange`/`setSelection`/`select`. The full `UITextInput`
protocol (which exposes `selectedTextRange` etc.) is **not vended to keyboard extensions**
— they run out-of-process and only get the proxy. So an iOS extension **cannot create,
extend, or render a selection.** The system keyboard can only because it's in-process with
full `UITextInput`/`UITextInteraction`. Android's `InputConnection` has `setSelection`/
`getSelectedText` — which is why Gboard/SwiftKey/HeliBoard select on Android but not iOS.
**This is a platform limit, not an Aura gap.** Scope the feature to **caret navigation +
selection-aware backspace**; lean on the host's native handles for actual selection.

## What IS doable: caret navigation (VERIFIED from KeyboardKit 9.9.1)

- **Activation:** long-press the space bar (~0.3–0.45s) → trackpad mode; drag to move the
  caret. (iPad: two-finger drag anywhere. Old force-touch: firm press anywhere — gone on
  current devices.) [REPORTED]
- **Visual:** key glyphs blank out to a plain trackpad surface; silent (no per-char haptic/
  sound by default). [REPORTED]
- **`adjustTextPosition(byCharacterOffset:)`:** moves the insertion point only; offset in
  **UTF-16 code units, NOT graphemes** (a single emoji is 2+ units) — hence the emoji
  multiplier below. Async XPC: rapid calls can coalesce/drop; `documentContext*` read right
  after a move can be stale — emit small ±1 steps, don't tight-loop or read back sync.

### KeyboardKit's algorithm (the reference to port)
- **Sensitivity = points of finger travel per one-character step:** low 10 / **medium 5
  (default)** / high 2. (`Keyboard+SpaceDragSensitivity.swift`)
- **Drag→offset** (`Gestures+SpaceDragGestureHandler.swift`): track a cumulative applied
  offset, emit only the incremental delta (usually ±1) per frame:
  `target = Int((anchorX − currentX) / points)`; if `target != applied` and
  `abs(currentY − anchorY) < 50` (vertical gate — a suppressor, NOT line-up/down):
  `delta = target − applied; applied = target; action(−delta)`.
- **Emoji multiplier** (UTF-16 pitfall): for a ±1 step, inspect the adjacent char
  (`documentContextAfterInput?.first` moving right / `documentContextBeforeInput?.last`
  moving left); if `isEmoji`, multiply the offset by `floor(utf8.count / 2)` so the caret
  jumps the whole grapheme. Only defined for ±1 steps — fine because deltas are single-step.
- **RTL:** flip the sign for right-to-left locales.
- **Gesture wiring** (`KeyboardAction+StandardActionHandlerSpace.swift`): the drag is
  ignored until the long-press *arms* it (`isSpaceDragGestureActive`); a normal quick tap
  never arms it, so release still inserts a space. On release, suppress the space only if
  the caret actually moved (`currentDragTextPositionOffset != 0`).

## Aura implementation spec

- **Pure core** (`SpaceCursorDrag`, Linux-testable): the anchor/cumulative-delta math above
  — begin(at:), update(to:) → Int caret delta, end(), didMove. Ships now with tests.
- **UIKit wiring** (device): a `UILongPressGestureRecognizer` on the space key
  (minimumPressDuration ~0.35s, large allowableMovement so sliding doesn't cancel):
  `.began` → enter trackpad mode, record anchor, suppress the pending space; `.changed` →
  feed the calculator, apply the emoji multiplier at the proxy, `adjustTextPosition`;
  `.ended` → restore visuals, insert space only if the caret didn't move. Blank the key
  glyphs while active. Haptics: default none (iOS is silent), gate any on Full Access.
- **Selection-aware backspace:** `if let s = proxy.selectedText, !s.isEmpty {
  deleteBackward() }` — leverages a host-made selection. (Aura already reads `selectedText`
  for privacy state; this reuses it.)
- Behind a toggle; device-verify the drag direction (KeyboardKit negates — confirm on
  device) and that a normal space tap still types a space.

Model on: KeyboardKit 9.9.1 `Gestures+SpaceDragGestureHandler.swift`,
`KeyboardAction+StandardActionHandlerSpace.swift`, `Keyboard+Services.swift#setupSpaceGesture`,
`Keyboard+SpaceDragSensitivity.swift`.
