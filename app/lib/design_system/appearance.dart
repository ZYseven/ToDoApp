import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../core/app_paths.dart';

/// 玻璃通透度三档预设。
enum GlassTier {
  /// 通透：实时折射 + 高光边，背景色带可见度最高。默认档。
  clear,

  /// 柔雾：纯磨砂、无折射，文字对比更稳。
  tinted,

  /// 省电：关闭色带与着色器，纯色实底。算力不足或低电量时可自动降级到此档。
  powerSaver;

  String get label => switch (this) {
        GlassTier.clear => '通透',
        GlassTier.tinted => '柔雾',
        GlassTier.powerSaver => '省电',
      };

  String get description => switch (this) {
        GlassTier.clear => '实时折射与高光边，最接近液态玻璃原意',
        GlassTier.tinted => '纯磨砂无折射，长时间阅读更稳',
        GlassTier.powerSaver => '关闭着色器与色带，纯色实底',
      };

  static GlassTier fromName(String? name) {
    for (final tier in GlassTier.values) {
      if (tier.name == name) return tier;
    }
    return GlassTier.clear;
  }
}

/// 色彩五档预设。默认紫色。
enum AccentPreset {
  violet('紫', Color(0xFF7C5CF6), Color(0xFF9B82FF)),
  blue('蓝', Color(0xFF2F7BF6), Color(0xFF6FA8FF)),
  teal('青', Color(0xFF0E9F8E), Color(0xFF3FCFBB)),
  amber('琥珀', Color(0xFFC8761B), Color(0xFFEBA04E)),
  coral('珊瑚', Color(0xFFDC4F45), Color(0xFFFF8177));

  const AccentPreset(this.label, this.light, this.dark);

  final String label;

  /// 浅色模式下使用的强调色。
  final Color light;

  /// 深色模式下使用的强调色（统一提亮一档，保证纯黑底上不刺眼且对比达标）。
  final Color dark;

  Color of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  static AccentPreset fromName(String? name) {
    for (final preset in AccentPreset.values) {
      if (preset.name == name) return preset;
    }
    return AccentPreset.violet;
  }
}

/// 外观模式：跟随系统 / 强制浅色 / 强制深色。
enum AppearanceMode {
  system,
  light,
  dark;

  String get label => switch (this) {
        AppearanceMode.system => '跟随系统',
        AppearanceMode.light => '浅色',
        AppearanceMode.dark => '深色',
      };

  static AppearanceMode fromName(String? name) {
    for (final mode in AppearanceMode.values) {
      if (mode.name == name) return mode;
    }
    return AppearanceMode.system;
  }
}

/// 外观设置（非敏感，落盘到 `prefs.json`）。
class AppearanceSettings {
  const AppearanceSettings({
    this.mode = AppearanceMode.system,
    this.glass = GlassTier.clear,
    this.accent = AccentPreset.violet,
    this.autoPowerSaver = true,
  });

  final AppearanceMode mode;
  final GlassTier glass;
  final AccentPreset accent;

  /// 低电量或帧率不足时自动降级到省电档。
  final bool autoPowerSaver;

  AppearanceSettings copyWith({
    AppearanceMode? mode,
    GlassTier? glass,
    AccentPreset? accent,
    bool? autoPowerSaver,
  }) {
    return AppearanceSettings(
      mode: mode ?? this.mode,
      glass: glass ?? this.glass,
      accent: accent ?? this.accent,
      autoPowerSaver: autoPowerSaver ?? this.autoPowerSaver,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'mode': mode.name,
        'glass': glass.name,
        'accent': accent.name,
        'auto_power_saver': autoPowerSaver,
      };

  static AppearanceSettings fromJson(Map<String, dynamic> json) =>
      AppearanceSettings(
        mode: AppearanceMode.fromName(json['mode'] as String?),
        glass: GlassTier.fromName(json['glass'] as String?),
        accent: AccentPreset.fromName(json['accent'] as String?),
        autoPowerSaver: (json['auto_power_saver'] as bool?) ?? true,
      );

  @override
  bool operator ==(Object other) =>
      other is AppearanceSettings &&
      other.mode == mode &&
      other.glass == glass &&
      other.accent == accent &&
      other.autoPowerSaver == autoPowerSaver;

  @override
  int get hashCode => Object.hash(mode, glass, accent, autoPowerSaver);
}

/// 外观设置的本地持久化。只存非敏感偏好，不含任何密钥。
class AppearanceStore {
  const AppearanceStore();

  Future<AppearanceSettings> load() async {
    try {
      final file = await AppPaths.prefsFile();
      if (!await file.exists()) return const AppearanceSettings();
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const AppearanceSettings();
      return AppearanceSettings.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return const AppearanceSettings();
    }
  }

  Future<void> save(AppearanceSettings settings) async {
    final file = await AppPaths.prefsFile();
    const encoder = JsonEncoder.withIndent('  ');
    await file.writeAsString(encoder.convert(settings.toJson()), flush: true);
  }

  /// 「一键彻底清除」时一并删除。
  Future<void> wipe() async {
    final file = await AppPaths.prefsFile();
    if (await file.exists()) {
      await file.delete();
    }
  }
}

/// 供 `prefs.json` 与数据库同目录收敛使用的读取器（测试可替换）。
typedef FileReader = Future<File> Function();
