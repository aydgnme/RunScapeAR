# RunScape AR — engineering review addendum

Date: 2026-11-13  
Status: Planning only; M0 has not started.  
Companion to the [approved product design](/Users/aydgn/.gstack/projects/aydgnme-RunScapeAR/aydgn-claude-office-hours-593f9e-design-20261113-170442.md), verified at that path. The design sets product direction. The explicit user-approved engineering decisions below amend its technical choices and milestone plan where they differ. Engineering D1–D11 are distinct from the design's product D1–D13.

## Approved product direction and review scope

The approved direction is a before-the-run trail course inspector: GPX-only MVP, full-screen interactive 3D as the primary experience, trustworthy elevation and climb analysis, offline route/profile/climbs when GPX elevation is usable, progressive terrain, and optional tabletop AR. Approach B uses a pure Swift course core and thin SwiftUI app. D6 now selects the production renderer through a measured pre-M2 spike. The physical iPhone 12 is the performance and AR reference device. Strava and Health journeys, satellite imagery, and a backend remain outside the public MVP.

Per D1, the review covers the whole approved design and M0–M7 against the actual prototype at `/Users/aydgn/Developer/RunScapeAR`, including uncommitted changes. The original transfer transcript and current source support the verified findings below. The complete D1–D11 answers were supplied directly by the user for this addendum.

## User-approved engineering decisions D1–D11

| ID | Approved decision |
|---|---|
| D1 — scope | Review the whole approved design and M0–M7 against the actual prototype, including uncommitted work; no branch-diff or directory-only limit. |
| D2 — preservation | Eventually preserve main on `prototype/main-snapshot` with a snapshot commit and annotated `prototype-2026-11` tag. Snapshot `strava-login-onboarding` independently on its own branch and uniquely named tag. Compare both before choosing a migration baseline; never auto-merge conflicts. No reset, stash, force push, destructive cleanup, or committing credentials, secrets, or generated files. **Do not run M0 yet.** |
| D3 — old journeys | Keep the existing app target. Remove public Strava authentication and Apple Health screens/requirements, unnecessary HealthKit entitlements, obsolete local-network permission, development broker URL settings and unused ATS exceptions. Replace account onboarding with GPX-first onboarding and three-corner measurement with one-tap AR. Keep appropriate reusable Strava/HealthKit data-layer code and tests; old screens remain recoverable via D2 snapshots. No parallel app target or legacy runtime flags. |
| D4 — route height | Before DEM, show the route on a neutral flat base. Use one visual height lookup for the active surface. On DEM arrival, settle route geometry smoothly onto it over about 0.5 seconds, aligning markers, selected climbs and highlights; preserve camera/selection, avoid z-fighting and thousands of node rebuilds. GPX-derived statistics stay independent. Replace “no visible jumps” with “smooth, controlled transition.” |
| D5 — terrain pipeline | M2 owns provider abstraction, configurable URL/fallback, async tile fetch, off-main decode, persistent disk storage, height grid/interpolation, batched renderer, D4 transition, fixtures and independent tests. M4 owns prefetch, offline readiness, network recovery, elevation-pending reanalysis and availability states. Keep networking separate from rendering. |
| D6 — renderer | After M1 and before M2, compare SceneKit and RealityKit using the same 15k-point course and equivalent mesh in standard 3D and tabletop AR on iPhone 12. Measure FPS/frame time, memory, camera interaction, placement, gestures and engineering complexity; verify iOS 18 APIs. Choose from measurements and record an ADR. Neither renderer has won. Remove the post-MVP M7 spike. |
| D7 — topology | Use one regular grid over a padded route bounding box, initially about 65k vertices, dimensioned for geographic aspect ratio. Sampling and mesh preparation stay renderer-independent. Use simple edges/tabletop base. No MVP corridor mesh or seam stitching; detail patches around climbs are post-MVP. Test narrow routes up to about 200 km. |
| D8 — prefetch/storage | Import never waits for terrain. Optionally prefetch afterward, asynchronously, preferably on Wi-Fi, initially capped at about 20 MB/course. Skip larger automatic downloads and offer an explicit action. Keep saved-course terrain in non-purgeable storage; track course-to-tile ownership, share tiles and evict only unrequired ones. Handle low space/interruptions. Mark offline-ready only after all required tiles are downloaded, validated and persisted; retain route-only fallback. M2 supplies acquisition/storage, M4 policy. |
| D9 — style | M2 generates deterministic DEM hillshade and 50 m or 100 m contours from real, unexaggerated elevation, off main actor. Bound/cache texture memory and keep gradient-colored route visible. No MVP slope tint or satellite imagery. No DEM means neutral flat base. |
| D10 — iOS/test split | During M1 align project, app, UI-test and package declarations to iOS 18.0 and verify an iOS 18 simulator exists. Use it for functional/UI compatibility; use physical iPhone 12 on its actual OS for performance/AR. Do not claim physical iOS 18 compatibility without an iOS 18 device. Spike APIs must support iOS 18. Do not change deployment settings in M0. |
| D11 — independent acceptance | Premark/commit intervals for 10 GPX files before tuning; use 6 development and 4 held-out, with coverage/false-positive metrics fixed in advance and no held-out tuning. Strip GPX elevation to test DEM fallback, provenance and source-aware tolerances; unavailable DEM tests are blocked. Replace rigid 5 MB memory rule with no leaked app-owned scene/session objects and device-measured growth over cycles 3–10 accounting for framework caches. Time import action through file access, parsing, analysis and first usable render; time terrain separately and report repeated median plus worst/p95. Define thresholds before tuning. |

## Verified findings and required engineering contracts

1. **Course model boundary (P1).** `Packages/Domain/Sources/Domain/Models/TrackPoint.swift` has nonoptional `altitude: Double`, so it cannot distinguish missing elevation from valid elevation. The new core needs optional raw elevation and an explicit processed-profile state/source. Preserve old Domain types for dormant Strava paths until migration is proven.
2. **Pure core boundary (P1).** `Packages/Platform/Sources/Platform/Geometry/RouteMapGeometry.swift` imports MapKit; `TerrainElevationLoader.swift` imports MapKit, is `@MainActor`, and fetches directly. Keep parsing, analysis, simplification, and engine-independent buffers free of UI, network, and rendering frameworks. Put tile fetching, persistent storage, and scene construction behind narrow adapters. `TerrainHeightGrid`, terrarium decoding, and surface math are candidates for reuse after dependency checks.
3. **Elevation correctness (P1).** `Packages/Domain/Sources/Domain/Services/ElevationAnalyzer.swift` sums raw positive changes. It cannot be the new gain algorithm; compare its behavior only as a legacy reference. One versioned processed profile must drive gain, gradients, climb detection, chart, and cursor positions. Preserve original GPX bytes for cache invalidation.
4. **Route/terrain alignment (P1, resolved by D4).** Specify one coordinate and visual height-lookup contract for route, terrain, marker, climb colors, camera focus, and AR. Test the approved flat-base to DEM settle, GPX/DEM disagreement, missing elevation, tile arrival, cancellation, retained selection/camera, and z-fighting. GPX analysis does not change with rendered height.
5. **M2/M4 dependency (P1, resolved by D5).** Build terrain acquisition, decoding, persistent storage, interpolation and D4 transition in M2. M4 depends on those primitives for prefetch/offline policy; M2's completion must not depend on M4.
6. **Rendering and lifecycle (P2).** Build a fixed number of batched meshes from prepared buffers, not a node per segment. Present AR full screen and pause the course scene while AR owns the GPU. The placement indicator should update one long-lived object from ARKit frames; `ARRouteCameraCoordinator.swift` currently uses a repeating `Timer` at line 96. Cancel loaders, tasks, observers, and sessions on exit.
7. **Persistent terrain and offline contract (P2).** `TerrainElevationLoader.swift` fetches public Terrarium tiles from `s3.amazonaws.com/elevation-tiles-prod`; availability, terms and attribution need verification. D5/D8 require validated persistent, non-purgeable tiles for saved courses, ownership tracking and recovery from interrupted downloads. URL response caching alone is insufficient. Capped, nonblocking post-import prefetch is now approved; an offline route-only state remains valid until the full required set is persisted.
8. **Migration safety (P1).** The current main checkout has substantial uncommitted changes and two worktrees. The `strava-login-onboarding` worktree overlaps main in app/auth/broker/config files. Before any future M0 commands, inventory tracked, staged, untracked, and ignored files separately in each worktree; preserve independent copies and decide overlap file by file. Do not merge, clean, reset, stash, branch, tag, or commit as part of this review.

## Independent reviewer findings and disposition

The second reviewer agreed on the missing-elevation model, route/terrain height conflict, and M2/M4 dependency. The user has now explicitly resolved its previously disputed proposals:

| Proposal | Review disposition |
|---|---|
| Renderer spike before M2 | Approved by D6, after M1 buffers. Select through physical-device comparison and ADR; remove M7 spike. |
| Flat route and surface height lookup | Approved by D4, with an approximately 0.5-second controlled settle and GPX statistics unchanged. |
| Single regular grid | Approved by D7 with aspect-aware dimensions and ~65k initial budget. Long narrow/200 km coverage remains a measurement risk. |
| Move tile source, decode and disk cache into M2 | Approved by D5; M4 is policy and offline behavior. |
| Test DEM-only courses | Approved by D11 with elevation-less GPX variants, provenance and source-aware tolerances; blocked if DEM unavailable. |
| Premark corpus and hold out four files | Approved by D11: 6 development, 4 held-out; metrics and thresholds fixed before tuning. |
| Prefetch and retain saved-course tiles | D8 approves capped, nonblocking post-import prefetch and non-purgeable saved-course terrain. Import itself cannot wait. |
| Generate hillshade and contours | Approved by D9; slope tint is excluded. Neutral flat base remains the no-DEM fallback. |
| Align targets and revise memory test | Approved by D10/D11 in M1 and acceptance respectively; simulator/device evidence must remain separate. |

## Superseded design requirements

| Original approved design | Approved review amendment |
|---|---|
| SceneKit is the MVP renderer; M7 is a post-MVP RealityKit spike. | D6 moves the comparative spike to the M1–M2 gate. M2 uses the measured winner; M7's renderer task is removed. |
| M2 has a corridor mesh with seam stitching, while M4 first supplies terrain tiles/cache. | D5 puts the minimum tile pipeline in M2; D7 selects a regular padded grid without corridor seams. |
| Terrain appears with “no visible jump” and neutral shading. | D4 permits a controlled 0.5-second settle; D9 adds DEM hillshade and contours. Neutral base is retained when DEM is absent. |
| No bulk import download; fetch on first online open; LRU cache can evict course tiles. | D8 allows capped asynchronous post-import prefetch and keeps tiles required by saved courses. Offline-ready requires complete validated persistence. |
| M3 hides old journeys behind flags. | D3 removes old public screens/permissions while retaining appropriate data-layer code and tests. |
| Section 8 uses a rigid 5 MB memory rule and simple corpus tally. | D11 substitutes leak/growth measurements, held-out and DEM fallback protocols, and full action-to-usable import timing. |
| iOS 18 target is stated while actual declarations differ. | D10 aligns declarations in M1, with explicit simulator/device evidence split; M0 does not change settings. |

## Milestone gates and sequencing

| Milestone | Engineering completion gate / unresolved dependency |
|---|---|
| M0 — preserve | Future work only: inventory tracked/staged/untracked/ignored files in both worktrees, screen secrets/generated files, make D2's separate snapshot branches/unique annotated tags, compare overlaps without automatic merging, choose baseline explicitly, and record a buildable recovery point/device baseline. Do **not** change deployment settings. **Not started.** |
| M1 — core | Pure Swift GPX/elevation/detection/model and renderer-independent buffers with deterministic fixtures and versioned analysis. Premark/commit 10-file corpus intervals before tuning; split 6 development/4 held-out and define coverage/false-positive/tolerance thresholds. Test elevation-less DEM variants and full-resolution distance mapping. Align project/app/UI-test/package targets to iOS 18 and verify simulator runtime. |
| Renderer gate — after M1, before M2 | D6's comparable SceneKit/RealityKit 15k-point 3D and tabletop AR experiments on iPhone 12. Measure FPS/frame time, memory, camera, placement, gestures and complexity; verify iOS 18 API availability; record production choice in an ADR. |
| M2 — terrain, geometry and chosen renderer | Provider abstraction with configurable URL/fallback, async fetch, off-main decode, validated persistent non-purgeable storage, height-grid interpolation, regular padded grid (~65k initial vertices, aspect-aware), batched adapter, D4 height lookup/settle, off-main DEM hillshade/contours, independent fixtures/tests. Measure long narrow ~200 km courses and benchmark against M0. Terrain networking stays separate from rendering. |
| M3 — app shell | Existing target: GPX import/share, recent library, three-state panel, linked profile/climbs/camera. Replace account onboarding and remove old public screens/entitlements/permissions/config and legacy flags per D3 after D2 preservation. Test multi-track choice, pending state, panel and marker alignment. |
| M4 — terrain policy/offline | Capped, nonblocking post-import prefetch (prefer Wi-Fi), explicit large-download action, ownership-aware retention, limited-space/interruption/network recovery, validated offline-ready state, once-only pending reanalysis, cached/never-ready/no-elevation offline matrix and user-facing messages. Depends on M2 acquisition/storage. |
| M5 — AR | One-tap placement, bounded pinch/rotate/raycast drag, reposition and poor-tracking guidance; full-screen GPU ownership, frame-driven placement indicator and lifecycle cleanup. Use D6-selected renderer with same prepared buffers; test device placement and repeated cycles. |
| M6 — acceptance | iOS 18 simulator functional/UI compatibility plus separate physical iPhone 12 performance/AR evidence. Report action-to-usable import latency (median and worst/p95), terrain timing separately, p50/p95 frame time, draw calls, peak/retained memory, hangs, thermal state, accessibility, landscape/small iPhone, held-out and DEM tests, 3–5 unassisted runner tasks, and zero-crash script. Record waivers explicitly. |
| M7 — no renderer spike | D6 removed the former post-MVP spike. No replacement M7 deliverable is approved; it is not an MVP gate. Future post-MVP work needs its own decision. |

## Open decisions and risks to carry forward

1. After future D2 snapshots, choose the migration baseline and reconcile overlapping `main`/onboarding files explicitly.
2. Specify provider configuration/fallback, terms and attribution, tile validation, required-tile manifest, shared ownership accounting and low-space behavior. Measure final cache and download limits; ~20 MB is the approved initial automatic cap.
3. Measure regular-grid dimensions, tile zoom, coverage, draw calls and texture budget for 200 km narrow courses. Set exact D4 transition easing and z-fighting checks without changing GPX statistics.
4. Define interval coverage and false-positive formulas, GPX/DEM tolerances, import-latency thresholds and memory-growth criteria **before tuning**. Finalize smoothing, ranking, Notable Sections and visual exaggeration from development corpus/device evidence.
5. Verify an iOS 18 simulator runtime and the iPhone 12's installed OS. Performance on a later OS does not prove physical iOS 18 compatibility.
6. Resolve the design's separate product questions as relevant: sample-course rights, units, GPX gaps/waypoints, orientation inset, trademark/name, satellite licensing and business model. These do not expand this MVP automatically.

**Engineering readiness:** All D1–D11 choices are approved. M0 and M1 can be prepared but have not begun. M2 depends on M1 buffers and D6's measured renderer ADR; M4 depends on M2 acquisition/storage. No physical-device benchmark or iOS 18 compatibility result was produced in this review. No further D1–D11 approval is required; the migration baseline and measured acceptance values remain to be established at their stated gates.
