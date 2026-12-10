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
