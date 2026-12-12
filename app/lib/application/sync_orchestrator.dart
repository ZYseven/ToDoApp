import 'dart:async';
import 'dart:convert';

import '../domain/conflict/conflict_resolver.dart';
import '../domain/crypto/crypto_engine.dart';
import '../domain/entities/task.dart';
import '../domain/recurrence/recurrence_engine.dart';
import '../infrastructure/db/app_database.dart';
import '../infrastructure/db/task_mapper.dart';
import '../infrastructure/keyvault/secure_key_vault.dart';
import '../infrastructure/sync/sync_api_client.dart';
import 'reminder_reconciler.dart';

/// 一次同步的结果。
class SyncOutcome {
  const SyncOutcome({
    required this.ok,
    this.message,
    this.pulled = 0,
    this.pushed = 0,
    this.merged = 0,
  });

  /// 未配置同步（缺服务器、令牌或密钥）时为 false。
  final bool ok;
  final String? message;
  final int pulled;
  final int pushed;

  /// 发生真实内容分歧并执行合并的记录数。
  final int merged;

  @override
  String toString() =>
      'SyncOutcome(ok: $ok, pulled: $pulled, pushed: $pushed, merged: $merged, '
      'message: $message)';
}

/// 同步编排器：Pull-Then-Push 四阶段。
///
/// 1. **拉取**：按游标增量取回服务端新版本，逐条解密后与本地合并。
/// 2. **合并**：LWW 裁决 + 防丢字追加；胜出方落库，败方文字保留在备注里。
/// 3. **推送**：把本地脏数据加密后带 `base_server_seq` 推送，乐观锁防覆盖。
/// 4. **收敛**：冲突记录立即重推，直到两端一致或达到重试上限。
///
/// 全程服务端只见密文；主口令与 DEK 永不离开本机。
class SyncOrchestrator {
  SyncOrchestrator({
    required AppDatabase database,
    required SecureKeyVault vault,
    required CryptoEngine crypto,
    required ReminderReconciler reconciler,
  })  : _db = database,
        _vault = vault,
        _crypto = crypto,
        _reconciler = reconciler;

  /// 冲突重推上限。
  static const int maxConflictRounds = 3;

  /// 单次拉取页大小。
  static const int pullPageSize = 200;

  /// 本地变更后的防抖间隔：连续编辑只触发一次同步。
  static const Duration debounce = Duration(seconds: 3);

  final AppDatabase _db;
  final SecureKeyVault _vault;
  final CryptoEngine _crypto;
  final ReminderReconciler _reconciler;

  bool _running = false;
  Timer? _debounceTimer;

  /// 本地变更后调用：防抖后自动同步一次。未配置同步时静默跳过。
  void scheduleSync() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () => unawaited(sync()));
  }

  void dispose() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
  }

  /// 是否已配置好同步所需的一切。
  Future<bool> isConfigured() async {
    final url = await _vault.readServerUrl();
    final token = await _vault.readServerToken();
    final dek = await _vault.readSyncDek();
    return (url?.isNotEmpty ?? false) &&
        (token?.isNotEmpty ?? false) &&
        dek != null &&
        dek.length == CryptoEngine.dekLength;
  }

  /// 执行一次完整同步。并发调用时直接返回正在进行的空结果。
  Future<SyncOutcome> sync() async {
    if (_running) {
      return const SyncOutcome(ok: false, message: '同步正在进行中');
    }
    _running = true;
    try {
      return await _run();
    } on SyncException catch (e) {
      return SyncOutcome(ok: false, message: e.message);
    } catch (e) {
      return SyncOutcome(ok: false, message: '同步失败：$e');
    } finally {
      _running = false;
    }
  }

  Future<SyncOutcome> _run() async {
    final url = await _vault.readServerUrl();
    final token = await _vault.readServerToken();
    final dek = await _vault.readSyncDek();
    final kcv = await _vault.readKcv();
    if (url == null || token == null || dek == null || kcv == null) {
      return const SyncOutcome(ok: false, message: '尚未配置同步');
    }

    final deviceId = await _vault.readDeviceId() ?? 'unknown-device';
    final client = SyncApiClient(
      baseUrl: url,
      token: token,
      kcvB64: base64Encode(kcv),
    );

    try {
      // 首次接入：服务端还没有账号时，用本机 salt + KCV 初始化。
      final account = await client.fetchAccount();
      if (!account.initialized) {
        final salt = await _vault.readSalt();
        if (salt == null) {
          return const SyncOutcome(ok: false, message: '缺少 KDF salt');
        }
        await client.initAccount(
          saltB64: base64Encode(salt),
          kcvB64: base64Encode(kcv),
        );
      }

      final pulled = await _pullPhase(client, dek, deviceId);
      final pushResult = await _pushPhase(client, dek, deviceId);

      // 提醒随数据变化重排（新增、修改、删除、跨端完成）。
      await _reconciler.reconcile();

      return SyncOutcome(
        ok: true,
        pulled: pulled.pulled,
        pushed: pushResult.pushed,
        merged: pulled.merged + pushResult.merged,
      );
    } finally {
      client.dispose();
    }
  }

  // ------------------------------------------------------------- pull

  Future<({int pulled, int merged})> _pullPhase(
    SyncApiClient client,
    List<int> dek,
    String deviceId,
  ) async {
    var cursor = await _db.syncCursor();
    var pulled = 0;
    var merged = 0;

    while (true) {
      final page = await client.pull(since: cursor, limit: pullPageSize);
      for (final remote in page.records) {
        if (remote.serverSeq <= cursor) continue;
        final changed = await _applyRemote(remote, dek, deviceId);
        pulled++;
        if (changed) merged++;
      }
      if (page.nextCursor > cursor) {
        cursor = page.nextCursor;
        await _db.setSyncCursor(cursor);
      }
      if (!page.hasMore) break;
    }
    return (pulled: pulled, merged: merged);
  }

  /// 应用一条远端版本。返回是否发生了真实内容合并。
  Future<bool> _applyRemote(
    RemoteRecord remote,
    List<int> dek,
    String deviceId,
  ) async {
    final payload = await _crypto.decryptRecord(
      recordId: remote.recordId,
      schemaVersion: remote.schemaVersion,
      ciphertextB64: remote.ciphertextB64,
      nonceB64: remote.nonceB64,
      dek: dek,
    );
    final remoteTask = Task.fromSyncPayload(payload);
    final localRow = await _db.findTask(remote.recordId);

    if (localRow == null) {
      // 本地没有：直接采用远端版本。
      final next = _nextTrigger(remoteTask);
      await _db.upsertTask(
        remoteTask
            .copyWith(
              syncState: SyncState.synced,
              baseServerSeq: remote.serverSeq,
              nextTriggerAt: next,
              clearNextTrigger: next == null,
            )
            .toRow(),
      );
      return false;
    }

    final local = localRow.toDomain();
    if (local.syncState == SyncState.synced &&
        local.baseServerSeq == remote.serverSeq) {
      // 本地已经确认过这个版本，无需重复处理。
      return false;
    }

    final outcome = ConflictResolver.resolve(
      local: local,
      remote: remoteTask,
      localDeviceId: deviceId,
      remoteDeviceId: remote.deviceId,
    );

    // 没有产生合并文字且远端胜出：直接采用远端并标记已同步。
    // 其余情况（本地胜出，或发生了防丢字合并）都必须再推一次。
    final adoptRemote = !outcome.hadConflict &&
        _remoteWins(local, remoteTask, deviceId, remote.deviceId);

    final next = _nextTrigger(outcome.merged);
    await _db.upsertTask(
      outcome.merged
          .copyWith(
            syncState: adoptRemote ? SyncState.synced : SyncState.dirty,
            baseServerSeq: remote.serverSeq,
            nextTriggerAt: next,
            clearNextTrigger: next == null,
          )
          .toRow(),
    );
    return outcome.hadConflict;
  }

  static bool _remoteWins(
    Task local,
    Task remote,
    String localDeviceId,
    String remoteDeviceId,
  ) {
    if (local.updatedAt != remote.updatedAt) {
      return remote.updatedAt > local.updatedAt;
    }
    return remoteDeviceId.compareTo(localDeviceId) < 0;
  }

  // ------------------------------------------------------------- push

  Future<({int pushed, int merged})> _pushPhase(
    SyncApiClient client,
    List<int> dek,
    String deviceId,
  ) async {
    var pushed = 0;
    var merged = 0;

    for (var round = 0; round < maxConflictRounds; round++) {
      final dirty = await _db.dirtyTasks();
      if (dirty.isEmpty) break;

      final outgoing = <OutgoingRecord>[];
      for (final row in dirty) {
        final task = row.toDomain();
        final envelope = await _crypto.encryptRecord(
          recordId: task.id,
          payload: task.toSyncPayload(),
          dek: dek,
        );
        outgoing.add(
          OutgoingRecord(
            recordId: task.id,
            baseServerSeq: task.baseServerSeq,
            schemaVersion: envelope.schemaVersion,
            ciphertextB64: envelope.ciphertextB64,
            nonceB64: envelope.nonceB64,
            updatedAt: task.updatedAt,
            deviceId: deviceId,
            deleted: task.isDeleted,
          ),
        );
      }

      final result = await client.push(outgoing);

      for (final entry in result.accepted.entries) {
        await _db.markSynced(entry.key, entry.value);
        pushed++;
      }

      if (result.conflicts.isEmpty) break;

      // 乐观锁冲突：把服务端版本解密后与本地合并，再进下一轮重推。
      for (final entry in result.conflicts.entries) {
        final remote = entry.value;
        final changed = await _applyRemote(remote, dek, deviceId);
        if (changed) merged++;
      }
    }

    return (pushed: pushed, merged: merged);
  }

  // ------------------------------------------------------------ 工具

  int? _nextTrigger(Task task) {
    if (task.isDone || task.isDeleted) return null;
    final config = task.reminderConfig;
    if (config == null || !config.isActive) return null;
    return RecurrenceEngine.nextTrigger(config: config, from: DateTime.now());
  }
}
