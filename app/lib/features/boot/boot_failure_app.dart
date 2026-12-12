import 'package:flutter/widgets.dart';

/// 启动失败兜底界面。
///
/// 初始化链路（密钥库、加密数据库、通知桥接）任何一步抛错都会走到这里，
/// 把原因直接摊在屏幕上，而不是留一块黑屏让用户无从判断。
class BootFailureApp extends StatelessWidget {
  const BootFailureApp({super.key, required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: '轻待办',
      color: const Color(0xFF7C5CF6),
      debugShowCheckedModeBanner: false,
      builder: (context, _) => Directionality(
        textDirection: TextDirection.ltr,
        child: Container(
          color: const Color(0xFF101014),
          padding: const EdgeInsets.all(24),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                '轻待办无法启动',
                style: TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '本地加密数据初始化失败。为避免读写到未加密的数据，应用已停止启动。',
                style: TextStyle(
                  color: Color(0xFFB8BCC6),
                  fontSize: 13,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0x1AFFFFFF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  error,
                  style: const TextStyle(
                    color: Color(0xFFFF8177),
                    fontSize: 12,
                    height: 1.5,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
