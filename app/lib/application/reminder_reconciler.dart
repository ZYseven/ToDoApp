import 'dart:async';

import '../domain/entities/reminder_config.dart';
import '../domain/recurrence/recurrence_engine.dart';
import '../infrastructure/db/app_database.dart';
import '../infrastructure/notifications/notification_bridge.dart';
import '../infrastructure/notifications/notification_id.dart';

/// 提醒编排器：把「任务 + 提醒规则」翻译成操作系统闹钟，并保持两端一致。
///
/// 核心是一次幂等的 [reconcile]：
/// 1. 按滚动窗口（未来 14 天 / 单任务最多 10 次）算出**期望实例集合**；
/// 2. 与数据库里**已注册实例集合**做 Diff；
/// 3. 多余的取消并删行，缺失的注册并落行。
///
/// 实例 ID 由 (任务, 触发时刻) 稳定哈希得到，所以触发时刻一变，
/// 必然表现为「旧 ID 取消 + 新 ID 注册」，不需要额外的迁移逻辑。
class ReminderReconciler {
  ReminderReconciler({
    required AppDatabase database,
    required NotificationBridge bridge,
    Duration refreshInterval = const Duration(hours: 6),
  })  : _db = database,
        _bridge = bridge,
        _refreshInterval = refreshInterval;

  /// 提醒实例状态。
  static const int stateScheduled = 0;

  /// 「推迟 30 分钟」产生的临时实例：不受滚动重排影响，只在任务完成/删除时清理。
  static const int stateSnoozed = 3;

  /// 推迟时长。
  static const Duration snoozeDuration = Duration(minutes: 30);

  final AppDatabase _db;
  final NotificationBridge _bridge;
  final Duration _refreshInterval;

  Timer? _timer;
  bool _running = false;
  bool _started = false;

  /// 首次排程并启动周期性刷新。
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await reconcile();
    _timer = Timer.periodic(_refreshInterval, (_) => unawaited(reconcile()));
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _started = false;
  }

  /// 让当前数据库状态与操作系统闹钟重新对齐。并发调用时只跑一次。
  Future<void> reconcile() async {
    if (_running) return;
    _running = true;
    try {
      final now = DateTime.now();
      final desired = await _desiredInstances(now);
      final existing = await _db.pendingInstances();
      final existingById = <int, ReminderInstanceRow>{
        for (final row in existing) row.osNotificationId: row,
      };

      // 1. 取消并清理不再需要的实例（含已完成、已删除、规则变更的任务）。
      for (final row in existing) {
        if (desired.containsKey(row.osNotificationId)) continue;
        await _bridge.cancel(row.osNotificationId);
        await _db.deleteInstance(row.osNotificationId);
        existingById.remove(row.osNotificationId);
      }

      // 2. 注册缺失的实例；已存在但元数据不一致的重新注册覆盖。
      for (final entry in desired.entries) {
        final notification = entry.value;
        final current = existingById[entry.key];
        final consistent = current != null &&
            current.taskId == notification.taskId &&
            current.scheduledAt == notification.atUtcMs;
        if (consistent) continue;

        if (current != null) {
          await _bridge.cancel(entry.key);
        }
        final ok = await _bridge.schedule(notification);
        if (!ok) continue;
        await _db.upsertInstance(
          ReminderInstanceRow(
            osNotificationId: entry.key,
            taskId: notification.taskId,
            scheduledAt: notification.atUtcMs,
            state: stateScheduled,
          ),
        );
      }

      // 3. 清理已经过期的实例行（系统侧闹钟已触发，含「推迟」临时实例）。
      final cutoff = now.toUtc().millisecondsSinceEpoch - 60000;
      await _db.pruneExpiredInstances(cutoff);
    } finally {
      _running = false;
    }
  }

  /// 处理通知动作：完成 / 推迟 30 分钟。
  Future<void> handleAction(String taskId, NotificationAction action) async {
    switch (action) {
      case NotificationAction.complete:
        await _completeTask(taskId);
      case NotificationAction.snooze30:
        await _snoozeTask(taskId);
    }
    await reconcile();
  }

  /// 取消某条任务的全部已注册提醒（含推迟产生的临时实例）。
  Future<void> cancelTask(String taskId) async {
    final instances = await _db.instancesOfTask(taskId);
    for (final instance in instances) {
      await _bridge.cancel(instance.osNotificationId);
      await _db.deleteInstance(instance.osNotificationId);
    }
  }

  Future<Map<int, ScheduledNotification>> _desiredInstances(
    DateTime now,
  ) async {
    final tasks = await _db.upcomingTasks();
    final desired = <int, ScheduledNotification>{};
    final taken = <int>{};

    for (final row in tasks) {
      final config = ReminderConfig.decode(row.reminderConfig);
      if (config == null || !config.isActive) continue;

      final triggers = RecurrenceEngine.upcomingTriggers(
        config: config,
        from: now,
      );
      for (final at in triggers) {
        var id = NotificationIds.forInstance(row.id, at);
        // 极小概率的哈希撞号：线性探测到空闲 ID。
        while (taken.contains(id)) {
          id = (id % 0x3fffffff) + 1;
        }
        taken.add(id);
        desired[id] = ScheduledNotification(
          id: id,
          taskId: row.id,
          atUtcMs: at,
          title: row.title,
          body: _bodyOf(row),
        );
      }
    }
    return desired;
  }

  static String _bodyOf(TaskRow row) {
    final note = row.note.trim();
    if (note.isEmpty) return '到点提醒';
    return note.length <= 80 ? note : '${note.substring(0, 80)}…';
  }

  Future<void> _completeTask(String taskId) async {
    final row = await _db.findTask(taskId);
    if (row == null || row.status == 1 || row.deletedAt != null) return;

    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _db.upsertTask(
      TaskRow(
        id: row.id,
        title: row.title,
        note: row.note,
        status: 1,
        completedAt: now,
        reminderConfig: row.reminderConfig,
        nextTriggerAt: null,
        createdAt: row.createdAt,
        updatedAt: now,
        deletedAt: row.deletedAt,
        syncState: 1,
        baseServerSeq: row.baseServerSeq,
      ),
    );
    await cancelTask(taskId);
  }

  Future<void> _snoozeTask(String taskId) async {
    final row = await _db.findTask(taskId);
    if (row == null || row.status == 1 || row.deletedAt != null) return;

    final at = DateTime.now().toUtc().add(snoozeDuration).millisecondsSinceEpoch;
    final id = NotificationIds.forSnooze(taskId, at);
    final ok = await _bridge.schedule(
      ScheduledNotification(
        id: id,
        taskId: taskId,
        atUtcMs: at,
        title: row.title,
        body: _bodyOf(row),
      ),
    );
    if (!ok) return;
    await _db.upsertInstance(
      ReminderInstanceRow(
        osNotificationId: id,
        taskId: taskId,
        scheduledAt: at,
        state: stateSnoozed,
      ),
    );
  }
}
