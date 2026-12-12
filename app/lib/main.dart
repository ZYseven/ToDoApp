import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'application/core_providers.dart';
import 'application/reminder_reconciler.dart';
import 'application/sync_orchestrator.dart';
import 'design_system/appearance.dart';
import 'domain/crypto/crypto_engine.dart';
import 'features/boot/boot_failure_app.dart';
import 'infrastructure/db/app_database.dart';
import 'infrastructure/db/quote_seed.dart';
import 'infrastructure/desktop/desktop_lifecycle.dart';
import 'infrastructure/keyvault/secure_key_vault.dart';
import 'infrastructure/notifications/local_notification_bridge.dart';
import 'infrastructure/notifications/notification_bridge.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 任何初始化失败都必须给出可读界面，绝不留黑屏。
  try {
    await _boot();
  } catch (error, stack) {
    debugPrint('[boot] FAILED: $error\n$stack');
    runApp(BootFailureApp(error: '$error'));
  }
}

Future<void> _boot() async {
  // 桌面端：自绘标题栏、记忆窗口尺寸、拦截关闭事件。
  final desktop = DesktopLifecycle();
  final isDesktop =
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  if (isDesktop) {
    await desktop.initialize();
  }

  // 密钥与加密库。加密底座不可用时这里直接抛错，绝不退化为明文库。
  final vault = SecureKeyVault();
  final hexKey = await vault.localDbKeyHex();
  final database = await AppDatabase.openEncrypted(hexKey);
  debugPrint('[boot] database open · cipher=${await database.readActiveCipher()}');
  await QuoteSeed.ensureSeeded(database);

  // 提醒：先初始化桥接（冷启动时通知动作回调可能早于 runApp 触发，先缓存）。
  final bridge = LocalNotificationBridge();
  try {
    await bridge.initialize();
  } catch (_) {
    // 通知能力不可用不应阻止应用启动：待办数据仍然完整可用。
  }

  final reconciler = ReminderReconciler(database: database, bridge: bridge);
  bridge.setActionHandler(
    (taskId, action) => reconciler.handleAction(taskId, action),
  );

  final sync = SyncOrchestrator(
    database: database,
    vault: vault,
    crypto: CryptoEngine(),
    reconciler: reconciler,
  );

  final appearance = await const AppearanceStore().load();

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        secureKeyVaultProvider.overrideWithValue(vault),
        notificationBridgeProvider.overrideWithValue(bridge),
        reminderReconcilerProvider.overrideWithValue(reconciler),
        syncOrchestratorProvider.overrideWithValue(sync),
        desktopLifecycleProvider.overrideWithValue(isDesktop ? desktop : null),
        appearanceProvider
            .overrideWith(() => AppearanceController(appearance)),
      ],
      child: TodoApp(desktop: desktop),
    ),
  );
  debugPrint('[boot] runApp done');

  // 应用装配完成后再排程：此时依赖齐备，且冷启动缓存的通知动作可以一并处理。
  unawaited(_bootstrapReminders(reconciler, bridge, sync));

  if (isDesktop) {
    desktop.addShutdownHook(() async {
      sync.dispose();
      reconciler.dispose();
      bridge.dispose();
      await database.checkpointAndClose();
    });
  }
}

Future<void> _bootstrapReminders(
  ReminderReconciler reconciler,
  NotificationBridge bridge,
  SyncOrchestrator sync,
) async {
  for (final event in bridge.takeBufferedActions()) {
    try {
      await reconciler.handleAction(event.taskId, event.action);
    } catch (_) {
      // 单个动作失败不影响其余排程。
    }
  }
  await reconciler.start();
  // 启动后拉一次：把另一端的新变更带回来。未配置同步时静默跳过。
  await sync.sync();
}
