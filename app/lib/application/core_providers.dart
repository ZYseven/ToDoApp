import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design_system/appearance.dart';
import '../domain/crypto/crypto_engine.dart';
import '../infrastructure/db/app_database.dart';
import '../infrastructure/desktop/desktop_lifecycle.dart';
import '../infrastructure/keyvault/secure_key_vault.dart';
import '../infrastructure/notifications/notification_bridge.dart';
import 'reminder_reconciler.dart';
import 'sync_orchestrator.dart';

/// 加密数据库。启动时在 `main()` 里打开后通过 override 注入。
final databaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('databaseProvider 必须在 main() 中 override');
});

/// 系统密钥库。
final secureKeyVaultProvider = Provider<SecureKeyVault>((ref) {
  throw UnimplementedError('secureKeyVaultProvider 必须在 main() 中 override');
});

/// 端到端加密引擎。
final cryptoEngineProvider = Provider<CryptoEngine>((ref) => CryptoEngine());

/// 操作系统通知桥接。启动时在 `main()` 里初始化后通过 override 注入。
final notificationBridgeProvider = Provider<NotificationBridge>((ref) {
  throw UnimplementedError('notificationBridgeProvider 必须在 main() 中 override');
});

/// 提醒编排器。启动时在 `main()` 里构造后通过 override 注入。
final reminderReconcilerProvider = Provider<ReminderReconciler>((ref) {
  throw UnimplementedError('reminderReconcilerProvider 必须在 main() 中 override');
});

/// 桌面端生命周期（移动端为 null）。启动时在 `main()` 里通过 override 注入。
final desktopLifecycleProvider = Provider<DesktopLifecycle?>((ref) => null);

/// 同步编排器。启动时在 `main()` 里构造后通过 override 注入。
final syncOrchestratorProvider = Provider<SyncOrchestrator>((ref) {
  throw UnimplementedError('syncOrchestratorProvider 必须在 main() 中 override');
});

/// 外观设置的本地存储。
final appearanceStoreProvider =
    Provider<AppearanceStore>((ref) => const AppearanceStore());

/// 当前外观设置。
final appearanceProvider =
    NotifierProvider<AppearanceController, AppearanceSettings>(
  AppearanceController.new,
);

/// 外观控制器：切换外观模式、玻璃档位与色彩预设，并立即落盘。
class AppearanceController extends Notifier<AppearanceSettings> {
  AppearanceController([this._initial = const AppearanceSettings()]);

  final AppearanceSettings _initial;

  @override
  AppearanceSettings build() => _initial;

  Future<void> setMode(AppearanceMode mode) =>
      _update(state.copyWith(mode: mode));

  Future<void> setGlass(GlassTier tier) =>
      _update(state.copyWith(glass: tier));

  Future<void> setAccent(AccentPreset accent) =>
      _update(state.copyWith(accent: accent));

  Future<void> setAutoPowerSaver(bool value) =>
      _update(state.copyWith(autoPowerSaver: value));

  Future<void> _update(AppearanceSettings next) async {
    if (next == state) return;
    state = next;
    await ref.read(appearanceStoreProvider).save(next);
  }
}
