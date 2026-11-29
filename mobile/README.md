# DemandSense Bus — Mobile Application

DemandSense Bus is a public transportation demand estimation application based on user interactions. The application provides relative demand information for bus lines and stops without claiming to measure actual passenger counts or vehicle occupancy.

## Development Status

The mobile application currently operates in mock mode. Its architecture is prepared for future integration with the backend REST API.

## Features

- User authentication and session management
- Bus line browsing and searching
- Turkish character-insensitive search
- Bus line and stop detail screens
- Relative demand indicators
- Stop viewing duration measurement
- Application lifecycle-aware duration tracking
- Bus line tracking interactions
- Mock event scoring and cooldown management
- Loading, empty state and error handling
- Responsive layouts and basic accessibility support

## Technology Stack

- Flutter
- Dart
- Material UI
- Material Design 3
- REST API-ready service architecture
- Constructor-based dependency injection
- Flutter unit and widget testing

## Pilot Route

| Property | Value |
|---|---|
| Bus line | 19K |
| Route | Kampüs / Merkez |
| Pilot stop | Mühendislik Fakültesi Durağı |

## Getting Started

### Prerequisites

The application was developed and tested using Flutter 3.50.1 and Dart 3.14.0.

For Android development, an Android SDK and an emulator or physical Android device are required.

### Installation

From the repository root:

```bash
cd mobile
flutter pub get
flutter doctor
```

### Running the Application

List available devices:

```bash
flutter devices
```

Run the application in mock mode:

```bash
flutter run --dart-define=USE_MOCK=true
```

Mock mode is enabled by default.

### Demo Credentials

| Field | Value |
|---|---|
| Email | demo@demandsense.local |
| Password | Demo1234! |

These credentials are used exclusively by the mock authentication service.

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
│   │   ├── theme/
│   │   └── utils/
│   ├── models/
│   ├── screens/
│   │   ├── login/
│   │   ├── lines/
│   │   ├── line_detail/
│   │   └── stop_detail/
│   ├── services/
│   ├── widgets/
│   ├── app.dart
│   └── main.dart
├── test/
├── pubspec.yaml
└── README.md
```

## Mock Demand Estimation

The mock implementation simulates the following project rules:

- A stop view lasting at least three seconds contributes one point.
- A bus line tracking interaction contributes three points.
- Repeated eligible interactions are subject to a 15-minute cooldown.
- Demand estimation uses a rolling 15-minute interaction window.
- Demand categories are determined by comparing current interaction scores with reference scores.

The supported demand categories are:

- Quieter than usual
- Normal
- Busier than usual
- Insufficient data

These rules are simulated locally for development and testing purposes. The backend will be responsible for authoritative event validation, scoring and demand calculation.

## Testing

Run static analysis:

```bash
flutter analyze
```

Run all automated tests:

```bash
flutter test
```

Generate a coverage report:

```bash
flutter test --coverage
```

### Mock Development Quality Report

Results recorded on November 29, 2026:

| Metric | Result |
|---|---|
| Automated tests | 199/199 passed |
| Static analysis issues | 0 |
| Reported line coverage | 94.90% |
| Covered executable lines | 967/1019 |
| Application Dart files | 38 |
| Test Dart files | 24 |

The test suite covers data models, authentication, session management, demand estimation, event scoring, cooldown behavior, navigation, search, responsive layouts and basic accessibility.

## Building the Application

### Android

```bash
flutter build apk --debug --dart-define=USE_MOCK=true
flutter build apk --release --dart-define=USE_MOCK=true
```

### Web

```bash
flutter build web --release --dart-define=USE_MOCK=true
```

### Windows

```bash
flutter build windows --release --dart-define=USE_MOCK=true
```

Android debug and release, Web release and Windows release builds were successfully verified during mock development.

## Backend Integration

The application uses separate service interfaces for authentication, transit data, events and demand information.

Mock implementations are provided through a centralized service factory. Real API implementations will be introduced during backend integration.

The default development API base URL is:

```text
http://10.0.2.2:8000/api/v1
```

Real API mode is not yet implemented.

## Disclaimer

DemandSense Bus estimates relative demand based on application interactions. It does not provide actual passenger counts, real-time vehicle occupancy or live vehicle location.

## Project Context

Developed as part of the Software Project Management course at Sakarya University.
