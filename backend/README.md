# DemandSense Bus — Backend

Python / FastAPI backend. API rules: `docs/API_Contract.md`.

## Requirements

- Python 3.11 or newer (official Windows installer; use `py -3.11 -m venv .venv` if `python` points to MSYS2)
- Docker Desktop (for PostgreSQL and Redis)

## First-time setup (Windows PowerShell)

From the repository root:

```powershell
docker compose up -d
cd backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
copy .env.example .env
```

If PowerShell blocks `Activate.ps1`, run once:
`Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`

## Run

```powershell
cd backend
.\.venv\Scripts\Activate.ps1
uvicorn app.main:app --reload
```

- Health check: http://localhost:8000/api/v1/health → `{"status": "ok", ...}`
- Interactive API docs: http://localhost:8000/docs

## Tests

```powershell
cd backend
pytest
```

Some tests use fakes and run without Docker (`test_health`, `test_errors`, `test_security`, scoring/cooldown/baseline unit tests).
Tests that call the real database (`test_auth`, `test_transit`, `test_simulation_database`) need PostgreSQL running with the schema and seed data:

```powershell
docker compose up -d
alembic upgrade head
python -m app.db.seed
python -m app.simulation.seed_users
```

## Authentication (#4)

- `POST /api/v1/auth/login` with `{"email", "password"}` returns a JWT (`access_token`, 60 minutes).
- Send it as `Authorization: Bearer <access_token>` to every other endpoint except `/health`.
- Demo accounts (from `python -m app.db.seed`): `demo@demandsense.local` / `Demo1234!` (user), `admin@demandsense.local` / `Admin1234!` (admin).
- In http://localhost:8000/docs: call `/auth/login`, copy `access_token`, click **Authorize** and paste it.
- Protect a new endpoint with `current_user: User = Depends(get_current_user)` or admin-only with `Depends(require_admin)` from `app/api/deps.py`.

## Interaction events (#7)

- `POST /api/v1/events` with a Bearer token. Body: `{"event_type": "STOP_VIEW", "line_id": 1, "stop_id": 101, "dwell_seconds": 4.2}` or `{"event_type": "LINE_TRACKING", "line_id": 1}`.
- The server takes the user from the token and sets `server_timestamp`; `user_id` or timestamps in the body are ignored.
- Responses follow API Contract v0.4 section 4: `ACCEPTED` (+1 / +2 / +3), `NOT_ELIGIBLE` (stop view under 3 s, saved with 0 points), `SUPPRESSED_COOLDOWN` (not saved, `retry_after_seconds`).
- Max 3 points per user and line per 15 minutes (`CooldownManager`, Redis). Redis down -> `503 COOLDOWN_UNAVAILABLE`, nothing is saved.
- If PostgreSQL fails while saving, the cooldown just set is released (`CooldownManager.releaseCooldown`) and the API returns `503 EVENT_NOT_SAVED`; a retry is scored normally.
- Rate limit: 60 requests per user per minute (`RATE_LIMIT_PER_MINUTE` in `.env`). Above it -> `429 RATE_LIMITED` with a `Retry-After` header.
- `tests/test_events.py` needs PostgreSQL (migrated + seeded) and Redis from `docker compose up -d`.

## Demand result (#10)

- `GET /api/v1/lines/{line_id}/demand` with a Bearer token. Unknown line -> `404 NOT_FOUND`.
- `current_score` = sum of `ACCEPTED` points of all users on the line with `now - 15 min < server_timestamp <= now`.
- `BaselineEvaluator.evaluateDemand` compares it with the baseline of the same line and Europe/Istanbul 15-minute slot: `QUIETER` (< 0.80), `NORMAL` (0.80-1.20), `BUSIER` (> 1.20), `INSUFFICIENT_DATA` when the baseline is missing or 0 (`ratio` and `baseline_score` are `null`).
- `ratio` is rounded to 2 decimals; the category uses the unrounded value. Response format: API Contract v0.5 section 5.
- `tests/test_demand.py` fixes the clock to a past date, so other events in the database do not affect it.

## Database migrations (Alembic)

```powershell
alembic revision --autogenerate -m "describe change"
alembic upgrade head
```

New models must inherit from `app.db.base.Base` and be imported in `app/db/models.py`.

## Folder structure

```
backend/
  app/
    main.py              FastAPI app, error handlers, /api/v1 router
    core/config.py       settings from .env
    core/errors.py       standard error body {"error": {"code", "message"}}
    core/redis_client.py Redis connection (cooldown, rate limit)
    db/                  SQLAlchemy Base, models import list, DB session
    api/v1/router.py     list of all endpoint modules
    api/v1/endpoints/    one file per module (health, auth, transit, events, demand, admin)
  alembic/               migrations
  tests/
```

## Ports

| Service | Port |
|---|---|
| API | 8000 |
| PostgreSQL | 5432 |
| Redis | 6379 |

If port 5432 is already used by a locally installed PostgreSQL, stop that service or change the left side of `"5432:5432"` in `docker-compose.yml` and the port in `.env`.

## Optional isolated admin simulation runtime

Use a dedicated acceptance environment for the admin API's own authentication
database and rate-limit Redis. Start with the
[local setup and pilot seed](../README.md#local-development-setup) against
those dedicated targets. Run the API with the seeded pilot admin role, and
use deployment-provisioned credentials for shared environments. The API
process needs no Docker access. Keep the manager's Docker access and private
state separate from the API and browser.

Prepare a read-only backend snapshot for the worker containing the required
`app/`, `alembic/` and `alembic.ini` sources. Omit credentials, dotfiles,
caches, symlinks and junctions. The snapshot path cannot contain a comma.
Supply a JSON object that maps **every** snapshot file's relative POSIX path
to its SHA256 hex digest. Prepare local Linux PostgreSQL and Redis images
and a Linux runner image with Python, the packages in
[`requirements.txt`](requirements.txt), and the commands used by
[the provisioner](app/simulation/docker_worker.py) and
[worker](app/simulation/worker_entry.py). Pass full local `sha256:` image IDs
from the intended engine. The manager targets the Docker Desktop Linux
engine on Windows and the local Unix Docker socket on other hosts.

Create a private file containing 32 randomly generated bytes encoded as 64
lowercase hexadecimal characters. Give only the manager and API identities
access to it. Keep the SQLite ledger and evidence directory outside the
repository with restricted permissions. In this PowerShell example, the
variables represent operator-supplied paths and verified local image IDs.
Run from `backend/` in a configured Python environment.

```powershell
python -m app.simulation.manager --port 8765 --token-file $TokenFile `
  --ledger $LedgerFile --evidence-dir $EvidenceDirectory --docker $DockerExe `
  --snapshot $WorkerSnapshot --manifest $SnapshotManifest `
  --postgres-image $PostgresImageId --redis-image $RedisImageId --runner-image $RunnerImageId
```

In the separate API shell, retain the dedicated `DATABASE_URL`, `REDIS_URL`
and `JWT_SECRET` settings and start the opt-in application:

```powershell
$env:SIMULATION_MANAGER_PORT = '8765'
$env:SIMULATION_MANAGER_TOKEN_FILE = $TokenFile
python -m uvicorn app.simulation_api:app --host 127.0.0.1 --port 8000
```

The port accepts values from 1024 through 65535. The manager binds loopback
and uses signed `GET /ready` and `POST /runs` requests with nonce checks.
Expose only the application's API through the trusted web origin. The
ordinary `app.main:app` leaves dispatch disabled. Each run migrates and seeds
its own temporary PostgreSQL and Redis targets from the selected fixture.
See the [API contract](../docs/API_Contract.md#6-admin--test-endpoints-12)
and [live evidence](../docs/Project_Technical_Documents.md#48-issue-12-delivery-evidence).

### Troubleshooting and recovery

- For 401 or 403, verify the session and current database role. For 429,
  respect `Retry-After`. For worker unavailable, check the opt-in entry
  point, port, token-file permissions, snapshot hashes, pinned images and
  signed manager readiness. For rate-limit unavailable, check the dedicated
  API Redis endpoint.
- A timeout, disconnect, isolation error or unverifiable response can leave
  a run active or partially committed in its isolated fixture. Stop new
  submissions and preserve the ledger, archive and matching resources.
  Correlate the run ID, recorded ownership, exact container IDs and process
  state. Never replay an ambiguous request or reset the ledger to unblock it.
- Successful release requires validated evidence and confirmed worker
  cleanup. On cleanup failure, retain the unknown outcome and avoid
  automatic retries. For controlled shutdown, close the browser and stop
  ingress before stopping API and manager, after checking for in-flight
  work. Remove only completed, ownership-verified, stopped containers with
  preserved evidence and no recovery or external dependencies, using
  `docker rm <exact-container-id>`. Preserve failed, paused, unknown and
  shared resources. Avoid force removal, prune and broad Compose teardown.

The commands above document the implemented interface. Standard local Docker
Compose setup and seeding were rehearsed from a clean database; the optional
isolated Docker manager workflow above was verified against prepared isolated
inputs rather than a fresh host rehearsal.
