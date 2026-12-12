import 'dart:async';

/// 通知动作。
enum NotificationAction {
  /// 通知内「完成」：直接更新加密库并标记待同步。
  complete,

  /// 通知内「推迟 30 分钟」：立即注册单次临时闹钟。
  snooze30,
}

/// 一次待注册的系统提醒。
class ScheduledNotification {
  const ScheduledNotification({
    required this.id,
    required this.taskId,
    required this.atUtcMs,
    required this.title,
    required this.body,
  });

  /// 32 位整型，直接映射 OS 通知 ID。
  final int id;

  final String taskId;

  /// 精确触发时间（UTC 毫秒）。
  final int atUtcMs;

  final String title;
  final String body;
}

/// 通知动作回调。
typedef NotificationActionHandler = Future<void> Function(
  String taskId,
  NotificationAction action,
);

/// 一次通知动作事件。
class NotificationActionEvent {
  const NotificationActionEvent({required this.taskId, required this.action});

  final String taskId;
  final NotificationAction action;

  @override
  String toString() => 'NotificationActionEvent($taskId, ${action.name})';
}

/// 操作系统通知桥接。
///
/// - Android：AlarmManager 精确闹钟 + 持久化通知（划掉才消失）。
/// - Windows：**不注册系统日程**。只在进程存活（含最小化到后台）时，
///   由进程内定时器到点弹出通知；进程退出后不再提醒。
abstract class NotificationBridge {
  Future<void> initialize();

  /// 注册一条定时提醒。返回是否成功交给系统调度。
  Future<bool> schedule(ScheduledNotification notification);

  /// 取消一条已注册的提醒。
  Future<void> cancel(int id);

  /// 取消全部已注册的提醒（「一键彻底清除」时调用）。
  Future<void> cancelAll();

  /// 当前由系统持有的待触发通知 ID。
  Future<Set<int>> pendingIds();

  /// 设置通知动作回调（完成 / 推迟 30 分钟）。
  void setActionHandler(NotificationActionHandler handler);

  /// 取走初始化期间缓存的动作事件。
  ///
  /// 冷启动场景下（进程被杀后点击通知动作），回调早于 `runApp` 触发，
  /// 届时还没有可用的依赖，所以先缓存，等应用装配完成后再取走处理。
  List<NotificationActionEvent> takeBufferedActions();

  /// 请求精确闹钟与通知权限（Android 13+ 需要）。
  Future<void> requestPermissions();

  /// 进程是否需要在应用内自行计时（Windows）。
  bool get schedulesInProcess;

  void dispose();
}
