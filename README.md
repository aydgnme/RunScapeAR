# RunScape AR

<p align="center">
  <img src="Apps/RunScapeAR/RunScapeAR/Resources/Assets.xcassets/AppIcon.appiconset/1024.png" width="160" alt="RunScape AR app icon">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Swift-6-orange?logo=swift" alt="Swift 6">
  <img src="https://img.shields.io/badge/iOS-18%2B-black?logo=apple" alt="iOS 18+">
  <img src="https://img.shields.io/badge/ARKit-SceneKit-blue" alt="ARKit + SceneKit">
  <a href="https://github.com/aydgnme/RunScapeAR/actions/workflows/ci.yml"><img src="https://github.com/aydgnme/RunScapeAR/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
</p>

**Understand a trail course before you run it.** Import a GPX file, see every climb on real 3D
terrain, fly along the route, and put the whole course on your table in augmented reality.

RunScape AR is for trail runners preparing a hilly race or a long mountain run. It answers the
questions a flat elevation chart doesn't: where the hard climbs are, how steep they really get,
how the profile maps onto the landscape, and roughly how long each part will take.

## What it does

| | |
|---|---|
| **Import** | GPX from Files, the share sheet, Strava (saved routes and runs) or Apple Health workouts. No account needed for GPX. |
| **Analyse** | Distance, D+ / D−, climbs and descents with fixed, documented thresholds, a difficulty ranking and the hardest climb up front. GPX elevation first, terrain data (DEM) when the file has none; the source is always shown. |
| **3D terrain** | Full-screen terrain with hillshade, contour lines and elevation labels, the route coloured by gradient. Optional satellite imagery on the terrain and an Apple Maps satellite view. |
| **Fly along** | A chase camera follows the whole course or a selected climb, with live km, elevation, gradient and estimated time. 1× / 2× / 4×, touch to pause. |
| **Time estimates** | Three methods to choose from in Settings: effort-km (100 m D+ ≈ 1 km), Tobler's hiking function, or your own pace learned from Apple Health runs. |
| **Tabletop AR** | Tap once to place the course on a table, then pinch, twist and drag. A course card stands beside the model, the fly-along plays on it, and satellite imagery can be switched on in place. |
| **Offline** | GPX analysis works without a connection. Terrain (and imagery) for courses in your library is kept on the device, so a course you opened once still works at the trailhead. |

## Requirements

- iPhone with iOS 18 or later (performance is tuned on iPhone 12; AR needs a physical device)
- Xcode 27 and Swift 6 to build
- Homebrew for the code-quality tools: `brew install swiftlint swiftformat`

## Project layout

```
Apps/RunScapeAR/        SwiftUI app: library, course screen, settings, import, AR screen
Packages/CourseCore/    Pure Swift (Foundation only): GPX parsing, elevation processing, climb
                        detection, time estimates, terrain tiles and cache, mesh building
Packages/Platform/      SceneKit and ARKit adapters: 3D course view, fly-along, tabletop AR
Packages/DataLayer/     Strava API client and Apple Health access (import sources)
Packages/Domain/        Shared domain models
Backend/strava-token/   Small serverless function that keeps the Strava client secret off the phone
Docs/                   Product design, engineering review, renderer ADR, brand assets
Scripts/                Format, lint and UI-test scripts used locally and in CI
```

The rule that keeps this maintainable: **CourseCore knows nothing about SwiftUI, SceneKit or
ARKit.** It produces plain buffers and numbers; Platform turns them into scenes; the app only
coordinates. Heavy work (parsing, analysis, terrain decoding, mesh building) runs off the main
thread, and the prepared scene is built once and reused by both the course view and AR.

```
GPX / Strava / Health ──► CourseCore ──► PreparedCourseScene ──► Platform (SceneKit / ARKit)
                             │                                        ▲
                             └── terrain tiles (DEM, imagery) ── cache ┘
```

Why SceneKit and not RealityKit: see [Docs/ADR/0001-mvp-renderer.md](Docs/ADR/0001-mvp-renderer.md).

## Build and run

```bash
open Apps/RunScapeAR/RunScapeAR.xcodeproj
```

Select the `RunScapeAR` scheme and an iPhone. AR only works on a physical device; everything
else also runs in the simulator. The empty library offers a sample course, so no setup is needed
to try it.

## Tests and code quality

Each package tests on its own:

```bash
swift test --package-path Packages/CourseCore
swift test --package-path Packages/Platform
swift test --package-path Packages/DataLayer
swift test --package-path Packages/Domain
npm test --prefix Backend/strava-token
```

UI tests for the main flows (library, course screen, climbs, fly-along, settings, offline terrain):

```bash
./Scripts/test-ui.sh
```

Formatting and lint (CI runs the same checks):

```bash
./Scripts/format.sh
./Scripts/check-format.sh
./Scripts/lint.sh
```

## Strava setup (optional)

GPX import, Apple Health and the whole 3D/AR experience work without Strava. To enable
"Connect with Strava":

1. Create an API application at strava.com/settings/api and set the
   **Authorization Callback Domain** to `localhost`.
2. Deploy `Backend/strava-token` (for example on Vercel, with the root directory set to that folder)
   and set `STRAVA_CLIENT_ID` and `STRAVA_CLIENT_SECRET` as environment variables there.
   See [Backend/strava-token/README.md](Backend/strava-token/README.md).
3. Set the `STRAVA_CLIENT_ID` and `STRAVA_TOKEN_URL` build settings of the app target
   (the token URL ends in `/api`).

The client secret only ever lives in the function's environment. The function stores nothing and
returns only the tokens the app needs. New Strava apps are limited to one athlete until Strava
approves them for more.

## Data sources and credits

- Elevation: Terrarium-encoded terrain tiles from AWS Open Data (Mapzen / Tilezen sources).
- Satellite imagery on terrain: Sentinel-2 cloudless by EOX IT Services GmbH (contains modified
  Copernicus Sentinel data). Off by default; check its licence before commercial use.
- Map view: Apple Maps.
- Strava data is shown with Strava's attribution, following its brand guidelines.

## Security

- No secrets in source control. The Strava secret lives only in the token function's environment.
- Strava tokens are kept in the Keychain; sign-in uses `ASWebAuthenticationSession` with a checked
  `state` value.
- Apple Health access is read-only and only requested when you choose to import or learn your pace.

## Status

The MVP is complete and runs on a physical iPhone 12: GPX import, analysis, 3D terrain, offline
terrain, tabletop AR, fly-along, time estimates, satellite imagery, and Strava / Apple Health import.
Still open before an App Store release: on-device performance measurements with Instruments,
verification on a physical iOS 18 device, Strava's approval for more athletes, and the imagery licence.

## License

License information will be added before public release.
