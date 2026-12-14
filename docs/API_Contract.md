# DemandSense Bus — API Contract (v0.5 — All Core Decisions Resolved)

**Status:** Approved by Ahmet Hilmi Güler (#3) — initial draft by Ali Caner Sezer (#4, #7, #10). All open decisions in Section 7 are resolved.
**Date:** 2026-12-10
**Consumers:** Flutter mobile app (Faruk, #13), Admin/Test panel (Muhammet Ali, #12), Synthetic data/tests (Yusuf, #11 #14)

> Core endpoint paths, pilot IDs, line-based scoring/cooldown rules, response payloads and status codes are approved for implementation. Remaining open item is tracked in Section 7.
> Until the backend runs, the mobile app can use these exact JSON bodies as mock data.

---

## 1. General Conventions

| Topic | Rule |
|---|---|
| Base URL (local) | `http://localhost:8000/api/v1` |
| Base URL (Android emulator) | `http://10.0.2.2:8000/api/v1` (emulator cannot reach `localhost` of the host) |
| Format | JSON, UTF-8, `Content-Type: application/json` |
| Authentication | `Authorization: Bearer <access_token>` on every endpoint except `POST /auth/login` |
| Timestamps | ISO 8601, UTC, e.g. `2026-12-06T12:30:00Z` |
| IDs | Integers |
| User identity | Always derived from the JWT on the server. Clients never send `user_id` (FR-02) |

### 1.1 Standard Error Body

All errors use the same shape so the mobile app can show one generic error handler:

```json
{
  "error": {
    "code": "INVALID_CREDENTIALS",
    "message": "Email or password is incorrect."
  }
}
```

| HTTP | `code` | When |
|---|---|---|
| 400 | `INVALID_EVENT` | Body is valid JSON but breaks a business rule (e.g. `STOP_VIEW` without `stop_id`) |
| 401 | `INVALID_CREDENTIALS` | Wrong email/password at login |
| 401 | `TOKEN_MISSING` / `TOKEN_INVALID` / `TOKEN_EXPIRED` | Missing, malformed or expired JWT (FR-03) |
| 403 | `FORBIDDEN` | Valid token but insufficient role (e.g. normal user calling admin endpoints) |
| 404 | `NOT_FOUND` | Line or stop ID does not exist |
| 422 | `VALIDATION_ERROR` | Missing field / wrong type (FastAPI validation) |
| 429 | `RATE_LIMITED` | Too many requests; response includes `Retry-After` header (NFR-02) |
| 503 | `COOLDOWN_UNAVAILABLE` | Redis is down; event is not scored (NFR-05 safe failure) |
| 503 | `EVENT_NOT_SAVED` | Event could not be saved to PostgreSQL; cooldown is rolled back so the client may retry |
| 503 | `RATE_LIMIT_UNAVAILABLE` | Admin simulation rate-limit store (Redis) is unavailable (Section 6.1) |
| 503 | `SIMULATION_WORKER_UNAVAILABLE` / `SIMULATION_ISOLATION_FAILED` / `SIMULATION_FAILED` | Isolated admin simulation dispatch disabled, unavailable, or unverifiable (Section 6.1) |

---

## 2. Authentication (#4)

### 2.1 `POST /auth/login`

**Request**
```json
{
  "email": "demo@demandsense.local",
  "password": "Demo1234!"
}
```

**200 OK**
```json
{
  "access_token": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
  "token_type": "bearer",
  "expires_in": 3600,
  "user": {
    "id": 1,
    "email": "demo@demandsense.local",
    "display_name": "Demo User",
    "role": "user"
  }
}
```

**401** → `INVALID_CREDENTIALS`

### 2.2 `GET /auth/me`

Returns the `user` object of the current token. Used by the app on startup to check whether a stored token is still valid.

```json
{
  "id": 1,
  "email": "demo@demandsense.local",
  "display_name": "Demo User",
  "role": "user"
}
```

### 2.3 Demo Accounts (seeded)

| Email | Password | Role | Purpose |
|---|---|---|---|
| `demo@demandsense.local` | `Demo1234!` | `user` | Mobile demo |
| `admin@demandsense.local` | `Admin1234!` | `admin` | Admin/Test panel (FR-20) |

Synthetic users for the 20-user simulation: `sim01@demandsense.local` … `sim20@demandsense.local` (password defined by Yusuf's seed script).

**JWT payload:** `sub` (user id), `role`, `exp`. Token lifetime: 60 minutes (stateless). No refresh token in the prototype; on `TOKEN_EXPIRED` the app returns to the login screen.

---

## 3. Lines and Stops (#5 — Ahmet)

Pilot data IDs (finalized — every team member must use these exact values):

| Entity | ID | Value | Sequence |
|---|---|---|---|
| Line | `1` | `19K` – Kampüs / Merkez | — |
| Stop | `100` | Esentepe Kampüs Son Durak | 1 |
| Stop | `101` | Mühendislik Fakültesi Durağı *(primary pilot stop)* | 2 |
| Stop | `102` | Serdivan Belediyesi | 3 |
| Stop | `103` | Kent Meydanı | 4 |
| Stop | `104` | Sakarya Park | 5 |

### 3.1 `GET /lines`

**200 OK**
```json
{
  "items": [
    {
      "id": 1,
      "code": "19K",
      "name": "Kampüs / Merkez"
    }
  ]
}
```

### 3.2 `GET /lines/{line_id}`

**200 OK**
```json
{
  "id": 1,
  "code": "19K",
  "name": "Kampüs / Merkez",
  "stops": [
    { "id": 100, "name": "Esentepe Kampüs Son Durak", "sequence": 1 },
    { "id": 101, "name": "Mühendislik Fakültesi Durağı", "sequence": 2 },
    { "id": 102, "name": "Serdivan Belediyesi", "sequence": 3 },
    { "id": 103, "name": "Kent Meydanı", "sequence": 4 },
    { "id": 104, "name": "Sakarya Park", "sequence": 5 }
  ]
}
```

`sequence` is the stop order on the line. A stop can belong to several lines (`line_stops` table), which is why stop events must also carry `line_id` (FR-11).

**404** → `NOT_FOUND`

---

## 4. Interaction Events (#7)

### 4.1 `POST /events`

**Request — stop view**
```json
{
  "event_type": "STOP_VIEW",
  "line_id": 1,
  "stop_id": 101,
  "dwell_seconds": 4.2
}
```

**Request — direct line tracking**
```json
{
  "event_type": "LINE_TRACKING",
  "line_id": 1
}
```

| Field | Type | Rule |
|---|---|---|
| `event_type` | string | `STOP_VIEW` or `LINE_TRACKING` |
| `line_id` | int | Always required; must exist |
| `stop_id` | int | Required for `STOP_VIEW` and must belong to `line_id`; omitted for `LINE_TRACKING` |
| `dwell_seconds` | number | Required for `STOP_VIEW`, `>= 0`, measured by the app; omitted for `LINE_TRACKING` |

The client **does not** send a timestamp or user ID. The server sets `server_timestamp` and takes the user from the JWT (FR-09, FR-02). Users can browse all lines and stops freely; cooldown only limits score contribution, never screen access.

**Mobile note:** send `STOP_VIEW` once when the user leaves the stop screen, with the measured duration, **even if it is under 3 seconds**. The server decides the points, so the 2.9 s / 3.0 s rule is tested in one place (AC2). Pause the timer when the app goes to the background.

### 4.2 Responses

Every processed event returns **200 OK** with a `status`. A suppressed event is not an error for the app.

**Accepted — first stop view on line (+1)**
```json
{
  "event_id": 5021,
  "status": "ACCEPTED",
  "points": 1,
  "server_timestamp": "2026-12-06T12:30:00Z",
  "cooldown_until": "2026-12-06T12:45:00Z"
}
```

**Accepted — line tracking after prior stop view in active window (+2 upgrade to cap of 3)**
```json
{
  "event_id": 5023,
  "status": "ACCEPTED",
  "points": 2,
  "server_timestamp": "2026-12-06T12:33:00Z",
  "cooldown_until": "2026-12-06T12:48:00Z"
}
```

**Rejected because of active 900 s line cooldown or 3-point cap**
```json
{
  "event_id": null,
  "status": "SUPPRESSED_COOLDOWN",
  "points": 0,
  "server_timestamp": "2026-12-06T12:34:10Z",
  "retry_after_seconds": 830
}
```

**Stop view shorter than 3 seconds**
```json
{
  "event_id": 5022,
  "status": "NOT_ELIGIBLE",
  "points": 0,
  "server_timestamp": "2026-12-06T12:35:00Z"
}
```

| `status` | Points | Saved to DB? | Effect on 900 s window |
|---|---|---|---|
| `ACCEPTED` | `1` (first `STOP_VIEW` ≥ 3.0 s on line), `2` (`LINE_TRACKING` upgrading an active `+1` on same line), or `3` (direct `LINE_TRACKING` with `0` active points) | Yes (`event_id` assigned) | Starts or refreshes 900 s TTL |
| `NOT_ELIGIBLE` | `0` (`STOP_VIEW` < 3.0 s) | Yes (`event_id` assigned) | None |
| `SUPPRESSED_COOLDOWN` | `0` (already contributed for `STOP_VIEW` on this line, or reached 3-point cap) | No (`event_id: null`) | Existing cooldown continues |

Errors: `400 INVALID_EVENT`, `401`, `404`, `422`, `429`, `503 COOLDOWN_UNAVAILABLE`, `503 EVENT_NOT_SAVED`.

### 4.3 Cooldown & 15-Minute Contribution Cap *(Updated — Line-Based Rule)*

Scoring and cooldown are scoped strictly per **`(user_id, line_id)`** rather than per individual stop, so a user's demand contribution does not grow with the number of stops on a line. Within any 15-minute (900 s) window, a single user can contribute **at most 3 points** to a given line, reflecting their strongest boarding intent. Different users on the same line are evaluated independently.

**Redis Key Format (atomic via Lua script):**
- Key: `cooldown:{user_id}:LINE:{line_id}` (e.g., `cooldown:7:LINE:1`)
- Stored value: integer current contribution in the active window (`1` or `3`)
- TTL: `900` seconds (set on initial score and refreshed on `+1 -> +3` upgrade so the rolling 15-minute contribution can never exceed 3 points)

**State Transition Rules per `(user_id, line_id)`:**

| Current Active Contribution | Incoming Event | Result `status` | Awarded `points` | New Stored Value |
|---|---|---|---|---|
| `0` (no key) | `STOP_VIEW` (< 3.0 s) | `NOT_ELIGIBLE` | `0` | unchanged (`0`) |
| `0` (no key) | `STOP_VIEW` (≥ 3.0 s) | `ACCEPTED` | `+1` | `1` (TTL 900 s) |
| `0` (no key) | `LINE_TRACKING` | `ACCEPTED` | `+3` | `3` (TTL 900 s) |
| `1` (prior stop view) | `STOP_VIEW` (≥ 3.0 s, same or different stop on same line) | `SUPPRESSED_COOLDOWN` | `0` | unchanged (`1`) |
| `1` (prior stop view) | `LINE_TRACKING` | `ACCEPTED` | `+2` *(delta to reach 3)* | `3` (TTL 900 s) |
| `3` (cap reached) | `STOP_VIEW` (≥ 3.0 s) or `LINE_TRACKING` | `SUPPRESSED_COOLDOWN` | `0` | unchanged (`3`) |

> **Concurrency guarantee (AC3 / NFR-04):** Reading the current value, validating the transition, computing the awarded delta (`1`, `2`, or `3`), and setting the key/TTL must execute atomically inside Redis so concurrent requests from the same user cannot exceed 1 point for stop views or 3 points total for a line.
> **Shared stops (FR-11):** Because the key includes `line_id` (and `POST /events` always requires `line_id`), inspecting a shared stop under line `A` does not affect line `B`.

---

## 5. Demand Result (#10)

### 5.1 `GET /lines/{line_id}/demand`

**200 OK — positive baseline**
```json
{
  "line_id": 1,
  "category": "BUSIER",
  "label": "Busier than usual",
  "current_score": 13,
  "baseline_score": 10.0,
  "ratio": 1.3,
  "window": {
    "start": "2026-12-06T12:15:00Z",
    "end": "2026-12-06T12:30:00Z"
  },
  "calculated_at": "2026-12-06T12:30:00Z",
  "disclaimer": "Estimated from in-app interest. Not a passenger count or vehicle occupancy."
}
```

**200 OK — missing or zero baseline**
```json
{
  "line_id": 1,
  "category": "INSUFFICIENT_DATA",
  "label": "Insufficient reference data",
  "current_score": 4,
  "baseline_score": null,
  "ratio": null,
  "window": {
    "start": "2026-12-06T12:15:00Z",
    "end": "2026-12-06T12:30:00Z"
  },
  "calculated_at": "2026-12-06T12:30:00Z",
  "disclaimer": "Estimated from in-app interest. Not a passenger count or vehicle occupancy."
}
```

| `category` | Rule (ratio = current / baseline) | Suggested Turkish UI text |
|---|---|---|
| `QUIETER` | ratio < 0.80 | Normalden sakin |
| `NORMAL` | 0.80 ≤ ratio ≤ 1.20 | Normal |
| `BUSIER` | ratio > 1.20 | Normalden yoğun |
| `INSUFFICIENT_DATA` | baseline missing or 0 | Yetersiz referans verisi |

The app should switch on `category`, not on `label`. `disclaimer` must be visible on screen (NFR-08).

**404** → `NOT_FOUND`

---

## 6. Admin / Test Endpoints (#12)

Use [login and current-user lookup](#2-authentication-4) to authenticate.
Send the JWT as `Authorization: Bearer <access-token>`. The API resolves the
user in its database and requires the current `admin` role for simulation.

### 6.1 `POST /admin/scenarios/{name}/run`

The production path prefix defaults to `/api/v1`. Send JSON with exactly
`scenario` and `fixture`; the former must equal the path name. Valid names
are `quieter`, `normal`, and `busier`, with 7, 10 and 20 active participants
respectively. Both fixture choices use a pool of 20 synthetic users.
`pdf` and `markdown` select built-in fixture profiles, with baseline and
initial scores of 20/10 and 10/0 respectively. They require no input upload.

```http
POST /api/v1/admin/scenarios/quieter/run HTTP/1.1
Authorization: Bearer <access-token>
Content-Type: application/json

{"scenario":"quieter","fixture":"pdf"}
```

A 200 response represents a completed run. This example shows the shape of
the response. The accepted event array is abbreviated to one row.

```json
{
  "run_id": "00000000-0000-4000-8000-000000000001",
  "status": "completed",
  "scenario": "quieter",
  "fixture": "pdf",
  "line_id": 1,
  "stop_id": 101,
  "synthetic_user_pool_size": 20,
  "active_participant_count": 7,
  "baseline_score": 20,
  "baseline_slot": 21,
  "before": {"current_score": 10, "ratio": 0.5, "category": "QUIETER", "calculated_at": "2026-12-14T02:16:30Z"},
  "after": {"current_score": 17, "ratio": 0.85, "category": "NORMAL", "calculated_at": "2026-12-14T02:16:31Z"},
  "accepted_events": [{"participant_no": 1, "status": "ACCEPTED", "points": 1, "server_timestamp": "2026-12-14T02:16:31Z"}],
  "suppressed_events": [{"participant_no": 1, "status": "SUPPRESSED_COOLDOWN", "points": 0, "server_timestamp": "2026-12-14T02:16:31Z"}]
}
```

Errors use the [standard envelope](#11-standard-error-body). For example,
`{"error":{"code":"FORBIDDEN","message":"Admin role is required for this endpoint."}}`.

| HTTP | Code | Meaning |
|---|---|---|
| 401 | `TOKEN_MISSING`, `TOKEN_INVALID`, `TOKEN_EXPIRED` | Sign-in required or token no longer valid. |
| 403 | `FORBIDDEN` | The current user lacks the admin role. |
| 422 | `VALIDATION_ERROR` | Invalid scenario, fixture, body or path/body mismatch. |
| 429 | `RATE_LIMITED` | Per-admin simulation request window exceeded. `Retry-After` is an integer in seconds. |
| 503 | `RATE_LIMIT_UNAVAILABLE` | API cannot enforce the admin Redis rate limit. |
| 503 | `SIMULATION_WORKER_UNAVAILABLE` | Dispatch disabled, unavailable or refused. |
| 503 | `SIMULATION_ISOLATION_FAILED`, `SIMULATION_FAILED` | The isolated run or its result could not be verified. Partial isolated writes are possible. |

### 6.2 Same-origin requests and unknown outcomes

Serve the admin bundle and `/api/v1` on the same origin. Preserve
`Authorization` and `Retry-After` through the proxy. The API-to-manager
HTTP timeout is 240 seconds and the admin simulation client uses 270
seconds. Configure the proxy response timeout to allow the backend budget
and operational margin. Disable proxy retries for simulation POSTs.
A 429 countdown permits a manual submission once the wait expires. A
timeout, lost connection, malformed result or ambiguous 503 can leave a
run in progress or completed on the server. There is no public run status
or resume endpoint. A new POST creates a separate run. See the
[operator recovery procedure](../backend/README.md#troubleshooting-and-recovery).

---

## 7. Open Decisions

| # | Question | Owner | Status |
|---|---|---|---|
| 1 | Final stop list and IDs for line 19K | Ahmet (#3, #5) | **Resolved** (Stops `100`–`104` finalized in Section 3) |
| 2 | Cooldown target & 15-minute scoring cap (section 4.3) | Hüseyin (#8) & Ahmet (#3) | **Resolved (Updated)** — Line-scoped `cooldown:{user_id}:LINE:{line_id}` with max 3 points / 15 min (`STOP_VIEW` max +1 per line; `LINE_TRACKING` +3 or +2 upgrade) |
| 3 | Token lifetime and whether a refresh token is needed | Ali (#4) | **Resolved** (60 min, no refresh token, stateless JWT) |
| 4 | Rate limit values (e.g. 60 requests/min per user) and owner of implementation | Ali (#7) | **Resolved** (60 requests/min per user; returns `429 RATE_LIMITED` + `Retry-After`, implemented in #40) |
| 5 | Is `/stops/{stop_id}` needed, or is line detail enough for the stop screen? | Faruk (#6) | **Resolved** (Not needed; `GET /lines/{line_id}` is enough) |