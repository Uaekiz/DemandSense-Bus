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

Tests use fakes for the database and Redis, so they also run without Docker.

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
