from fastapi.testclient import TestClient

from app.core.security import create_access_token
from app.main import app

client = TestClient(app)
# /lines requires a Bearer token since #4; user 1 is the seeded demo account.
client.headers["Authorization"] = f"Bearer {create_access_token(1, 'user')}"


def test_list_lines_returns_pilot_line_19k() -> None:
    response = client.get("/api/v1/lines")
    assert response.status_code == 200
    body = response.json()
    assert "items" in body
    assert {"id": 1, "code": "19K", "name": "Kampüs / Merkez"} in body["items"]


def test_get_line_detail_returns_ordered_stops() -> None:
    response = client.get("/api/v1/lines/1")
    assert response.status_code == 200
    body = response.json()
    assert body["id"] == 1
    assert body["code"] == "19K"
    assert body["stops"] == [
        {"id": 100, "name": "Esentepe Kampüs Son Durak", "sequence": 1},
        {"id": 101, "name": "Mühendislik Fakültesi Durağı", "sequence": 2},
        {"id": 102, "name": "Serdivan Belediyesi", "sequence": 3},
        {"id": 103, "name": "Kent Meydanı", "sequence": 4},
        {"id": 104, "name": "Sakarya Park", "sequence": 5},
    ]


def test_get_nonexistent_line_returns_contract_404() -> None:
    response = client.get("/api/v1/lines/999")
    assert response.status_code == 404
    body = response.json()
    assert body["error"]["code"] == "NOT_FOUND"