"""SQLite 存储层：append-only 的记录版本日志。

每次变更都插入一行新的版本，`seq` 单调递增，天然充当同步游标。
服务端从不覆盖历史行，因此：

- 拉取只需 `seq > cursor`，不会漏掉任何变更；
- 冲突检测只需比较「该记录最新版本的 seq」与客户端带来的 `base_server_seq`；
- 旧版本与过期墓碑由后台 GC 清理。
"""

from __future__ import annotations

import sqlite3
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable, Optional

SCHEMA = """
CREATE TABLE IF NOT EXISTS record_versions (
    seq             INTEGER PRIMARY KEY AUTOINCREMENT,
    record_id       TEXT    NOT NULL,
    schema_version  INTEGER NOT NULL,
    ciphertext_b64  TEXT    NOT NULL,
    nonce_b64       TEXT    NOT NULL,
    updated_at      INTEGER NOT NULL,
    device_id       TEXT    NOT NULL,
    deleted         INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_record_versions_record
    ON record_versions (record_id, seq DESC);
CREATE INDEX IF NOT EXISTS idx_record_versions_updated
    ON record_versions (updated_at);

CREATE TABLE IF NOT EXISTS meta (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
"""


@dataclass(frozen=True)
class RecordVersion:
    """一条记录的一个版本（密文信封 + 服务端簿记字段）。"""

    seq: int
    record_id: str
    schema_version: int
    ciphertext_b64: str
    nonce_b64: str
    updated_at: int
    device_id: str
    deleted: bool

    def to_wire(self) -> dict:
        return {
            "server_seq": self.seq,
            "record_id": self.record_id,
            "schema_version": self.schema_version,
            "ciphertext_b64": self.ciphertext_b64,
            "nonce_b64": self.nonce_b64,
            "updated_at": self.updated_at,
            "device_id": self.device_id,
            "deleted": self.deleted,
        }


@dataclass(frozen=True)
class IncomingRecord:
    """客户端推送的一条待写入记录。"""

    record_id: str
    base_server_seq: int
    schema_version: int
    ciphertext_b64: str
    nonce_b64: str
    updated_at: int
    device_id: str
    deleted: bool


@dataclass(frozen=True)
class PushOutcome:
    """一条推送的处理结果。"""

    record_id: str
    accepted: bool
    server_seq: int
    conflict: Optional[RecordVersion] = None


class Store:
    """线程安全的薄封装：每次操作使用独立连接，靠 WAL 与 busy_timeout 兜底。"""

    def __init__(self, db_path: Path) -> None:
        self._db_path = db_path
        self._db_path.parent.mkdir(parents=True, exist_ok=True)
        with self._connect() as conn:
            conn.executescript(SCHEMA)
            conn.execute("PRAGMA journal_mode = WAL")
            conn.execute("PRAGMA synchronous = NORMAL")

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self._db_path, timeout=10.0, isolation_level=None)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA foreign_keys = ON")
        conn.execute("PRAGMA busy_timeout = 10000")
        return conn

    # ------------------------------------------------------------ meta

    def get_meta(self, key: str) -> Optional[str]:
        with self._connect() as conn:
            row = conn.execute("SELECT value FROM meta WHERE key = ?", (key,)).fetchone()
            return None if row is None else row["value"]

    def set_meta(self, key: str, value: str) -> None:
        with self._connect() as conn:
            conn.execute(
                "INSERT INTO meta (key, value) VALUES (?, ?) "
                "ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                (key, value),
            )

    def set_meta_if_absent(self, key: str, value: str) -> bool:
        """仅当键不存在时写入，返回是否写入成功。"""
        with self._connect() as conn:
            conn.execute("BEGIN IMMEDIATE")
            try:
                row = conn.execute(
                    "SELECT value FROM meta WHERE key = ?", (key,)
                ).fetchone()
                if row is not None:
                    conn.execute("COMMIT")
                    return False
                conn.execute(
                    "INSERT INTO meta (key, value) VALUES (?, ?)", (key, value)
                )
                conn.execute("COMMIT")
                return True
            except Exception:
                conn.execute("ROLLBACK")
                raise

    # --------------------------------------------------------- records

    def latest(self, record_id: str) -> Optional[RecordVersion]:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM record_versions WHERE record_id = ? "
                "ORDER BY seq DESC LIMIT 1",
                (record_id,),
            ).fetchone()
            return None if row is None else _to_version(row)

    def current_server_seq(self) -> int:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT COALESCE(MAX(seq), 0) AS s FROM record_versions"
            ).fetchone()
            return int(row["s"])

    def push(self, records: Iterable[IncomingRecord]) -> list[PushOutcome]:
        """整批在一个写事务里处理：要么全部判定完成，要么整体回滚。"""
        outcomes: list[PushOutcome] = []
        with self._connect() as conn:
            conn.execute("BEGIN IMMEDIATE")
            try:
                for record in records:
                    row = conn.execute(
                        "SELECT * FROM record_versions WHERE record_id = ? "
                        "ORDER BY seq DESC LIMIT 1",
                        (record.record_id,),
                    ).fetchone()
                    latest = None if row is None else _to_version(row)

                    if latest is not None and latest.seq != record.base_server_seq:
                        outcomes.append(
                            PushOutcome(
                                record_id=record.record_id,
                                accepted=False,
                                server_seq=latest.seq,
                                conflict=latest,
                            )
                        )
                        continue

                    cursor = conn.execute(
                        "INSERT INTO record_versions "
                        "(record_id, schema_version, ciphertext_b64, nonce_b64, "
                        " updated_at, device_id, deleted) VALUES (?, ?, ?, ?, ?, ?, ?)",
                        (
                            record.record_id,
                            record.schema_version,
                            record.ciphertext_b64,
                            record.nonce_b64,
                            record.updated_at,
                            record.device_id,
                            1 if record.deleted else 0,
                        ),
                    )
                    outcomes.append(
                        PushOutcome(
                            record_id=record.record_id,
                            accepted=True,
                            server_seq=int(cursor.lastrowid),
                        )
                    )
                conn.execute("COMMIT")
            except Exception:
                conn.execute("ROLLBACK")
                raise
        return outcomes

    def pull(self, since: int, limit: int) -> list[RecordVersion]:
        """返回 `seq > since` 且是各自记录最新版本的那些行，按 seq 升序。"""
        with self._connect() as conn:
            rows = conn.execute(
                """
                SELECT * FROM record_versions
                WHERE seq > ?
                  AND seq IN (
                      SELECT MAX(seq) FROM record_versions GROUP BY record_id
                  )
                ORDER BY seq ASC
                LIMIT ?
                """,
                (since, limit),
            ).fetchall()
            return [_to_version(row) for row in rows]

    def gc(self, tombstone_days: int) -> int:
        """清理：过期墓碑 + 非最新且过期的历史版本。返回删除行数。"""
        cutoff = int(time.time() * 1000) - tombstone_days * 24 * 3600 * 1000
        with self._connect() as conn:
            conn.execute("BEGIN IMMEDIATE")
            try:
                # 1. 过期墓碑：最新版本标记删除且时间早于保留期。
                conn.execute(
                    """
                    DELETE FROM record_versions
                    WHERE updated_at < ?
                      AND deleted = 1
                      AND seq IN (
                          SELECT MAX(seq) FROM record_versions GROUP BY record_id
                      )
                    """,
                    (cutoff,),
                )
                # 2. 非最新且过期的历史版本。
                conn.execute(
                    """
                    DELETE FROM record_versions
                    WHERE updated_at < ?
                      AND seq NOT IN (
                          SELECT MAX(seq) FROM record_versions GROUP BY record_id
                      )
                    """,
                    (cutoff,),
                )
                deleted = conn.total_changes
                conn.execute("COMMIT")
                return deleted
            except Exception:
                conn.execute("ROLLBACK")
                raise


def _to_version(row: sqlite3.Row) -> RecordVersion:
    return RecordVersion(
        seq=int(row["seq"]),
        record_id=row["record_id"],
        schema_version=int(row["schema_version"]),
        ciphertext_b64=row["ciphertext_b64"],
        nonce_b64=row["nonce_b64"],
        updated_at=int(row["updated_at"]),
        device_id=row["device_id"],
        deleted=bool(row["deleted"]),
    )
