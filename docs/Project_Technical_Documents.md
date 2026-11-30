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

*(Template to duplicate for UC-01 through UC-06)*

| Field | Details |
|---|---|
| **Use Case ID & Name** | UC-XX: [Name] |
| **Actors** | [Primary Actor(s)] |
| **Pre-conditions** | [What must be true before starting] |
| **Post-conditions** | [System state after successful completion] |
| **Typical Flow of Events** | 1. ... 2. ... 3. ... |
| **Alternative Flow of Events** | A1. ... |
| **Exceptional Flow of Events** | E1. ... |

---

## 3. Software Design

### 3.1 High-Level System Architecture
> **[Assigned to: Ali Caner Sezer]**  
> Insert architecture diagram (`docs/diagrams/system_architecture.png`) and a brief explanation covering: Flutter Mobile Client, Admin/Test Panel, FastAPI Backend (Auth, Transit, Ingestion, Scoring/Baseline modules), PostgreSQL (persistent data), and Redis (atomic cooldown & rate limiting).

### 3.2 Database Design
> **[Assigned to: Ahmet Hilmi Güler]**  
> Insert ER / Database Design diagram (`docs/diagrams/database_design.png`) showing entity names and relationships (e.g., `Users`, `BusLines`, `BusStops`, `LineStops`, `InteractionEvents`, `HistoricalBaselines`). Attribute details are optional per course guidelines.

### 3.3 Class Diagram
> **[Assigned to: Ahmet Hilmi Güler]**  
> Insert UML Class Diagram (`docs/diagrams/class_diagram.png`) showing core domain/service classes and their relationships (e.g., `AuthService`, `TransitService`, `EventIngestionService`, `ScoringEngine`, `CooldownManager`, `BaselineEvaluator`, `SimulationRunner`).

### 3.4 Sequence Diagrams
> **[Assigned to: Ali Caner Sezer]**  
> Insert Sequence Diagrams (`docs/diagrams/seq_*.png`) for key flows:
> 1. User Sign-In & JWT Verification
> 2. Interaction Event Ingestion + Redis Cooldown Check + Scoring
> 3. Relative Demand Query & Historical Baseline Comparison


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
> Include table covering: `UT-01` (2.9s -> 0), `UT-02` (3.0s -> +1), `UT-03` (direct tracking -> +3), `UT-04` (899s suppressed), `UT-05` (900s accepted), `UT-06` (ratio < 0.80 -> Quieter), `UT-07` (0.80 & 1.20 inclusive -> Normal), `UT-08` (ratio > 1.20 -> Busier), `UT-09` (missing/zero baseline -> Insufficient Reference Data).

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