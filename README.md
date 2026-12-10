# RunScape AR

<p align="left">
  <img src="https://img.shields.io/badge/Swift-6-orange?logo=swift" alt="Swift 6">
  <img src="https://img.shields.io/badge/iOS-18%2B-black?logo=apple" alt="iOS 18+">
  <img src="https://img.shields.io/badge/ARKit-SceneKit-blue" alt="ARKit + SceneKit">
  <img src="https://img.shields.io/badge/Architecture-Clean%20Architecture-green" alt="Clean Architecture">
</p>

[![CI](https://github.com/aydgnme/RunScapeAR/actions/workflows/ci.yml/badge.svg)](https://github.com/aydgnme/RunScapeAR/actions/workflows/ci.yml)

RunScape AR is a native iOS application that transforms Strava routes into interactive 3D models and augmented reality experiences.

A route fetched from Strava is converted from geographic coordinates into local 3D geometry, normalized for tabletop visualization, rendered with RealityKit (3D preview) and SceneKit (AR), and placed on a real-world surface using ARKit with a selected horizontal surface, a measured placement area, and automatic fitting after confirmation.

## Demo

### Strava Routes

Browse routes loaded directly from the authenticated Strava account.

![Strava Routes](Docs/Screenshots/routes-list.png)

### Interactive 3D Route

Routes are converted from geographic coordinates into normalized local 3D geometry and rendered with RealityKit.

![3D Route Preview](Docs/Screenshots/route-3d-preview.png)

### Augmented Reality

The same route geometry can be placed on a detected real-world horizontal surface using ARKit.

![AR Route Placement](Docs/Screenshots/ar-route-placement.png)

MVP scope and first-use flow: [Docs/MVP.md](Docs/MVP.md).

## Features

- Strava OAuth authentication
- Secure Keychain token storage with automatic refresh
- Strava route and activity integration
- Route and activity stream decoding
- Route elevation statistics (ascent, descent, gradient, altitude range)
- Interactive 3D route preview with orbit and zoom
- Augmented Reality surface measurement: select a floor or tabletop, mark three points, and fit the route inside the reviewed area
- ARCoachingOverlayView onboarding
- Surface detection state machine with visual indicator
- Elevation-aware route geometry
- Clean Architecture with Swift Package Manager modularization
- Unit and opt-in integration tests
- GitHub Actions CI
- SwiftLint and SwiftFormat quality gates

## Tech Stack

- Swift 6
- SwiftUI
- ARKit
- SceneKit (AR rendering)
- RealityKit (3D preview)
- Observation
- URLSession
- Swift Package Manager
- Swift Testing
- SwiftLint
- SwiftFormat

## Architecture

RunScape AR follows a modular Clean Architecture approach.

```mermaid
flowchart TD
    App[RunScapeAR App]

    RoutesView[RoutesView]
    RoutesVM[RoutesViewModel]
    DetailVM[RouteDetailViewModel]

    GetRoutes[GetRoutesUseCase]
    GetRoute[GetRouteUseCase]

    Repository[RouteRepository]
    StravaRepo[StravaRouteRepository]
    StravaClient[StravaClient]
    StravaAPI[Strava API]

    SceneBuilder[RouteSceneBuilder]
    SCNBuilder[SceneKitRouteSceneBuilder]
    Projector[TrackPointProjector]
    Normalizer[RouteNormalizer]
    Segments[RouteSegmentBuilder]
    RealityKit[RealityKitRouteFactory]
    SceneKit[SceneKitRouteFactory]
    Fitter[SurfaceFitter]

    App --> RoutesView
    RoutesView --> RoutesVM
    RoutesView --> DetailVM

    RoutesVM --> GetRoutes
    DetailVM --> GetRoute

    GetRoutes --> Repository
    GetRoute --> Repository
    Repository --> StravaRepo
    StravaRepo --> StravaClient
    StravaClient --> StravaAPI

    DetailVM --> SceneBuilder
    DetailVM --> SCNBuilder
    SceneBuilder --> Projector
    SCNBuilder --> Projector
    Projector --> Normalizer
    Normalizer --> Segments
    Segments --> RealityKit
    Segments --> SceneKit
    SCNBuilder --> Fitter
```

```text
RunScapeAR/
├── Apps/
│   └── RunScapeAR/
│
├── Packages/
│   ├── Domain/
│   ├── DataLayer/
│   └── Platform/
│
├── Scripts/
├── .swiftformat
└── .swiftlint.yml
```

### Domain

Contains platform-independent business models, repository contracts and use cases.

Examples:

- `Route`
- `RouteSummary`
- `Activity`
- `ActivitySummary`
- `TrackPoint`
- `GetRoutesUseCase`
- `GetRouteUseCase`

### DataLayer

Responsible for external data access.

```text
Strava API
    ↓
DTO
    ↓
Mapper
    ↓
Repository
    ↓
Domain
```

Includes:

- HTTP client abstraction
- Strava API client
- Route and activity DTOs
- Stream decoding
- Repository implementations
- Unit and integration tests

### Platform

Contains Apple platform-specific functionality.

```text
TrackPoint[]
    ↓
TrackPointProjector
    ↓
LocalPoint3D[]
    ↓
RouteNormalizer
    ↓
RouteSegmentBuilder
    ↓
RealityKitRouteFactory → Entity (3D preview)
SceneKitRouteFactory   → SCNNode (AR)
    ↓
TabletopArea + SurfaceFitter (fit route to the confirmed tabletop rectangle)
```

Responsibilities include:

- Geographic coordinate projection
- Route normalization
- 3D geometry generation
- RealityKit rendering (3D preview)
- SceneKit rendering (AR placement)
- Surface fitting and auto-scaling
- AR route scene construction

## 3D Route Pipeline

```mermaid
flowchart LR
    A[Strava Streams] --> B[TrackPoint]
    B --> C[TrackPointProjector]
    C --> D[LocalPoint3D]
    D --> E[RouteNormalizer]
    E --> F[RouteSegmentBuilder]
    F --> G[RouteSegment]
    G --> H[RealityKitRouteFactory]
    G --> S[SceneKitRouteFactory]
    H --> I[RealityKit Entity]
    S --> N[SCNNode]
    I --> J[3D Preview]
    N --> K[AR Placement]
    K --> SF[SurfaceFitter]
```

## Application Flow

```text
Strava
  ↓
Routes
  ↓
Route Detail
  ↓
Interactive 3D Preview
  ↓
View in AR
  ↓
ARCoachingOverlay + Surface Detection
  ↓
Mark three tabletop points
  ↓
Review dimensions and confirm the outlined area
  ↓
Fit route bounds to the area with margins and a height limit
  ↓
Tap Place route inside area
  ↓
Stable SceneKit Route on Surface
```

## Development Setup

### Requirements

- macOS
- Xcode
- iOS 18+
- Swift 6
- Homebrew

Install development tools:

```bash
brew install swiftlint swiftformat
```

### Code Quality

Format:

```bash
./Scripts/format.sh
```

Check formatting:

```bash
./Scripts/check-format.sh
```

Lint:

```bash
./Scripts/lint.sh
```

## Tests

Each package can be tested independently.

Library connection-state regression tests compile the app's actual view-model sources:

```bash
swift test
```

They cover disconnect/reconnect during an in-flight load and late responses after cancellation. They also cover Health permission behavior and activity detail error/source mapping.

Run the iOS screen tests on an available simulator:

```bash
./Scripts/test-ui.sh
```

Set `TEST_DEVICE_ID` to select a specific simulator. Result bundles are saved under `TestResults/`.



```bash
cd Packages/Domain
swift test

cd ../DataLayer
swift test

cd ../Platform
swift test
```

Strava integration tests are disabled by default so the standard test suite remains deterministic.

To enable them:

```bash
RUN_STRAVA_INTEGRATION_TESTS=1 swift test
```

A valid `STRAVA_ACCESS_TOKEN` must also be provided through the local environment.

## Strava Configuration

RunScape AR authenticates with Strava using OAuth 2.0. Tokens are stored securely in the iOS Keychain and refreshed automatically when expired.

The `client_secret` never leaves the server. The iOS app talks to a lightweight OAuth broker that holds the secret and forwards token requests to Strava.

```text
iPhone App                 OAuth Broker              Strava API
    │                          │                         │
    ├── POST /token ──────────►│                         │
    │   { client_id, code }    ├── + client_secret ─────►│
    │                          │◄── token ───────────────┤
    │◄── token ────────────────┤                         │
    │                          │                         │
    ├── POST /refresh ────────►│                         │
    │   { client_id,           ├── + client_secret ─────►│
    │     refresh_token }      │◄── token ───────────────┤
    │◄── token ────────────────┤                         │
```

### OAuth Broker

The broker lives in `Backend/oauth-broker/`. It is a zero-dependency Node.js server.

Put your Client Secret into `Backend/oauth-broker/.env` (gitignored, see `.env.example`):

```text
STRAVA_CLIENT_SECRET=your-40-character-client-secret
```

Then start the broker:

```bash
cd Backend/oauth-broker
npm start
```

The broker runs on port 3000 by default (override with `PORT`).

### OAuth Setup

Register a Strava API application at [strava.com/settings/api](https://www.strava.com/settings/api) and configure:

- **Authorization Callback Domain**: `localhost`

The app redirects to `runscapear://localhost/callback`.

Set the following build settings on the RunScapeAR target (Build Settings → User-Defined). They are written into `Info.plist`, so they also apply when the app is launched from the home screen:

```text
STRAVA_CLIENT_ID        # your Strava application's Client ID
OAUTH_BROKER_URL        # default: http://localhost:3000
```

On a physical iPhone, `localhost` is the phone itself: point `OAUTH_BROKER_URL` at your Mac's Bonjour name (for example `http://Your-Mac.local:3000`) or a deployed broker. The phone must be on the same Wi-Fi network and allow Local Network access.

### Security

The `client_secret` is held only by the OAuth broker and is never embedded in the iOS binary.

Do not commit:

- Access tokens
- Refresh tokens
- Client secrets
- OAuth authorization codes

## AR Testing

The non-AR 3D route preview can be tested in the iOS Simulator.

Actual AR features such as plane detection and route placement require a physical ARKit-compatible iPhone.

## Current Status

Implemented:

- [x] Domain layer
- [x] Strava networking
- [x] Route repositories
- [x] Activity repositories
- [x] Route and activity stream parsing
- [x] Interactive 3D route preview
- [x] AR route placement (SceneKit + ARSCNView)
- [x] AR route reposition
- [x] AR surface detection, three-point tabletop measurement, and explicit placement confirmation
- [x] Area-constrained uniform scaling, height limit, and pinch capped at the fitted size
- [x] ARCoachingOverlayView onboarding
- [x] AR session lifecycle management (background/foreground)
- [x] Route elevation statistics
- [x] Route detail UI with statistics
- [x] Strava OAuth login
- [x] Keychain token storage
- [x] Automatic token refresh
- [x] User-facing error messages with retry
- [x] GitHub Actions CI
- [x] SwiftLint / SwiftFormat
- [x] Unit test suite
- [x] Opt-in Strava integration tests
- [x] Server-side OAuth broker (client_secret off device)

Planned:

- [ ] Activity list and detail UI
- [ ] Route gradient visualization (color-coded segments)
- [ ] MapKit route visualization
- [ ] Activity replay

## Security

Secrets and credentials must remain outside source control.

Local Xcode and SwiftPM metadata containing environment variables should remain ignored by Git.

## License

License information will be added before public release.
