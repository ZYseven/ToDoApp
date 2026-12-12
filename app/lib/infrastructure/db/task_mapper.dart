import 'package:drift/drift.dart';

import '../../domain/entities/reminder_config.dart';
import '../../domain/entities/task.dart';
import 'app_database.dart';

/// `tasks` 表行与领域实体之间的映射。
extension TaskRowMapper on TaskRow {
  Task toDomain() => Task(
        id: id,
        title: title,
        note: note,
        status: status,
        completedAt: completedAt,
        reminderConfig: ReminderConfig.decode(reminderConfig),
        nextTriggerAt: nextTriggerAt,
        createdAt: createdAt,
        updatedAt: updatedAt,
        deletedAt: deletedAt,
        syncState: SyncState.fromCode(syncState),
        baseServerSeq: baseServerSeq,
      );
}

extension TaskEntityMapper on Task {
  TaskRow toRow() => TaskRow(
        id: id,
        title: title,
        note: note,
        status: status,
        completedAt: completedAt,
        reminderConfig: reminderConfig?.encode(),
        nextTriggerAt: nextTriggerAt,
        createdAt: createdAt,
        updatedAt: updatedAt,
        deletedAt: deletedAt,
        syncState: syncState.code,
        baseServerSeq: baseServerSeq,
      );

  TasksCompanion toCompanion() => TasksCompanion(
        id: Value(id),
        title: Value(title),
        note: Value(note),
        status: Value(status),
        completedAt: Value(completedAt),
        reminderConfig: Value(reminderConfig?.encode()),
        nextTriggerAt: Value(nextTriggerAt),
        createdAt: Value(createdAt),
        updatedAt: Value(updatedAt),
        deletedAt: Value(deletedAt),
        syncState: Value(syncState.code),
        baseServerSeq: Value(baseServerSeq),
      );
}
