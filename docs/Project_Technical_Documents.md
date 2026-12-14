# DemandSense Bus — Project Technical Documents

**Course:** SWE 305 – Software Project Management  
**Institution:** Sakarya University  
**Instructor:** Beyza Eken  
**Project Title:** DemandSense Bus — Intent-Based Public Transport Demand Estimation  
**Document Version:** 0.1 (Draft for Technical Progress Meeting)  
**Document Date:** November 29, 2026  
**Status:** Draft — SRS & Document Baseline Complete; Design & Test Sections In Progress  

---

## Revision History

| Version | Date | Author(s) | Description of Changes |
|---|---|---|---|
| 0.1 | 2026-11-29 | Umut Arda Ekiz | Initial document structure, standards, user types, and complete SRS (FR/NFR) baseline. Assigned Design and Test sections to team members. |
| 0.2 | TBD | All Team Members | Added Use Case, Architecture, Database, Class, Sequence diagrams, UI mockups, and Test Plan draft for the Dec 1 progress meeting. |
| 1.0 | TBD | Umut Arda Ekiz & Muhammet Ali Damgacı | Final review, traceability verification, and formatting for Dec 4 submission. |

---

## 1. Introduction

### 1.1 Brief Project Definition
**DemandSense Bus** is a mobile application prototype designed to estimate relative public transportation demand before passengers board, without relying on physical on-board sensors or vehicle counting hardware. Instead, the system collects authenticated mobile application interaction signals—such as stop view duration and direct bus line tracking—applies weighted scoring and anti-spam cooldown filtering, and compares aggregated activity against historical reference values for the same bus line and 15-minute time period. Users receive a relative demand category (*Quieter Than Usual*, *Normal*, *Busier Than Usual*, or *Insufficient Reference Data*).

The system represents estimated digital travel interest relative to typical historical activity; it does **not** measure exact passenger counts or validated physical vehicle occupancy percentages.

### 1.2 Document Purpose
This document consolidates the core technical specifications of the DemandSense Bus prototype across three main areas:
1. **Software Requirements Specification (SRS):** Defines user types, functional and non-functional requirements, and system use cases.
2. **Software Design:** Documents high-level system architecture, database schema, class structure, sequence flows, and UI mockups.
3. **Software Test:** Establishes the testing strategy, tools, scope, defect management process, unit/system test cases, and requirements-to-test traceability matrix.

It serves as the shared technical reference for implementation, verification, and course evaluation.

### 1.3 Team Members, Roles, and Structure
The project follows an iterative Agile/Kanban delivery model coordinated by the Project Manager across six functional engineering roles:

| Member | Code | Project Role | Primary Technical & Document Ownership |
|---|---|---|---|
| **Umut Arda Ekiz** | UE | Project Manager | Coordination, scope approval, SRS (FR/NFR), document integration, final demo |
| **Faruk Turnalı** | FT | Mobile Development | Flutter screens, API integration, Overall Use Case Diagram, Mobile UI Mockups |
| **Ali Caner Sezer** | AS | Auth & Backend Integration | JWT auth, ingestion/demand APIs, System Architecture, Sequence Diagrams |
| **Ahmet Hilmi Güler** | HG | Database & API Design | PostgreSQL schema, contracts, access tests, Database Design, Class Diagram |
| **Hüseyin Yılmaz** | HY | Scoring & Baseline Logic | Weighted scoring, Redis cooldown, baseline logic, Core Use Cases, Unit Tests |
| **Yusuf Büyüktaş** | YB | Simulation & System Testing | 20-user synthetic generator, E2E/boundary tests, Test Strategy, System Tests, RTM |
| **Muhammet Ali Damgacı** | MD | Test Panel & Documentation | Admin/test panel, setup guide, Defect Tracking Strategy, Admin Mockup & Final Polish |

### 1.4 Definitions, Acronyms, and Notations

| Term / Acronym | Definition |
|---|---|
| **AC** | Acceptance Criterion (AC1–AC7 defined in `Scope_and_Acceptance_Criteria.md`) |
| **API** | Application Programming Interface (RESTful HTTP JSON endpoints via FastAPI) |
| **Baseline** | Historical mean demand score for a specific bus line during a matching 15-minute time period |
| **Cooldown** | 900-second (15-minute) suppression window per `(user, target_type, target_id)` preventing repeated score inflation |
| **Demand Ratio** | `Current 15-Minute Activity Score / Historical Baseline Score` |
| **Dwell Time** | Continuous duration (in seconds) that a user views a specific bus stop screen |
| **FR / NFR** | Functional Requirement / Non-Functional Requirement |
| **JWT** | JSON Web Token used for stateless authenticated user sessions |
| **Pilot Dataset** | Approved shared demo route: Line `19K - Kampüs / Merkez` and Stop `Mühendislik Fakültesi Durağı` |
| **RTM** | Requirements Traceability Matrix |
| **SRS** | Software Requirements Specification |
| **UC** | Use Case |
| **UML** | Unified Modeling Language (used for Use Case, Class, and Sequence diagrams) |

### 1.5 References, Assumptions, and Constraints

**References:**
1. *DemandSense Bus Project Charter* (`docs/DemandSense_Project_Charter.pdf`, October 12, 2026)
2. *DemandSense Bus Project Plan* (`docs/DemandSense_Project_Plan_EN.docx`, November 1, 2026)
3. *DemandSense Bus Scope and Acceptance Criteria v1.0* (`docs/Scope_and_Acceptance_Criteria.md`, November 29, 2026)
4. *SWE 305 Project Technical Documents Specification* (Instructor: Beyza Eken)

**Assumptions:**
- Team members have access to local development machines, GitHub, a mobile emulator/device, PostgreSQL, and Redis.
- Pilot bus lines, stops, and historical baseline activity can be represented through repeatable synthetic datasets.
- Mobile app interactions provide useful—though imperfect—proxy signals of boarding intent for prototype validation.

**Constraints:**
- Delivery is constrained to an 8-week academic timeline, a 7-student team, and a 0–1,500 TRY cash budget.
- No live municipal API feeds, vehicle telemetry, or on-board physical hardware sensors are integrated.
- The prototype is limited to pilot routes/stops (anchored by Line `19K - Kampüs / Merkez` and Stop `Mühendislik Fakültesi Durağı`) and demonstrated in a local environment.
- App-based sampling introduces demographic bias (e.g., lower smartphone usage among elderly passengers), which is documented as a known limitation.

---

## 2. Software Requirements Specification (SRS)

### 2.1 User Types

| User Type | Description | Primary Capabilities |
|---|---|---|
| **Standard Commuter (Authenticated Passenger)** | Everyday public transport passenger using the Flutter mobile application. | Sign in with account credentials; browse pilot bus lines and stops; view stop details (generating dwell-time signals); open direct line tracking; view relative demand indicators. |
| **Administrator / Tester** | Authorized project evaluator or team member accessing the protected admin/test panel. | Authenticate with elevated/authorized credentials; seed or reset pilot and historical baseline data; trigger synthetic multi-user (e.g., 20-user) simulation scenarios; inspect calculated scores, cooldown states, and demand categories. |
| **Unauthenticated Visitor** | Any client without a valid JWT access token. | Can only access the authentication (sign-in) endpoint; strictly rejected from browsing protected resources, submitting events, or accessing the test panel. |

### 2.2 Functional Requirements

#### Authentication & Access Control
- **FR-01 (User Sign-In):** The system shall authenticate users via credentials and issue a signed JWT access token upon successful verification against hashed passwords stored in PostgreSQL.
- **FR-02 (Session Validation):** The backend shall validate the JWT access token on every protected endpoint and derive the acting user identity exclusively from the verified token (never trusting client-supplied user IDs).
- **FR-03 (Unauthorized Rejection):** The system shall reject any request to protected user or admin endpoints that lacks a valid, non-expired token with an appropriate HTTP error status (`401 Unauthorized` / `403 Forbidden`).

#### Pilot Transit Browsing
- **FR-04 (List Pilot Bus Lines):** The system shall allow authenticated users to retrieve and view the list of configured pilot bus lines (including `19K - Kampüs / Merkez`).
- **FR-05 (View Line & Stop Details):** The system shall allow authenticated users to select a bus line, view its associated bus stops (including `Mühendislik Fakültesi Durağı`), and open an individual stop detail screen.
- **FR-06 (UI State Handling):** The mobile client shall display clear loading, empty-state, and network/error messages whenever backend data is unavailable or loading.

#### Interaction Tracking & Weighted Scoring
- **FR-07 (Stop View Dwell Measurement):** The mobile client shall measure the duration a user views a stop detail screen and submit a stop-view interaction event containing the selected `line_id`, `stop_id`, `event_type`, and observed `dwell_seconds`.
- **FR-08 (Direct Line Tracking Event):** The mobile client shall submit a direct line-tracking interaction event when a user explicitly opens live tracking for a selected bus line.
- **FR-09 (Server-Side Validation & Timestamping):** The backend shall validate all incoming event payload fields and assign the authoritative event timestamp on the server side.
- **FR-10 (Weighted Scoring Rules):** The scoring engine shall assign:
  - `0` points for a stop view lasting strictly less than `3.0` seconds (e.g., `2.9s`),
  - `+1` point for a stop view lasting `>= 3.0` seconds,
  - `+3` points for direct line tracking.
- **FR-11 (Shared-Stop Attribution):** Every stop-view event shall be attributed strictly to the selected `line_id` so shared bus stops do not inflate scores for unrelated lines.

#### Anti-Spam Cooldown & Aggregation
- **FR-12 (Atomic 15-Minute Cooldown):** The system shall enforce a 900-second cooldown using an atomic Redis operation keyed by `(user_id, target_type, target_id)`. Only the first eligible event within 900 seconds shall be counted; different event types targeting the same entity share the cooldown.
- **FR-13 (Cooldown Expiry & Concurrency Safety):** Duplicate events submitted before 900 seconds—including concurrent duplicate requests—shall not increase the score. A new eligible event submitted at `>= 900` seconds shall be accepted.
- **FR-14 (Rolling Window Aggregation):** The system shall aggregate all accepted interaction scores for a given bus line over a rolling 15-minute window.

#### Baseline Comparison & Relative Demand Output
- **FR-15 (Historical Baseline Lookup):** The system shall retrieve the historical mean activity score for the requested bus line and matching 15-minute time period from PostgreSQL.
- **FR-16 (Relative Demand Classification):** When a positive historical baseline exists, the system shall compute `Demand Ratio = Current Score / Historical Baseline` and classify demand as:
  - `< 0.80`: **Quieter Than Usual**
  - `0.80 <= ratio <= 1.20`: **Normal**
  - `> 1.20`: **Busier Than Usual**
- **FR-17 (Missing / Zero Baseline Fallback):** If the historical baseline is missing or equals `0`, the system shall avoid division by zero and return **Insufficient Reference Data**.
- **FR-18 (Display Relative Demand):** The mobile app shall query the demand results API and display the current relative demand category and supporting indicator clearly on the line/stop detail screen.

#### Synthetic Simulation & Test Panel
- **FR-19 (Repeatable Seeding & Synthetic Users):** The system shall support seeding pilot lines, stops, historical baselines, and at least 20 distinct synthetic users in a clean local database.
- **FR-20 (Protected Admin/Test Panel):** The system shall provide an authenticated admin/test interface allowing authorized testers to trigger multi-user interaction scenarios and inspect pre- and post-scenario demand scores and categories.

### 2.3 Non-Functional Requirements

- **NFR-01 (Security — Password & Token Protection):** Passwords shall be stored using a strong one-way hashing algorithm (e.g., bcrypt/argon2), and all session tokens shall be cryptographically signed JWTs with bounded expiration.
- **NFR-02 (Abuse Prevention — Rate Limiting):** Protected API endpoints shall enforce configurable request rate limits via Redis to prevent request flooding and denial-of-service abuse.
- **NFR-03 (Data Minimization & Privacy):** The prototype shall store only minimal user attributes required for authentication and event deduplication; no continuous GPS tracking or biometric/camera data shall be collected.
- **NFR-04 (Concurrency & Atomicity):** Cooldown verification and key creation shall execute atomically in Redis (e.g., `SET ... NX EX 900`) so simultaneous duplicate requests cannot bypass suppression.
- **NFR-05 (Reliability & Safe Failure):** If Redis cooldown control is unavailable, the system shall fail safely by rejecting or deferring scoring and returning an explicit error rather than silently recording unverified scores.
- **NFR-06 (Performance):** Under local prototype and 20-user synthetic simulation load, standard API endpoints (`GET` lines/demand, `POST` events) shall respond within `< 500 ms` on average.
- **NFR-07 (Reproducibility & Maintainability):** The entire backend, database schema, seed data, and mobile prototype shall be runnable in a clean local environment by following documented setup instructions in `README.md`.
- **NFR-08 (Usability & Clarity):** Demand indicators shall be labeled explicitly as relative app demand (not physical passenger counts) so users cannot misinterpret them as exact bus occupancy.

### 2.4 Overall Use Case Diagram

The overall UML Use Case Diagram illustrates the
interactions between the primary actors and the
DemandSense Bus system.

The Standard Commuter can authenticate, browse pilot
bus lines and stops, submit stop-view interactions,
open direct line tracking, and view relative demand
status.

The Admin / Tester can authenticate and execute
synthetic simulation scenarios through the protected
admin/test panel.

![Overall Use Case Diagram](diagrams/use_case_diagram.png)

*Figure 1. Overall UML Use Case Diagram of DemandSense Bus.*

All protected use cases require a valid authenticated
session. The use cases correspond to UC-01 through
UC-06 defined in Section 2.5.

### 2.5 Detailed Use Cases
> **[Assigned to: Hüseyin Yılmaz (`UC-01` to `UC-05`) & Muhammet Ali Damgacı (`UC-06`)]**  
> Complete each use case using the standardized format below (Actors, Pre-conditions, Post-conditions, Typical Flow, Alternative Flow, Exceptional Flow):
> - **UC-01:** User Authentication (Sign In) *(Mapped to FR-01, FR-02, FR-03)*
> - **UC-02:** Browse Pilot Bus Lines and Stops *(Mapped to FR-04, FR-05, FR-06)*
> - **UC-03:** Submit Stop View Event (Dwell Time >= 3s) *(Mapped to FR-07, FR-09, FR-10, FR-11, FR-12, FR-13)*
> - **UC-04:** Open Direct Line Tracking (+3 Event) *(Mapped to FR-08, FR-09, FR-10, FR-12, FR-13)*
> - **UC-05:** View Relative Demand Status *(Mapped to FR-14, FR-15, FR-16, FR-17, FR-18)*
> - **UC-06:** Execute Synthetic Simulation via Admin/Test Panel *(Mapped to FR-19, FR-20)*

#### UC-01 — User Authentication (Sign In)

*Mapped to FR-01, FR-02, FR-03.*

| Field | Details |
|---|---|
| **Actors** | Commuter |
| **Pre-conditions** | The user has a registered account and has opened the sign-in screen. |
| **Post-conditions** | After successful sign-in, the app has a signed access token and displays the line list. The API uses the verified token to identify the user on protected requests. |
| **Typical Flow of Events** | 1. The user enters their email and password. 2. The app submits `POST /auth/login`. 3. The API verifies the password against the stored hash and returns a signed JWT and the user profile. 4. The app opens the line list. |
| **Alternative Flow of Events** | **A1 — Existing session:** On app startup, the app sends `GET /auth/me` with the stored token. If the token is valid, the user continues to the line list. |
| **Exceptional Flow of Events** | **E1 — Incorrect email or password:** The API returns `401 INVALID_CREDENTIALS` and the app stays on the sign-in screen. **E2 — Missing, invalid, or expired token:** A protected endpoint returns the applicable `401` error and the app prompts the user to sign in. |

#### UC-02 — Browse Pilot Bus Lines and Stops

*Mapped to FR-04, FR-05, FR-06.*

| Field | Details |
|---|---|
| **Actors** | Signed-in commuter |
| **Pre-conditions** | The user has a valid session and has opened the line list. |
| **Post-conditions** | The app displays the selected line and its stops in route order. If the user selects a stop, the app displays its details. |
| **Typical Flow of Events** | 1. The app calls `GET /lines` and displays the pilot lines. 2. The user selects 19K (`line_id=1`). 3. The app calls `GET /lines/1` and displays the five stops in route order. 4. The user selects Mühendislik Fakültesi Durağı (`stop_id=101`) and the app opens the stop detail screen. |
| **Alternative Flow of Events** | **A1 — Request in progress:** The app displays a loading indicator. **A2 — Empty line list:** The app displays a message that no pilot lines are available. |
| **Exceptional Flow of Events** | **E1 — Unknown line:** The API returns `404 NOT_FOUND` and the app displays an error. **E2 — Network failure:** The app displays a connection error. **E3 — Expired session:** The API returns `401 TOKEN_EXPIRED` and the app prompts the user to sign in. |

#### UC-03 — Submit Stop View Event

*Mapped to FR-07, FR-09, FR-10, FR-11, FR-12, FR-13.*

| Field | Details |
|---|---|
| **Actors** | Signed-in commuter |
| **Pre-conditions** | The user has a valid session and has opened the details of 19K (`line_id=1`), which serves Mühendislik Fakültesi Durağı (`stop_id=101`). |
| **Post-conditions** | An accepted event is stored with 1 point and starts a 900-second cooldown. An ineligible event is stored with 0 points. A suppressed event creates no database record. |
| **Typical Flow of Events** | 1. The user opens the stop screen. 2. The app measures the viewing time and sends one `STOP_VIEW` event when the user leaves the screen. 3. The API validates the line and stop. 4. If the view lasts at least 3 seconds and the cooldown key is acquired, the API records the event as `ACCEPTED` and awards 1 point. |
| **Alternative Flow of Events** | **A1 — Under 3 seconds:** The API records `NOT_ELIGIBLE` with 0 points, returns an event ID, and skips cooldown. **A2 — Active cooldown:** The API returns `SUPPRESSED_COOLDOWN` with 0 points and a null event ID. The existing cooldown continues. |
| **Exceptional Flow of Events** | **E1 — Expired session:** `401 TOKEN_EXPIRED`. **E2 — Unknown line or stop:** `404 NOT_FOUND`. **E3 — Redis unavailable during cooldown acquisition:** `503 COOLDOWN_UNAVAILABLE`, with no points awarded. |

#### UC-04 — Open Direct Line Tracking (+3 Event)

*Mapped to FR-08, FR-09, FR-10, FR-12, FR-13.*

| Field | Details |
|---|---|
| **Actors** | Signed-in commuter |
| **Pre-conditions** | The user has a valid session and has selected a pilot bus line. |
| **Post-conditions** | An accepted event is stored with 3 points for the selected line and starts a 900-second cooldown. A suppressed event creates no database record and adds no points. |
| **Typical Flow of Events** | 1. The user opens tracking for 19K. 2. The app sends `POST /events` with `event_type=LINE_TRACKING` and `line_id=1`. 3. The API validates the event, identifies the user from the JWT, and assigns the server timestamp. 4. The API atomically acquires the cooldown key for the user and line. 5. The API records the event as `ACCEPTED` and returns 3 points. |
| **Alternative Flow of Events** | **A1 — Active cooldown:** The API returns `SUPPRESSED_COOLDOWN` with 0 points, a null event ID, and the remaining wait time. The existing cooldown continues. |
| **Exceptional Flow of Events** | **E1 — Expired session:** `401 TOKEN_EXPIRED`. **E2 — Unknown line:** `404 NOT_FOUND`. **E3 — Redis unavailable during cooldown acquisition:** `503 COOLDOWN_UNAVAILABLE`, with no points awarded. |

#### UC-05 — View Relative Demand Status

*Mapped to FR-14, FR-15, FR-16, FR-17, FR-18.*

| Field | Details |
|---|---|
| **Actors** | Signed-in commuter |
| **Pre-conditions** | The user has a valid session and has opened the detail screen for a pilot line or one of its stops. |
| **Post-conditions** | The app displays the relative demand category for the selected line and a disclaimer explaining that the estimate is based on in-app interest. |
| **Typical Flow of Events** | 1. The app requests `GET /lines/1/demand` for 19K. 2. The API sums points from `ACCEPTED` events for 19K over the last 15 minutes. 3. The API retrieves the historical baseline for the current 15-minute slot in `Europe/Istanbul`. 4. The API divides the current score by the positive baseline and returns `QUIETER` below 0.80, `NORMAL` from 0.80 through 1.20, or `BUSIER` above 1.20. 5. The app displays the returned category and disclaimer. |
| **Alternative Flow of Events** | **A1 — Missing or zero baseline:** The API returns `INSUFFICIENT_DATA` with a null ratio. The app displays the insufficient reference data message. |
| **Exceptional Flow of Events** | **E1 — Unknown line:** `404 NOT_FOUND`. **E2 — Expired session:** `401 TOKEN_EXPIRED`. **E3 — Network failure:** The app displays an error while loading the demand status. |
---


## 3. Software Design

### 3.1 High-Level System Architecture
> **[Prepared by: Ali Caner Sezer]**

![High-Level System Architecture](diagrams/system_architecture.png)

DemandSense Bus follows a three-layer client–server architecture that runs entirely in a local environment.

**Client layer.** The *Flutter mobile app* is used by standard commuters. It handles sign-in, lists the pilot lines, shows line and stop details, measures how long a stop screen stays open (dwell time), sends interaction events and displays the relative demand category. The *Admin/Test panel* is used by authorized testers to seed or reset data, run the 20-user synthetic scenario and inspect scores and categories. Both clients talk to the backend over HTTP with JSON bodies and send a JWT access token in the `Authorization: Bearer` header.

**Backend layer (Python / FastAPI, REST, `/api/v1`).** Every request first passes through a common *request pipeline* that verifies the JWT, derives the acting user only from the token (never from the request body), checks the role for admin endpoints, applies the rate limit and validates the payload. Requests are then handled by the service classes defined in the class diagram (Section 3.3):

| Class | Responsibility | Main endpoints |
|---|---|---|
| `AuthService` | Verifies credentials against bcrypt password hashes and issues signed JWTs | `POST /auth/login`, `GET /auth/me` |
| `TransitService` | Returns pilot lines and the ordered stops of a line | `GET /lines`, `GET /lines/{id}` |
| `EventService` | Validates interaction events, assigns the server-side timestamp and stores them | `POST /events` |
| `BaselineEvaluator` | Aggregates accepted scores for the last 15 minutes and returns the relative demand category | `GET /lines/{id}/demand` |
| Admin / Simulation | Seeds pilot data and baselines and runs synthetic scenarios (admin role only) | `/admin/*` |

`EventService` uses the `ScoringEngine` (+1 for a stop view of at least 3 seconds, +3 for direct line tracking, 0 otherwise) and the `CooldownManager` (one scored event per user and target every 900 seconds). `BaselineEvaluator` divides the current score by the historical baseline of the same line and 15-minute `slot_index` (0–95, calculated in Europe/Istanbul local time) and classifies the ratio as quieter (< 0.80), normal (0.80–1.20) or busier (> 1.20), or returns *insufficient reference data* when the baseline is missing or zero.

**Data layer.** *PostgreSQL* stores persistent data: users, bus lines, bus stops, the line–stop relation, interaction events and historical baselines. *Redis* stores short-lived control data: cooldown keys created atomically with `SET key 1 NX EX 900`, so concurrent duplicate requests cannot both be counted, and rate-limit counters. If Redis is unavailable, the backend rejects scoring with an explicit error instead of recording unverified scores (NFR-05). A *synthetic data generator* seeds the pilot line `19K – Kampüs / Merkez`, historical baselines and 20 synthetic users for repeatable tests.

### 3.2 Database Design
> **[Prepared by: Ahmet Hilmi Güler]**  

PostgreSQL schema implementation matches standard PostgreSQL conventions with explicit constraints (`PK`, `FK`, `UQ`, `nullable`). Database table and field names use the exact lowercase `snake_case` naming specified in current API/backend contracts. The database diagram below details the six core system entities and their respective associations:

- **users**: Holds authenticated user identities, standard commuters, and administrators/testers.
- **bus_lines**: Configures available pilot bus lines (including the core `19K - Kampüs / Merkez` line).
- **bus_stops**: Configures shared physical stop locations (including `Mühendislik Fakültesi Durağı`).
- **line_stops**: Associates stops with transit lines under specified sequence (stopping order) constraints.
- **interaction_events**: Chronicled user behaviors with weighted event status classification (`ACCEPTED`, `NOT_ELIGIBLE`).
- **historical_baselines**: Aggregated time-slice reference performance data for baseline calculations.

![3.2 Database Design ERD](diagrams/database_design.jpg)

### 3.3 Class Diagram
> **[Prepared by: Ahmet Hilmi Güler]**  
The class diagram maps the layered architectural components of the FastAPI and mobile backends. It outlines the logical objects (Model, Domain) and programmatic modules/services (Controllers, Evaluators, Managers) handling standard commuter operations, anti-spam protections, and administrative test execution:

- **Domain Model Layer**: Represents key PostgreSQL tables mapped to Python / API schemas (PascalCase: `User`, `BusLine`, `BusStop`, `LineStop`, `InteractionEvent`, `HistoricalBaseline`).
- **Service/Logic Layer**: Core server modules including `AuthService` (session processing), `TransitService` (line retrieval), `EventService` (activity tracking validation), `ScoringEngine` (point allocation rules), `CooldownManager` (suppression validation based on Redis), and `BaselineEvaluator` (demand scoring and comparison).

![3.3 Class Diagram UML](diagrams/class_diagram.jpg)

### 3.4 Sequence Diagrams
> **[Prepared by: Ali Caner Sezer]**

Endpoint names and payloads follow the API contract draft (`docs/API_Contract.md`).

#### 3.4.1 User Sign-In and JWT Verification (UC-01; FR-01, FR-02, FR-03)

![Sequence diagram: sign-in and JWT verification](diagrams/seq_signin.png)

The app sends the email and password to `POST /auth/login`. `AuthService.login()` loads the user from PostgreSQL and compares the password with the stored bcrypt hash. Invalid credentials return `401 INVALID_CREDENTIALS`. Valid credentials return a signed JWT containing the user ID (`sub`), role and expiry, which the app keeps in secure storage. On every later request the backend verifies the token signature and expiry and reads the user identity from the token; a missing, invalid or expired token returns `401` and the app goes back to the sign-in screen.

#### 3.4.2 Interaction Event Ingestion, Cooldown and Scoring (UC-03, UC-04; FR-07 – FR-13)

![Sequence diagram: event ingestion, cooldown and scoring](diagrams/seq_event_ingestion.png)

When the user leaves a stop screen, the app sends a `STOP_VIEW` event with the selected line, stop and measured dwell time (a `LINE_TRACKING` event carries only the line). The backend verifies the JWT and applies the per-user rate limit. `EventService.ingestEvent()` validates that the stop belongs to the line, assigns the server timestamp and asks `ScoringEngine.calculatePoints()` for the points. A stop view shorter than 3.0 seconds is stored with 0 points and does not start a cooldown (`NOT_ELIGIBLE`). For an eligible event `CooldownManager.setCooldown()` runs a single atomic `SET NX EX 900` in Redis, so checking and setting the cooldown cannot be split by a concurrent request: if the key already exists the event is suppressed (`SUPPRESSED_COOLDOWN`, 0 points, remaining seconds returned); if the key is created `EventService.saveEvent()` stores the event with its points (`ACCEPTED`). If Redis cannot be reached, the request fails with `503 COOLDOWN_UNAVAILABLE` and nothing is scored.

#### 3.4.3 Relative Demand Query and Historical Baseline Comparison (UC-05; FR-14 – FR-18)

![Sequence diagram: relative demand query](diagrams/seq_demand_query.png)

When the user opens the line detail, the app calls `GET /lines/{id}/demand`. `BaselineEvaluator.evaluateDemand()` sums the points of accepted events for that line in the last 15 minutes, calculates the current `slot_index` from Europe/Istanbul local time and loads the baseline score for the same line and slot from `historical_baselines`. If the baseline is missing or zero, the result is *Insufficient Reference Data* and no ratio is calculated. Otherwise `calculateRatio()` computes `current score / baseline`, which is classified with the 0.80 and 1.20 thresholds. The response contains the category, scores, ratio, time window and a disclaimer, and the app shows the category together with a note that it is not a passenger count (NFR-08).


### 3.5 User Interface Mockups

The following mobile user interface mockups are captured
directly from the implemented Flutter prototype running in
mock mode on an Android emulator.

The interface follows a consistent Material Design 3
approach, using a green-based color palette, readable
typography, card-based layouts, and clear navigation.

The mobile interface is presented in Turkish to support
the intended local commuter audience. All screenshots use
the approved pilot dataset defined in API Contract v0.2.

#### 3.5.1 Sign-In Screen

The sign-in screen provides email and password input
fields, password visibility control, and a sign-in button.

Users must authenticate before accessing protected
transit resources. The interface supports input validation,
loading states, and authentication error messages.

The demo mode notice informs users that the current
prototype operates with mock data.

<img src="mockups/01_sign_in.png" alt="Mobile Sign-In Screen" width="320">

*Mobile UI Figure 1. Sign-In Screen.*

**Related Use Case:** UC-01

**Related Requirements:** FR-01, FR-02, FR-03

#### 3.5.2 Pilot Bus Line List Screen

After successful authentication, the user is presented
with the available pilot bus lines.

The screen displays the authenticated user's name,
a searchable bus line list, refresh and sign-out controls.

Users can search for a bus line by its code or name.
Selecting the 19K - Kampüs / Merkez line opens the
corresponding line detail screen.

<img src="mockups/02_bus_line_list.png" alt="Pilot Bus Line List Screen" width="320">

*Mobile UI Figure 2. Pilot Bus Line List Screen.*

**Related Use Case:** UC-02

**Related Requirements:** FR-04, FR-05, FR-06

#### 3.5.3 Line Detail Screen

The line detail screen presents information about the
selected bus line, its current relative demand category,
a direct line tracking action, and its ordered stop list.

The approved 19K pilot route contains the following stops:

| Sequence | Stop ID | Stop Name |
|---|---|---|
| 1 | 100 | Esentepe Kampüs Son Durak |
| 2 | 101 | Mühendislik Fakültesi Durağı |
| 3 | 102 | Serdivan Belediyesi |
| 4 | 103 | Kent Meydanı |
| 5 | 104 | Sakarya Park |

The direct line tracking button generates a LINE_TRACKING
interaction. Eligible interactions contribute three points
according to the project scoring rules.

The demand indicator presents the relative activity
category rather than actual passenger counts or physical
vehicle occupancy.

The stop list is scrollable, allowing users to access
all five stops on smaller mobile screens.

<img src="mockups/03_line_detail.png" alt="Line Detail and Relative Demand" width="320">
<img src="mockups/03b_line_detail_scrolled.png" alt="Complete Pilot Stop List" width="320">

*Mobile UI Figure 3. Line Detail Screen and Complete Stop List.*

**Related Use Cases:** UC-02, UC-04, UC-05

**Related Requirements:** FR-05, FR-06, FR-08, FR-18, NFR-08

#### 3.5.4 Stop Detail Screen

The stop detail screen displays the selected bus stop,
its sequence on the route, the associated bus line, and
the current relative demand category of that line.

The primary pilot stop is Mühendislik Fakültesi Durağı
(stop ID 101), which is the second stop on line 19K.

The application measures the duration of the stop view
while the screen is active and pauses measurement when
the application moves to the background.

When the user leaves the stop detail screen, a STOP_VIEW
interaction containing the observed dwell duration is
submitted once. All measured durations are submitted,
including durations shorter than three seconds.

According to the scoring rules, an eligible stop view
lasting at least three seconds contributes one point.
Shorter views contribute zero points.

<img src="mockups/04_stop_detail.png" alt="Pilot Stop Detail Screen" width="320">

*Mobile UI Figure 4. Stop Detail Screen.*

**Related Use Cases:** UC-02, UC-03, UC-05

**Related Requirements:** FR-05, FR-06, FR-07, FR-10,
FR-11, FR-18, NFR-08

#### 3.5.5 Relative Demand Indicators

The mobile application supports four relative demand
categories:

| API Category | Turkish UI Label | Visual Indicator |
|---|---|---|
| QUIETER | Normalden sakin | Green |
| NORMAL | Normal | Amber |
| BUSIER | Normalden yoğun | Red |
| INSUFFICIENT_DATA | Yetersiz referans verisi | Blue-grey |

Demand information is presented with text, color,
and an accompanying icon to support clear interpretation.

Both line and stop detail screens display a disclaimer
explaining that the estimated demand is based on
application interactions and does not represent actual
passenger counts or vehicle occupancy.

The screenshots demonstrate the QUIETER category using
mock data. During real API integration, the application
will display the category returned by the backend.

**Related Use Case:** UC-05

**Related Requirements:** FR-16, FR-17, FR-18, NFR-08

#### 3.5.6 Protected Admin / Test Simulation Panel

> **[Assigned to: Muhammet Ali Damgacı]**
>
> Insert the protected Admin / Test Panel mockup and
> describe the authorized simulation, seed management,
> and demand inspection capabilities.
>
> Related Use Case: UC-06
>
> Related Requirements: FR-19, FR-20


---

## 4. Software Test


### 4.1 Testing Strategy

**Responsible Team Member:** Yusuf Büyüktaş
**Testing Approach:** Risk-Based and Requirement-Driven Testing

The DemandSense Bus project will follow a multi-level testing strategy to verify the correctness, reliability, security, and integration of its main components.

Testing activities will be aligned with the functional requirements (FR), non-functional requirements (NFR), use cases (UC), and acceptance criteria (AC1–AC7).

#### 4.1.1 Unit Testing

Unit testing will verify individual functions and services independently from external dependencies.

The primary testing targets are:

- **Interaction Scoring:** Verify that stop views shorter than 3 seconds produce 0 points, views lasting at least 3 seconds produce +1 point, and direct line tracking produces +3 points.
- **Cooldown Logic:** Verify duplicate suppression within 900 seconds and eligibility at the expiration boundary.
- **Baseline Evaluation:** Verify the classification thresholds of 0.80 and 1.20.
- **Missing Reference Handling:** Verify that missing or zero baseline values produce `INSUFFICIENT_DATA`.
- **Input Validation:** Verify the handling of invalid event types and malformed values.

Existing backend unit tests will be reused and extended where necessary.

#### 4.1.2 Integration and API Testing

Integration testing will verify communication between backend components, API endpoints, PostgreSQL, and Redis.

The testing activities will include:

- Authentication and JWT validation.
- Authorized and unauthorized API access.
- Interaction event validation and persistence.
- Redis-based cooldown enforcement.
- Concurrent duplicate event suppression.
- Demand calculation using stored interaction and baseline data.
- API error responses and rate limiting.

External services may be replaced with test doubles in isolated tests. Database-backed integration tests will use a controlled test environment.

#### 4.1.3 System and End-to-End Testing

System testing will verify the behavior of the complete application.

The main end-to-end scenario will include:

1. An authenticated user signs in.
2. The user browses pilot bus line `19K`.
3. The user opens a bus stop detail screen.
4. The application submits an interaction event.
5. The backend processes the scoring and cooldown rules.
6. The system calculates relative demand.
7. The mobile application displays the resulting demand category.

An additional simulation will use at least 20 distinct synthetic users to verify that controlled interaction activity can change the displayed demand category.

End-to-end tests will be executed after the necessary backend APIs, mobile integration, and simulation components become available.

#### 4.1.4 Security and Boundary Testing

Security tests will verify:

- Rejection of requests without valid authentication.
- Prevention of unauthorized access to protected endpoints.
- Enforcement of configured API rate limits.
- Protection against repeated or concurrent score inflation.

Boundary-value testing will focus on:

- Stop-view durations of 2.9 and 3.0 seconds.
- Cooldown durations of 899 and 900 seconds.
- Demand ratios at and around 0.80 and 1.20.
- Missing and zero historical baseline values.

#### 4.1.5 Manual Acceptance Testing

Manual acceptance testing will verify the primary user workflows and final demonstration requirements.

The project team will inspect mobile navigation, demand indicators, important error states, and the protected administration/testing functionality.

Acceptance testing will use the criteria defined in `Scope_and_Acceptance_Criteria.md`.

#### 4.1.6 Test Execution and Reporting

Test activities will follow these principles:

- Each test case will have an identifier, expected result, and execution status.
- Automated tests will be executed after relevant implementation changes.
- Failed tests will be investigated and documented.
- Confirmed defects will be tracked using GitHub Issues.
- Corrected defects will be verified through regression testing.
- Test cases will be mapped to requirements using the Requirements Traceability Matrix (RTM).

Test execution statuses will be recorded as `Not Executed`, `Passed`, `Failed`, or `Blocked`.

Planned tests will not be reported as passed until their execution results have been verified.



### 4.2 Testing Tools and Environment

**Responsible Team Member:** Yusuf Büyüktaş

The DemandSense Bus project uses a local testing environment to validate backend services, mobile functionality, database operations, and interaction-based demand estimation.

#### 4.2.1 Testing Tools

| Tool / Technology | Version / Configuration | Purpose |
|---|---|---|
| Python | 3.11 or newer | Backend testing environment |
| pytest | 8.3.4 | Automated backend unit and integration tests |
| FastAPI | 0.115.6 | REST API implementation |
| FastAPI TestClient | FastAPI / Starlette | HTTP endpoint testing |
| HTTPX | 0.28.1 | HTTP client and API testing |
| PostgreSQL | 16-alpine | Persistent test data storage |
| Redis | 7-alpine | Cooldown and rate-limiting tests |
| SQLAlchemy | 2.0.36 | Database models and ORM operations |
| Alembic | 1.14.0 | Database schema migrations |
| Flutter | Project SDK configuration | Mobile application testing |
| flutter_test | Flutter SDK | Automated Flutter widget tests |
| Docker Compose | Local configuration | PostgreSQL and Redis container management |
| GitHub Issues | Project repository | Defect tracking and test-related task management |

These configurations are based on the project's backend dependencies, Flutter configuration, and Docker Compose services.

#### 4.2.2 Local Testing Environment

The project supports local development and testing on Windows.

The backend runs as a Python/FastAPI application. PostgreSQL and Redis are provided through Docker containers.

The local infrastructure uses the following ports:

| Service | Port |
|---|---|
| FastAPI | 8000 |
| PostgreSQL | 5432 |
| Redis | 6379 |

The database connection is configured through the `DATABASE_URL` environment variable.

The Redis connection is configured through `REDIS_URL`.

Authentication settings and other environment-specific values are stored in a local `.env` file.

Real credentials and secret keys must not be committed to the Git repository.

#### 4.2.3 Backend Test Execution

Backend automated tests are stored in the `backend/tests/` directory.

They can be executed from the backend directory using:

```bash
python -m pytest
```

Existing test modules cover scoring, cooldown, baseline comparison, transit functionality, health checks, and error handling.

The test suite uses pytest fixtures and dependency overrides.

Some tests replace PostgreSQL and Redis dependencies with test doubles, allowing isolated tests to run without Docker.

Tests using these replacements do not, by themselves, verify real PostgreSQL or Redis integration.

#### 4.2.4 Database and Redis Integration Environment

Integration testing with real infrastructure will use PostgreSQL and Redis containers managed by Docker Compose.

The required services can be started from the repository root:

```bash
docker compose up -d
```

The test environment will use the project's SQLAlchemy models, Alembic migrations, and seed scripts.

Synthetic users and interaction events will be used to test database persistence, cooldown enforcement, and demand calculations.

Integration tests must use controlled test data and must not unintentionally modify shared development data.

#### 4.2.5 Mobile Testing Environment

The Flutter application will be tested using the Flutter testing framework.

Automated Flutter tests can be executed from the `mobile/` directory:

```bash
flutter test
```

Widget tests will validate important user interface components and interaction states.

After backend integration, application workflows will also be validated using a supported emulator or physical test device.

#### 4.2.6 Test Data and Reproducibility

Testing will use synthetic and repeatable datasets.

The synthetic data generator will support at least 20 distinct simulated users.

Test scenarios will include:

- Valid and invalid stop-view durations.
- Direct line tracking interactions.
- Repeated interactions within the cooldown period.
- Cooldown expiration boundary conditions.
- Different historical baseline values.
- All supported demand classifications.

Where applicable, deterministic seeds and predefined test inputs will be used to make results reproducible.

Test results will be recorded with their execution status and relevant evidence.

#### 4.2.7 Test Environment Limitations

The project does not require access to production municipal systems.

The local environment cannot establish real-world passenger occupancy accuracy.

Automated tests using mocked dependencies must be distinguished from tests executed against real infrastructure.

Full end-to-end verification depends on completion of the authentication, event ingestion, demand API, mobile integration, and simulation components.



### 4.3 Scope of Testing Activity

**Responsible Team Member:** Yusuf Büyüktaş

The testing scope of DemandSense Bus is defined according to the Project Charter, Project Plan, Software Requirements Specification (SRS), and acceptance criteria AC1–AC7.

The main objective is to verify that the prototype correctly processes authenticated user interactions, enforces scoring and cooldown rules, calculates relative demand, and supports repeatable synthetic simulations.

Testing will focus on functional correctness, integration reliability, security, and acceptance requirements.

#### 4.3.1 Features Included in Testing

The following components and functionalities are included in the testing scope.

| Test Area | Features to Be Tested | Related Acceptance Criteria |
|---|---|---|
| Authentication | Valid login, invalid credentials, JWT validation, unauthorized access | AC1, AC6 |
| Bus Lines and Stops | Pilot line listing, stop details, valid and invalid line IDs | AC1 |
| Interaction Scoring | Stop-view duration threshold and direct line tracking weights | AC2 |
| Cooldown Mechanism | Duplicate suppression, expiration boundaries, concurrent requests | AC3 |
| Synthetic Simulation | Reproducible interaction scenarios with at least 20 distinct users | AC4 |
| Demand Classification | Quieter, Normal, Busier, and insufficient reference data | AC5 |
| API Security | Protected endpoints, role-based access, request rate limiting | AC6 |
| Mobile Integration | Sign-in, browsing, interaction submission, demand display | AC1 |
| Local Installation | Dependency installation, service startup, migrations, seed data | AC7 |
| Final Demonstration | End-to-end workflow and recorded acceptance evidence | AC7 |

#### 4.3.2 Boundary and Exceptional Conditions

Special attention will be given to boundary values and exceptional scenarios.

**Interaction Scoring**
- Stop view lasting 2.9 seconds: 0 points.
- Stop view lasting 3.0 seconds: +1 point.
- Direct line tracking: +3 points.
- Invalid event type or negative dwell time: validation failure.

**Cooldown Enforcement**
- Repeated interaction before 900 seconds: suppressed.
- Repeated interaction at exactly 900 seconds: eligible.
- Concurrent duplicate requests: only one eligible interaction is accepted for the same cooldown target.

**Demand Classification**
- Ratio below 0.80: QUIETER.
- Ratio exactly 0.80: NORMAL.
- Ratio exactly 1.20: NORMAL.
- Ratio above 1.20: BUSIER.
- Missing or zero baseline: INSUFFICIENT_DATA.

**Security and API Errors**
- Missing or invalid JWT: unauthorized response.
- Insufficient permissions: forbidden response.
- Invalid request data: validation error.
- Exceeded configured rate limit: rate-limit response.
- Unavailable Redis cooldown service: safe failure without accepting an unprotected scoring event.

#### 4.3.3 Synthetic Data Testing

The synthetic data generator will provide controlled and reproducible scenarios.

Testing will verify that:

1. At least 20 distinct simulated users are generated.
2. Generated interactions follow the defined event schema.
3. Valid interaction scores are calculated correctly.
4. Repeated interactions do not artificially increase demand.
5. Historical reference values can be used for demand comparison.
6. Different interaction scenarios produce the expected demand categories.
7. Repeating a scenario with the same configuration produces consistent expected results.

The synthetic data must remain distinguishable from real passenger activity.

#### 4.3.4 Features Excluded from Testing

The following activities are outside the scope of the prototype and will not be tested:

| Excluded Area | Reason |
|---|---|
| Live Municipal API Integration | The prototype does not integrate with production transportation systems. |
| Physical Bus Sensors | No onboard hardware or passenger counting sensors are included. |
| Actual Passenger Occupancy Accuracy | Ground-truth occupancy measurements are unavailable. |
| City-Wide Load Testing | The system is limited to a small pilot environment. |
| Large-Scale Field Studies | Representative real-world user samples are outside the project scope. |
| Production Availability Testing | The project does not guarantee production uptime or service-level objectives. |
| Alternative Route Recommendations | Route recommendation functionality is excluded. |
| Sensor and App Data Fusion | Combining physical sensor measurements with application interactions is excluded. |

These exclusions are consistent with the project's approved scope boundaries and do not represent missing acceptance requirements.

#### 4.3.5 Test Dependencies and Limitations

Some testing activities depend on the completion and integration of other project components.

- Authentication testing requires the authentication API.
- Interaction integration testing requires the event ingestion API.
- Full demand testing requires the demand API and historical baseline integration.
- End-to-end testing requires the mobile application to communicate with the real backend.
- Simulation testing requires the synthetic data generator and compatible data models.
- Administration workflows require the protected test panel.

Unit tests may be executed independently using mocks or test doubles.

However, successful unit tests do not automatically prove that the complete application works correctly.

#### 4.3.6 Scope Completion Criteria

Testing activities will be considered complete when:

- Planned acceptance tests have been executed.
- Actual results have been compared with expected results.
- Blocking defects have been corrected and verified.
- Relevant regression tests have passed.
- Test evidence has been recorded.
- The Requirements Traceability Matrix reflects the verified test statuses.
- Remaining limitations have been documented.

**Current Status:** Testing scope defined. Full system-level execution is pending completion of the required integration components.


### 4.4 Defect Reporting and Tracking Strategy
> **[Assigned to: Muhammet Ali Damgacı]**  
> Describe how defects are logged, prioritized, linked to WBS/GitHub Issues (e.g., `#15 Defect correction and regression`), reproduced (steps, expected vs. actual, screenshots/logs), fixed, and regression-verified on the GitHub Task Board.

### 4.5 Test Cases

#### 4.5.1 Unit Test Cases
> **[Assigned to: Hüseyin Yılmaz]** 

| Test ID | Scenario | Input / Setup | Expected Result | Traceability | Status |
|---|---|---|---|---|---|
| UT-01 | Stop view below the scoring threshold | `STOP_VIEW`, `dwell_seconds=2.9` | The scoring engine returns `0` points. | FR-07, FR-10 / UC-03 / AC2 | Passed |
| UT-02 | Stop view at the scoring threshold | `STOP_VIEW`, `dwell_seconds=3.0` | The scoring engine returns `1` point before cooldown is applied. | FR-07, FR-10 / UC-03 / AC2 | Passed |
| UT-03 | Direct line tracking | `LINE_TRACKING` for line `1` | The scoring engine returns `3` points before cooldown is applied. | FR-08, FR-10 / UC-04 / AC2 | Passed |
| UT-04 | Duplicate event after 899 seconds | Same user and target. Simulate an existing Redis key with 1 second remaining. | Cooldown acquisition fails. The event is `SUPPRESSED_COOLDOWN` and adds `0` points. | FR-12, FR-13, NFR-04 / UC-03, UC-04 / AC3 | Passed |
| UT-05 | Eligible event at 900 seconds | Same user and target. Simulate that the previous key has expired and Redis creates a new key. | Cooldown acquisition succeeds. The event is `ACCEPTED` and starts a new 900-second cooldown. | FR-12, FR-13, NFR-04 / UC-03, UC-04 / AC3 | Passed |
| UT-06 | Ratio below the lower threshold | Current score `7`, baseline `10` | Ratio `0.70`, category `QUIETER`. | FR-16 / UC-05 / AC5 | Passed |
| UT-07 | Ratios at both category boundaries | Current scores `8` and `12`, each with baseline `10` | Ratios `0.80` and `1.20` both return `NORMAL`. | FR-16 / UC-05 / AC5 | Passed |
| UT-08 | Ratio above the upper threshold | Current score `13`, baseline `10` | Ratio `1.30`, category `BUSIER`. | FR-16 / UC-05 / AC5 | Passed |
| UT-09 | Missing or zero baseline | Current score `4`. Test with a missing baseline and with baseline `0`. | Both inputs return `INSUFFICIENT_DATA` with `ratio=null`. | FR-17 / UC-05 / AC5 | Passed |


#### 4.5.2 System-Level Test Scenarios

**Responsible Team Member:** Yusuf Büyüktaş

System-level testing will verify that the integrated DemandSense Bus application satisfies its functional requirements and acceptance criteria.

The following scenarios cover complete user workflows, synthetic simulations, cooldown protection, security, and installation.

Test execution results and current statuses are documented below. Scenarios that have not been fully verified retain a partial or unexecuted status.

##### ST-01 — End-to-End Passenger Workflow

**Objective:** Verify the complete passenger workflow from authentication to demand visualization.

**Preconditions:**
- The mobile application and backend are running.
- The PostgreSQL database contains pilot line `19K` and its stops.
- A valid passenger account is available.
- Authentication, event ingestion, and demand APIs are operational.

**Test Steps:**
1. Open the Flutter mobile application.
2. Sign in using valid passenger credentials.
3. Browse the available pilot bus lines.
4. Select line `19K`.
5. Open stop `101` (Mühendislik Fakültesi Durağı).
6. View the stop for at least 3 seconds.
7. Leave the stop screen to submit the interaction.
8. Request the relative demand information.
9. Verify the demand indicator displayed by the application.

**Expected Results:**
- Authentication succeeds.
- The correct line and stop information is displayed.
- The interaction is submitted and processed according to scoring and cooldown rules.
- The backend returns the correct demand category based on current activity and historical baseline.
- The mobile application displays the returned category and relevant information.

**Actual Results:**
- Passenger authentication was verified using a valid JWT.
- The pilot line `19K` and stop `101` were retrieved successfully.
- A STOP_VIEW event with a 3-second dwell time was accepted by the API.
- The demand API returned `QUIETER`, with current score `1`, baseline score `10`, and ratio `0.1`.
- The Flutter application was launched successfully in Chrome.
- Passenger demo login succeeded through the Flutter UI.
- The `19K` line, stop list, and demand indicator were displayed.
- After selecting `Mühendislik Fakültesi` and waiting, the user navigated away and returned. The displayed demand category was then observed to have changed from `QUIETER` to `NORMAL`.

**Limitation:** No visible countdown or dwell timer was found. Client-side dwell measurement and automatic event submission from the Flutter UI were not independently verified.

**Status:** Partially Passed

**Traceability:** AC1, AC2, FR-01, FR-04, FR-05, FR-07, FR-10, FR-18, UC-01, UC-02, UC-03, UC-05

**Status:** Partially Passed

---

##### ST-02 — Twenty-User Synthetic Demand Simulation

**Objective:** Verify that synthetic interaction activity can change the relative demand classification.

**Preconditions:**
- The synthetic data generator is available.
- At least 20 distinct simulated users exist.
- A controlled test dataset is prepared.
- The selected pilot line has a predefined historical baseline.
- Existing activity and cooldown state are isolated or reset for the scenario.

**Test Steps:**
1. Configure historical baseline score `10` for line `19K` and the relevant time slot.
2. Start with a current activity score of `0`.
3. Verify the initial demand category.
4. Generate 20 distinct synthetic users.
5. Generate one eligible stop-view interaction for each user, targeting line `19K`, stop `101`, with dwell time of at least 3 seconds.
6. Process all events within the same rolling 15-minute window.
7. Calculate the updated current activity score.
8. Compare the resulting demand category with the initial category.
9. Record the seed, generated events, scores, and comparison results.

**Expected Results:**
- All 20 simulated users have distinct identities.
- Each valid interaction contributes +1 point.
- The resulting current score is `20`.
- With baseline `10`, the demand ratio becomes `2.0`.
- The demand category changes from `QUIETER` to `BUSIER`.
- Repeating the scenario with the same initial conditions produces the same expected results.

**Actual Results:**
- The deterministic busier scenario was generated using seed `42`.
- 20 synthetic users and 20 interaction events were generated.
- 20 events were inserted into the local PostgreSQL database.
- The resulting current score was `20`, baseline score was `10`, and ratio was `2.0`.
- The demand API returned `BUSIER`.
- Event insertion was performed directly through the database seeding script rather than through 20 independent API requests.

**Status:** Partially Passed

**Traceability:** AC2, AC4, AC5, FR-10, FR-14, FR-16, FR-19, UC-03, UC-05

**Status:** Partially Passed

---

##### ST-03 — Concurrent Duplicate Interaction Suppression

**Objective:** Verify that concurrent duplicate interactions cannot bypass the cooldown mechanism.

**Preconditions:**
- The interaction ingestion API is operational.
- Redis is available.
- A valid authenticated user exists.
- No cooldown key currently exists for the selected user and target.

**Test Steps:**
1. Select a test user and stop `101` on line `19K`.
2. Prepare multiple identical eligible stop-view requests.
3. Submit the requests concurrently using the same authenticated identity.
4. Collect all API responses.
5. Inspect accepted interaction records and awarded points.
6. Verify the cooldown state in Redis.

**Expected Results:**
- Exactly one eligible interaction is accepted.
- Duplicate requests are suppressed by the cooldown mechanism.
- The total awarded score for the duplicate request group is +1.
- The cooldown remains active for the configured 900-second period.
- Concurrent requests do not cause score inflation.

**Actual Results:**
- The automated access and abuse test module completed with 58 passing tests.
- Automated cooldown and abuse-control behavior was covered by the test suite.
- A separate live concurrent-request test against Redis and PostgreSQL was not performed.

**Status:** Partially Passed


**Traceability:** AC3, FR-12, FR-13, NFR-04, UC-03

**Status:** Partially Passed

---

##### ST-04 — Authentication and API Security

**Objective:** Verify that protected endpoints reject unauthorized requests and enforce configured rate limits.

**Preconditions:**
- Authentication and protected API endpoints are operational.
- A test account and valid JWT are available.
- Rate limiting is configured for the test environment.

**Test Steps:**
1. Send a request to a protected endpoint without a JWT.
2. Repeat the request with an invalid JWT.
3. Send a request using a valid JWT.
4. Attempt to access an administrator-only endpoint using a standard user account.
5. Send requests exceeding the configured API rate limit.
6. Inspect the HTTP responses and error messages.

**Expected Results:**
- Missing or invalid authentication produces HTTP `401`.
- Valid authentication permits authorized operations.
- Insufficient permissions produce HTTP `403`.
- Exceeding the configured rate limit produces HTTP `429`.
- Error responses follow the documented API contract.

**Actual Results:**
- Missing JWT was rejected with `TOKEN_MISSING` (HTTP 401).
- Invalid JWT was rejected with `TOKEN_INVALID` (HTTP 401).
- A valid passenger JWT successfully accessed protected endpoints.
- A standard passenger account was rejected from an administrator-only endpoint with `FORBIDDEN` (HTTP 403).
- Of 61 sequential event requests, 60 passed the rate-limit checks and the 61st was rejected with HTTP 429.

**Status:** Passed


**Traceability:** AC6, FR-01–FR-03, NFR-01, NFR-02, UC-01

**Status:** Passed

---

##### ST-05 — Clean Local Installation and Setup

**Objective:** Verify that the project can be installed and started using documented instructions.

**Preconditions:**
- A clean, isolated local test environment is available.
- Required software and dependencies can be installed.
- The repository contains the necessary configuration templates and setup instructions.

**Test Steps:**
1. Clone the DemandSense Bus repository.
2. Configure the local environment variables.
3. Start PostgreSQL and Redis using Docker Compose.
4. Install backend Python dependencies.
5. Apply database migrations.
6. Execute the pilot data seed script.
7. Start the FastAPI backend.
8. Verify the health endpoint.
9. Execute available automated backend tests.
10. Start the Flutter application and perform the documented smoke checks.

**Expected Results:**
- Required services start without blocking errors.
- Database migrations complete successfully.
- Pilot data is inserted correctly.
- The FastAPI health endpoint responds successfully.
- Automated tests complete with recorded results.
- The application can be started according to the installation documentation.
- Any limitations or missing dependencies are documented.

**Actual Results:**
- PostgreSQL and Redis containers started and reported healthy status.
- Database migrations were verified at the current Alembic head.
- The API health endpoint confirmed database and Redis connectivity.
- Python dependency validation completed without broken requirements.
- Backend tests completed with 285 passed and 20 skipped.
- Flutter dependency resolution succeeded.
- Flutter analysis reported no issues.
- All 507 Flutter tests passed.
- A fresh installation on a separate machine was not performed.

**Status:** Partially Passed

**Traceability:** AC7, NFR-07

**Status:** Partially Passed

---

##### System Test Execution Summary

| Test ID | Test Scenario | Acceptance Criteria | Status |
|---|---|---|---|
| ST-01 | End-to-End Passenger Workflow | AC1 | Partially Passed |
| ST-02 | Twenty-User Synthetic Demand Simulation | AC2, AC4, AC5 | Partially Passed |
| ST-03 | Concurrent Duplicate Interaction Suppression | AC3 | Partially Passed |
| ST-04 | Authentication and API Security | AC6 | Passed |
| ST-05 | Clean Local Installation and Setup | AC7 | Partially Passed |

**Execution Note:** The system-level scenarios were executed to the extent documented above. Actual results and remaining limitations are recorded in `docs/evidence/issue-14-e2e-execution-report.md`. Partially passed scenarios retain their status because some acceptance conditions were not verified through the complete live application workflow.


### 4.6 Requirements and Test Traceability Matrix (RTM)

**Responsible Team Member:** Yusuf Büyüktaş

The Requirements Traceability Matrix (RTM) establishes a relationship between software requirements, use cases, acceptance criteria, and verification activities.

The matrix covers all functional requirements (FR-01 to FR-20) and non-functional requirements (NFR-01 to NFR-08).

Test identifiers refer to the test scenarios defined in Section 4.5. Requirements without sufficient test coverage are explicitly identified.


#### 4.6.1 Functional Requirements Traceability

| Requirement | Related AC | Use Case | Test Case(s) | Coverage | Execution Status |
|---|---|---|---|---|---|
| FR-01 User Sign-In | AC1, AC6 | UC-01 | ST-01, ST-04 | Covered | Passed |
| FR-02 Session Validation | AC6 | UC-01 | ST-01, ST-04 | Covered | Passed |
| FR-03 Unauthorized Rejection | AC6 | UC-01 | ST-04 | Covered | Passed |
| FR-04 List Pilot Bus Lines | AC1 | UC-02 | ST-01 | Covered | Passed |
| FR-05 View Line and Stop Details | AC1 | UC-02 | ST-01 | Covered | Passed |
| FR-06 UI State Handling | AC1 | UC-02 | TBD | Gap | Not Executed |
| FR-07 Stop View Dwell Measurement | AC2 | UC-03 | ST-01, UT-01, UT-02 | Partial | Partially Verified |
| FR-08 Direct Line Tracking Event | AC2 | UC-04 | UT-03 | Partial | Not Executed |
| FR-09 Server Validation and Timestamping | AC2 | UC-03, UC-04 | ST-01 | Partial | Partially Verified |
| FR-10 Weighted Scoring Rules | AC2 | UC-03, UC-04 | UT-01, UT-02, UT-03 | Covered | Passed |
| FR-11 Shared-Stop Attribution | AC2 | UC-03 | TBD | Gap | Not Executed |
| FR-12 Atomic Cooldown | AC3 | UC-03, UC-04 | UT-04, UT-05, ST-03 | Covered | Partially Verified |
| FR-13 Cooldown Expiry and Concurrency | AC3 | UC-03, UC-04 | UT-04, UT-05, ST-03 | Covered | Partially Verified |
| FR-14 Rolling Window Aggregation | AC5 | UC-05 | ST-02 | Partial | Partially Verified |
| FR-15 Historical Baseline Lookup | AC5 | UC-05 | ST-01, ST-02 | Partial | Partially Verified |
| FR-16 Relative Demand Classification | AC5 | UC-05 | UT-06, UT-07, UT-08, ST-02 | Covered | Passed |
| FR-17 Missing or Zero Baseline | AC5 | UC-05 | UT-09 | Covered | Passed |
| FR-18 Display Relative Demand | AC1, AC5 | UC-05 | ST-01 (API and manual Flutter UI observation) | Covered | Partially Verified |
| FR-19 Synthetic Users and Seeding | AC4 | UC-06 | ST-02 | Covered | Partially Verified |
| FR-20 Protected Admin/Test Panel | AC4, AC6 | UC-06 | ST-02, ST-04 | Partial | Partially Verified |

#### 4.6.2 Non-Functional Requirements Traceability

| Requirement | Related AC | Test Case(s) | Coverage | Execution Status |
|---|---|---|---|---|
| NFR-01 Password and Token Security | AC6 | ST-04 | Partial | Partially Verified |
| NFR-02 API Rate Limiting | AC6 | ST-04 | Covered | Passed |
| NFR-03 Data Minimization and Privacy | AC6 | TBD | Gap | Not Executed |
| NFR-04 Redis Atomicity | AC3 | ST-03 | Covered | Partially Verified |
| NFR-05 Safe Failure when Redis is Unavailable | AC3 | TBD | Gap | Not Executed |
| NFR-06 API Performance | AC1 | TBD | Gap | Not Executed |
| NFR-07 Reproducibility and Maintainability | AC7 | ST-05 | Covered | Partially Verified |
| NFR-08 Demand Indicator Clarity | AC1 | ST-01 | Partial | Partially Verified |

#### 4.6.3 Coverage Definitions

- **Covered:** The documented test cases explicitly verify the requirement.
- **Partial:** Existing tests verify only part of the requirement.
- **Gap:** No sufficient test case has been defined.

Coverage represents the completeness of test specifications, not successful test execution.

Execution Status is independent of Coverage. A requirement may have Covered test specifications while its execution remains partially verified or not executed.

#### 4.6.4 Identified Test Coverage Gaps

The following areas require additional test cases or extensions to existing scenarios:

| Area | Missing Verification |
|---|---|
| UI State Handling | Loading, empty, and network-error states |
| Dwell Measurement | Client-side timer accuracy and background behavior |
| Direct Tracking | Actual mobile-to-backend event submission |
| Event Validation | Server-generated timestamps and invalid payload handling |
| Shared Stops | Correct attribution when one stop belongs to multiple lines |
| Rolling Window | Events entering and leaving the 15-minute window |
| Baseline Lookup | Retrieval of the matching historical baseline from PostgreSQL |
| Admin Panel | Authorized scenario execution through the protected interface |
| Password and Token Security | Password hash storage and token expiration |
| Data Privacy | Verification of stored user attributes and excluded sensitive data |
| Redis Failure | Safe rejection when cooldown infrastructure is unavailable |
| API Performance | Average response time under 20-user synthetic load |
| Indicator Clarity | Explicit display of the relative-demand disclaimer |

These gaps remain open and must be addressed before claiming complete requirements verification. Some related API and automated test behavior has been verified, but the listed end-to-end acceptance conditions have not all been demonstrated.

#### 4.6.5 Test Execution Status

The following execution statuses are used in this RTM:

- `Not Executed`: The requirement has not been tested or no execution evidence is available.
- `Passed`: The tested requirement behavior matched the expected result within the defined test scope.
- `Partially Verified`: Some aspects of the requirement were verified, but one or more acceptance conditions remain untested.
- `Failed`: The actual result differed from the expected result.
- `Blocked`: The test could not be executed because a required dependency was unavailable.

Execution status reflects the available evidence as of December 14, 2026.

The backend and Flutter regression suites completed successfully within their reported results. Live API checks verified passenger authentication, line and stop retrieval, event submission, demand calculation, authorization, and rate limiting.

However, automated test execution does not establish complete live integration coverage. In particular, the mobile passenger workflow, live concurrent Redis behavior, and clean-machine installation remain partially or entirely unverified.

The detailed execution results and limitations are documented in `docs/evidence/issue-14-e2e-execution-report.md`.

**Current Status:** Initial requirements traceability is complete. Several requirements have been verified, while others remain partially verified or not executed. Full requirements verification remains pending.

### 4.7 Test Results (Issue #14 – E2E Execution)

**Responsible Team Member:** Yusuf Büyüktaş

**Report Date:** December 14, 2026

**Report Status:** Execution Completed – Partial E2E Verification

#### 4.7.1 Test Execution Overview

The DemandSense Bus backend, mobile application, and locally integrated services were tested in the existing development environment.

The following components were verified:

- Backend automated regression tests using pytest.
- Flutter static analysis and automated tests.
- PostgreSQL and Redis connectivity through the running API.
- Passenger authentication and protected API endpoints.
- Line and stop retrieval.
- Stop-view event submission and demand classification.
- Synthetic demand generation and database persistence.
- Authentication, authorization, and event rate limiting.

The execution results are documented in `docs/evidence/issue-14-e2e-execution-report.md`.

The results distinguish automated tests, live API checks, direct database seeding, and UI-level verification. A successful automated test suite does not by itself establish that every complete end-to-end acceptance scenario has passed.

#### 4.7.2 Automated Test Execution Results

| Test Suite | Framework / Tool | Result |
|---|---|---|
| Backend Full Test Suite | pytest | 285 passed, 20 skipped |
| Access and Abuse Tests | pytest | 58 passed |
| Flutter Automated Tests | flutter_test | 507 passed |
| Flutter Static Analysis | flutter analyze | No issues found |
| Python Dependency Consistency | pip check | No broken requirements found |
| Database Migration Status | Alembic | Current revision matches head |
| API Health Check | FastAPI | Database and Redis healthy |

The backend full test suite completed in 1116.73 seconds, with one warning.

The access and abuse test module completed in 364.30 seconds, with one warning.

Flutter tests completed successfully with 507 passing tests.

These automated results do not replace live concurrency testing against Redis or complete mobile-to-backend acceptance testing.

#### 4.7.3 System Test Results

| Test ID | Scenario | Status |
|---|---|---|
| ST-01 | End-to-End Passenger Workflow | Partially Passed |
| ST-02 | Twenty-User Synthetic Demand Simulation | Partially Passed |
| ST-03 | Concurrent Duplicate Interaction Suppression | Partially Passed |
| ST-04 | Authentication and API Security | Passed |
| ST-05 | Clean Local Installation and Setup | Partially Passed |

**ST-01 – End-to-End Passenger Workflow**

Passenger login, JWT-protected identity retrieval, line and stop retrieval, stop-view event submission, and demand API response were verified.

A STOP_VIEW event for line 19K and stop 101 was accepted with a dwell time of 3 seconds. The demand API subsequently returned QUIETER with a current score of 1 and a baseline score of 10.

The complete Flutter passenger UI workflow, including its dwell timer and screen-transition behavior, was not independently executed. Therefore, the scenario remains partially passed.

**ST-02 – Twenty-User Synthetic Demand Simulation**

The deterministic busier scenario was generated with seed 42.

The simulation generated 20 synthetic users and 20 interaction events. Its scoring output was:

- Current score: 20
- Baseline score: 10
- Demand ratio: 2.00
- Expected category: BUSIER
- Calculated category: BUSIER

Twenty synthetic users were already present in the local database. The event seeding command inserted 20 new synthetic events, and the demand API returned BUSIER with a score of 20 and a baseline of 10.

The seeded events were inserted directly into PostgreSQL rather than submitted through the event API. Consequently, this verifies persistence and demand calculation, but not the complete 20-user API-to-Redis-to-database workflow.

**ST-03 – Concurrent Duplicate Interaction Suppression**

The access and abuse automated test module completed with 58 passing tests.

The automated suite provides verification of the implemented access, cooldown, and abuse-control behavior within its test environment.

A separate live concurrent-request test against the running Redis and PostgreSQL services was not performed. The scenario is therefore partially passed.

**ST-04 – Authentication and API Security**

The following checks were verified:

- Missing JWT: rejected with TOKEN_MISSING.
- Invalid JWT: rejected with TOKEN_INVALID.
- Valid passenger JWT: authorized access to protected passenger endpoints.
- Passenger account accessing an admin-only endpoint: rejected with FORBIDDEN.
- Event rate limit: 60 requests passed the rate-limit checks; request 61 was rejected with HTTP 429.

The tested authentication, authorization, and rate-limit behavior met the expected conditions within the executed scope.

**ST-05 – Clean Local Installation and Setup**

The existing local environment was validated:

- PostgreSQL and Redis containers were running and healthy.
- Database connectivity and Redis connectivity were verified through the API health endpoint.
- Alembic reported the current migration revision at the repository head.
- Python dependency validation completed without broken requirements.
- The backend full test suite completed successfully.
- Flutter dependencies were resolved.
- Flutter static analysis reported no issues.
- All 507 Flutter tests passed.

A fresh installation from a clean clone on a separate machine was not performed. Therefore, the scenario is partially passed rather than fully passed.

#### 4.7.4 Test Evidence Collection

The detailed execution record is maintained at:

`docs/evidence/issue-14-e2e-execution-report.md`

The report records:

- Test execution date and environment.
- Test commands and configurations.
- Actual automated test results.
- Live API request and response outcomes.
- Synthetic simulation results.
- Authentication and rate-limit checks.
- Known limitations and deferred checks.

The following existing evidence images are also present in the evidence directory:

- `evidence/pdf-quieter-result.png`
- `evidence/markdown-busier-events.png`

These images belong to earlier delivery evidence and are not presented as screenshots of the December 14 local API execution.

No verified code coverage percentage is reported.

#### 4.7.5 Known Testing Limitations

The following limitations remain:

- The complete Flutter passenger workflow has not been verified against the live backend.
- The 20-user synthetic event scenario used direct database insertion rather than 20 independent API submissions.
- Live concurrent duplicate suppression and cooldown behavior against Redis have not been independently verified.
- A clean installation on a separate machine has not been performed.
- The optional isolated admin simulation manager was unavailable in the local environment and returned `SIMULATION_WORKER_UNAVAILABLE` (HTTP 503).
- No verified code coverage percentage is available.
- Real-world passenger occupancy accuracy is outside the project scope.

The unavailable optional simulation manager is recorded as a deferred environment-dependent check, not as a failure of the core demand API.

#### 4.7.6 Final Test Report Conclusion

Issue #14 execution produced partial end-to-end verification evidence.

ST-04 passed within the tested scope. ST-01, ST-02, ST-03, and ST-05 were partially passed because their complete acceptance conditions were not all exercised against the live integrated application.

The automated backend and Flutter test suites passed within their reported results. Remaining work is primarily related to complete mobile-to-backend workflow verification, live concurrency testing, and clean-machine installation validation.

The detailed execution report is maintained separately in `docs/evidence/issue-14-e2e-execution-report.md`.

**Current Conclusion:** Issue #14 has execution evidence for automated regression, passenger API operations, synthetic demand calculation, and API security. Remaining end-to-end acceptance gaps are explicitly documented. Previous delivery evidence for Issues #12, #16, and #20 remains consolidated in §4.8 below.



## 4.8 Issue #12 Delivery Evidence

Refs #12, #16 and #20. The verified implementation was delivered on
`feat/admin-test-panel` at commit
`2bb9f9a673de9d575fca32422986c4f4db21284d`. This section records evidence
for that delivery and updates the preliminary execution status in §4.7.

### Architecture and requirements

The passenger Flutter app calls the FastAPI transit, event and demand
endpoints. The separate admin Flutter web app signs in through the same API
and uses a memory-only session. Its simulation request goes through
admin-role and rate-limit checks to the loopback manager over a signed
transport. The manager tracks ownership and release in SQLite; it
provisions and verifies a disposable PostgreSQL, Redis and runner for
each run. The runner seeds its selected fixture, calls the shared scoring
and cooldown logic and returns snapshots and event outcomes. The UI
renders the API's scores, categories and event filters. See the
[setup guide](../README.md#local-development-setup) and
[admin API contract](API_Contract.md#6-admin--test-endpoints-12).

| Requirement | Evidence for this delivery |
|---|---|
| AC1 / FR-01–06 | Separate passenger build and frontend regression; live admin sign-in, role verification and sign-out. The six-run matrix covers the admin workflow. |
| AC2–AC3 / FR-07–13 | Backend regression and live synthetic events. Every live run accepted each active participant once and recorded one duplicate suppressed by cooldown. |
| AC4 / FR-19–20 | Both fixture profiles ran all three scenarios. Each Busier run used 20 active synthetic participants and changed the category to BUSIER. |
| AC5 / FR-14–18 | Backend classification and baseline tests cover boundaries and missing/zero baselines. See the observed fixture ratios below. |
| AC6 / authentication and request limits | Backend role and validation tests plus live admin access and rate-limit checks. See the isolation and evidence controls below. |
| AC7 / installation and delivery | Setup, usage, test evidence and limitations are documented. Standard local clean-setup rehearsal (`docker compose down -v` -> `up -d` -> `alembic upgrade head` -> `seed` -> `seed_users` -> `pytest`) was verified; a fresh install of the optional isolated Docker manager runtime, project demonstration and final release tag remain outside this record. |

### Automated and browser execution

| Evidence record | Verified result |
|---|---|
| `ds158-frontend-regression-20261213223855` | 507 Flutter tests passed. The existing passenger and admin release builds were reused for subsequent acceptance. |
| `ds162-backend-regression-20261213230003-retry` | 305 pytest tests passed, 0 failed, 0 skipped, 0 errors; one BlockingPortal warning. |
| `ds167-live-acceptance-20261213231539` | Six real Chrome runs on the admin release bundle. Each POST returned HTTP 200, UI results matched the API, and event filters and Run ID copy were verified. |
| `ds168-final-cleanup-20261214022229` and its `-live-final` follow-up | Controlled cleanup removed 21 verified containers, from 123 to 102. Source integrity matched all 275 recorded SHA256 digests. |

The backend and frontend regressions ran separately. The duration below
is the recorded browser HTTP round-trip, including provisioning and
cleanup, measured in seconds.

| Fixture | Scenario | Baseline | Score before → after | Ratio before → after | Category before → after | Participants | Accepted / suppressed | HTTP seconds |
|---|---|---:|---:|---:|---|---:|---:|---:|
| PDF | Quieter | 20 | 10 → 17 | 0.50 → 0.85 | QUIETER → NORMAL | 7 | 7 / 1 | 12.765 |
| PDF | Normal | 20 | 10 → 20 | 0.50 → 1.00 | QUIETER → NORMAL | 10 | 10 / 1 | 11.625 |
| PDF | Busier | 20 | 10 → 30 | 0.50 → 1.50 | QUIETER → BUSIER | 20 | 20 / 1 | 13.250 |
| Markdown | Quieter | 10 | 0 → 7 | 0.00 → 0.70 | QUIETER → QUIETER | 7 | 7 / 1 | 13.250 |
| Markdown | Normal | 10 | 0 → 10 | 0.00 → 1.00 | QUIETER → NORMAL | 10 | 10 / 1 | 12.437 |
| Markdown | Busier | 10 | 0 → 20 | 0.00 → 2.00 | QUIETER → BUSIER | 20 | 20 / 1 | 11.219 |

- [PDF Quieter result and score comparison](evidence/pdf-quieter-result.png)
- [Markdown Busier result and event filters](evidence/markdown-busier-events.png)

### Isolation, cleanup and limitations

- Live acceptance verified the dedicated infrastructure identities and
  excluded development ports. The API and worker had no Docker socket
  mounts. Each worker used isolated connectivity and a read-only source
  mount. All six archived responses matched their worker results, the
  recorded evidence hashes verified, and the ledger released each run
  after confirmed cleanup. All 18 per-run containers were verified absent.
- The later cleanup removed 19 successful regression containers and the
  two live acceptance data services. Development, Agri and other project
  containers were preserved, along with volume, network and image
  inventories. The historical `ds144` runner timed out on normal shutdown
  and was still running at the follow-up check. Its group was retained.
- Offline browser console health was not fully established. Chrome
  recorded three runtime exceptions. Acceptance mapped CanvasKit and a
  font locally, while external fallback font requests were blocked and
  some glyphs in the captures are visibly affected.
- Narrator and live evidence tamper injection were not exercised. PDF
  Quieter describes the selected scenario. Its actual outcome was NORMAL
  because 17/20 produces a ratio of 0.85.
- Unknown outcomes can require manual reconciliation. Preserve the
  ledger, archive and exact resource ownership until execution and
  cleanup are resolved. Follow the
  [operator recovery procedure](../backend/README.md#troubleshooting-and-recovery).
