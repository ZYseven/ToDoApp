# 轻待办 · 零知识同步服务

只保存密文信封的极简同步后端。服务端**看不到**任何待办标题、备注或提醒规则——
它只负责给密文分配单调递增的版本号、做乐观锁冲突检测，并按游标增量下发。

## 目录结构

```
server/
├── app/
│   ├── main.py        # FastAPI 入口（--factory 启动）
│   ├── config.py      # 环境变量配置与令牌生成
│   ├── db.py          # SQLite append-only 版本日志
│   ├── auth.py        # Bearer 令牌 + KCV 双重校验
│   └── schemas.py     # 请求/响应模型
├── tests/
│   └── test_sync.py   # 协议端到端测试
├── Dockerfile
├── docker-compose.yml
└── requirements.txt
```

## 协议

| 方法 | 路径                | 认证        | 说明                                   |
|------|---------------------|-------------|----------------------------------------|
| GET  | `/healthz`          | 无          | 存活检查，返回当前 `server_seq`         |
| GET  | `/v1/account`       | 令牌        | 读取 salt 与是否已初始化                |
| POST | `/v1/account`       | 令牌        | 首次写入 salt + KCV（幂等，冲突返回 409）|
| POST | `/v1/account/verify`| 令牌        | 校验 KCV，不回显 KCV 本身               |
| GET  | `/v1/records`       | 令牌 + KCV  | 增量拉取：`since` 游标 + `limit`        |
| POST | `/v1/records/push`  | 令牌 + KCV  | 批量推送，带 `base_server_seq` 乐观锁   |

### 记录版本日志（append-only）

每次变更都插入新行，`seq` 自增充当同步游标：

```sql
CREATE TABLE record_versions (
    seq            INTEGER PRIMARY KEY AUTOINCREMENT,
    record_id      TEXT    NOT NULL,
    schema_version INTEGER NOT NULL,
    ciphertext_b64 TEXT    NOT NULL,   -- AES-256-GCM 密文（含 AuthTag）
    nonce_b64      TEXT    NOT NULL,   -- 96-bit 随机 nonce
    updated_at     INTEGER NOT NULL,   -- 客户端时间戳（UTC 毫秒）
    device_id      TEXT    NOT NULL,
    deleted        INTEGER NOT NULL DEFAULT 0
);
```

- **拉取**：`seq > cursor` 且为各记录最新版本的行，天然不漏变更；
- **冲突**：`base_server_seq` 与服务端最新 `seq` 不一致即判定冲突，
  并把服务端当前版本回传给客户端做合并；
- **GC**：后台每 6 小时清理过期墓碑（默认 90 天）与非最新历史版本。

## 部署

```bash
cd /home/ubuntu/todoapp-sync
docker compose up -d --build
```

- 容器监听 `8792`，只绑定宿主 Docker 网桥地址 `172.25.0.1`，
  公网访问经网关 nginx 反代（`todo.zybytes.space`）。
- 数据落在 `./data`（`sync.db` 与 `token.txt`）。
- **访问令牌**：首次启动时自动生成并写入 `data/token.txt`
  （也可用环境变量 `TODO_SYNC_TOKEN` 覆盖）。客户端在「设置 → 同步与加密」里填入。
  令牌与数据库都**不要**提交到仓库。

### 环境变量

| 变量                       | 默认值 | 说明                     |
|----------------------------|--------|--------------------------|
| `TODO_SYNC_DATA_DIR`       | `/data`| 数据目录                 |
| `TODO_SYNC_TOKEN`          | 自动生成 | 访问令牌               |
| `TODO_SYNC_TOMBSTONE_DAYS` | `90`   | 墓碑保留天数             |
| `TODO_SYNC_MAX_PUSH`       | `500`  | 单次推送条数上限         |
| `TODO_SYNC_MAX_PULL`       | `500`  | 单次拉取条数上限         |

## 本地测试

```bash
python -m venv .venv
./.venv/Scripts/python.exe -m pip install --index-url https://pypi.org/simple -r requirements.txt pytest httpx
./.venv/Scripts/python.exe -m pytest -q --basetemp=tmp/pytest
```

## 备份

`data/sync.db` 是唯一需要备份的文件。备份时建议先
`sqlite3 sync.db ".backup backup.db"`，避免拷到不一致的 WAL 快照。
