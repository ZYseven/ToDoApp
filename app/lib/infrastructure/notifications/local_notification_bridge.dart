import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'notification_bridge.dart';

/// 操作系统通知桥接实现。
///
/// **Android**：AlarmManager 精确闹钟（`exactAllowWhileIdle`），杀后台、
/// 息屏、重启后依然准时弹出；通知常驻，直到用户划掉或点「完成」。
///
/// **Windows**：**不注册任何系统日程**。只在进程存活（含最小化到后台）时
/// 由进程内定时器到点弹出；进程退出后不再提醒，也不会拉起进程。
/// 动作按钮依赖进程内注册的 COM 激活回调，因此同样只在进程存活时有效。
class LocalNotificationBridge implements NotificationBridge {
  LocalNotificationBridge({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  /// Android 通知渠道。
  static const String androidChannelId = 'todo_reminder';
  static const String androidChannelName = '待办提醒';

  /// Windows 应用标识。写 HKCU 注册表，无需管理员权限。
  static const String windowsAppName = '轻待办';
  static const String windowsAumid = 'Zybytes.TodoGlass';
  static const String windowsGuid = '8f4b2c1e-6d3a-4f57-9c8e-1a2b3c4d5e6f';

  /// Android 动作 ID。
  static const String actionComplete = 'complete';
  static const String actionSnooze = 'snooze30';

  /// Windows 进程内兜底扫描间隔：防系统休眠唤醒后定时器漂移。
  static const Duration windowsTick = Duration(seconds: 20);

  bool _initialized = false;
  NotificationActionHandler? _handler;
  final List<NotificationActionEvent> _buffered = <NotificationActionEvent>[];

  /// Windows 进程内待触发队列。
  final Map<int, ScheduledNotification> _queue = <int, ScheduledNotification>{};
  Timer? _exactTimer;
  Timer? _tickTimer;
  bool _firing = false;

  bool get _isAndroid => Platform.isAndroid;

  bool get _isWindows => Platform.isWindows;

  @override
  bool get schedulesInProcess => _isWindows;

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    if (_isAndroid) {
      tz_data.initializeTimeZones();
      await _applyLocalTimezone();
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@drawable/ic_stat_todo'),
        ),
        onDidReceiveNotificationResponse: _onAndroidResponse,
      );
      await _ensureAndroidChannel();
      return;
    }

    if (_isWindows) {
      await _plugin.initialize(
        settings: const InitializationSettings(
          windows: WindowsInitializationSettings(
            appName: windowsAppName,
            appUserModelId: windowsAumid,
            guid: windowsGuid,
          ),
        ),
        onDidReceiveNotificationResponse: _onWindowsResponse,
      );
      _tickTimer = Timer.periodic(windowsTick, (_) => unawaited(_fireDue()));
    }
  }

  /// 把 timezone 包的本地时区对齐到系统时区，失败时保留 UTC 兜底。
  Future<void> _applyLocalTimezone() async {
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {
      // 极端情况下取不到系统时区：退化为 UTC，触发时刻仍按绝对时间戳计算，
      // 只是重复规则在跨时区时的墙上时间会偏移。
    }
  }

  @override
  void setActionHandler(NotificationActionHandler handler) {
    _handler = handler;
  }

  @override
  List<NotificationActionEvent> takeBufferedActions() {
    if (_buffered.isEmpty) return const <NotificationActionEvent>[];
    final taken = List<NotificationActionEvent>.from(_buffered);
    _buffered.clear();
    return taken;
  }

  @override
  Future<bool> schedule(ScheduledNotification notification) async {
    if (!_initialized) await initialize();

    if (_isAndroid) {
      final when = tz.TZDateTime.fromMillisecondsSinceEpoch(
        tz.local,
        notification.atUtcMs,
      );
      if (when.isBefore(tz.TZDateTime.now(tz.local))) return false;
      try {
        await _plugin.zonedSchedule(
          id: notification.id,
          title: notification.title,
          body: notification.body,
          scheduledDate: when,
          notificationDetails: _androidDetails(),
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: notification.taskId,
        );
        return true;
      } catch (_) {
        // 精确闹钟权限被撤销时插件会抛错：交给上层按「未注册」处理。
        return false;
      }
    }

    if (_isWindows) {
      _queue[notification.id] = notification;
      _rescheduleExact();
      return true;
    }

    return false;
  }

  @override
  Future<void> cancel(int id) async {
    if (_isAndroid) {
      await _plugin.cancel(id: id);
      return;
    }
    if (_isWindows) {
      _queue.remove(id);
      _rescheduleExact();
      // 未打包（无 MSIX 包身份）时 cancel 在系统侧无效，这里静默忽略。
      try {
        await _plugin.cancel(id: id);
      } catch (_) {}
    }
  }

  @override
  Future<void> cancelAll() async {
    if (_isAndroid) {
      await _plugin.cancelAll();
      return;
    }
    if (_isWindows) {
      _queue.clear();
      _rescheduleExact();
      try {
        await _plugin.cancelAll();
      } catch (_) {}
    }
  }

  @override
  Future<Set<int>> pendingIds() async {
    if (_isAndroid) {
      final requests = await _plugin.pendingNotificationRequests();
      return requests.map((r) => r.id).toSet();
    }
    if (_isWindows) {
      return _queue.keys.toSet();
    }
    return const <int>{};
  }

  @override
  Future<void> requestPermissions() async {
    if (!_isAndroid) return;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;
    await android.requestNotificationsPermission();
    await android.requestExactAlarmsPermission();
  }

  /// 精确闹钟权限是否已授予（Android 12+）。
  Future<bool> canScheduleExact() async {
    if (!_isAndroid) return true;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return false;
    return await android.canScheduleExactNotifications() ?? false;
  }

  @override
  void dispose() {
    _exactTimer?.cancel();
    _tickTimer?.cancel();
    _exactTimer = null;
    _tickTimer = null;
    _queue.clear();
  }

  // ------------------------------------------------------------- Android

  /// 渠道必须**在应用存活时就存在**：否则 `ScheduledNotificationReceiver`
  /// 在进程被杀后被闹钟拉起时，如果渠道创建失败用户就永远收不到提醒，
  /// 且系统设置里也找不到可调整的「待办提醒」开关。
  Future<void> _ensureAndroidChannel() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;
    try {
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          androidChannelId,
          androidChannelName,
          description: '到点提醒你的待办事项',
          importance: Importance.max,
          enableVibration: true,
          playSound: true,
          showBadge: true,
        ),
      );
    } catch (_) {
      // 渠道已存在且被用户改过设置时系统会忽略本次调用；失败不阻塞启动。
    }
  }

  NotificationDetails _androidDetails() => const NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannelId,
          androidChannelName,
          channelDescription: '到点提醒你的待办事项',
          importance: Importance.max,
          priority: Priority.high,
          category: AndroidNotificationCategory.reminder,
          visibility: NotificationVisibility.public,
          // 常驻：点击通知本体不会自动消失，只有划掉或点动作才移除。
          autoCancel: false,
          showWhen: true,
          enableVibration: true,
          playSound: true,
          actions: <AndroidNotificationAction>[
            AndroidNotificationAction(
              actionComplete,
              '完成',
              // 拉起界面，让动作在主 isolate 里处理（数据库只在主 isolate 打开）。
              showsUserInterface: true,
              cancelNotification: true,
            ),
            AndroidNotificationAction(
              actionSnooze,
              '推迟 30 分钟',
              showsUserInterface: true,
              cancelNotification: true,
            ),
          ],
        ),
      );

  void _onAndroidResponse(NotificationResponse response) {
    final taskId = response.payload;
    if (taskId == null || taskId.isEmpty) return;
    final action = switch (response.actionId) {
      actionComplete => NotificationAction.complete,
      actionSnooze => NotificationAction.snooze30,
      _ => null,
    };
    // 点击通知本体：仅把应用带到前台，不做任何数据变更。
    if (action == null) return;
    _emit(NotificationActionEvent(taskId: taskId, action: action));
  }

  // ------------------------------------------------------------- Windows

  void _onWindowsResponse(NotificationResponse response) {
    // Windows 侧点击通知本体与点击动作都会走 args：
    // 本体 = payload（open|<taskId>），动作 = action arguments（complete|<taskId>）。
    final args = response.actionId ?? response.payload ?? '';
    final parts = args.split('|');
    if (parts.length != 2) return;
    final action = switch (parts[0]) {
      actionComplete => NotificationAction.complete,
      actionSnooze => NotificationAction.snooze30,
      _ => null,
    };
    if (action == null) return;
    _emit(NotificationActionEvent(taskId: parts[1], action: action));
  }

  void _rescheduleExact() {
    _exactTimer?.cancel();
    _exactTimer = null;
    if (_queue.isEmpty) return;

    var next = _queue.values.first;
    for (final item in _queue.values) {
      if (item.atUtcMs < next.atUtcMs) next = item;
    }
    final delayMs =
        next.atUtcMs - DateTime.now().toUtc().millisecondsSinceEpoch;
    _exactTimer = Timer(
      Duration(milliseconds: delayMs < 0 ? 0 : delayMs),
      () => unawaited(_fireDue()),
    );
  }

  Future<void> _fireDue() async {
    if (_firing) return;
    _firing = true;
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final due = _queue.values
          .where((n) => n.atUtcMs <= now)
          .toList(growable: false);
      for (final notification in due) {
        _queue.remove(notification.id);
        await _showWindows(notification);
      }
      _rescheduleExact();
    } finally {
      _firing = false;
    }
  }

  Future<void> _showWindows(ScheduledNotification notification) async {
    try {
      await _plugin.show(
        id: notification.id,
        title: notification.title,
        body: notification.body,
        payload: 'open|${notification.taskId}',
        notificationDetails: NotificationDetails(
          windows: WindowsNotificationDetails(
            scenario: WindowsNotificationScenario.reminder,
            actions: <WindowsAction>[
              WindowsAction(
                content: '完成',
                arguments: '$actionComplete|${notification.taskId}',
              ),
              WindowsAction(
                content: '推迟 30 分钟',
                arguments: '$actionSnooze|${notification.taskId}',
              ),
            ],
          ),
        ),
      );
    } catch (_) {
      // 通知被系统拦截或初始化失败：静默丢弃，不影响进程存活。
    }
  }

  // -------------------------------------------------------------- 公共

  void _emit(NotificationActionEvent event) {
    final handler = _handler;
    if (handler == null) {
      _buffered.add(event);
      return;
    }
    unawaited(handler(event.taskId, event.action));
  }
}
