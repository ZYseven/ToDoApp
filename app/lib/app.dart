import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'application/core_providers.dart';
import 'design_system/app_theme.dart';
import 'design_system/appearance.dart';
import 'design_system/ui_localizations.dart';
import 'features/home/home_page.dart';
import 'infrastructure/desktop/desktop_lifecycle.dart';

/// 应用根：把外观设置映射为 prism_ui 主题，并装配液态玻璃作用域。
class TodoApp extends ConsumerWidget {
  const TodoApp({super.key, required this.desktop});

  final DesktopLifecycle desktop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appearanceProvider);

    final themeMode = switch (settings.mode) {
      AppearanceMode.system => ThemeMode.system,
      AppearanceMode.light => ThemeMode.light,
      AppearanceMode.dark => ThemeMode.dark,
    };

    return PrismApp(
      navigatorKey: desktop.navigatorKey,
      title: '轻待办',
      theme: AppTheme.build(
        accent: settings.accent,
        brightness: Brightness.light,
      ),
      darkTheme: AppTheme.build(
        accent: settings.accent,
        brightness: Brightness.dark,
      ),
      themeMode: themeMode,
      // 省电档传 null，PrismApp 将完全不绘制玻璃。
      liquidGlass: AppTheme.glassQuality(settings.glass),
      debugShowCheckedModeBanner: false,
      supportedLocales: const <Locale>[Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        ZhUiLocalizations.delegate,
        DefaultWidgetsLocalizations.delegate,
      ],
      home: const HomePage(),
    );
  }
}
