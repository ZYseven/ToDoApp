"""同步协议端到端测试：覆盖账号初始化、KCV 校验、乐观锁冲突与墓碑 GC。"""

from __future__ import annotations

import base64
import os
import sys
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.config import Settings  # noqa: E402
from app.main import create_app  # noqa: E402

TOKEN = "test-token"
SALT = base64.b64encode(b"0123456789abcdef").decode()
KCV = base64.b64encode(b"kcv-0123456789ab").decode()


@pytest.fixture()
def client(tmp_path: Path):
    settings = Settings(data_dir=tmp_path, token=TOKEN, tombstone_days=90)
    app = create_app(settings)
    with TestClient(app) as c:
        yield c


def auth(headers: dict | None = None) -> dict:
    base = {"Authorization": f"Bearer {TOKEN}"}
    if headers:
        base.update(headers)
    return base


def init_account(client: TestClient) -> None:
    res = client.post(
        "/v1/account", json={"salt_b64": SALT, "kcv_b64": KCV}, headers=auth()
    )
    assert res.status_code == 200, res.text


def record(record_id: str, base_seq: int = 0, body: str = "cipher") -> dict:
    return {
        "record_id": record_id,
        "base_server_seq": base_seq,
        "schema_version": 1,
        "ciphertext_b64": base64.b64encode(body.encode()).decode(),
        "nonce_b64": base64.b64encode(b"nonce-12byte").decode(),
        "updated_at": 1_700_000_000_000,
        "device_id": "device-a",
        "deleted": False,
    }


def test_healthz_needs_no_auth(client: TestClient) -> None:
    res = client.get("/healthz")
    assert res.status_code == 200
    assert res.json()["status"] == "ok"


def test_requires_token(client: TestClient) -> None:
    assert client.get("/v1/account").status_code == 401
    assert (
        client.get("/v1/account", headers={"Authorization": "Bearer nope"}).status_code
        == 401
    )


def test_account_init_and_conflict(client: TestClient) -> None:
    assert client.get("/v1/account", headers=auth()).json() == {
        "initialized": False,
        "salt_b64": None,
    }
    init_account(client)

    # 重复初始化且 KCV 不同 → 拒绝覆盖。
    res = client.post(
        "/v1/account",
        json={"salt_b64": SALT, "kcv_b64": base64.b64encode(b"other-kcv-value!").decode()},
        headers=auth(),
    )
    assert res.status_code == 409

    # 相同 KCV 幂等。
    init_account(client)


def test_verify_kcv(client: TestClient) -> None:
    init_account(client)
    ok = client.post("/v1/account/verify", json={"kcv_b64": KCV}, headers=auth())
    assert ok.json()["matched"] is True
    bad = client.post(
        "/v1/account/verify",
        json={"kcv_b64": base64.b64encode(b"wrong-kcv-bytes").decode()},
        headers=auth(),
    )
    assert bad.json()["matched"] is False


def test_push_requires_kcv_header(client: TestClient) -> None:
    init_account(client)
    res = client.post("/v1/records/push", json={"records": [record("a")]}, headers=auth())
    assert res.status_code == 403

    res = client.post(
        "/v1/records/push",
        json={"records": [record("a")]},
        headers=auth({"X-Sync-Kcv": base64.b64encode(b"wrong").decode()}),
    )
    assert res.status_code == 403


def test_push_and_pull_roundtrip(client: TestClient) -> None:
    init_account(client)
    headers = auth({"X-Sync-Kcv": KCV})

    pushed = client.post(
        "/v1/records/push", json={"records": [record("a"), record("b")]}, headers=headers
    )
    assert pushed.status_code == 200
    body = pushed.json()
    assert len(body["accepted"]) == 2
    assert body["conflicts"] == []

    pulled = client.get("/v1/records?since=0", headers=headers)
    assert pulled.status_code == 200
    ids = {r["record_id"] for r in pulled.json()["records"]}
    assert ids == {"a", "b"}
    assert pulled.json()["has_more"] is False


def test_optimistic_lock_conflict(client: TestClient) -> None:
    init_account(client)
    headers = auth({"X-Sync-Kcv": KCV})

    first = client.post(
        "/v1/records/push", json={"records": [record("a")]}, headers=headers
    ).json()
    seq = first["accepted"][0]["server_seq"]

    # 另一个设备基于旧版本推送 → 冲突，并带回服务端当前版本。
    stale = record("a", base_seq=0, body="stale")
    res = client.post(
        "/v1/records/push", json={"records": [stale]}, headers=headers
    ).json()
    assert res["accepted"] == []
    assert len(res["conflicts"]) == 1
    conflict = res["conflicts"][0]
    assert conflict["record_id"] == "a"
    assert conflict["server"]["server_seq"] == seq

    # 基于正确版本重推 → 接受，且产生新 seq。
    retry = record("a", base_seq=seq, body="merged")
    res = client.post(
        "/v1/records/push", json={"records": [retry]}, headers=headers
    ).json()
    assert res["accepted"][0]["server_seq"] > seq


def test_pull_returns_only_latest_version(client: TestClient) -> None:
    init_account(client)
    headers = auth({"X-Sync-Kcv": KCV})

    first = client.post(
        "/v1/records/push", json={"records": [record("a", body="v1")]}, headers=headers
    ).json()
    seq = first["accepted"][0]["server_seq"]
    client.post(
        "/v1/records/push",
        json={"records": [record("a", base_seq=seq, body="v2")]},
        headers=headers,
    )

    pulled = client.get("/v1/records?since=0", headers=headers).json()
    assert len(pulled["records"]) == 1
    assert pulled["records"][0]["record_id"] == "a"
    # 最新版本的密文应当是 v2。
    assert base64.b64decode(pulled["records"][0]["ciphertext_b64"]).decode() == "v2"


def test_pull_cursor_is_incremental(client: TestClient) -> None:
    init_account(client)
    headers = auth({"X-Sync-Kcv": KCV})

    client.post("/v1/records/push", json={"records": [record("a")]}, headers=headers)
    cursor = client.get("/v1/records?since=0", headers=headers).json()["next_cursor"]

    client.post("/v1/records/push", json={"records": [record("b")]}, headers=headers)
    incremental = client.get(
        f"/v1/records?since={cursor}", headers=headers
    ).json()
    assert [r["record_id"] for r in incremental["records"]] == ["b"]


def test_tombstone_gc(tmp_path: Path) -> None:
    from app.db import IncomingRecord, Store

    store = Store(tmp_path / "gc.db")
    old = 1_600_000_000_000
    store.push(
        [
            IncomingRecord(
                record_id="gone",
                base_server_seq=0,
                schema_version=1,
                ciphertext_b64="x",
                nonce_b64="y",
                updated_at=old,
                device_id="d",
                deleted=True,
            )
        ]
    )
    assert store.current_server_seq() == 1
    removed = store.gc(tombstone_days=90)
    assert removed >= 1
    assert store.latest("gone") is None
