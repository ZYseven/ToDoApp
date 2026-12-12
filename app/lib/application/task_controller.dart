import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/uuid_v7.dart';
import '../domain/entities/reminder_config.dart';
import '../domain/entities/task.dart';
import '../domain/recurrence/recurrence_engine.dart';
import '../infrastructure/db/app_database.dart';
import '../infrastructure/db/task_mapper.dart';
import 'core_providers.dart';

/// 主屏两段列表的响应式数据源。
final activeTasksProvider = StreamProvider<List<TaskRow>>((ref) {
  return ref.watch(databaseProvider).watchActiveTasks();
});

/// 待同步条数。
final dirtyCountProvider = StreamProvider<int>((ref) {
  return ref.watch(databaseProvider).watchDirtyCount();
});

/// 已完成条数。
final completedCountProvider = StreamProvider<int>((ref) {
  return ref.watch(databaseProvider).watchCompletedCount();
});

/// 任务控制器：新建、编辑、勾选（含 350ms 延迟消融缓冲）、软删除。
final taskControllerProvider =
    NotifierProvider<TaskController, TaskControllerState>(
  TaskController.new,
);

/// 控制器对外暴露的瞬时状态。
class TaskControllerState {
  const TaskControllerState({this.pendingIds = const <String>{}});

  /// 正处于 350ms 消融缓冲中的任务 ID。UI 用它播放动画，
  /// 期间再次点击即视为反悔并打断。
  final Set<String> pendingIds;

  bool isPending(String id) => pendingIds.contains(id);
}

class TaskController extends Notifier<TaskControllerState> {
  /// 勾选后的水墨延迟消融缓冲。
  static const Duration toggleBuffer = Duration(milliseconds: 350);

  final Map<String, Timer> _timers = <String, Timer>{};

  @override
  TaskControllerState build() {
    ref.onDispose(() {
      for (final timer in _timers.values) {
        timer.cancel();
      }
      _timers.clear();
    });
    return const TaskControllerState();
  }

  AppDatabase get _db => ref.read(databaseProvider);

  /// 写库后让操作系统闹钟与数据库重新对齐，并排队一次防抖同步。
  void _afterChange() {
    unawaited(ref.read(reminderReconcilerProvider).reconcile());
    ref.read(syncOrchestratorProvider).scheduleSync();
  }

  /// 新建待办。返回新记录。
  Future<TaskRow> create({
    required String title,
    String note = '',
    ReminderConfig? reminder,
  }) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final task = Task(
      id: UuidV7.generate(timestampMs: now),
      title: title.trim(),
      note: note.trim(),
      status: 0,
      createdAt: now,
      updatedAt: now,
      reminderConfig: reminder,
      nextTriggerAt: _nextTrigger(reminder),
      syncState: SyncState.dirty,
    );
    final row = task.toRow();
    await _db.upsertTask(row);
    _afterChange();
    return row;
  }

  /// 编辑标题、备注与提醒。
  Future<void> edit({
    required String id,
    String? title,
    String? note,
    ReminderConfig? reminder,
    bool clearReminder = false,
  }) async {
    final existing = await _db.findTask(id);
    if (existing == null) return;
    final current = existing.toDomain();
    final nextReminder =
        clearReminder ? null : (reminder ?? current.reminderConfig);

    final updated = current.copyWith(
      title: title?.trim() ?? current.title,
      note: note?.trim() ?? current.note,
      reminderConfig: nextReminder,
      clearReminder: clearReminder,
      nextTriggerAt: _nextTrigger(nextReminder),
      clearNextTrigger: nextReminder == null || !nextReminder.isActive,
      updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
      syncState: SyncState.dirty,
    );
    await _db.upsertTask(updated.toRow());
    _afterChange();
  }

  /// 勾选 / 取消勾选，带 350ms 缓冲。
  ///
  /// 缓冲期内再次调用视为反悔：取消计时器，不落库。
  void toggleWithBuffer(String id) {
    if (_timers.containsKey(id)) {
      _timers.remove(id)!.cancel();
      state = TaskControllerState(
        pendingIds: <String>{...state.pendingIds}..remove(id),
      );
      return;
    }

    state = TaskControllerState(
      pendingIds: <String>{...state.pendingIds, id},
    );
    _timers[id] = Timer(toggleBuffer, () async {
      _timers.remove(id);
      state = TaskControllerState(
        pendingIds: <String>{...state.pendingIds}..remove(id),
      );
      await _commitToggle(id);
    });
  }

  /// 立即落库（通知动作「标记完成」等场景使用）。
  Future<void> completeNow(String id) => _commitToggle(id, done: true);

  Future<void> _commitToggle(String id, {bool? done}) async {
    final existing = await _db.findTask(id);
    if (existing == null) return;
    final current = existing.toDomain();
    final target = done ?? !current.isDone;
    if (target == current.isDone) return;

    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final updated = current.copyWith(
      status: target ? 1 : 0,
      completedAt: target ? now : null,
      clearCompletedAt: !target,
      nextTriggerAt: target ? null : _nextTrigger(current.reminderConfig),
      clearNextTrigger: target,
      updatedAt: now,
      syncState: SyncState.dirty,
    );
    await _db.upsertTask(updated.toRow());
    _afterChange();
  }

  /// 软删除：写墓碑并推送，另一端同步后也会删除并取消提醒。
  Future<void> softDelete(String id) async {
    final existing = await _db.findTask(id);
    if (existing == null) return;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final updated = existing.toDomain().copyWith(
          deletedAt: now,
          nextTriggerAt: null,
          clearNextTrigger: true,
          updatedAt: now,
          syncState: SyncState.dirty,
        );
    await _db.upsertTask(updated.toRow());
    // 软删除后立即清掉该任务的全部闹钟（含「推迟」临时实例）。
    await ref.read(reminderReconcilerProvider).cancelTask(id);
    _afterChange();
  }

  /// 从已完成抽屉恢复为未解决事项。
  Future<void> reopen(String id) => _commitToggle(id, done: false);

  /// 重新计算某条任务的下次触发时间（同步合并后调用）。
  Future<void> refreshNextTrigger(String id) async {
    final existing = await _db.findTask(id);
    if (existing == null) return;
    final current = existing.toDomain();
    final next = current.isDone ? null : _nextTrigger(current.reminderConfig);
    await _db.upsertTask(
      current.copyWith(
        nextTriggerAt: next,
        clearNextTrigger: next == null,
      ).toRow(),
    );
    _afterChange();
  }

  int? _nextTrigger(ReminderConfig? reminder) {
    if (reminder == null || !reminder.isActive) return null;
    return RecurrenceEngine.nextTrigger(
      config: reminder,
      from: DateTime.now(),
    );
  }
}
