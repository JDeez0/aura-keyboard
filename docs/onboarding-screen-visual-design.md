# Aura Onboarding Screen Visual Design Notes

## Overview
Settings configuration screen featuring a 3D platform composed of faint/thin lines, with a central orb that projects a dialogue box toward the user for multi-choice and open-ended settings configuration.

## 3D Platform Structure
- **Composition**: Made of very light, thin lines forming a platform in 3D space
- **Shape**: Curved/arcuate lines along the Z-axis creating a bowl-like or concave depth effect
- **Visual weight**: Extremely subtle — lines are faint and thin, not drawing attention
- **Spatial relationship**: Positioned behind the dialogue box, creating layered depth
- **Perspective**: Platform curves toward/away from viewer, giving sense of 3D ground plane

## Orb Icon
- **Position**: Rests on top of the line platform (centered)
- **Concept**: "Orb of lightning" — represents the conversational AI that guides configuration
- **Function**: Visual anchor that "projects" the dialogue box toward the camera
- **Style**: Likely glowing or luminous to convey energy/intelligence (lightning motif)

## Dialogue Box (Projected Panel)
- **Placement**: Floating in front of the orb/platform (toward camera), NOT above the platform
- **Orientation**: Angled slightly toward the viewer for readability
- **Distance**: Clearly separated from the platform — suspended in space
- **Visual treatment**: Panel appears to be emitted/projected from the orb

## Content & Interaction
- **Purpose**: Settings configuration for Aura
- **Format**: Conversational prompts from the "orb of lightning"
- **Input types**:
  - Multiple choice options (selectable)
  - Open-ended text fields for custom answers
- **Flow**: Progressive questions to gather user preferences/settings
- **Tone**: Conversational, guided by AI persona (orb)

## Visual Hierarchy
1. **Dialogue box**: Primary focus (floating front layer)
2. **Orb**: Secondary focus (emitter/anchor point)
3. **Line platform**: Background depth element (subtle, not distracting)

## Spatial Depth
- **Foreground**: Dialogue box (closest to camera)
- **Midground**: Orb (on platform surface)
- **Background**: Curved line platform (receding into Z-space)
- **Effect**: Creates convincing 3D environment without traditional "ground plane"

## Design Implications
- **Use case**: Onboarding/initial setup where AI guides user through configuration
- **Questions to be designed later**: Specific prompts, options, and branching logic TBD
- **Animation potential**: Orb could pulse/glow while projecting; platform could subtly animate
- **Accessibility**: Ensure contrast between faint lines and background; maintain readable text on dialogue box

## Technical Considerations
- **Implementation**: Likely 3D rendering (Three.js, SceneKit, or custom OpenGL/Metal)
- **Performance**: Thin lines should be lightweight; orb effects should be optimized
- **Platform**: iOS-native rendering within app-host or Flutter-based solution

---
Notes captured from examplefromearlier.jpg, 8th screen reference.
Status: Initial visual documentation. Questions/flows to be designed separately.