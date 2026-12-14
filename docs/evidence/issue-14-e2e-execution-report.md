# Issue #14 — End-to-End Scenario Execution Report



**Project:** DemandSense Bus

**Issue:** #14 — [N][WBS 7.3] End-to-end scenario testing

**Execution Date:** December 14, 2026

**Environment:** Windows, Python 3.13.17, FastAPI, PostgreSQL, Redis, Flutter 3.50.3, Dart 3.14.3

**Repository Branch:** `main`

**Purpose:** Record the verified execution results of system-level scenarios ST-01 through ST-05.



## 1. Execution Summary



| Test ID | Scenario | Status | Summary |

|---|---|---|---|

| ST-01 | End-to-End Passenger Workflow | Partially Passed | Authentication, line/stop retrieval, event submission, demand API and manual Flutter UI navigation were verified. Client-side dwell measurement remains unverified. |

| ST-02 | Twenty-User Synthetic Demand Simulation | Partially Passed | Twenty synthetic events were persisted and the BUSIER classification was verified through the demand API. Events were inserted directly into PostgreSQL rather than submitted through the API. |

| ST-03 | Concurrent Duplicate Interaction Suppression | Partially Passed | Automated access and abuse test module passed. Live concurrent requests against Redis were not independently verified. |

| ST-04 | Authentication and API Security | Passed | JWT authentication, authorization and event rate limiting were verified. |

| ST-05 | Clean Local Installation and Setup | Partially Passed | Existing local environment, migrations, service health and backend/mobile test suites were verified. A fresh-machine installation was not performed. |



## 2. Test Environment



- Repository: `Uaekiz/DemandSense-Bus`

- Backend: FastAPI with Python 3.13.17

- Database: PostgreSQL running through Docker Compose

- Cache and cooldown service: Redis running through Docker Compose

- Backend URL: `http://127.0.0.1:8000`

- API documentation: `http://127.0.0.1:8000/docs`

- Flutter SDK: 3.50.3

- Dart SDK: 3.14.3

- Database migration revision: `fc9399e819c2 (head)`



The local PostgreSQL container used host port 5433 because port 5432 was already occupied by a Windows PostgreSQL service. Redis was available on port 6379.



## 3. Detailed Scenario Results



### ST-01 — End-to-End Passenger Workflow



**Status: Partially Passed**



Verified operations:



1. Passenger demo account authentication succeeded.

2. JWT-protected `GET /api/v1/auth/me` returned the authenticated passenger.

3. `GET /api/v1/lines` returned the pilot line `19K — Kampüs / Merkez`.

4. `GET /api/v1/lines/1` returned the pilot stops, including stop `101 — Mühendislik Fakültesi Durağı`.

5. `POST /api/v1/events` accepted an eligible `STOP_VIEW` event with a dwell time of 3 seconds.

6. `GET /api/v1/lines/1/demand` returned the updated demand information.



Observed event response:



- Status: `ACCEPTED`

- Points: `1`

- Event ID: `296`



Observed demand response after the event:



- Current score: `1`

- Baseline score: `10`

- Ratio: `0.1`

- Category: `QUIETER`



**Flutter UI validation (manual):**

The Flutter application was launched in Chrome using `flutter run -d chrome`.

The following UI operations were manually observed:

1. The application launched without a visible runtime error.
2. Passenger demo account login succeeded.
3. The `19K` line and its stop list were displayed.
4. The demand indicator was visible in the passenger interface.
5. The user selected `Mühendislik Fakültesi` stop and waited.
6. After navigating away and returning to the stop, the displayed demand category was observed to have changed from `QUIETER` to `NORMAL`.

**Limitation:** The UI navigation and demand indicator were manually observed, but no visible countdown or dwell timer was found. The client-side dwell measurement was therefore not independently verified, and the manually observed UI behavior is not treated as proof that the API event with a 3-second dwell value originated from the Flutter client.



### ST-02 — Twenty-User Synthetic Demand Simulation



**Status: Partially Passed**



The deterministic generator was executed using:



`python -m app.simulation.generator --scenario busier --seed 42`



Observed result:



- Generated users: `20`

- Generated interaction events: `20`

- Current score: `20`

- Baseline score: `10.0`

- Demand ratio: `2.00`

- Expected category: `BUSIER`

- Calculated category: `BUSIER`



The database seeding command was also executed:



`python -m app.simulation.seed_users`



All 20 synthetic users already existed, so no duplicate users were inserted.



The event seeding command was executed:



`python -m app.simulation.seed_events`



Observed result:



- Generated events: `20`

- Newly inserted events: `20`

- Skipped recent events: `0`

- Total database events: `41`

- Current 15-minute score: `20`

- Historical baseline: `10.0`

- Demand category: `BUSIER`



Finally, `GET /api/v1/lines/1/demand` returned:



- Current score: `20`

- Baseline score: `10`

- Ratio: `2.0`

- Category: `BUSIER`



**Limitation:** The 20 events were inserted directly into PostgreSQL by the seed script. This verifies persistence and demand aggregation, but does not verify 20 separate authenticated API submissions or Redis cooldown behavior for those events.



### ST-03 — Concurrent Duplicate Interaction Suppression



**Status: Partially Passed**



Command executed from the backend environment:



`python -m pytest tests/test_access_and_abuse.py -v`



Observed result:



- Passed: `58`

- Failed: `0`

- Skipped: `0`

- Duration: `364.30 seconds`

- Warnings: `1`



The automated test module completed successfully and covers access and abuse protections, including cooldown, duplicate suppression and concurrency-related behavior.



**Limitation:** These automated tests use the project's test fixtures and dependency isolation where configured. A separate live concurrent request test against the running PostgreSQL and Redis services was not performed as part of this execution.



### ST-04 — Authentication and API Security



**Status: Passed**



The following checks were performed:



| Check | Expected Result | Observed Result |

|---|---|---|

| Missing JWT on protected endpoint | HTTP 401 | `TOKEN_MISSING` |

| Invalid JWT | HTTP 401 | `TOKEN_INVALID` |

| Valid passenger JWT | Authorized access | Passenger identity returned |

| Passenger accessing admin-only endpoint | HTTP 403 | `FORBIDDEN` |

| Event rate limit | HTTP 429 after configured limit | 60 requests passed rate-limit checks; request 61 was rejected |



The rate-limit test submitted 61 sequential event requests using a synthetic test account.



Observed totals:



- Requests passing rate-limit checks: `60`

- Rate-limited requests: `1`

- Other errors: `0`



The test confirmed that the configured limit of 60 requests per user per minute was enforced.



### ST-05 — Clean Local Installation and Setup



**Status: Partially Passed**



The following local setup and validation steps were completed:



- PostgreSQL and Redis containers started successfully.

- Database connection and Redis connectivity were verified.

- Alembic reported revision `fc9399e819c2 (head)`.

- `pip check` reported no broken requirements.

- FastAPI health endpoint returned:



`{"status":"ok","checks":{"database":"ok","redis":"ok"}}`



Backend regression execution:



- Command: `python -m pytest`

- Passed: `285`

- Skipped: `20`

- Warnings: `1`

- Failed: `0`

- Duration: `1116.73 seconds`



Flutter validation:



- `flutter pub get`: successful

- `flutter analyze`: no issues found

- `flutter test`: `507` tests passed



**Limitation:** Validation was performed in the existing local development environment. A fresh clone and installation on a separate clean machine were not performed.



## 4. Blocked and Deferred Checks



The optional isolated admin simulation manager was not available in the running local setup.



A request to `POST /api/v1/admin/scenarios/{name}/run` returned:



- HTTP status: `503`

- Error code: `SIMULATION_WORKER_UNAVAILABLE`

- Message: `No simulation worker is available.`



The ordinary backend and PostgreSQL/Redis Compose services were running, but the separate simulation manager/worker runtime was not configured for this execution.



Therefore, the optional isolated manager workflow is recorded as blocked in this local environment, not as a failure of the core demand API.



## 5. Evidence and Supporting Records



Existing evidence files:



- `pdf-quieter-result.png`

- `markdown-busier-events.png`



These images belong to the previously documented Issue #12 admin simulation delivery in Section 4.8. They are retained as supporting project evidence and are not presented as screenshots of the separate December 14 local API execution.



Additional execution evidence is available in the command outputs and API responses recorded during the December 14 test session.



## 6. Overall Conclusion



The December 14 execution verified important backend, database, authentication, authorization, rate-limiting, synthetic demand and Flutter regression behaviors.



ST-04 passed within the tested scope. ST-01, ST-02, ST-03 and ST-05 were partially passed because their complete end-to-end acceptance conditions were not all exercised against the live integrated application.



The results distinguish automated tests, direct database seeding, live API checks and UI-level verification.

The Flutter passenger interface was manually exercised, but client-side dwell measurement and live Redis concurrency behavior were not independently verified. No unexecuted test is reported as passed.


**Final assessment:** Issue #14 has substantial verified execution evidence, but complete end-to-end passenger acceptance and the remaining live integration checks require further validation.
