# RunScape: Design System (draft)

Draft written by /plan-design-review on 2026-12-10, from `TrailTheme.swift`, `Docs/OUTDOOR-UI.md` and the review decisions D6–D17. This repo copy (added in M1) is the source of truth. App UI rules apply: calm surfaces, strong type, few colours, minimal chrome.

## 1. Colour

### Surfaces and text (existing `TrailTheme`, adaptive)
| Token | Light | Dark | Use |
|---|---|---|---|
| canvas | #F5F3EC | #17211D | screen background, empty states |
| surface | #FFFEFA | #223129 | panel, sheets, glass buttons (88% opacity) |
| ink | #243E32 | #F0F1E7 | primary text, primary buttons, climb badges |
| secondary | #647166 | #B3C0B5 | supporting text (at least 4.5:1 on surface; verify in dark mode) |
| line | #DADFD3 | #405146 | dividers |
| accent | #B84C2B | #ED9975 | **Brand mark, the "HARDEST" tag, focus rings. Never a data colour.** |

### Section scale (route ribbon, profile bands): data colours, never used for text
| Section | Colour | Notes |
|---|---|---|
| Steep descent | #1F5A8A | |
| Descent | #5BA3C6 | |
| Flat / rolling | #C9BFA6 | |
| Climb | #E3A33B | |
| Steep climb | #9C2A6E | Magenta, chosen to avoid a red/green pair and to stay distinct from the terracotta accent |

- The route ribbon always has a cream (#FFFEFA) outline, 1.5× the ribbon's width, for contrast on hillshade.
- Selected climb: a white halo (about 2.5× the width, 75% opacity) behind the coloured ribbon, plus a floating ink label "Climb N".
- Colour is never the only carrier: every coloured section is also listed with numbers (the accessible path).
- Check the scale with a colour-blindness simulator (deuteranopia, protanopia, tritanopia) before M3 sign-off.

### Terrain (procedural, E7)
Hillshade from the elevation data in warm greys and sage (light: #F3F1E8 → #9FA893). Contour lines #A88F6A at 0.8 pt, 50 m or 100 m apart depending on scale. No slope tint. Thin side walls (#8C9A86 / #728068): the walls must never be taller than the relief they show.

## 2. Typography
- Titles: **New York** (`.serif`), semibold, tracking −0.3 (course name, empty-state title).
- UI: **SF Pro** (system). Numbers: `monospacedDigit()` wherever a value can change (stats, readouts, rows).
- Sizes come from Dynamic Type text styles only (title3, headline, subheadline, caption); no fixed point sizes.

## 3. Space, radius, elevation
- Spacing scale: 4 · 8 · 12 · 16 · 24 · 32. Panel inner padding 16; row vertical padding 8.
- Radii: panel 22 (top corners only) · primary button 18 · info notes 14 · rows and inline blocks 10 · badges 6 · pills fully rounded.
- One shadow level for floating elements (buttons, pills, panel); none on list rows.

## 4. Components
| Component | Spec |
|---|---|
| Glass map button | 36 pt visual circle, **44 pt hit area**, surface at 88%, SF Symbol, accessibility label. Back (`chevron.left`), Reset camera (`arrow.counterclockwise`). |
| "View on table" capsule | Ink fill, canvas text, `arkit` symbol + label. Sits above the panel's top-right edge in collapsed and medium; hidden in expanded and on devices without AR. |
| Pull-up panel | 3 states: collapsed (name, stats row, Hardest line), medium, expanded. Heights fit their content; never fixed. Landscape: a leading side sheet at about 40% width. |
| Stats row | Always distance · D+ · D−, in the same order in every state. A missing value shows "—", never 0. |
| Hardest line | "Hardest: Climb N · +410 m · 14.6% · km 18" + chevron; tapping it focuses the camera. |
| Climb row | Neutral ink badge with the route number · "Climb N" (+ accent "HARDEST" tag on #1) · km range and length · on the right: gain (headline size) + "avg% · max x% · 200 m". |
| Segmented control | Key climbs / All climbs (n) / Descents (n). On a flat course: Notable sections (n). |
| Status pill | Top-centre over the terrain, surface at 95%, caption text; optional 2 pt progress bar. One pill at a time. |
| Terrain-status row | In the medium panel: "✓ Available offline" / "Downloading… 40%" / "Download terrain · 34 MB" / "Paused, needs Wi-Fi" / "Download failed · Retry". |
| Primary / secondary button | The existing `TrailButtonStyle` (ink / surface). |
| States | The existing `TrailStateView` / `TrailLoadingView`. The empty library uses a live sample-terrain preview instead of an icon. |

## 5. Motion (all of it respects Reduce Motion)
| Motion | Duration / curve | With Reduce Motion |
|---|---|---|
| First-open fly-in (once per course) | ~2 s ease-in-out, then one pulse on the hardest climb | Skipped; start at the default view |
| Focus a climb / re-frame when the panel changes | 0.6 s ease-in-out | 0.2 s crossfade |
| Terrain settle (E3) | ~0.5 s ease-out | Instant swap |
| Scrub marker after release | 2 s hold, 0.3 s fade | Same, without the fade |
| Empty-state sample rotation | Slow and continuous (~30 s per turn) | Static |

Any touch cancels a camera animation immediately.

## 6. Haptics
A light selection tick when scrubbing crosses a climb boundary, and a success notification when the course is placed in AR. Nothing else.

## 7. Copy rules
- Utility language: orientation, status, action. No marketing lines inside the app.
- One identifier per climb: "Climb N" in route order, everywhere.
- Never invent numbers: unknown shows "—", with the reason one tap away.
- Always label derived metrics: "max 28% · 200 m", and the elevation source ("Elevation: GPX" / "Elevation: terrain data").
- Units follow the iPhone's region (km/m or mi/ft); no toggle in the MVP.
