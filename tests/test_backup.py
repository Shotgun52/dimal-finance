from concurrent.futures import ThreadPoolExecutor
from copy import deepcopy
from threading import Barrier
import sqlite3

import pytest
from fastapi.testclient import TestClient

from backend.backup import MAX_BYTES
from backend.main import create_app


DAY = "2025-02-14"


@pytest.fixture
def client(tmp_path):
    with TestClient(create_app(tmp_path / "restore.sqlite3")) as test_client:
        yield test_client


@pytest.fixture
def legacy_backup():
    return {
        "schema_version": 1,
        "accounts": [
            {"id": 4, "name": "Source", "opening_cents": 1000},
            {"id": 5, "name": "Target", "opening_cents": 0},
        ],
        "entries": [
            {"id": 7, "kind": "transfer", "amount_cents": 137, "account_id": 4, "target_id": 5,
             "category": "Transfer", "day": DAY, "note": "Synthetic"},
        ],
        "goals": [{"id": 3, "name": "Synthetic goal", "target_cents": 10000, "saved_cents": 500}],
    }


def test_legacy_preview_then_restore(client, legacy_backup):
    initial = client.get("/api/export").json()
    preview = client.post("/api/restore/preview", json=legacy_backup)
    assert preview.status_code == 200
    assert preview.json() == {
        "schema_version": 1,
        "currency": "EUR",
        "counts": {"accounts": 2, "entries": 1, "goals": 1, "entry_history": 0},
        "can_restore": True,
    }
    assert client.get("/api/export").json() == initial

    response = client.post("/api/restore", json=legacy_backup)
    assert response.status_code == 200
    assert response.json()["can_restore"] is False
    state = client.get("/api/state", params={"month": DAY[:7]}).json()
    assert [row["balance_cents"] for row in state["accounts"]] == [863, 137]
    assert state["balance_cents"] == 1000
    assert state["income_cents"] == state["expense_cents"] == 0
    snapshot = client.get("/api/export").json()
    assert snapshot["schema_version"] == 2
    assert snapshot["accounts"][0]["opening_day"] is None
    assert snapshot["entries"][0]["revision"] == 1
    assert client.post("/api/restore/preview", json=legacy_backup).json()["can_restore"] is False
    assert client.post("/api/restore", json=legacy_backup).status_code == 409
    assert client.get("/api/export").json() == snapshot


def test_v2_round_trip_keeps_corrections_and_voided_ids(client, tmp_path):
    for name in ("Source", "Target"):
        assert client.post("/api/accounts", json={"name": name, "opening_day": DAY}).status_code == 201
    details = {"kind": "transfer", "amount_cents": 137, "account_id": 1, "target_id": 2, "day": DAY}
    transfer_id = client.post("/api/entries", json=details).json()["id"]
    assert client.put(f"/api/entries/{transfer_id}", json={**details, "amount_cents": 181, "revision": 1}).status_code == 200
    void_id = client.post("/api/entries", json=details).json()["id"]
    assert client.delete(f"/api/entries/{void_id}").status_code == 200
    expected = client.get("/api/export").json()
    assert expected["entry_history"][0]["after"]["amount_cents"] == 181
    assert expected["entry_history"][1]["action"] == "void"

    with TestClient(create_app(tmp_path / "roundtrip.sqlite3")) as restored:
        for field in ("currency", "history", "timestamp"):
            invalid = deepcopy(expected)
            if field == "currency":
                invalid["currency"] = "USD"
            elif field == "history":
                invalid["entry_history"][0]["after"]["amount_cents"] = 1
            else:
                invalid["entry_history"][0]["recorded_at"] = "2025-02-14x00:00:00.000000Z"
            assert restored.post("/api/restore", json=invalid).status_code == 422
            assert not restored.get("/api/export").json()["accounts"]

        assert restored.post("/api/restore", json=expected).status_code == 200
        assert restored.get("/api/export").json() == expected
        state = restored.get("/api/state", params={"month": DAY[:7]}).json()
        assert [row["balance_cents"] for row in state["accounts"]] == [-181, 181]
        assert restored.post("/api/entries", json=details).json()["id"] > void_id


@pytest.mark.parametrize("changes", [
    {"amount_cents": 1.5},
    {"amount_cents": True},
    {"amount_cents": 10**20},
    {"target_id": 4},
    {"target_id": 9999},
    {"day": "2999-01-01"},
    {"day": "20250214"},
])
def test_invalid_backup_records_leave_database_untouched(client, legacy_backup, changes):
    legacy_backup["entries"][0].update(changes)
    before = client.get("/api/export").json()
    response = client.post("/api/restore", json=legacy_backup)
    assert response.status_code == 422
    assert response.json() == {"detail": "Invalid backup records"}
    assert client.get("/api/export").json() == before


def test_restore_input_and_local_guards(client, legacy_backup):
    assert client.post("/api/restore", json=legacy_backup, headers={"Origin": "https://example.test"}).status_code == 403
    assert client.post("/api/restore", content="{}").status_code == 415
    json_header = {"Content-Type": "application/json"}
    assert client.post("/api/restore", content=b" " * (MAX_BYTES + 1), headers=json_header).status_code == 413
    duplicate = client.post(
        "/api/restore", content='{"schema_version": 1, "schema_version": 2, "private-field": ""}', headers=json_header,
    )
    assert duplicate.status_code == 422
    assert duplicate.json() == {"detail": "Invalid backup JSON"}


def test_restore_rolls_back_after_database_failure(client, tmp_path, legacy_backup):
    connection = sqlite3.connect(tmp_path / "restore.sqlite3")
    try:
        connection.execute("""
            CREATE TRIGGER reject_test_goal BEFORE INSERT ON goals
            BEGIN SELECT RAISE(ABORT, 'synthetic write failure'); END
        """)
        connection.commit()
    finally:
        connection.close()

    before = client.get("/api/export").json()
    assert client.post("/api/restore", json=legacy_backup).status_code == 422
    assert client.get("/api/export").json() == before


def test_two_restore_requests_cannot_both_write(client, legacy_backup):
    barrier = Barrier(2, timeout=5)

    def restore():
        barrier.wait()
        return client.post("/api/restore", json=legacy_backup).status_code

    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(restore)
        second = pool.submit(restore)
        assert sorted((first.result(), second.result())) == [200, 409]
    assert len(client.get("/api/export").json()["entries"]) == 1


def test_correction_rolls_back_if_imported_history_exhausts_ids(client, legacy_backup, tmp_path):
    assert client.post("/api/restore", json=legacy_backup).status_code == 200
    details = {key: value for key, value in legacy_backup["entries"][0].items() if key != "id"}
    assert client.put("/api/entries/7", json={**details, "amount_cents": 200, "revision": 1}).status_code == 200
    snapshot = client.get("/api/export").json()
    snapshot["entry_history"][0]["id"] = 2**53 - 1

    with TestClient(create_app(tmp_path / "max-history-id.sqlite3")) as restored:
        assert restored.post("/api/restore", json=snapshot).status_code == 200
        assert restored.put("/api/entries/7", json={**details, "amount_cents": 300, "revision": 2}).status_code == 409
        assert restored.get("/api/export").json() == snapshot
