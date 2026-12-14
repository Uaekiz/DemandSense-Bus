
# DemandSense Bus — Mobile Application

DemandSense Bus is a public transportation demand estimation application
based on user interactions. The application provides relative demand
information for bus lines and stops without claiming to measure actual
passenger counts or vehicle occupancy.

## Development Status

The Flutter mobile application supports both standalone mock mode and real
backend REST API integration.

Real API integration has been implemented and verified against API Contract
v0.5, including authentication, transit data, interaction events and relative
demand estimation.

## Features

- JWT-based authentication and secure session management
- Session restoration and logout
- Automatic session invalidation on authentication failures
- Bus line browsing and searching
- Turkish character-insensitive search
- Bus line and stop detail screens
- Relative demand indicators
- Stop viewing duration measurement
- Application lifecycle-aware duration tracking
- Bus line tracking interactions
- Automatic demand refresh after interaction events
- Line-based event scoring and cooldown behavior
- Standalone mock mode
- Real backend API mode
- Loading, empty state and error handling
- Network, timeout and rate-limit error handling
- Responsive layouts and basic accessibility support

## Technology Stack

- Flutter 3.50.1
- Dart 3.14.0
- Material UI
- Material Design 3
- HTTP-based REST API integration
- Flutter Secure Storage
- Constructor-based dependency injection
- Flutter unit, widget and API integration testing

The backend uses FastAPI, PostgreSQL, Redis and JWT authentication.

## Pilot Route

| Property | Value |
|---|---|
| Bus line | 19K |
| Route | Kampüs / Merkez |
| Number of stops | 5 |

The pilot route contains the following stops:

1. Esentepe Kampüs Son Durak
2. Mühendislik Fakültesi Durağı
3. Serdivan Belediyesi
4. Kent Meydanı
5. Sakarya Park

## Getting Started

### Prerequisites

- Flutter SDK
- Dart SDK
- Android SDK and an emulator or physical Android device for Android development
- A supported browser for Web development
- Visual Studio with the required C++ desktop development tools for Windows builds

Real API mode additionally requires a running DemandSense Bus backend,
PostgreSQL and Redis.

See the [Backend README](../backend/README.md) for backend setup instructions.

### Installation

From the repository root:

```bash
cd mobile
flutter pub get
flutter doctor
```

List available devices:

```bash
flutter devices
```

## Running the Application

### Mock Mode

Mock mode is enabled by default and does not require a running backend.

```bash
flutter run --dart-define=USE_MOCK=true
```

The mock implementation provides local authentication, transit data,
event scoring and demand estimation for development and demonstrations.

### Real API Mode

Before starting the mobile application:

1. Start PostgreSQL and Redis.
2. Configure the backend environment.
3. Apply database migrations and seed the required pilot data.
4. Start the FastAPI backend.
5. Verify that the backend health endpoint is available.

Follow the backend README for the corresponding setup commands.

For an Android emulator:

```bash
flutter run -d emulator-5554 --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

Replace the device ID if a different emulator is used.

For Web development:

```bash
flutter run -d chrome --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=http://localhost:8000/api/v1
```

For Windows:

```bash
flutter run -d windows --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
```

### API Configuration

| Parameter | Default | Description |
|---|---|---|
| USE_MOCK | true | Selects mock or real API services |
| API_BASE_URL | http://10.0.2.2:8000/api/v1 | Backend REST API base URL |

The HTTP request timeout is 15 seconds.

The Android emulator uses `10.0.2.2` to access the host computer.
Web and Windows development can use localhost or 127.0.0.1.

Android debug builds permit HTTP access to configured local development
addresses. Android release deployments should use an HTTPS backend URL.

The default emulator URL is intended for local development, not production.

### Demo Credentials

| Field | Value |
|---|---|
| Email | demo@demandsense.local |
| Password | Demo1234! |

These credentials are supported by mock authentication and by the seeded
backend demo account.

The backend account must exist before signing in through real API mode.
The credentials are intended only for development and demonstrations.

### Separate admin web entry point

From `mobile/`, resolve the committed dependencies with
`flutter pub get --enforce-lockfile`. The acceptance SDK was Flutter 3.50.1
with Dart 3.14.0. For a passenger session against the local backend:

```powershell
flutter run -d chrome -t lib/main.dart --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=http://localhost:8000/api/v1
```

For the admin web bundle:

```powershell
flutter build web --release -t lib/admin_main.dart
```

Use separate output directories when retaining both bundles. Serve the admin
bundle through a trusted web origin that proxies `/api/v1` to the opt-in
simulation API. With no `API_BASE_URL` override, the admin build uses the
page's origin plus `/api/v1`. Serve through HTTP on loopback or HTTPS for
shared deployment. Start with the
[backend runtime instructions](../backend/README.md#optional-isolated-admin-simulation-runtime).

The admin signs in with the API and checks the current role with
`GET /auth/me`. JWT storage is in memory. Sign-out and reload discard the
browser session, while an issued token remains subject to server-side
expiry. A browser reload cannot cancel a dispatched run. A 429 can start a
countdown from a valid `Retry-After` value. An unknown outcome requires
operator review before any fresh run. See the
[API contract](../docs/API_Contract.md#6-admin--test-endpoints-12).

## Project Structure

```text
mobile/
├── android/
├── web/
├── windows/
├── lib/
│   ├── core/
│   │   ├── config/
│   │   ├── network/
│   │   ├── storage/
│   │   ├── theme/
│   │   └── utils/
│   ├── models/
│   ├── screens/
│   │   ├── login/
│   │   ├── lines/
│   │   ├── line_detail/
│   │   ├── session/
│   │   └── stop_detail/
│   ├── services/
│   ├── widgets/
│   ├── app.dart
│   └── main.dart
├── test/
├── pubspec.yaml
└── README.md
```

## Service Architecture

The application separates its service interfaces from their implementations.

| Service | Mock implementation | Real implementation |
|---|---|---|
| Authentication | MockAuthService | RealAuthService |
| Transit | MockTransitService | RealTransitService |
| Events | MockEventService | RealEventService |
| Demand | MockDemandService | RealDemandService |

A centralized service factory selects the appropriate implementation
according to the USE_MOCK configuration.

Real services share a centralized HTTP API client and authentication
session management.

The UI does not directly depend on HTTP request implementations.

## Backend API Integration

The real API implementation follows API Contract v0.5.

| Method | Endpoint | Purpose |
|---|---|---|
| POST | /auth/login | Authenticate a user |
| GET | /auth/me | Retrieve the authenticated user |
| GET | /lines | Retrieve available bus lines |
| GET | /lines/{line_id} | Retrieve line details and ordered stops |
| POST | /events | Submit interaction events |
| GET | /lines/{line_id}/demand | Retrieve relative demand information |

All paths are relative to API_BASE_URL.

Protected endpoints use Bearer JWT authentication.

The application validates API responses and handles authentication,
validation, network, timeout, rate-limit and service availability errors.

Event requests are not automatically retried.

## Authentication and Session Management

Real API mode stores the access token through a secure token storage
abstraction.

The application restores existing sessions by validating stored tokens
against the backend.

Authentication failures invalidate the current session and return the
user to the sign-in flow.

Logout removes the locally stored access token. Backend token revocation
and refresh-token rotation are not part of the current API contract.

Mock mode uses an in-memory authentication session.

## Interaction Scoring and Cooldown

The application supports the following interaction types:

- STOP_VIEW
- LINE_TRACKING

The scoring rules follow the current line-based API contract:

| Interaction | Awarded points |
|---|---:|
| Stop view shorter than 3 seconds | 0 |
| First eligible stop view | 1 |
| Direct line tracking | 3 |
| Line tracking after an eligible stop view | 2 |
| Repeated interaction after the line cap is reached | 0 |

Each user can contribute up to three points per bus line during the
active cooldown period.

An eligible stop view establishes a one-point contribution. A subsequent
line tracking interaction can upgrade the contribution to three points.

Initial accepted interactions and accepted upgrades establish or refresh
the 15-minute cooldown period. Suppressed interactions do not extend it.

Short stop views are submitted but do not contribute demand points.

The backend is authoritative for event validation, timestamps, scoring,
cooldown enforcement and demand calculation in real API mode.

The mock implementation simulates the same interaction rules locally.

## Relative Demand Estimation

Demand is calculated using accepted interaction points within a rolling
15-minute window and the corresponding historical baseline.

The ratio is calculated as:

```text
current_score / baseline_score
```

| API category | Rule | Mobile label |
|---|---|---|
| QUIETER | Ratio below 0.8 | Normalden sakin |
| NORMAL | Ratio between 0.8 and 1.2, inclusive | Normal |
| BUSIER | Ratio above 1.2 | Normalden yoğun |
| INSUFFICIENT_DATA | Missing or zero baseline | Yetersiz referans verisi |

The backend determines the authoritative demand category.

The mobile application displays the returned category without recalculating
it from the rounded response ratio.

Demand information can be refreshed manually and is automatically requested
again after completed interaction events.

## Testing

Run static analysis:

```bash
flutter analyze
```

Check source formatting:

```bash
dart format --output=none --set-exit-if-changed lib test
```

Run all automated tests:

```bash
flutter test
```

Generate a coverage report:

```bash
flutter test --coverage
```

The coverage report is generated at:

```text
coverage/lcov.info
```

### Final Mobile Quality Report

Results verified on December 11, 2026:

| Metric | Result |
|---|---|
| Automated tests | 441/441 passed |
| Failed tests | 0 |
| Static analysis issues | 0 |
| Formatting check | 89 files, 0 changes |
| Reported line coverage | 94.70% |
| Covered executable lines | 1377/1454 |

The automated test suite covers:

- Data models and API response validation
- HTTP request construction and error handling
- Authentication and secure token storage abstractions
- Session restoration and invalidation
- Transit service integration
- Event submission and cooldown behavior
- Demand response handling
- Mock and real service composition
- Navigation and interaction flows
- Controlled HTTP integration scenarios
- Responsive layouts and accessibility behavior

### Real Backend Integration Verification

Real API integration was verified on an Android emulator against a local
FastAPI, PostgreSQL and Redis environment.

The verified scenarios include:

- Successful and unsuccessful sign-in
- Session restoration
- Real bus line and stop data
- Short stop views
- Eligible stop views
- Direct line tracking
- Stop-view-to-line-tracking upgrades
- Suppressed repeated interactions
- PostgreSQL event persistence
- Redis cooldown state
- All four demand categories
- Missing reference data handling
- Automatic demand refresh after a mobile interaction

A real mobile line tracking event increased the demand score from 12 to
15, changing the category from NORMAL to BUSIER.

The related backend regression run recorded 124 passed tests, seven skipped
tests and zero failures. The seven skipped tests required a standalone
redis-server executable unavailable in the Windows test environment.

## Building the Application

### Android Debug

```bash
flutter build apk --debug --dart-define=USE_MOCK=true
flutter build apk --debug --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

### Android Release

Mock mode:

```bash
flutter build apk --release --dart-define=USE_MOCK=true
```

Real API deployment:

```bash
flutter build apk --release --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=https://your-backend.example.com/api/v1
```

Replace the example HTTPS URL with the actual deployed backend address.

APK output directory:

```text
build/app/outputs/flutter-apk/
```

### Web Release

```bash
flutter build web --release --dart-define=USE_MOCK=true
flutter build web --release --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=http://localhost:8000/api/v1
```

Output directory:

```text
build/web/
```

Production Web deployments require an appropriate backend URL and compatible
HTTPS and CORS configuration.

### Windows Release

```bash
flutter build windows --release --dart-define=USE_MOCK=true
flutter build windows --release --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
```

Output directory:

```text
build/windows/x64/runner/Release/
```

### Final Build Verification

Results verified on December 11, 2026:

| Build target | Mock mode | Real API mode |
|---|---|---|
| Android Debug | Passed | Passed |
| Android Release | Passed | Passed |
| Web Release | Passed | Passed |
| Windows Release | Passed | Passed |

All eight build configurations completed successfully.

Android release APK sizes were approximately 46.2 MB in mock mode and
47.1 MB in real API mode.

Real API Android release compilation was verified independently of a
production HTTPS deployment.

Build success confirms compilation and packaging compatibility. It does
not imply complete runtime verification on every target platform.

## Current Scope and Limitations

- The application currently focuses on the seeded pilot route.
- The backend provides relative demand information rather than actual occupancy.
- The application does not provide live vehicle location tracking.
- Continuous user GPS tracking is not required.
- Real API mode requires an accessible backend.
- Production deployment requires appropriate HTTPS and environment configuration.
- Real backend runtime integration has been verified on Android.
- Web and Windows build compatibility has been verified.

## Disclaimer

DemandSense Bus estimates relative demand based on application interactions.
It does not provide actual passenger counts, real-time vehicle occupancy
or live vehicle location.

## Project Context

Developed as part of the Software Project Management course at Sakarya
University.
