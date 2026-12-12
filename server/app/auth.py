"""认证：单一访问令牌 + KCV 二次校验。

- `Authorization: Bearer <token>`：令牌由服务端生成，客户端写在系统密钥库里。
- `X-Sync-Kcv`：客户端用主口令/恢复密钥派生出的密钥校验值。
  服务端只比对、不返回、不落日志，避免离线口令猜测。

即使令牌泄露，没有正确口令派生出的 KCV 也无法读写任何记录。
"""

from __future__ import annotations

import hmac
from typing import Optional

from fastapi import Header, HTTPException, Request, status

from .config import Settings
from .db import Store

KCV_HEADER = "x-sync-kcv"
SALT_META_KEY = "account_salt_b64"
KCV_META_KEY = "account_kcv_b64"


def require_token(
    request: Request,
    authorization: Optional[str] = Header(default=None),
) -> None:
    """校验 Bearer 令牌。"""
    settings: Settings = request.app.state.settings
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="缺少访问令牌",
            headers={"WWW-Authenticate": "Bearer"},
        )
    provided = authorization[7:].strip()
    if not hmac.compare_digest(provided, settings.token):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="访问令牌无效",
            headers={"WWW-Authenticate": "Bearer"},
        )


def require_kcv(
    request: Request,
    x_sync_kcv: Optional[str] = Header(default=None, alias="X-Sync-Kcv"),
) -> None:
    """校验密钥校验值：令牌之外的第二道门。"""
    store: Store = request.app.state.store
    expected = store.get_meta(KCV_META_KEY)
    if expected is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="同步账号尚未初始化",
        )
    if not x_sync_kcv or not hmac.compare_digest(x_sync_kcv.strip(), expected):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="密钥校验值不匹配",
        )
