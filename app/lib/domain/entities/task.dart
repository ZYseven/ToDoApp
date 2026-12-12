import 'dart:convert';

import 'reminder_config.dart';

/// 本地同步簿记状态。
enum SyncState {
  synced(0),
  dirty(1);

  const SyncState(this.code);
  final int code;

  static SyncState fromCode(int code) =>
      code == 0 ? SyncState.synced : SyncState.dirty;
}

/// 待办领域实体。字段与本地 `tasks` 表一一对应，
/// 同时也是同步时加密进信封的明文载荷来源。
class Task {
  const Task({
    required this.id,
    required this.title,
    required this.note,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.completedAt,
    this.reminderConfig,
    this.nextTriggerAt,
    this.deletedAt,
    this.syncState = SyncState.dirty,
    this.baseServerSeq = 0,
  });

  /// UUIDv7。
  final String id;

  final String title;
  final String note;

  /// 0 未完成，1 已完成。
  final int status;

  final int? completedAt;
  final ReminderConfig? reminderConfig;

  /// 预计算的下次触发时间（UTC 毫秒），用于「即将提醒」排序。
  final int? nextTriggerAt;

  final int createdAt;
  final int updatedAt;

  /// 软删除墓碑时间；null 表示有效。
  final int? deletedAt;

  final SyncState syncState;

  /// 上次同步确认的服务端版本号。
  final int baseServerSeq;

  bool get isDone => status == 1;
  bool get isDeleted => deletedAt != null;
  bool get hasReminder =>
      reminderConfig != null && reminderConfig!.isActive && !isDone;

  Task copyWith({
    String? title,
    String? note,
    int? status,
    int? completedAt,
    bool clearCompletedAt = false,
    ReminderConfig? reminderConfig,
    bool clearReminder = false,
    int? nextTriggerAt,
    bool clearNextTrigger = false,
    int? updatedAt,
    int? deletedAt,
    bool clearDeletedAt = false,
    SyncState? syncState,
    int? baseServerSeq,
  }) {
    return Task(
      id: id,
      title: title ?? this.title,
      note: note ?? this.note,
      status: status ?? this.status,
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
      reminderConfig:
          clearReminder ? null : (reminderConfig ?? this.reminderConfig),
      nextTriggerAt:
          clearNextTrigger ? null : (nextTriggerAt ?? this.nextTriggerAt),
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      syncState: syncState ?? this.syncState,
      baseServerSeq: baseServerSeq ?? this.baseServerSeq,
    );
  }

  /// 同步信封中的明文载荷。`sync_state` 与 `base_server_seq` 是本地簿记字段，
  /// 不进入密文。
  Map<String, dynamic> toSyncPayload() => <String, dynamic>{
        'id': id,
        'title': title,
        'note': note,
        'status': status,
        'completed_at': completedAt,
        'reminder_config': reminderConfig?.toJson(),
        'created_at': createdAt,
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
      };

  static Task fromSyncPayload(Map<String, dynamic> json) {
    final rawReminder = json['reminder_config'];
    return Task(
      id: json['id'] as String,
      title: (json['title'] as String?) ?? '',
      note: (json['note'] as String?) ?? '',
      status: (json['status'] as int?) ?? 0,
      completedAt: json['completed_at'] as int?,
      reminderConfig: rawReminder is Map<String, dynamic>
          ? ReminderConfig.decode(jsonEncode(rawReminder))
          : null,
      createdAt: (json['created_at'] as int?) ?? 0,
      updatedAt: (json['updated_at'] as int?) ?? 0,
      deletedAt: json['deleted_at'] as int?,
    );
  }
}
