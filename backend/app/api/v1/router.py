"""Collects all /api/v1 routers. New modules add one include_router line here.

Planned (API contract):
    auth     -> POST /auth/login, GET /auth/me          (#4)
    transit  -> GET /lines, GET /lines/{id}             (#5)
    events   -> POST /events                            (#7)
    demand   -> GET /lines/{id}/demand                  (#10)
    admin    -> /admin/*                                (#12)
"""

from fastapi import APIRouter

from app.api.v1.endpoints import health

api_router = APIRouter()
api_router.include_router(health.router)
