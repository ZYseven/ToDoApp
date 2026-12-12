<!-- Page 1 -->

# 极简液态玻璃双端待办软件（MVP）PRD 与工

# 程架构文档

产品定位：一款面向个人日常使用的跨平台（Windows 桌面端 + Android 移动端）极简待办与提醒 工具。核心设计哲学为 离线优先（Local-First）、零知识端到端加密（E2EE）、Apple Liquid Glass 级视觉动效、零后台进程残留与零数据污染。

## 一、MVP 范围界定与产品需求（PRD）

1. 功能边界矩阵

模块 MVP 必做范围（V1.0） 明确不做（延后至 V2 或永不 做）

首页与每日一句 顶部离线每日一句（含出处， 按日期确定性映射）；支持手 动换一句；列表上滑平滑淡 隐 联网推荐流、句子点赞收藏 社区、自定义字体商城

待办核心流 两段式极简列表（即将提醒 / 未解决事项）；标题、备注、 完成状态、软删除；底部折 叠已完成抽屉 多级子任务、看板视图、标 签体系、优先级打分、番茄 钟、附件/图片上传

提醒系统 单次定时、多日离散日期选 择（如本周二/四/六同时 间）、基础周期重复；到点 强提醒，仅在用户手动划掉 或点完成时消失 地理围栏提醒、协作指派提 醒、短信/邮件推送

按需云同步 自建个人服务器中转；顶部 胶囊一键手动同步 + 可选启 动同步；断网完全可用；端到 端密文存储 实时毫秒级 WebSocket 协 同编辑、多人共享清单、第 三方网盘 OAuth

审美与动效 三层 Z 轴材质分离；浅/深色 切换；液态玻璃「通透 / 柔雾 / 省电」三档；全链路物理弹 簧可打断动效 主题商店、复杂皮肤自定 义、过度装饰粒子特效

数据主权与退出 本地整库 AES-256 加密； 云端明文搜索、遥测埋点、


<!-- Page 2 -->

Windows 单目录收敛与真退 出（零后台常驻）；一键零残 留粉碎本地数据 后台静默自动更新守护进程

### 2. 核心页面与交互规格

- 主工作台（唯一主屏）

○ 顶部呼吸区：轻量衬线体展示每日一句与出处，右上角悬浮液态玻璃同步胶囊（常态显示 已 同步 / 仅本地 / 待同步 N 项，轻点触发同步并弹性延展流光，不弹遮挡式 Toast）。

○ 双段列表区：上方「即将提醒」按最近触发时间升序排列；下方「未解决事项」按创建时间倒 序排列。单条卡片严控 3 项元素：左侧流体勾选环、中间正文、右侧等宽数字（ tabular-nums）时间摘要（如 今天 20:00、3 天 · 09:30）。 ○ 底部操控岛：移动端沉底至拇指热区（左侧 待办 / 日历概览 切换，右侧独立 + 号液态玻璃胶 囊）；桌面端默认 420×680 紧凑悬浮便签窗，宽度大于 760px 自动平滑展开为「左列表 + 右 详情/每日一句画框」双栏。

- 新建与编辑浮层（原地液化展开）

○ 点击 +（或桌面端 Ctrl + N）由按钮原地弹簧形变为玻璃卡片，默认聚焦标题输入，回车即保 存为未解决事项。

○ 快捷胶囊支持 今天、明天、自选时刻、多日提醒。多日提醒展开极简月历网格，支持直接点 选多个离散日期并共享同一提醒时刻，下方生成自然语言确认条。

- 轻量设置浮层

○ 收口为 4 项：服务器与加密密钥管理、玻璃档位与外观、桌面退出与提醒模式说明、本地数 据目录查看与一键彻底清除。

### 3. 非功能性验收指标（SLO）

指标项 目标红线

帧率与动效 移动端与桌面端列表滚动、浮层液化展开稳 定跑满屏幕刷新率（60Hz/120Hz），单帧渲染 耗时不超过 8ms（120Hz 档）

冷启动速度 本地打开至首屏待办与每日一句渲染完成小 于 600ms（全程零网络阻塞）

内存与后台占用 Windows 端运行态常驻内存控制在 120MB 以内；点击关闭按钮后 1 秒内任务管理器进 程数归零、内存占用 0MB

数据安全性 本地数据库文件静态加密；服务端数据库仅 存密文与不可逆同步游标，无法还原任何待


<!-- Page 3 -->

办正文与备注

卸载与清除洁癖 Windows 端不向系统注册表写入业务数据； 触发「彻底清除」后本地数据库、密钥库凭 证、系统预排程通知全部归零

## 二、系统与客户端工程架构

1. 技术栈选型

层级 选型方案 选型依据

跨平台客户端 Flutter（3.41+） 原生机器码编译，双端共享 业务逻辑与高刷动画，移动 端手势与桌面端渲染一致性 最高

液态玻璃与动效 liquid\_glass\_widgets + Flutter SpringSimulation 原生 Fragment Shader 折 射、物理弹性形变，支持

adaptiveQuality 按设备算力 自动降级

状态管理 Riverpod 2.x 无上下文依赖、声明式依赖 注入，便于管理离线数据库 流与同步状态机

本地加密存储 Drift（SQLite） + SQLite3MultipleCiphers 类型安全 SQL、编译期校 验、支持 AES-256 整库加密 与 PRAGMA secure\_delete

= ON

密钥托管 flutter\_secure\_storage 密钥交由 Android Keystore 与 Windows Credential Manager 硬件/系统级隔离 保管

双端本地提醒 flutter\_local\_notifications

+ rrule 统一封装 Android AlarmManager 与 Windows 原生


<!-- Page 4 -->

ScheduledToastNotification

桌面窗口控制 window\_manager 自绘极简无边框标题栏、窗 口尺寸记忆、关闭拦截与资 源彻底回收

自建同步服务端 FastAPI（Python）+ SQLite （WAL 模式）（可选 Go 单文 件） 轻量单容器部署于个人 VPS

，内存占用极低，核心同步 接口代码量可控在 250 行以 内，完全掌控 E2EE 协议

### 2. 客户端四层模块化架构

为避免 UI 动效代码、加解密逻辑和平台通知 API 耦合，客户端采用严格的四层单向依赖架构： 1. Presentation 层（视觉与交互）

○ design\_system/：集中定义三层 Z 轴材质 Token、Clear/Tinted/Power-Saver 玻璃配置、浅/ 深色画布色板、等宽数字与衬线字体排版、物理弹簧参数常量。 ○ features/：主屏、新建液化浮层、日历概览、轻量设置 4 个独立视觉模块。列表项严禁嵌 套实时折射玻璃，仅顶层悬浮胶囊使用 Shader。 2. Application 层（状态编排）

○ TaskController：响应勾选（含 350ms 水墨延迟消融缓冲）、编辑与软删除。 ○ SyncOrchestrator：调度加密打包、拉取远端游标、冲突合并与推送脏数据，维护胶囊状态 机（idle / syncing / synced / offline / error）。

○ ReminderReconciler：监听本地任务变更与同步完成事件，计算未来提醒窗口并与系统通 知队列做差量对齐。 3. Domain 层（纯业务逻辑，零平台依赖）

○ CryptoEngine：Argon2id 密钥派生、HKDF 子密钥拆分、AES-256-GCM 加解密与 AAD 校 验。

○ RecurrenceEngine：解析单次、多日离散日期、RFC 5545 RRULE，输出未来 N 次精确触发 时间戳。

○ ConflictResolver：基于逻辑时钟/时间戳执行确定性合并。 4. Infrastructure 层（平台与持久化） ○ LocalDatabase（Drift + SQLite3MultipleCiphers）、SecureKeyVault、OsNotificationBridge

、SyncApiClient、DesktopLifecycleManager。

## 三、数据模型与表结构设计

核心设计原则：本地库面向高频离线交互（明文存在加密 SQLite 内），远端库面向零知识中转（仅 存密文与单调递增同步游标）。 1. 客户端本地数据库（Drift / SQLite 加密库）


<!-- Page 5 -->

SQL

-- 1. 待办主表（本地查询与同步源头） CREATE TABLE tasks ( id TEXT PRIMARY KEY, -- UUIDv7（含时间序，防双端主键碰撞）

title TEXT NOT NULL, -- 待办标题

note TEXT NOT NULL DEFAULT '', -- 可选简短备注 status INTEGER NOT NULL DEFAULT 0,-- 0: 未完成, 1: 已完成 completed\_at INTEGER, -- 完成时间（UTC 毫秒） reminder\_config TEXT, -- JSON：提醒规则（见第五节） next\_trigger\_at INTEGER, -- 预计算的下次触发时间（UTC 毫秒，用于主屏「即将提醒」排 序）

created\_at INTEGER NOT NULL, -- UTC 毫秒

updated\_at INTEGER NOT NULL, -- 内容最后修改时间（UTC 毫秒，LWW 依据） deleted\_at INTEGER, -- 软删除墓碑时间（NULL 表示有效）

sync\_state INTEGER NOT NULL DEFAULT 1,-- 0: synced, 1: dirty（待推送） base\_server\_seq INTEGER NOT NULL DEFAULT 0 -- 上次同步确认的服务端版本号 ); CREATE INDEX idx\_tasks\_active\_trigger ON tasks (deleted\_at, status, next\_trigger\_at); CREATE INDEX idx\_tasks\_dirty ON tasks (sync\_state) WHERE sync\_state = 1;

-- 2. 系统通知映射表（纯本地，不同步至服务器） CREATE TABLE reminder\_instances (

os\_notification\_id INTEGER PRIMARY KEY, -- 32位整型，直接映射 OS 通知 ID task\_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,

scheduled\_at INTEGER NOT NULL, -- 精确触发时间戳（UTC 毫秒） state INTEGER NOT NULL DEFAULT 0-- 0: 已注册待触发, 1: 已触发/完成, 2: 已取消 ); CREATE INDEX idx\_reminder\_task ON reminder\_instances (task\_id, state);

-- 3. 每日一句离线只读库（源自 hitokoto-osc/sentences-bundle 精选打包） CREATE TABLE daily\_quotes ( id INTEGER PRIMARY KEY, -- 连续自增 ID（1..N），用于按日期做哈希取模

content TEXT NOT NULL, source TEXT NOT NULL DEFAULT '', -- 出处（书名/作品名） author TEXT NOT NULL DEFAULT '', -- 作者 category TEXT NOT NULL -- literature / poetry / philosophy );

-- 4. 同步与设备元数据表（单行 KV） CREATE TABLE sync\_meta (


<!-- Page 6 -->

key TEXT PRIMARY KEY, -- device\_id, server\_url, last\_server\_cursor, kcv, salt\_b64

value TEXT NOT NULL );

每日一句跨端一致算法：以本地日期字符串 YYYY-MM-DD 计算确定性哈希值（如 SHA-256("2026-12-06") 取前 8 字节转无符号整数），对内置 daily\_quotes 总条数 N 取模得 到索引。完全不联网的情况下，手机端和电脑端在同一天也会展示同一句话。

### 2. 个人服务器数据库（零知识密文存储）

服务端绝不依赖客户端可能漂移的本地时钟来做增量拉取，而是维护一个服务端严格单调递增的 server\_seq 游标。

SQL

-- 1. 加密同步记录表（服务端零明文） CREATE TABLE sync\_records (

record\_id TEXT PRIMARY KEY, -- 客户端生成的 UUIDv7（非敏感） server\_seq INTEGER NOT NULL UNIQUE, -- 服务端单调递增游标（每次成功写入均分配新 值）

schema\_version INTEGER NOT NULL DEFAULT 1, ciphertext\_b64 TEXT NOT NULL, -- AES-256-GCM 密文（含 16 字节 AuthTag） nonce\_b64 TEXT NOT NULL, -- 12 字节随机 Nonce，每次加密强制重新生成 is\_deleted INTEGER NOT NULL DEFAULT 0,-- 仅标记墓碑以便未来清理，具体内容仍在密文中

client\_updated\_at INTEGER NOT NULL, -- 客户端声明的修改时间（用于审计与防回退辅助） updated\_device\_id TEXT NOT NULL, received\_at INTEGER NOT NULL -- 服务端接收时间戳（UTC 毫秒） ); CREATE INDEX idx\_sync\_seq ON sync\_records (server\_seq);

-- 2. 授权设备表（管理个人双端独立访问令牌） CREATE TABLE devices ( device\_id TEXT PRIMARY KEY, device\_name TEXT NOT NULL, -- 例如 "Windows-Desktop" / "Android-Phone"

token\_hash TEXT NOT NULL, -- SHA-256 哈希后的 Bearer Token，服务端不存明文 Token last\_seen\_at INTEGER NOT NULL,

revoked INTEGER NOT NULL DEFAULT 0 );

# 四、端到端加密（E2EE）与增量同步协议

### 1. 密钥体系与零泄漏设计


<!-- Page 7 -->

服务端只负责“保管加密后的盲盒”，全程接触不到解密密钥： 1. 主同步口令（Master Passphrase）：首次配置同步时，用户在客户端设定一条高强度同步口 令（或生成 24 词/32 字节恢复密钥），该口令永远不离开客户端。 2. 密钥派生（KDF）：客户端生成 16 字节随机 salt（可安全存放在服务端用于新设备登录拉取）

，通过 Argon2id（建议参数：m=64MB, t=3, p=1）派生出 32 字节 Master Key。 3. 子密钥分离（HKDF-SHA256）：

○ DEK（Data Encryption Key，32 字节）：专用于加密待办 JSON 载荷。 ○ KCV（Key Check Value，16 字节）：将固定常量用 DEK 做一次 HMAC 存至服务端。新设备 输入同步口令时，本地先比对 KCV，输错密码立即提示，避免用错密钥污染同步数据。 4. 本地双密钥隔离：

○ 本地 SQLite 整库加密密钥 LocalDBKey（随机生成的 32 字节）与 DEK 均存入 OS 密钥库（ Windows Credential Manager / Android Keystore），不写入任何配置文件或明文日志。 5. 单条记录加密信封： ○ 将待办的明文字段（title、note、status、completed\_at、reminder\_config、created\_at、 updated\_at、deleted\_at）序列化为规范 JSON。 ○ 使用 AES-256-GCM + 每次随机生成的 96-bit nonce 加密。 ○ 绑定 AAD（附加认证数据） = record\_id + "|" + schema\_version，彻底防止服务器被入侵后 遭攻击者恶意调包不同记录的密文。

### 2. 拉取优先（Pull-Then-Push）增量同步流程

用户点击顶部液态玻璃同步胶囊（或 App 启动自动同步）时，执行以下原子流程： 1. 阶段一 · Pull（拉取远端增量）

○ 客户端携带当前游标请求 GET /v1/sync/pull?after\_seq={last\_server\_cursor}&limit=200。 ○ 服务端返回所有 server\_seq 大于该游标的加密记录以及服务端当前最大 latest\_seq。 2. 阶段二 · Decrypt & Merge（本地解密与冲突消解）

○ 客户端逐条用 DEK 和 AAD 验签解密。 ○ 若本地无此记录：直接插入本地 tasks 表，标记 sync\_state = 0，记录 base\_server\_seq = record.server\_seq。 ○ 若本地存在且 sync\_state == 0（本地未改动）：直接覆盖更新本地记录。 ○ 若本地存在且 sync\_state == 1（离线双端冲突）：触发冲突消解策略——比较双方的 updated\_at（若毫秒相等则按 device\_id 字典序做确定性裁决），胜出方保留主字段；防丢字 兜底规则：若失败方的 title 或 note 与胜出方不同，将其自动追加至 note 末尾并标注 \[冲突 保留 · 原设备时间\]，确保用户手打的文字绝对不会静默消失。合并后的记录保持

sync\_state = 1 进入推送阶段。 3. 阶段三 · Push（推送本地脏数据）

○ 收集所有 sync\_state == 1 的本地记录，逐条生成新 nonce 加密打包，发送 POST /v1/sync/push（附带每条记录的 base\_server\_seq）。 ○ 服务端在单个事务中校验乐观锁：若某条记录的当前 server\_seq 大于客户端提交的 base\_server\_seq（说明推送期间另一台设备刚写过），拒绝该条并返回 conflict\_ids，客户 端自动回退重试一轮 Pull-Merge-Push；校验通过则分配新 server\_seq 落盘，返回新映射 表 {record\_id: new\_server\_seq}。 4. 阶段四 · 事务提交与提醒对齐

○ 客户端在一个 SQLite 事务内将推送成功的记录置为 sync\_state = 0、更新


<!-- Page 8 -->

base\_server\_seq 与全局 last\_server\_cursor。 ○ 立即调用 ReminderReconciler，根据同步后的最新任务状态增删本地系统提醒（例如：在手 机上已完成某待办，电脑同步后自动撤销电脑上尚未响起的定时弹窗）。

### 3. 软删除与墓碑清理

- 删除单条待办时不直接物理 DELETE，而是设置 deleted\_at = now 并将加密后的墓碑推送

至服务端，使另一端同步后也能删除该记录并取消对应提醒。

- 墓碑保留 90 天后可由用户手动触发「压缩历史墓碑」或在所有已绑定设备游标均已越过该

server\_seq 时由服务端自动物理清理。

## 五、双端提醒全生命周期管理

### 1. 多日与重复提醒的数据结构（reminder\_config）

采用轻量 JSON 覆盖所有场景，避免建复杂的关联子表：

JSON { "mode": "discrete\_dates", // "none" | "once" | "discrete\_dates" | "rrule" "time": "09:30", // 24小时制本地时间 HH:mm "dates": \[ // mode="discrete\_dates" 时生效，支持任意勾选多天 "2026-12-08", "2026-12-10", "2026-12-12" \], "rrule": null, // mode="rrule" 时生效，如 "FREQ=WEEKLY;BYDAY=MO,WE,FR" "timezone": "Asia/Shanghai" }

### 2. 滚动预排程窗口机制（Rolling Schedule Window）

操作系统对单个 App 允许注册的未来闹钟/定时通知数量均有硬上限。客户端采用滚动窗口对齐 算法：

- 每次任务新建、修改、同步完成、App 启动或收到通知触发时，ReminderReconciler 为每条

未完成任务计算未来 14 天内（或最多未来 10 次） 尚未触发的精确时间点。

- 将计算结果与本地 reminder\_instances 表做集合 Diff：

○ 多余的旧实例：立即调用 OS API 按 os\_notification\_id 取消，并更新状态为已取消。 ○ 缺失的新实例：分配全局唯一的 32 位整型 ID，向操作系统注册定时提醒，并写入 reminder\_instances。

- 同步刷新 tasks.next\_trigger\_at 字段，确保主屏「即将提醒」分组排序始终绝对精准。

### 3. 双端原生提醒与「划掉才消失」实现矩阵


<!-- Page 9 -->

生命周期阶段 Android 移动端实现方案 Windows 桌面端实现方案

系统调度底座 AlarmManager.setExactAnd AllowWhileIdle()（引导开启 SCHEDULE\_EXACT\_ALARM 精准闹钟与通知权限） MSIX 打包提供合法 AppUserModelID，调用 WinRT 原生 ScheduledToastNotificati on

真退出后的准时触发 App 彻底划掉后内存占用为 0；到点由 Android 系统广播 唤醒极短生命周期接收器投 递通知，投递后进程随即休 眠 核心破局点：未来 14 天的提 醒已提前托管进 Windows 操作中心队列；主程序彻底 退出、零进程驻留，到点依 然由 Windows 系统准时弹 出

划掉才消失机制 通知渠道设为 Importance.max，配置 autoCancel: false、 timeoutAfter: null；除非用户 手动左/右滑掉或点击通知内 「完成」按钮，否则永久滞留 通知栏 Toast XML 根节点强制指定 scenario="reminder"（系统 级提醒模板），弹窗会停留在 桌面角落与通知中心，绝不 5 秒自动消失，直到用户点 击关闭/划掉或触发动作

通知内快捷操作 通知栏附带两个轻量动作： 标记完成（直接更新加密库 并标记待同步）、推迟 30 分 钟（立即注册单次临时闹 钟） Toast 底部附带 完成 与 推迟 30 分钟 原生按钮，通过协议 激活轻量后台处理或唤起主 窗完成状态写入

异常与重启兜底 注册 BOOT\_COMPLETED 与 TIMEZONE\_CHANGED 静态 广播接收器，手机重启或跨 时区后自动读取

reminder\_instances 重新注 册系统闹钟 Windows 托管的 ScheduledToastNotification 天然跨重启持久化；另提供 「绿色免安装模式」降级开关

——若用户不装 MSIX，默认 关闭即彻底退出，由手机端 承担离线提醒，桌面打开时 补发过期提醒

## 六、内存洁癖、隐私防泄漏与零残留规范


<!-- Page 10 -->

### 1. 数据库级防数据残片与防泄漏

- 打开数据库即注入安全 Pragma：

SQL PRAGMA journal\_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA secure\_delete = ON; -- 删除行或清空表时立即用 0x00 覆写空闲页，防磁盘恢复 PRAGMA temp\_store = MEMORY; -- 临时查询表只在内存中处理，绝不写磁盘临时文件

- 禁用明文日志：Release 构建严格剥离任何包含任务标题、备注、密钥、Token 的 print /

debugPrint 输出；崩溃堆栈采集默认完全关闭。

- 内存敏感对象擦除：同步口令与派生过程中的临时字节数组（Uint8List）使用完毕后立即显

式填充零字节（.fillRange(0, len, 0)），减少内存驻留窗口。

### 2. 桌面端「真退出」资源回收链路

接入 window\_manager，配置 setPreventClose(true) 拦截窗口关闭事件，按以下确定性顺序执行 优雅退出（全程耗时控制在 200ms 内）： 1. 立即隐藏窗口（让用户体感“秒关”）。 2. 取消所有活跃 Ticker、液态玻璃 Shader 缓存与 Riverpod Stream 订阅，防止内存句柄滞 留。 3. 若存在挂起的网络请求，设置 150ms 超时取消，绝不卡死退出。 4. 执行 SQLite PRAGMA wal\_checkpoint(TRUNCATE); 将 WAL 日志刷回主加密库并截断日志 体积，随后关闭数据库连接。 5. 调用 windowManager.destroy() 并触发原生进程退出，确保任务管理器无残留进程、无隐 藏托盘图标。

### 3. 单目录收敛与「一键零残留粉碎」

- 目录收敛：Windows 端默认将加密库 vault.db、配置文件 prefs.json 统一收口在

%LOCALAPPDATA%\\<AppName>\\data\\（或绿色版同级 .\\data\\ 目录），不向 Documents、 桌面或注册表散落任何文件。

- 一键彻底清除流程（设置页提供二次确认入口）：

1. 撤销该设备在操作系统中注册的全部未触发定时通知。 2. 执行数据库连接关闭，并对 vault.db、-wal、-shm 文件覆写随机/零字节后物理删除。 3. 清除 Windows Credential Manager / Android Keystore 中保存的 LocalDBKey、DEK 与服 务器 Token。 4. 递归删除本地数据与缓存目录，并提示用户可安全卸载应用（如需同时抹除服务器密文，提 供可选勾选「同步销毁云端密文」）。

## 七、MVP 分阶段实施路线图

阶段 核心交付物 关键验证门禁（Verification Gate）

M1 · 离线加密底座 Flutter 工程脚手架、Drift + SQLite3MultipleCiphers 加 脱离网络正常增删改查；用 普通 SQLite 查看器打开


<!-- Page 11 -->

密库、离线每日一句库、任 务 CRUD vault.db 确认为乱码； secure\_delete 生效

M2 · 液态玻璃与高刷 UI 三层 Z 轴材质系统、 liquid\_glass\_widgets 悬浮控 制岛、双端自适应布局、弹 簧微动效 Android 真机与 Windows 桌 面跑满高刷无掉帧； Clear/Tinted/省电三档平滑 切换；勾选 350ms 延迟消融 可打断

M3 · 双端提醒与真退出 ReminderReconciler 滚动窗 口、多日离散选日器、 Android 持久化通知、 Windows MSIX + ScheduledToastNotification + window\_manager 真退出 Android 杀后台 + 重启后准 时弹窗且划掉前常驻； Windows 点关闭后任务管理 器进程归零，到点仍准时弹 出 scenario="reminder" 提 醒

M4 · E2EE 同步服务端与收 尾 FastAPI + SQLite 零知识同 步服务（Docker 部署）、 Argon2id + AES-256-GCM 同步引擎、冲突保留策略、

一键粉碎本地数据 手机/电脑双端断网同时修改 同一任务，联网点击同步胶 囊后无丢字合并，已完成任 务的另一端系统提醒被自动 撤销

