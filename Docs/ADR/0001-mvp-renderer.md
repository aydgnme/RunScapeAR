# ADR 0001: SceneKit is the MVP renderer

- Status: Accepted (2026-12-11)
- Context: eng-review addendum E5 (renderer spike after M1, before M2's renderer)
- Spike code: branch `spike/renderer` (commit `ea29eb6`), disposable, not merged

## Decision

Build the M2 renderer on **SceneKit**, as a thin adapter over CourseCore's engine-neutral
`MeshBuffers` / `TerrainTexture`. Keep the renderer boundary small, so a later move to RealityKit
replaces one adapter, not the course core.

## Evidence (iPhone 12, its installed iOS; same CourseCore inputs for both engines)

Input: synthetic 15,000-point course → 345-vertex render line, 258×251 terrain grid,
73,206 drawable vertices, 1024 px hillshade + contour texture.

| Measure | SceneKit | RealityKit |
|---|---|---|
| 10 s orbit (display-link cadence) | 59.8 fps, p95 16.7 ms, 0 hitches | 59.8 fps, p95 16.7 ms, 0 hitches |
| 0.5 s flat → terrain settle | 58.8 fps, 1/60 slow frames | 57.9 fps, 1/62 slow frames |
| Memory, run 1 (before → peak) | 15.5 → 77 MB (+61) | 43 → 177 MB (+133) |
| AR placement (owner, real table) | Tap to place; **more stable** | Auto-placed on first plane; less stable |
| AR gestures | Pinch, twist, **drag on surface** | Pinch, twist; **no drag** (needs unprojection plumbing) |
| Route colours | Per-vertex colours (1 draw call) | No per-vertex colour; per-face materials (up to 5) |
| iOS 18 APIs | Available | All used APIs available on iOS 18.0 (checked in SDK) |
| Longevity | Soft-deprecated by Apple (2025) | Current |

Caveats:
- Frame timing is the main-thread display-link cadence, capped at 60 Hz. Both engines hit the cap, so it cannot rank GPU headroom; Instruments (Metal System Trace) would.
- Memory comparison is indicative only. Both engines ran in one process, and a second run showed both starting from ~219 MB because memory wasn't released between them. A fair comparison needs a separate launch per engine.
- AR stability is the owner's hands-on judgement on one table, not a measured drift figure.

## Decision rule applied (owner's rule from E5)

"Choose RealityKit if it demonstrates acceptable performance, supports the required camera and AR
interactions, and has manageable implementation complexity. Choose SceneKit if RealityKit introduces
serious unresolved limitations within the spike's scope and SceneKit meets our measurable requirements."

RealityKit's performance was acceptable. Within the spike's scope it did **not** support the required
drag-on-surface interaction, and it was less stable in hands-on use. SceneKit met all spike
requirements. → **SceneKit.**

## Consequences

- M2 renderer: SceneKit adapter (`SCNGeometry` from `MeshBuffers`, constant-lit textured terrain,
  vertex-coloured route, settle by swapping in a blended geometry; measured smooth above).
- Deprecation risk accepted for the MVP. Revisit after the MVP if Apple's SceneKit support changes,
  or once RealityKit's per-vertex colour / drag-on-plane gaps are solved; the CourseCore buffers make
  that an adapter swap.
- The 0.5 s settle by geometry swap is fast enough on iPhone 12 in SceneKit; no Metal-buffer path needed for now.
