"""The standard error body (API contract 1.1) is used for every error."""

from fastapi import APIRouter
from pydantic import BaseModel

from app.core.errors import ApiError
from app.main import app

_router = APIRouter()


class _Body(BaseModel):
    line_id: int


@_router.get("/_test/api-error")
def _raise_api_error():
    raise ApiError(400, "INVALID_EVENT", "stop_id is required for STOP_VIEW.")


@_router.post("/_test/validation")
def _needs_body(body: _Body):
    return body


app.include_router(_router)


def test_unknown_url_returns_contract_error(make_client):
    response = make_client().get("/api/v1/does-not-exist")

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "NOT_FOUND"


def test_api_error_uses_contract_shape(make_client):
    response = make_client().get("/_test/api-error")

    assert response.status_code == 400
    assert response.json() == {
        "error": {"code": "INVALID_EVENT", "message": "stop_id is required for STOP_VIEW."}
    }


def test_validation_error_uses_contract_shape(make_client):
    response = make_client().post("/_test/validation", json={"line_id": "abc"})

    assert response.status_code == 422
    body = response.json()
    assert body["error"]["code"] == "VALIDATION_ERROR"
    assert "line_id" in body["error"]["message"]
