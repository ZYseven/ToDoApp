import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
// 0.7 起主入口换成 nativeapi；这里用仍在维护的 0.5.x 兼容层，
// 它的 API 稳定且覆盖我们需要的全部窗口控制能力。
// ignore: deprecated_member_use
import 'package:window_manager/legacy.dart';

import '../../features/desktop/close_choice_dialog.dart';

/// 桌面端生命周期管理。
///
/// 关闭行为（按需求约定）：
/// - 点关闭按钮 → 询问「最小化到后台」还是「退出应用」。
/// - 最小化：窗口收到任务栏，进程驻留，到点照常提醒。
/// - 退出：走确定性回收链路，进程归零，到点不再提醒。
///
/// 桌面端不注册任何系统日程提醒，也没有后台守护进程。
class DesktopLifecycle with WindowListener {
  DesktopLifecycle();

  /// 供关闭确认弹窗取用上下文。
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  final List<Future<void> Function()> _shutdownHooks = <Future<void> Function()>[];

  bool _quitting = false;
  bool _initialized = false;

  bool get isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  /// 紧凑便签窗默认尺寸；宽度大于 760 时 UI 自动展开为双栏。
  static const Size compactSize = Size(420, 680);
  static const Size minimumSize = Size(360, 480);

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        size: compactSize,
        minimumSize: minimumSize,
        center: true,
        title: '轻待办',
        titleBarStyle: TitleBarStyle.hidden,
        backgroundColor: Color(0x00000000),
      ),
      () async {
        await windowManager.show();
        await windowManager.focus();
      },
    );

    windowManager.addListener(this);
    // 拦截关闭事件，交给 onWindowClose 决定去向。
    await windowManager.setPreventClose(true);
  }

  /// 注册退出前的回收动作，按注册顺序执行。
  void addShutdownHook(Future<void> Function() hook) {
    _shutdownHooks.add(hook);
  }

  @override
  void onWindowClose() {
    unawaited(_handleCloseRequest());
  }

  Future<void> _handleCloseRequest() async {
    if (_quitting) return;
    final context = navigatorKey.currentContext;
    if (context == null || !context.mounted) {
      await quit();
      return;
    }

    final choice = await showCloseChoiceDialog(context);
    switch (choice) {
      case CloseChoice.minimize:
        await minimizeToBackground();
      case CloseChoice.quit:
        await quit();
      case null:
        // 用户取消或按 Esc：什么都不做，窗口保持原状。
        break;
    }
  }

  /// 最小化到后台：进程继续驻留，提醒照常。
  Future<void> minimizeToBackground() => windowManager.minimize();

  /// 真退出：确定性顺序回收资源，全程控制在 200ms 量级。
  ///
  /// 1. 立即隐藏窗口（体感秒关）。
  /// 2. 依次执行回收钩子（取消 Ticker / 订阅 / 网络请求、刷 WAL 并关库）。
  /// 3. 销毁窗口并退出进程，确保任务管理器无残留进程、无隐藏托盘图标。
  Future<void> quit() async {
    if (_quitting) return;
    _quitting = true;

    try {
      await windowManager.hide();
    } catch (_) {
      // 窗口已不可用时忽略。
    }

    for (final hook in _shutdownHooks) {
      try {
        await hook().timeout(const Duration(milliseconds: 150));
      } catch (_) {
        // 单个钩子超时或失败不阻塞退出。
      }
    }

    try {
      await windowManager.destroy();
    } catch (_) {
      // 忽略，交由 exit 兜底。
    }
    exit(0);
  }
}
