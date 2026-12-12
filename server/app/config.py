"""运行期配置。全部通过环境变量注入，不写死任何路径或凭据。"""

from __future__ import annotations

import os
import secrets
from dataclasses import dataclass
from pathlib import Path


@dataclass(frozen=True)
class Settings:
    """服务配置。"""

    data_dir: Path
    token: str
    tombstone_days: int = 90
    max_push_records: int = 500
    max_pull_limit: int = 500

    @property
    def db_path(self) -> Path:
        return self.data_dir / "sync.db"

    @property
    def token_path(self) -> Path:
        return self.data_dir / "token.txt"


def load_settings() -> Settings:
    """读取环境变量；未提供令牌时在数据目录里生成并持久化一份。"""
    data_dir = Path(os.environ.get("TODO_SYNC_DATA_DIR", "/data")).resolve()
    data_dir.mkdir(parents=True, exist_ok=True)

    token = os.environ.get("TODO_SYNC_TOKEN", "").strip()
    token_path = data_dir / "token.txt"
    if not token:
        if token_path.exists():
            token = token_path.read_text(encoding="utf-8").strip()
        else:
            token = secrets.token_urlsafe(32)
            token_path.write_text(token + "\n", encoding="utf-8")
            try:
                token_path.chmod(0o600)
            except OSError:
                # 某些挂载卷不支持 chmod，忽略即可。
                pass

    return Settings(
        data_dir=data_dir,
        token=token,
        tombstone_days=int(os.environ.get("TODO_SYNC_TOMBSTONE_DAYS", "90")),
        max_push_records=int(os.environ.get("TODO_SYNC_MAX_PUSH", "500")),
        max_pull_limit=int(os.environ.get("TODO_SYNC_MAX_PULL", "500")),
    )
