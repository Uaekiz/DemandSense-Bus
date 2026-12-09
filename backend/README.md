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
