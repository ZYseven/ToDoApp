"""FastAPI 入口：零知识同步 API。

端点一览：

| 方法 | 路径                | 说明                                   |
|------|---------------------|----------------------------------------|
| GET  | /healthz            | 存活检查（无需认证）                    |
| GET  | /v1/account         | 读取 salt 与是否已初始化（需令牌）       |
| POST | /v1/account         | 首次初始化 salt + KCV（需令牌）         |
| POST | /v1/account/verify  | 校验 KCV（需令牌）                      |
| GET  | /v1/records         | 增量拉取（需令牌 + KCV）                |
| POST | /v1/records/push    | 批量推送（需令牌 + KCV）                |
"""

from __future__ import annotations

import asyncio
import logging
from contextlib import asynccontextmanager
from typing import Optional

from fastapi import Depends, FastAPI, HTTPException, Query, Request, status

from .auth import KCV_META_KEY, SALT_META_KEY, require_kcv, require_token
from .config import Settings, load_settings
from .db import IncomingRecord, Store
from .schemas import (
    AcceptedRecord,
    AccountInitRequest,
    AccountStatus,
    ConflictRecord,
    PullResponse,
    PushRequest,
    PushResponse,
    VerifyRequest,
    VerifyResponse,
    WireRecord,
)

logger = logging.getLogger("todo_sync")

GC_INTERVAL_SECONDS = 6 * 3600


def create_app(settings: Optional[Settings] = None) -> FastAPI:
    """构造应用。测试时传入自定义 settings。"""
    resolved = settings or load_settings()
    store = Store(resolved.db_path)

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        app.state.settings = resolved
        app.state.store = store
        gc_task = asyncio.create_task(_gc_loop(store, resolved))
        try:
            yield
        finally:
            gc_task.cancel()

    app = FastAPI(
        title="轻待办 · 零知识同步",
        version="1.0.0",
        docs_url=None,
        redoc_url=None,
        openapi_url=None,
        lifespan=lifespan,
    )
    app.state.settings = resolved
    app.state.store = store

    @app.get("/healthz")
    def healthz() -> dict:
        return {"status": "ok", "server_seq": store.current_server_seq()}

    @app.get("/v1/account", response_model=AccountStatus)
    def get_account(request: Request, _: None = Depends(require_token)):
        salt = store.get_meta(SALT_META_KEY)
        return AccountStatus(initialized=salt is not None, salt_b64=salt)

    @app.post("/v1/account", response_model=AccountStatus)
    def init_account(
        body: AccountInitRequest,
        request: Request,
        _: None = Depends(require_token),
    ):
        created = store.set_meta_if_absent(SALT_META_KEY, body.salt_b64)
        if created:
            store.set_meta(KCV_META_KEY, body.kcv_b64)
        elif store.get_meta(KCV_META_KEY) != body.kcv_b64:
            # 已初始化且 KCV 不同：拒绝覆盖，避免误把另一套密钥写进来。
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="账号已初始化，密钥校验值不匹配",
            )
        return AccountStatus(
            initialized=True, salt_b64=store.get_meta(SALT_META_KEY)
        )

    @app.post("/v1/account/verify", response_model=VerifyResponse)
    def verify_account(
        body: VerifyRequest,
        request: Request,
        _: None = Depends(require_token),
    ):
        expected = store.get_meta(KCV_META_KEY)
        if expected is None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT, detail="账号尚未初始化"
            )
        return VerifyResponse(matched=expected == body.kcv_b64)

    @app.get("/v1/records", response_model=PullResponse)
    def pull_records(
        request: Request,
        since: int = Query(default=0, ge=0),
        limit: int = Query(default=200, ge=1),
        _: None = Depends(require_token),
        __: None = Depends(require_kcv),
    ):
        capped = min(limit, resolved.max_pull_limit)
        versions = store.pull(since=since, limit=capped)
        next_cursor = versions[-1].seq if versions else since
        server_seq = store.current_server_seq()
        return PullResponse(
            records=[WireRecord(**v.to_wire()) for v in versions],
            next_cursor=next_cursor,
            has_more=next_cursor < server_seq,
            server_seq=server_seq,
        )

    @app.post("/v1/records/push", response_model=PushResponse)
    def push_records(
        body: PushRequest,
        request: Request,
        _: None = Depends(require_token),
        __: None = Depends(require_kcv),
    ):
        if not body.records:
            return PushResponse(accepted=[], conflicts=[], server_seq=store.current_server_seq())
        if len(body.records) > resolved.max_push_records:
            raise HTTPException(
                status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                detail=f"单次最多推送 {resolved.max_push_records} 条",
            )

        incoming = [
            IncomingRecord(
                record_id=r.record_id,
                base_server_seq=r.base_server_seq,
                schema_version=r.schema_version,
                ciphertext_b64=r.ciphertext_b64,
                nonce_b64=r.nonce_b64,
                updated_at=r.updated_at,
                device_id=r.device_id,
                deleted=r.deleted,
            )
            for r in body.records
        ]
        outcomes = store.push(incoming)

        accepted = [
            AcceptedRecord(record_id=o.record_id, server_seq=o.server_seq)
            for o in outcomes
            if o.accepted
        ]
        conflicts = [
            ConflictRecord(
                record_id=o.record_id,
                server=WireRecord(**o.conflict.to_wire()),
            )
            for o in outcomes
            if not o.accepted and o.conflict is not None
        ]
        return PushResponse(
            accepted=accepted,
            conflicts=conflicts,
            server_seq=store.current_server_seq(),
        )

    return app


async def _gc_loop(store: Store, settings: Settings) -> None:
    """后台清理：过期墓碑与历史版本。"""
    while True:
        try:
            removed = store.gc(settings.tombstone_days)
            if removed:
                logger.info("gc removed %s rows", removed)
        except Exception as exc:  # noqa: BLE001 - 后台任务不能因单次失败退出
            logger.warning("gc failed: %s", exc)
        await asyncio.sleep(GC_INTERVAL_SECONDS)


# 启动方式：uvicorn app.main:create_app --factory
# 不在导入期创建应用，避免测试与 CLI 工具在 import 时就写数据目录。
