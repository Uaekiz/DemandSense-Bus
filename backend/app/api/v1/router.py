"""Collects all /api/v1 routers. New modules add one include_router line here."""

from fastapi import APIRouter

from app.api.v1.endpoints import auth, demand, events, health, transit

api_router = APIRouter()
api_router.include_router(health.router)
api_router.include_router(auth.router)
api_router.include_router(transit.router)
api_router.include_router(events.router)
api_router.include_router(demand.router)