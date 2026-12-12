# 轻待办 · 液态玻璃双端待办

极简、离线优先、零知识端到端加密的待办应用。Windows 桌面 + Android 移动双端，
数据只落在本机一个加密目录里，同步时服务端只见密文。

## 目录结构

```
.
├── app/                     # Flutter 客户端（双端同一套代码）
│   ├── lib/
│   │   ├── core/            # 路径收敛、UUIDv7、时间摘要
│   │   ├── domain/          # 实体、重复规则、加密引擎、冲突消解
│   │   ├── infrastructure/  # 加密数据库、密钥库、通知桥接、同步客户端、桌面生命周期
│   │   ├── application/     # Riverpod 控制器：任务、提醒编排、同步编排、外观
│   │   ├── design_system/   # 液态玻璃外观：主题、玻璃表面、字体、间距
│   │   ├── features/        # 主屏、新建/编辑浮层、日历、设置、关闭确认、启动兜底
│   │   └── main.dart        # 启动装配
│   ├── assets/quotes/       # 每日一句离线句库
│   └── android/ windows/    # 平台工程
├── server/                  # 零知识同步服务（FastAPI + SQLite）
├── docs/                    # PRD 与设计规范提取稿
├── scripts/                 # 句库构建脚本
└── .workbuddy/memory/       # 开发日志
```

## 核心约定

### 本地数据

- 全部落在 `getApplicationSupportDirectory()/data/`：加密库 `vault.db` 与偏好 `prefs.json`。
- 整库加密：SQLite3MultipleCiphers，运行时探测可用方案（`aes256gcm` → `chacha20` →
  `aegis` → `sqlcipher`），密钥为系统密钥库保管的 32 字节随机数（`PRAGMA key = 'raw:…'`）。
- 加密底座不可用时**直接启动失败并显示原因**，绝不退化为明文库。
- 「设置 → 一键彻底清除」：取消全部闹钟 → 刷 WAL 关库 → 随机字节覆写后删除 →
  抹掉系统密钥库条目 → 删除偏好文件 → 退出进程。

### 提醒

| 平台 | 行为 |
|------|------|
| Android | `AlarmManager` 精确闹钟（`exactAllowWhileIdle`），杀后台、息屏、重启后仍准时；通知常驻，划掉或点动作才消失 |
| Windows | **不注册系统日程**：仅在进程存活（含最小化到后台）时由进程内定时器提醒；选择「退出应用」后进程归零，到点不再提醒 |

通知动作：「完成」直接改库并标记待同步；「推迟 30 分钟」注册一次性临时闹钟。

### 同步

- Pull-Then-Push 四阶段：拉取 → LWW 合并 → 推送（带 `base_server_seq` 乐观锁）→ 冲突重推。
- 冲突裁决：`updated_at` 大者胜；毫秒相等按 `device_id` 字典序，**两端结果必然一致**。
- 防丢字：败方的标题/备注若与胜方不同，追加到合并结果的备注里并标注
  `[冲突保留 · 设备 · 时间]`，用户手打的文字不会静默消失。
- 密钥：Argon2id(m=64MB,t=3,p=1) → Master Key → HKDF-SHA256 → DEK；
  KCV = HMAC-SHA256(DEK, 常量) 截 16 字节，用于校验口令与防错密钥写入。
  单条记录 AES-256-GCM + 96-bit nonce，AAD = `record_id|schema_version`。
- 主口令或恢复密钥**只在本地参与派生**，落进系统密钥库的只有 DEK / KCV / salt。

## 构建与运行

### 客户端

```bash
cd app
flutter pub get
flutter analyze
flutter build apk --debug          # Android
flutter build windows --release    # Windows（需开启开发者模式以支持插件符号链接）
```

### 服务端

见 [`server/README.md`](server/README.md)。部署在 `todo.zybytes.space`，
容器只绑宿主 Docker 网桥地址，公网经网关 nginx 反代。

## 第三方与许可

- 液态玻璃：`prism_ui`（FlClash 同款，GPL-3.0）
- 每日一句：`hitokoto-osc/sentences-bundle`（AGPL-3.0），许可证文本见
  `app/assets/quotes/LICENSE-sentences-bundle`
- 本项目仅供个人自用，不做分发。
