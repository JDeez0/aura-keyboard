# Reference Image — `examplefromearlier.jpg`, Screen 8

**Revised 2026-07-26 after actually looking at the image.** The previous version of this file was
written by a model that could not see `examplefromearlier.jpg` and inferred its contents from a
verbal description. **Several of its central claims were wrong** (§0). This version is a description
of what is in the file. Implementation guidance derived from it lives in
[`design/design-system.md`](design/design-system.md) §8.

---

## 0. Corrections to the previous version

| Previous claim | What the image shows |
|---|---|
| "3D platform … curved/arcuate lines along the Z-axis creating a **bowl-like or concave** depth effect" | A **flat perspective floor** in one-point perspective, below a straight horizon. It is not a bowl and it is not concave. The grid lines splay outward with a slight convex barrel curvature at the frame edges — like standing on a large sphere — but the plane itself reads as flat ground. |
| "Orb … **'orb of lightning'** … likely glowing or luminous" | A **planet glyph**: a small sphere with a single elliptical ring around it, tilted roughly 30°, drawn as a white outline with a soft interior fill. Saturn, not lightning. It is not luminous; it has no glow, bloom, or emitted light. |
| "Dialogue box … floating **in front of** the orb, toward the camera … **angled** slightly toward the viewer … suspended in space" | The panel is **flat, screen-aligned, and axis-parallel**. No perspective, no rotation, no angle, no float. It is an ordinary rounded rectangle sitting in the lower two-thirds of the screen. |
| "Panel appears to be **emitted/projected** from the orb" | The projection is drawn **literally, with four straight lines** running from the orb down to the panel's two top corners — a hologram-projector cone, rendered as line art. This is the one thing the previous version got right in spirit, and the mechanism is much simpler than it guessed. |
| "**Settings configuration screen** for Aura … conversational prompts from the orb … multiple choice and open-ended" | The panel is a **create-an-event form** — `Title`, `Calendar ›`, `Repeat ⌄ / Reward ⌄`, `If ______, then ______`, `Comments`. It is not conversational and it is not an Aura screen. See §1. |
| "Implementation: likely 3D rendering (Three.js, SceneKit …)" | Nothing in the image requires a 3D engine. Every element is 2D line art with fixed perspective baked in. See `design/design-system.md` §8. |

---

## 1. What this image actually is

**It is not a mockup of Aura.** It is a 12-screen mockup set for a **social calendar / event
invitation app**. Legible content across the other eleven screens includes: "no new invitations", "no
accepted messages", a list of invitations from "Eddie Hayward, Addison Rowe" with "1 new event" and
"2 event streak" badges, an event row "Sewell Lunch — January 10, 11:45 PM" with a progress bar, a
compose screen addressed `To: Eddie Hayward, Addison Rowe` with the body "hey anyone want to go on a
Chataqua hike next weekend?", and two placeholder panels reading "When2Meet-like calendar tool".

**Treat it as a visual-language reference, not a flow reference.** The layout, the motif and the
palette are usable. The information architecture is a different product's.

**One structural idea does transfer directly, and it is the important one:** the panel's fourth row
is a fill-in-the-blank sentence — `If ______, then ______`. That is exactly the shape Aura's rule
builder needs (`planning/00-v1-scope.md` §G: "if I type X-feeling stuff for Y seconds, do Z"), and
`design/ux-flows.md` §4.1 adopts it.

---

## 2. Screen 8, described

Screen 8 is row 2, position 3 of the contact sheet — a full-bleed dark screen with the motif at rest.
A twin screen (row 2, position 4) shows the same panel with the system keyboard raised, which is how
the panel behaves when a field is focused.

### 2.1 Layout, as fractions of device height

Measured off the mockup; the frame is a 393 × 852 pt device.

| Element | Vertical position | Notes |
|---|---|---|
| Status bar | 0 – 6% | Stock. `1:46`, `SOS`, battery. Dynamic Island present. |
| `×` (cancel) top-left, `✓` (confirm) top-right | ≈ 9% | Hairline glyphs, no button chrome, no nav bar, no title. |
| Empty space | 9 – 24% | Deliberately large. Nothing here. |
| **Horizon line** | **≈ 25%** | A single brighter hairline, faintly cool-tinted, running the full width. |
| **Orb** | centre ≈ **28%**, horizontally centred | Sits just below the horizon, i.e. *on* the ground plane rather than above it. ≈ 24 pt tall. |
| Projection beams | 28% → 40% | Four straight lines. See §2.3. |
| **Panel** | **40% – 84%** | Height ≈ 44% of the device. Width ≈ 92% (≈ 16 pt side margins). Corner radius ≈ 28 pt. |
| Grid floor | 25% – 100% | Continues behind and below the panel, all the way to the bottom edge. |

In the keyboard-raised twin, the panel keeps its top edge and the keyboard covers the grid from ≈ 60%
down; the orb and beams are hidden behind the panel, which has slid up. The horizon remains visible
as a thin line just above the keyboard in the *compose* screen (row 2, position 2), where three
circular toolbar buttons — the orb glyph, a smiley, and `?` — sit directly on the horizon line.

### 2.2 The grid floor

- One-point perspective. The vanishing point coincides with the orb.
- **Two line families:** lines converging on the vanishing point (the "depth" family) and lines
  parallel to the horizon (the "distance" family), spaced with the usual perspective compression —
  tight near the horizon, wide near the bottom edge.
- Near the horizon the depth family compresses into a fine fan that reads as a haze band rather than
  as individual lines. That band is the densest, brightest part of the motif.
- The outer lines bow outward slightly toward the frame edges — a gentle convex curvature, not a
  bowl. It suggests a very large sphere, not a dish.
- Stroke: hairline (≈ 0.5 pt), warm neutral, very low alpha. Sampled around `#4a3a3c` against a
  `#221f20` ground — a contrast ratio of roughly 1.3:1. **It is below any accessibility threshold and
  must never carry information** (see `design/accessibility.md` §6).
- The horizon line itself is brighter and cooler than the grid — the only cool accent on the screen
  apart from the panel.

### 2.3 The orb

- A sphere with one elliptical ring, tilted ≈ 30° from horizontal, the ring passing behind the sphere
  at the top and in front at the bottom.
- Drawn as a **white outline, ~1.5 pt**, with a soft light-to-dark interior fill on the sphere. No
  glow, no bloom, no outer stroke halo, no particles.
- ≈ 24 pt tall including the ring; the sphere alone ≈ 16 pt.
- The same glyph appears elsewhere in the set at ≈ 16 pt as a list-row badge and a toolbar button
  icon — i.e. **it is the app's brand mark, not a character.** It has no face, no eyes, and no
  expression in any of the twelve screens.

### 2.4 The projection beams

- **Four straight lines**, in two pairs. Each pair runs from a point at the base of the orb to one of
  the panel's top corners, with the two lines in a pair separated by a few degrees so they form a
  narrow wedge that widens as it descends.
- Hairline, white, low alpha, no gradient along their length, no animation cue in the still.
- They terminate exactly at the panel's top corner radii — they do not pass behind the panel and do
  not overlap it.

### 2.5 The panel

- Flat rounded rectangle, screen-aligned, no rotation and no perspective.
- Fill: desaturated teal-navy, sampled ≈ `#21323a` over a `#221f20` ground. Flat — no gradient, no
  blur, no vibrancy, no material.
- Border: a hairline white stroke at low alpha around the full perimeter, slightly brighter along
  the top edge where the beams land.
- **Five rows**, each ≈ 20% of the panel height (≈ 68 pt), separated by full-bleed hairline dividers
  at the same alpha as the border:
  1. `Title` — centred placeholder
  2. `Calendar ›` — centred, with a disclosure chevron
  3. `Repeat ⌄` | `Reward ⌄` — two columns, split by a vertical hairline, each with a small chevron
  4. `If ______, then ______` — a sentence with two ruled blanks
  5. `Comments` — centred placeholder
- **Everything is centred.** No left-aligned labels, no label/value split, no leading icons, no
  trailing values. Every row reads as a slot in a sentence rather than a field in a form.
- Type: a single weight, medium, ≈ 15 pt, near-white, generous letter-spacing. Placeholders and
  filled values are typographically identical — there is no visible "empty state" treatment beyond
  the wording.

### 2.6 Palette, sampled

| Role | Sample | Notes |
|---|---|---|
| Ground | `#221f20` | Warm near-black. Not `#000`, not a cool grey. |
| Grid lines | `≈ #4a3a3c` at low alpha | Warm. Effectively invisible; decorative only. |
| Panel fill | `#21323a` | The only large area of colour on the screen. |
| Panel stroke / dividers | white at ≈ 10–20% | Hairline. |
| Text | near-white | |
| Orb | white outline + soft interior | The only pure white in the composition. |
| Accent, elsewhere in the set | `#8289b9` periwinkle (CTA pill), `#f7931d` orange / `#e879c8` pink (contact avatar dots) | Small, saturated, used only for identity and a single call to action. |
| Keyboard | stock iOS | **The mockup did not design a keyboard.** Every keyboard in the set is the system one, screenshotted. |

---

## 3. What is *not* in the image

Worth listing, because the previous version implied several of these and a build could chase them:

- No 3D rendering, no camera, no lighting, no depth of field, no parallax.
- No glow, bloom, particles, or emissive material anywhere.
- No conversational UI, no chat bubbles, no AI persona, no multiple-choice question cards.
- No animation cues — no motion blur, trails, or ghosting that would imply a moving element.
- No light-mode variant. Every screen in the set is dark.
- No accessibility affordances of any kind — no focus rings, no large-text variant, no contrast
  consideration. The grid is decorative and unreadable by design.
- No branding beyond the orb glyph. No wordmark, no logotype, no colour identity.

---

## 4. Open questions for the founder

1. **Is the orb Aura's mark, or is it this other project's mark?** The image is a calendar app. If the
   glyph belongs to that project, Aura needs its own. `design/design-system.md` §8 assumes it carries
   over and presents the alternatives.
2. **How much of the motif belongs in Aura at all?** The grid-and-projector staging is beautiful and
   is also, on inspection, a screen that spends 40% of its height on decoration. For a product whose
   first job is to be a keyboard, that is a real cost. `design/design-system.md` §8 recommends
   confining the motif to three host-app screens and keeping it out of the keyboard entirely.
3. **Does the orb ever animate?** Nothing in the still says. `design/design-system.md` §9 recommends
   it does not, for reasons that are about the product's meaning rather than performance.

---

*Source file: `examplefromearlier.jpg`, 1873 × 925, a 12-screen contact sheet. Screen 8 = row 2,
position 3. Measurements taken from a 4× upscale; treat all figures as ±2%.*
