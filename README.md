# DemandSense Bus

Intent-based public transport demand estimation.

SWE 305 — Software Project Management  
Sakarya University

## Project Overview

DemandSense Bus is a mobile prototype designed to estimate
public transport demand from user interactions with bus lines
and stops.

The system compares current interaction scores with historical
reference values and displays relative demand as:

- Quieter than usual
- Normal
- Busier than usual

The indicators represent estimated interest, not measured
passenger counts or actual vehicle occupancy.

## Planned Features

- User authentication
- Pilot bus line and stop listings
- Interaction-based demand scoring
- Historical baseline comparison
- Relative demand indicators
- Synthetic data generation
- A small admin and test panel
- Automated tests and setup documentation


## Scoring Rules

- Viewing a stop for at least 3 seconds: +1 point.
- Direct bus or line tracking: +3 points if the user has no active contribution on that line.
- If a user already earned +1 point from a stop view, subsequent line tracking adds +2 points, reaching the 3-point cap.
- Each user can contribute a maximum of 3 points per bus line within an active 15-minute (900-second) cooldown window.
- Repeated stop views on the same line do not add additional points during the active cooldown.
- Scoring and cooldown are enforced per `(user_id, line_id)` using Redis.


## Local Development Setup

Requirements are Git, Python 3.11 or newer (the isolated workflow used
Python 3.12), Docker with Compose and a Linux container engine, and Flutter
for either client. The accepted Flutter/Dart pair was 3.50.1/3.14.0.
Compose uses PostgreSQL 16 Alpine and Redis 7 Alpine. Backend dependency
pins are in [requirements.txt](backend/requirements.txt) and Flutter pins
are in [pubspec.lock](mobile/pubspec.lock).

The following steps prepare the local PostgreSQL and Redis
services, initialize the database, seed the required test
users, and run the backend tests.

### 1. Start PostgreSQL and Redis

Run from the project root:

```bash
docker compose up -d
```

Make sure Docker Desktop is running.

### 2. Prepare the Python Environment

Navigate to the backend directory:

```bash
cd backend
python -m venv .venv
```

Activate the virtual environment on Windows CMD:

```cmd
.venv\Scripts\activate.bat
```

Install the required dependencies:

```bash
python -m pip install -r requirements.txt
```

### 3. Configure the Environment

Copy `.env.example` to `.env` and configure the database
connection and other required settings.

On Windows CMD:

```cmd
copy .env.example .env
```

Set `DATABASE_URL` and `REDIS_URL` to your dedicated local services.
The checked-in `.env.example` contains loopback-only development examples
and a placeholder `JWT_SECRET`. Replace the placeholder with a locally
generated value. Defaults include `JWT_ALGORITHM=HS256`,
`JWT_EXPIRE_MINUTES=60`, `APP_TIMEZONE=Europe/Istanbul`,
`API_PREFIX=/api/v1` and `RATE_LIMIT_PER_MINUTE=60`.
The Compose file publishes ports on the host. Use it on an isolated
development machine and check for collisions before starting it. The
optional Compose override uses PostgreSQL port 55432 on loopback.

The PostgreSQL port in `DATABASE_URL` must match the
port exposed by your local Docker configuration.

Do not commit the `.env` file or real credentials.

### 4. Initialize and Seed the Database

Run these commands from the `backend` directory:

```bash
python -m alembic upgrade head
python -m app.db.seed
python -m app.simulation.seed_users
```

**Important:** The synthetic database integration tests
require 20 synthetic users to exist in PostgreSQL.

The command:

```bash
python -m app.simulation.seed_users
```

must be executed before running the full test suite on
a fresh local database.

The script is idempotent: running it again does not create
duplicate synthetic users.

### 5. Run Backend Tests

From the `backend` directory:

```bash
python -m pytest -q
```

The suite includes unit tests and PostgreSQL integration
tests. The Redis cooldown tests require a compatible local
Redis test server; tests may be skipped if it is unavailable.

### 6. Run Synthetic Demand Scenarios (Optional)

```bash
python -m app.simulation.generator --scenario quieter
python -m app.simulation.generator --scenario normal
python -m app.simulation.generator --scenario busier
```

These commands generate demand scenarios without inserting
new interaction events into PostgreSQL.

The persistent synthetic event simulation is available
separately through:

```bash
python -m app.simulation.seed_events
```

This writes test events to the local development database
and should not be used against production data.


## Project Documentation

- [Project Charter](docs/DemandSense_Project_Charter.pdf)
- [Project Plan Word](docs/DemandSense_Project_Plan_EN.docx)

- [Backend and isolated runtime setup](backend/README.md)
- [Passenger and admin Flutter setup](mobile/README.md)
- [API contract](docs/API_Contract.md)
- [Issue #12 test and acceptance evidence](docs/Project_Technical_Documents.md#48-issue-12-delivery-evidence)

The project plan contains the WBS, proposed responsibilities,
Gantt chart, activity network, critical path analysis,
cost estimates and risk mitigation plan.

## Team

| Member | Role |
|--------|------|
| Umut Arda Ekiz | Project Manager |
| Faruk Turnalı | Team Member |
| Ali Caner Sezer | Team Member |
| Ahmet Hilmi Güler | Team Member |
| Hüseyin Yılmaz | Team Member |
| Yusuf Büyüktaş | Team Member |
| Muhammet Ali Damgacı | Team Member |

## Project Status

Planning stage.

The implementation is planned for eight weeks.
Detailed assignments and technical choices in the project
plan are proposals for team review.
