import 'package:flutter/widgets.dart';

/// 排版与尺寸 Token。
///
/// 所有样式都显式声明 `decoration: TextDecoration.none`：
/// prism_ui 的兜底文本样式带黄色双下划线（用来提示「文本没放进 surface」），
/// 不显式覆盖就会继承下来。
///
/// 字体策略：
/// - 每日一句使用衬线体（宋体族），与正文的无衬线形成呼吸感。
/// - 时间摘要一律等宽数字（tabular-nums），避免数字跳动。
class AppTypography {
  const AppTypography._();

  /// 衬线字体族回退链。Android 与 Windows 上依次尝试。
  static const List<String> serifFallback = <String>[
    'Songti SC',
    'Noto Serif CJK SC',
    'Source Han Serif SC',
    'SimSun',
    'serif',
  ];

  static const List<String> sansFallback = <String>[
    'PingFang SC',
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'Noto Sans CJK SC',
    'sans-serif',
  ];

  static TextStyle serif({
    required Color color,
    double size = 19,
    double height = 1.55,
    FontWeight weight = FontWeight.w400,
  }) {
    return TextStyle(
      color: color,
      fontSize: size,
      height: height,
      fontWeight: weight,
      fontFamilyFallback: serifFallback,
      letterSpacing: 0.2,
      decoration: TextDecoration.none,
    );
  }

  static TextStyle sans({
    required Color color,
    double size = 14,
    double height = 1.4,
    FontWeight weight = FontWeight.w400,
  }) {
    return TextStyle(
      color: color,
      fontSize: size,
      height: height,
      fontWeight: weight,
      fontFamilyFallback: sansFallback,
      decoration: TextDecoration.none,
    );
  }

  /// 等宽数字，用于时间摘要。
  static TextStyle tabular({
    required Color color,
    double size = 12,
    FontWeight weight = FontWeight.w400,
  }) {
    return TextStyle(
      color: color,
      fontSize: size,
      fontWeight: weight,
      fontFamilyFallback: sansFallback,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      decoration: TextDecoration.none,
    );
  }
}

/// 间距与圆角。
class AppSpace {
  const AppSpace._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 22;
  static const double xxl = 30;

  static const double radiusCard = 18;
  static const double radiusSheet = 24;
  static const double radiusCapsule = 999;
}

/// 物理弹簧参数。全链路动效可打断。
class AppMotion {
  const AppMotion._();

  /// 列表项勾选与浮层展开的弹性。
  static const SpringDescription spring = SpringDescription(
    mass: 1,
    stiffness: 320,
    damping: 26,
  );

  /// 更轻快的胶囊弹跳。
  static const SpringDescription snappy = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 28,
  );

  /// 勾选后的水墨延迟消融缓冲。
  static const Duration toggleBuffer = Duration(milliseconds: 350);
}
