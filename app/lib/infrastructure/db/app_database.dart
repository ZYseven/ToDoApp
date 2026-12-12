import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/common.dart';

import '../../core/app_paths.dart';

part 'app_database.g.dart';

/// 待办主表（本地查询与同步源头）。
@DataClassName('TaskRow')
@TableIndex(
  name: 'idx_tasks_active_trigger',
  columns: {#deletedAt, #status, #nextTriggerAt},
)
class Tasks extends Table {
  /// UUIDv7（含时间序，防双端主键碰撞）。
  TextColumn get id => text()();

  TextColumn get title => text()();

  TextColumn get note => text().withDefault(const Constant(''))();

  /// 0 未完成，1 已完成。
  IntColumn get status => integer().withDefault(const Constant(0))();

  /// 完成时间（UTC 毫秒）。
  IntColumn get completedAt => integer().nullable()();

  /// JSON：提醒规则。
  TextColumn get reminderConfig => text().nullable()();

  /// 预计算的下次触发时间（UTC 毫秒），用于「即将提醒」排序。
  IntColumn get nextTriggerAt => integer().nullable()();

  IntColumn get createdAt => integer()();

  /// 内容最后修改时间（UTC 毫秒，LWW 依据）。
  IntColumn get updatedAt => integer()();

  /// 软删除墓碑时间（NULL 表示有效）。
  IntColumn get deletedAt => integer().nullable()();

  /// 0 synced，1 dirty（待推送）。
  IntColumn get syncState => integer().withDefault(const Constant(1))();

  /// 上次同步确认的服务端版本号。
  IntColumn get baseServerSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 系统通知映射表（纯本地，不同步至服务器）。
@DataClassName('ReminderInstanceRow')
@TableIndex(name: 'idx_reminder_task', columns: {#taskId, #state})
class ReminderInstances extends Table {
  /// 32 位整型，直接映射 OS 通知 ID。
  IntColumn get osNotificationId => integer()();

  TextColumn get taskId =>
      text().references(Tasks, #id, onDelete: KeyAction.cascade)();

  /// 精确触发时间戳（UTC 毫秒）。
  IntColumn get scheduledAt => integer()();

  /// 0 已注册待触发，1 已触发/完成，2 已取消。
  IntColumn get state => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {osNotificationId};
}

/// 每日一句离线只读库。
@DataClassName('DailyQuoteRow')
class DailyQuotes extends Table {
  /// 连续自增 ID（1..N），用于按日期做哈希取模。
  IntColumn get id => integer()();

  TextColumn get content => text()();

  /// 出处（书名 / 作品名）。
  TextColumn get source => text().withDefault(const Constant(''))();

  TextColumn get author => text().withDefault(const Constant(''))();

  /// literature / poetry / philosophy。
  TextColumn get category => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 同步与设备元数据表（单行 KV）。
@DataClassName('SyncMetaRow')
class SyncMeta extends Table {
  /// device_id / server_url / last_server_cursor / kcv / salt_b64 等。
  TextColumn get key => text()();

  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(
  tables: <Type>[Tasks, ReminderInstances, DailyQuotes, SyncMeta],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// 打开加密库。`hexKey` 为 64 位十六进制的 32 字节本地库密钥。
  ///
  /// 加密底座不可用时直接抛错，绝不退化为明文库。
  static Future<AppDatabase> openEncrypted(String hexKey) async {
    final file = await AppPaths.vaultFile();
    return AppDatabase(_openConnection(file, hexKey));
  }

  /// 仅测试用：内存库（同样走加密 pragma 校验）。
  static AppDatabase openInMemory(String hexKey) =>
      AppDatabase(NativeDatabase.memory(setup: (db) => _applyPragmas(db, hexKey)));

  static QueryExecutor _openConnection(File file, String hexKey) {
    return NativeDatabase.createInBackground(
      file,
      setup: (db) => _applyPragmas(db, hexKey),
    );
  }

  /// 注入安全 Pragma 并设置加密密钥。
  ///
  /// 顺序要求：先选密码方案，再设密钥，最后才是日志与删除策略。
  ///
  /// 密码方案按 [cipherCandidates] 顺序探测：不同版本的 SQLite3MultipleCiphers
  /// 支持的方案不同（`aes256gcm` 需要较新的构建），选第一个可用的即可。
  /// 候选方案全部支持 `raw:` 原始密钥写法，跳过 KDF，密钥由系统密钥库保管。
  static void _applyPragmas(CommonDatabase db, String hexKey) {
    final reported = db.select('PRAGMA cipher');
    if (reported.isEmpty) {
      throw StateError(
        'SQLite3MultipleCiphers 未生效：PRAGMA cipher 返回空。'
        '请检查 pubspec.yaml 中的 hooks.user_defines.sqlite3.source。',
      );
    }

    _activeCipher = _selectCipher(db);

    db.execute("PRAGMA key = 'raw:$hexKey'");

    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA synchronous = NORMAL');

    // 删除行或清空表时立即用 0x00 覆写空闲页，防磁盘恢复。
    db.execute('PRAGMA secure_delete = ON');

    // 临时查询表只在内存中处理，绝不写磁盘临时文件。
    db.execute('PRAGMA temp_store = MEMORY');

    // 打开即校验：密钥错误或库损坏时这里就会失败。
    db.select('SELECT count(*) AS c FROM sqlite_master');
  }

  /// 候选加密方案（按优先级）。全部为 AEAD 或带 HMAC 的方案，且都支持原始密钥。
  static const List<String> cipherCandidates = <String>[
    'aes256gcm',
    'chacha20',
    'aegis',
    'sqlcipher',
  ];

  static String? _activeCipher;

  /// 实际生效的加密方案（诊断与设置页展示用）。
  ///
  /// 静态字段在后台 isolate 里赋值，主 isolate 读不到；需要准确值时用
  /// [readActiveCipher] 直接向连接查询。
  static String? get activeCipher => _activeCipher;

  /// 向当前连接查询生效的加密方案。
  Future<String?> readActiveCipher() async {
    try {
      final row = await customSelect(
        'PRAGMA cipher',
        readsFrom: const <ResultSetImplementation<Table, Object?>>{},
      ).getSingleOrNull();
      final data = row?.data;
      if (data == null || data.isEmpty) return null;
      final value = data.values.first.toString();
      return value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }

  static String _selectCipher(CommonDatabase db) {
    for (final name in cipherCandidates) {
      try {
        db.execute("PRAGMA cipher = '$name'");
        final current = db.select('PRAGMA cipher').first.values.first;
        final text = current?.toString() ?? '';
        if (text.toLowerCase() == name) return name;
      } catch (_) {
        // 该构建不支持这个方案，继续尝试下一个。
      }
    }
    throw StateError(
      'SQLite3MultipleCiphers 未提供任何可用加密方案（已尝试：'
      '${cipherCandidates.join(", ")}）',
    );
  }

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
          // 部分索引：只索引脏数据，推送阶段扫描成本恒定。
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_tasks_dirty '
            'ON tasks (sync_state) WHERE sync_state = 1',
          );
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  /// 关闭前把 WAL 刷回主加密库并截断日志体积。
  Future<void> checkpointAndClose() async {
    await customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    await close();
  }

  // ---------------------------------------------------------------- tasks

  /// 主屏「即将提醒」：未删除、未完成、有下次触发时间，按时间升序。
  Future<List<TaskRow>> upcomingTasks() {
    return (select(tasks)
          ..where(
            (t) =>
                t.deletedAt.isNull() &
                t.status.equals(0) &
                t.nextTriggerAt.isNotNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.nextTriggerAt)]))
        .get();
  }

  /// 主屏「未解决事项」：未删除、未完成，按创建时间倒序。
  Future<List<TaskRow>> unresolvedTasks() {
    return (select(tasks)
          ..where((t) => t.deletedAt.isNull() & t.status.equals(0))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
  }

  /// 底部折叠抽屉：已完成，按完成时间倒序。
  Future<List<TaskRow>> completedTasks({int limit = 100}) {
    return (select(tasks)
          ..where((t) => t.deletedAt.isNull() & t.status.equals(1))
          ..orderBy([(t) => OrderingTerm.desc(t.completedAt)])
          ..limit(limit))
        .get();
  }

  /// 主屏两段列表的响应式流。
  Stream<List<TaskRow>> watchActiveTasks() {
    return (select(tasks)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.asc(t.status),
            (t) => OrderingTerm.asc(t.nextTriggerAt),
            (t) => OrderingTerm.desc(t.createdAt),
          ]))
        .watch();
  }

  Future<TaskRow?> findTask(String id) =>
      (select(tasks)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<TaskRow>> dirtyTasks() =>
      (select(tasks)..where((t) => t.syncState.equals(1))).get();

  Future<int> countDirty() async {
    final row = await customSelect(
      'SELECT count(*) AS c FROM tasks WHERE sync_state = 1',
    ).getSingle();
    return row.read<int>('c');
  }

  /// 脏数据条数（同步胶囊显示「待同步 N 项」）。
  Stream<int> watchDirtyCount() {
    return customSelect(
      'SELECT count(*) AS c FROM tasks WHERE sync_state = 1',
      readsFrom: <ResultSetImplementation<Table, Object?>>{tasks},
    ).watchSingle().map((row) => row.read<int>('c'));
  }

  /// 已完成任务条数（底部折叠抽屉标题）。
  Stream<int> watchCompletedCount() {
    return customSelect(
      'SELECT count(*) AS c FROM tasks '
      'WHERE deleted_at IS NULL AND status = 1',
      readsFrom: <ResultSetImplementation<Table, Object?>>{tasks},
    ).watchSingle().map((row) => row.read<int>('c'));
  }

  Future<void> upsertTask(TaskRow row) =>
      into(tasks).insertOnConflictUpdate(row);

  Future<void> markSynced(String id, int serverSeq) async {
    await (update(tasks)..where((t) => t.id.equals(id))).write(
      TasksCompanion(
        syncState: const Value(0),
        baseServerSeq: Value(serverSeq),
      ),
    );
  }

  Future<void> setSyncCursor(int cursor) =>
      into(syncMeta).insertOnConflictUpdate(
        SyncMetaCompanion(
          key: const Value('last_server_cursor'),
          value: Value(cursor.toString()),
        ),
      );

  Future<int> syncCursor() async {
    final row = await (select(syncMeta)
          ..where((m) => m.key.equals('last_server_cursor')))
        .getSingleOrNull();
    return int.tryParse(row?.value ?? '') ?? 0;
  }

  // ---------------------------------------------------- reminder instances

  Future<List<ReminderInstanceRow>> pendingInstances() =>
      (select(reminderInstances)..where((r) => r.state.equals(0))).get();

  Future<List<ReminderInstanceRow>> instancesOfTask(String taskId) =>
      (select(reminderInstances)..where((r) => r.taskId.equals(taskId))).get();

  Future<void> upsertInstance(ReminderInstanceRow row) =>
      into(reminderInstances).insertOnConflictUpdate(row);

  Future<void> deleteInstance(int osNotificationId) =>
      (delete(reminderInstances)
            ..where((r) => r.osNotificationId.equals(osNotificationId)))
          .go();

  Future<void> clearAllInstances() => delete(reminderInstances).go();

  /// 清理触发时刻早于 [cutoffMs] 的实例行（含「推迟」产生的临时实例）。
  ///
  /// 闹钟触发后系统侧不再持有该通知，本地映射行留着只会让表无限增长。
  Future<int> pruneExpiredInstances(int cutoffMs) {
    return (delete(reminderInstances)
          ..where((r) => r.scheduledAt.isSmallerThanValue(cutoffMs)))
        .go();
  }

  // ---------------------------------------------------------- daily quotes

  Future<int> quoteCount() async {
    final row = await customSelect('SELECT count(*) AS c FROM daily_quotes')
        .getSingle();
    return row.read<int>('c');
  }

  Future<DailyQuoteRow?> quoteById(int id) =>
      (select(dailyQuotes)..where((q) => q.id.equals(id))).getSingleOrNull();

  Future<void> replaceQuotes(List<DailyQuotesCompanion> rows) async {
    await transaction(() async {
      await delete(dailyQuotes).go();
      await batch((b) => b.insertAll(dailyQuotes, rows));
    });
  }

  // ------------------------------------------------------------- sync meta

  Future<String?> meta(String key) async {
    final row = await (select(syncMeta)..where((m) => m.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setMeta(String key, String value) =>
      into(syncMeta).insertOnConflictUpdate(
        SyncMetaCompanion(key: Value(key), value: Value(value)),
      );

  Future<void> removeMeta(String key) =>
      (delete(syncMeta)..where((m) => m.key.equals(key))).go();
}
