# Astra

简体中文个人待办，Windows x64 与 Android arm64 共用 Flutter 客户端。启动后可以直接离线使用。

## 日常操作

- 点击右下角 ＋，输入标题后回车保存。Windows 还支持 Ctrl + N。轻点每日一句换句，向上滚动收起。
- 从“今天”“明天”或“时间”开始设置提醒。“多日”可连续选择多个日期并共用同一时间。仅选一天时可选每天、工作日、每周或每月。每月遇到缺少该日期的月份会跳过。
- 按住底栏拖动，或点选待办与日历。宽窗点击待办在右侧查看详情，长按直接编辑。点击勾选环后有 350 ms 可以再次点击撤销，稍后也可以展开已完成恢复。
- 完成会结束整条待办的后续提醒。若只想略过本次，请关闭当前提醒。推迟会增加一次 30 分钟后的提醒。
- Windows 关闭时可选留在托盘或完全退出。双击程序也可恢复隐藏窗口。完全退出期间暂停桌面提醒。运行数据位于 `%LOCALAPPDATA%\Astra\data`，便携包与安装包共用此目录。
- Android 首次保存带时间的待办时会按需申请通知、精准闹钟、后台运行权限。vivo / iQOO 设备还会引导允许 Astra 自启动。若仅收到通知栏消息，请在系统通知设置中打开悬浮通知和声音。
- 左上角设置提供主题和玻璃档位。清除本机数据会撤销本机排程、删除本机数据库与密钥并退出。云端记录继续保留。

## 加密同步

右上角“仅本地”进入连接页。两端使用各自的设备令牌和同一条至少 12 位的同步口令。第一次成功配置会初始化服务器密钥校验值。请自行安全保存口令。轻点顶部胶囊执行同步，也可在设置中选择启动同步。切换设备前先在刚修改的一端同步，再在另一端同步。

本地数据库由 SQLite3MultipleCiphers 的 SQLCipher 模式加密。系统保管数据库密钥，设备令牌与同步子密钥保存在加密库中。同步载荷使用 Argon2id、HKDF-SHA256、AES-256-GCM 和记录 ID 认证。服务端可见设备代号、记录 ID、版本序号和密文长度。离线冲突按更新时间及设备 ID 裁决，差异文本追加至备注。删除通过加密墓碑传播。当前版本保留历史墓碑。

## 构建

验证环境为 Windows、Flutter 3.50.2、Dart 3.14.2、Android SDK 37、Visual Studio C++ Build Tools。使用 PowerShell 在仓库根目录运行。Windows 插件需要符号链接支持。若本机缺少该权限，可在第一次解析依赖后运行 `./tool/links.ps1` 创建工程内目录联接，再运行一次依赖解析。

```powershell
flutter pub get
flutter test --no-pub
flutter build windows --release --no-pub
flutter build apk --release --target-platform android-arm64 --no-pub
```

Android 发布构建读取本地 `local/astra.jks` 和 `local/password`，别名为 astra。新开发环境可用下列命令生成独立签名。原应用升级需要沿用初次签名。

```powershell
New-Item -ItemType Directory -Force local
if (!(Test-Path local/astra.jks) -and !(Test-Path local/password)) {
  [guid]::NewGuid().ToString('N') | Set-Content local/password
  keytool -genkeypair -keystore local/astra.jks -storepass:file local/password -alias astra -keyalg RSA -keysize 3072 -validity 10000 -dname "CN=Astra"
}
```

若 Windows 的 Gradle 日志出现 UnixDomainSockets 的回环连接错误，可在本次构建的终端设置 `$env:JAVA_TOOL_OPTIONS="-Djdk.net.unixdomain.tmpdir=$PWD\local -Djava.nio.channels.spi.SelectorProvider=sun.nio.ch.WindowsSelectorProvider"`。发布打包前按本机 SDK 和证书配置检查 `tool/package.ps1`。签名证书、运行数据和发布包均在 Git 之外。

## 个人同步服务

服务端使用 FastAPI 和 SQLite WAL。每套实例面向同一人的所有授权设备。复制 server 目录到服务器，为容器用户 10001 创建可写的 data 目录。设置 device.env，单行格式为 `DEVICES={"Windows":"令牌的SHA256小写十六进制","Android":"另一令牌的SHA256小写十六进制"}`。令牌应由安全随机数生成器独立生成，各至少 32 字节，哈希输入为客户端实际填写的字符串。变更或撤销设备后重新创建容器。

按实际反向代理网段调整 compose.yaml 的宿主机绑定，限制为仅网关可达。运行 `docker compose up -d --build` 并通过 HTTPS 反向代理到该端口。健康检查为 GET /health。GET /v1/key 需 Bearer 令牌。备份时使用 SQLite 在线备份或停止服务后复制完整 data 目录，并妥善保存设备授权配置。

## 代码位置

| 文件 | 内容 |
|---|---|
| lib/main.dart、panels.dart、glass.dart | 工作台、编辑面板、日历、外观、交互动效 |
| lib/controller.dart | 待办、提醒排程、同步状态 |
| lib/domain.dart | 日期计算、合并规则、离线诗文 |
| lib/vault.dart | 本地数据库、加密信封、同步协议 |
| android/app/src/main/kotlin | Keystore、系统权限、闹钟与通知 |
| windows/runner | 单实例、系统凭据、原生声音 |
| server | 密文中转与容器部署 |

