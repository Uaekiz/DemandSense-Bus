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
> **[Assigned to: Yusuf Büyüktaş]**  
> Describe test levels and techniques: Unit Testing (scoring, thresholds, fallback), Integration/API Testing (auth, rate limits, Redis cooldown concurrency), System / End-to-End Testing (20-user synthetic simulation & mobile flow), and Manual Acceptance Verification.

### 4.2 Testing Tools and Environment
> **[Assigned to: Yusuf Büyüktaş]**  
> List tools and local setup: `pytest`, `httpx` / FastAPI `TestClient`, Flutter test framework, local PostgreSQL & Redis instances, synthetic seed scripts.

### 4.3 Scope of Testing Activity
> **[Assigned to: Yusuf Büyüktaş]**  
> Explicitly list what **will be tested** (AC1–AC7: auth, scoring rules, 900s cooldown, concurrency, 0.80/1.20 boundaries, missing/zero baseline, 20-user category transition, rate limits) and what **will not be tested** (live municipal APIs, physical sensors, city-wide load testing, real-world occupancy ground truth).

### 4.4 Defect Reporting and Tracking Strategy
> **[Assigned to: Muhammet Ali Damgacı]**  
> Describe how defects are logged, prioritized, linked to WBS/GitHub Issues (e.g., `#15 Defect correction and regression`), reproduced (steps, expected vs. actual, screenshots/logs), fixed, and regression-verified on the GitHub Task Board.

### 4.5 Test Cases

#### 4.5.1 Unit Test Cases
> **[Assigned to: Hüseyin Yılmaz]** 

| Test ID | Scenario | Input / Setup | Expected Result | Traceability | Status |
|---|---|---|---|---|---|
| UT-01 | Stop view below the scoring threshold | `STOP_VIEW`, `dwell_seconds=2.9` | The scoring engine returns `0` points. | FR-07, FR-10 / UC-03 / AC2 | Not Executed |
| UT-02 | Stop view at the scoring threshold | `STOP_VIEW`, `dwell_seconds=3.0` | The scoring engine returns `1` point before cooldown is applied. | FR-07, FR-10 / UC-03 / AC2 | Not Executed |
| UT-03 | Direct line tracking | `LINE_TRACKING` for line `1` | The scoring engine returns `3` points before cooldown is applied. | FR-08, FR-10 / UC-04 / AC2 | Not Executed |
| UT-04 | Duplicate event after 899 seconds | Same user and target. Simulate an existing Redis key with 1 second remaining. | Cooldown acquisition fails. The event is `SUPPRESSED_COOLDOWN` and adds `0` points. | FR-12, FR-13, NFR-04 / UC-03, UC-04 / AC3 | Not Executed |
| UT-05 | Eligible event at 900 seconds | Same user and target. Simulate that the previous key has expired and Redis creates a new key. | Cooldown acquisition succeeds. The event is `ACCEPTED` and starts a new 900-second cooldown. | FR-12, FR-13, NFR-04 / UC-03, UC-04 / AC3 | Not Executed |
| UT-06 | Ratio below the lower threshold | Current score `7`, baseline `10` | Ratio `0.70`, category `QUIETER`. | FR-16 / UC-05 / AC5 | Not Executed |
| UT-07 | Ratios at both category boundaries | Current scores `8` and `12`, each with baseline `10` | Ratios `0.80` and `1.20` both return `NORMAL`. | FR-16 / UC-05 / AC5 | Not Executed |
| UT-08 | Ratio above the upper threshold | Current score `13`, baseline `10` | Ratio `1.30`, category `BUSIER`. | FR-16 / UC-05 / AC5 | Not Executed |
| UT-09 | Missing or zero baseline | Current score `4`. Test with a missing baseline and with baseline `0`. | Both inputs return `INSUFFICIENT_DATA` with `ratio=null`. | FR-17 / UC-05 / AC5 | Not Executed |

#### 4.5.2 System-Level Test Scenarios
> **[Assigned to: Yusuf Büyüktaş]**  
> Include table covering: `ST-01` (E2E sign-in -> browse `19K` -> view stop -> demand indicator), `ST-02` (20 distinct synthetic users shifting demand category), `ST-03` (concurrent duplicate event suppression), `ST-04` (unauthorized token rejection & rate limit enforcement), `ST-05` (clean local setup rehearsal).

### 4.6 Requirements and Test Traceability Matrix (RTM)
> **[Assigned to: Yusuf Büyüktaş]**  
> Map each `FR` / `NFR` / `AC` to its Use Case(s) and Test Case(s), and maintain execution status (`Not Executed`, `Passed`, `Failed`, `Blocked`):

| Req ID | Related AC | Use Case(s) | Test Case ID(s) | Status |
|---|---|---|---|---|
| FR-01, FR-02, FR-03 | AC1, AC6 | UC-01 | ST-01, ST-04 | Not Executed |
| FR-04, FR-05, FR-06 | AC1 | UC-02 | ST-01 | Not Executed |
| FR-07, FR-08, FR-09, FR-10, FR-11 | AC2 | UC-03, UC-04 | UT-01, UT-02, UT-03 | Not Executed |
| FR-12, FR-13, NFR-04 | AC3 | UC-03, UC-04 | UT-04, UT-05, ST-03 | Not Executed |
| FR-14, FR-15, FR-16, FR-17, FR-18 | AC5 | UC-05 | UT-06, UT-07, UT-08, UT-09 | Not Executed |
| FR-19, FR-20 | AC4 | UC-06 | ST-02 | Not Executed |
| NFR-01, NFR-02 | AC6 | UC-01 | ST-04 | Not Executed |
| NFR-07 | AC7 | All | ST-05 | Not Executed |

### 4.7 Test Results (Optional / As Available)
> **[Assigned to: Yusuf Büyüktaş]**  
> Summarize executed test counts (passed / failed / coverage) once implementation tests run; note as *"Pending implementation execution"* in the Dec 1 draft if code tests are not yet executed.
