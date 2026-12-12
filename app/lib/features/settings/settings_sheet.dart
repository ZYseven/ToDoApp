import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../application/core_providers.dart';
import '../../application/data_wipe_service.dart';
import '../../application/sync_key_setup.dart';
import '../../core/app_paths.dart';
import '../../design_system/appearance.dart';
import '../../design_system/glass.dart';
import '../../design_system/typography.dart';

/// 设置浮层。
Future<void> showSettingsSheet(BuildContext context) {
  return showFloatingDialog<void>(
    context: context,
    child: const _SettingsSheet(),
  );
}

class _SettingsSheet extends ConsumerStatefulWidget {
  const _SettingsSheet();

  @override
  ConsumerState<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<_SettingsSheet> {
  late final SyncKeySetup _keySetup;
  late final Future<String> _dataPath;

  final TextEditingController _serverUrl = TextEditingController();
  final TextEditingController _token = TextEditingController();
  final TextEditingController _deviceName = TextEditingController();
  final TextEditingController _passphrase = TextEditingController();
  final TextEditingController _recoveryInput = TextEditingController();

  SyncKeyStatus? _status;
  String? _message;
  bool _busy = false;
  String? _recoveryKeyText;

  @override
  void initState() {
    super.initState();
    _keySetup = SyncKeySetup(
      vault: ref.read(secureKeyVaultProvider),
      crypto: ref.read(cryptoEngineProvider),
    );
    _dataPath = AppPaths.displayPath();
    _reload();
  }

  @override
  void dispose() {
    _serverUrl.dispose();
    _token.dispose();
    _deviceName.dispose();
    _passphrase.dispose();
    _recoveryInput.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final status = await _keySetup.status();
    if (!mounted) return;
    setState(() {
      _status = status;
      _serverUrl.text = status.serverUrl ?? '';
      _deviceName.text = status.deviceName ?? '';
    });
  }

  void _say(String text) => setState(() => _message = text);

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appearanceProvider);
    final scheme = ColorScheme.of(context);
    final status = _status;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 640),
          child: GlassSurface(
            tier: settings.glass,
            borderRadius: BorderRadius.circular(AppSpace.radiusSheet),
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      '设置',
                      style: AppTypography.sans(
                        color: scheme.onSurface,
                        size: 17,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    _PillButton(label: '完成', onTap: _close),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _Group(
                          title: '外观',
                          children: <Widget>[
                            _RowLabel(text: '模式'),
                            const SizedBox(height: AppSpace.sm),
                            _ChoiceRow<AppearanceMode>(
                              values: AppearanceMode.values,
                              selected: settings.mode,
                              labelOf: (m) => m.label,
                              onChanged: (m) => ref
                                  .read(appearanceProvider.notifier)
                                  .setMode(m),
                            ),
                            const SizedBox(height: AppSpace.lg),
                            _RowLabel(text: '玻璃通透度'),
                            const SizedBox(height: AppSpace.sm),
                            _ChoiceRow<GlassTier>(
                              values: GlassTier.values,
                              selected: settings.glass,
                              labelOf: (t) => t.label,
                              onChanged: (t) => ref
                                  .read(appearanceProvider.notifier)
                                  .setGlass(t),
                            ),
                            const SizedBox(height: AppSpace.sm),
                            Text(
                              settings.glass.description,
                              style: AppTypography.sans(
                                color: scheme.onSurfaceVariant,
                                size: 12,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: AppSpace.lg),
                            _RowLabel(text: '强调色'),
                            const SizedBox(height: AppSpace.sm),
                            _AccentRow(
                              selected: settings.accent,
                              onChanged: (a) => ref
                                  .read(appearanceProvider.notifier)
                                  .setAccent(a),
                            ),
                            const SizedBox(height: AppSpace.lg),
                            _SwitchRow(
                              label: '低电量时自动降级到省电档',
                              value: settings.autoPowerSaver,
                              onChanged: (v) => ref
                                  .read(appearanceProvider.notifier)
                                  .setAutoPowerSaver(v),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.lg),
                        _Group(
                          title: '提醒',
                          children: <Widget>[
                            Text(
                              _reminderNote(),
                              style: AppTypography.sans(
                                color: scheme.onSurfaceVariant,
                                size: 12,
                                height: 1.6,
                              ),
                            ),
                            if (Platform.isAndroid) ...<Widget>[
                              const SizedBox(height: AppSpace.md),
                              _PillButton(
                                label: '授予通知与精确闹钟权限',
                                onTap: _requestPermissions,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: AppSpace.lg),
                        _Group(
                          title: '同步与加密',
                          children: <Widget>[
                            _StatusLine(
                              label: '服务器',
                              value: status?.serverUrl ?? '未配置',
                            ),
                            _StatusLine(
                              label: '访问令牌',
                              value: (status?.hasToken ?? false)
                                  ? '已保存'
                                  : '未配置',
                            ),
                            _StatusLine(
                              label: '加密密钥',
                              value: (status?.hasDek ?? false)
                                  ? '已建立 · 指纹 ${status!.kcvHex}'
                                  : '未建立',
                            ),
                            _StatusLine(
                              label: '设备',
                              value: status?.deviceName?.isNotEmpty ?? false
                                  ? '${status!.deviceName}（${_short(status.deviceId)}）'
                                  : _short(status?.deviceId),
                            ),
                            const SizedBox(height: AppSpace.md),
                            _Field(
                              controller: _serverUrl,
                              hint: 'https://todo.zybytes.space',
                              label: '服务器地址',
                            ),
                            const SizedBox(height: AppSpace.sm),
                            _Field(
                              controller: _token,
                              hint: '粘贴服务端签发的令牌',
                              label: '访问令牌',
                              obscure: true,
                            ),
                            const SizedBox(height: AppSpace.sm),
                            _Field(
                              controller: _deviceName,
                              hint: '例如：办公室台式机',
                              label: '设备名称',
                            ),
                            const SizedBox(height: AppSpace.sm),
                            _PillButton(
                              label: '保存服务器与设备',
                              onTap: _busy ? null : _saveServer,
                            ),
                            const SizedBox(height: AppSpace.lg),
                            _Field(
                              controller: _passphrase,
                              hint: '至少 8 位，只在本机参与派生',
                              label: '主口令',
                              obscure: true,
                            ),
                            const SizedBox(height: AppSpace.sm),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: _PillButton(
                                    label: '用主口令建立密钥',
                                    onTap: _busy ? null : _setupPassphrase,
                                  ),
                                ),
                                const SizedBox(width: AppSpace.sm),
                                Expanded(
                                  child: _PillButton(
                                    label: '生成恢复密钥',
                                    onTap: _busy ? null : _generateRecovery,
                                  ),
                                ),
                              ],
                            ),
                            if (_recoveryKeyText != null) ...<Widget>[
                              const SizedBox(height: AppSpace.md),
                              _RecoveryKeyCard(
                                text: _recoveryKeyText!,
                                onCopy: () => _copy(_recoveryKeyText!),
                              ),
                            ],
                            const SizedBox(height: AppSpace.lg),
                            _Field(
                              controller: _recoveryInput,
                              hint: '粘贴已有的恢复密钥',
                              label: '用恢复密钥接入',
                            ),
                            const SizedBox(height: AppSpace.sm),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: _PillButton(
                                    label: '用恢复密钥建立',
                                    onTap: _busy ? null : _setupRecovery,
                                  ),
                                ),
                                const SizedBox(width: AppSpace.sm),
                                Expanded(
                                  child: _PillButton(
                                    label: '断开同步',
                                    destructive: true,
                                    onTap: _busy ? null : _disconnect,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpace.sm),
                            _PillButton(
                              label: '立即同步',
                              onTap: _busy ? null : _syncNow,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.lg),
                        _Group(
                          title: '本地数据',
                          children: <Widget>[
                            Text(
                              '所有数据只落在下面这个目录里，不向桌面、文档或注册表散落任何文件。',
                              style: AppTypography.sans(
                                color: scheme.onSurfaceVariant,
                                size: 12,
                                height: 1.6,
                              ),
                            ),
                            const SizedBox(height: AppSpace.sm),
                            FutureBuilder<String>(
                              future: _dataPath,
                              builder: (context, snapshot) => _PathCard(
                                path: snapshot.data ?? '…',
                                onCopy: () => _copy(snapshot.data ?? ''),
                              ),
                            ),
                            const SizedBox(height: AppSpace.md),
                            _PillButton(
                              label: '一键彻底清除本机数据',
                              destructive: true,
                              onTap: _busy ? null : _confirmWipe,
                            ),
                          ],
                        ),
                        if (_message != null) ...<Widget>[
                          const SizedBox(height: AppSpace.md),
                          Text(
                            _message!,
                            style: AppTypography.sans(
                              color: scheme.onSurfaceVariant,
                              size: 12,
                              height: 1.5,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpace.lg),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _short(String? id) =>
      id == null || id.length < 8 ? '—' : id.substring(0, 8);

  static String _reminderNote() {
    if (Platform.isWindows) {
      return 'Windows 端不注册系统日程：应用在后台（含最小化）时到点提醒；'
          '选择「退出应用」后进程归零，到点不再提醒。';
    }
    return 'Android 端使用精确闹钟：杀后台、息屏、重启后依然准时提醒，'
        '通知常驻直到你划掉或点「完成」。';
  }

  void _close() => Navigator.of(context).pop();

  Future<void> _copy(String text) async {
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    _say('已复制到剪贴板');
  }

  Future<void> _requestPermissions() async {
    final bridge = ref.read(notificationBridgeProvider);
    await bridge.requestPermissions();
    _say('已发起权限请求，请在系统弹窗中允许');
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveServer() => _guard(() async {
        final url = _serverUrl.text.trim();
        final token = _token.text.trim();
        if (url.isEmpty || token.isEmpty) {
          _say('服务器地址与访问令牌都不能为空');
          return;
        }
        await _keySetup.saveServer(url: url, token: token);
        await _keySetup.saveDeviceName(_deviceName.text);
        _token.clear();
        await _reload();
        _say('已保存服务器凭据');
      });

  Future<void> _setupPassphrase() => _guard(() async {
        final result = await _keySetup.setupWithPassphrase(_passphrase.text);
        _passphrase.clear();
        await _reload();
        _say(result.ok
            ? '同步密钥已建立 · 指纹 ${result.kcvHex}'
            : (result.message ?? '建立失败'));
      });

  Future<void> _setupRecovery() => _guard(() async {
        final result =
            await _keySetup.setupWithRecoveryKey(_recoveryInput.text);
        _recoveryInput.clear();
        await _reload();
        _say(result.ok
            ? '已用恢复密钥接入 · 指纹 ${result.kcvHex}'
            : (result.message ?? '建立失败'));
      });

  Future<void> _generateRecovery() => _guard(() async {
        final outcome = await _keySetup.generateRecoveryKey();
        await _reload();
        setState(() => _recoveryKeyText = outcome.recoveryKeyText);
        _say(outcome.result.ok
            ? '恢复密钥已生成，请立刻抄写保存，它只显示这一次'
            : (outcome.result.message ?? '生成失败'));
      });

  Future<void> _disconnect() => _guard(() async {
        await _keySetup.disconnect();
        setState(() => _recoveryKeyText = null);
        await _reload();
        _say('已断开同步，本机待办保持不变');
      });

  Future<void> _syncNow() => _guard(() async {
        final outcome = await ref.read(syncOrchestratorProvider).sync();
        await _reload();
        _say(outcome.ok
            ? '同步完成：拉取 ${outcome.pulled} 条，推送 ${outcome.pushed} 条，'
                '合并 ${outcome.merged} 条'
            : (outcome.message ?? '同步失败'));
      });

  Future<void> _confirmWipe() async {
    final confirmed = await showFloatingDialog<bool>(
      context: context,
      child: const _WipeConfirmDialog(),
    );
    if (confirmed != true || !mounted) return;

    await _guard(() async {
      final service = DataWipeService(
        database: ref.read(databaseProvider),
        bridge: ref.read(notificationBridgeProvider),
        vault: ref.read(secureKeyVaultProvider),
        appearance: ref.read(appearanceStoreProvider),
      );
      final report = await service.wipe();
      if (!mounted) return;
      _say('已清除 ${report.removedFiles.length} 个数据文件，'
          '取消 ${report.cancelledAlarms} 条闹钟。应用即将退出。');

      // 库与密钥已抹除，当前进程状态不可继续使用，直接走确定性退出。
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final desktop = ref.read(desktopLifecycleProvider);
      if (desktop != null) {
        await desktop.quit();
        return;
      }
      exit(0);
    });
  }
}

class _WipeConfirmDialog extends StatelessWidget {
  const _WipeConfirmDialog();

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: PlainSurface(
            elevated: true,
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '彻底清除本机数据？',
                  style: AppTypography.sans(
                    color: scheme.onSurface,
                    size: 16,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  '加密库、密钥、偏好与全部已注册提醒都会被覆写删除，'
                  '且无法恢复。已同步到服务器的数据不受影响。',
                  style: AppTypography.sans(
                    color: scheme.onSurfaceVariant,
                    size: 13,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    _PillButton(
                      label: '取消',
                      onTap: () => Navigator.of(context).pop(false),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    _PillButton(
                      label: '确认清除',
                      destructive: true,
                      onTap: () => Navigator.of(context).pop(true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          title,
          style: AppTypography.sans(
            color: scheme.onSurfaceVariant,
            size: 11,
          ).copyWith(letterSpacing: 0.8),
        ),
        const SizedBox(height: AppSpace.sm),
        PlainSurface(
          padding: const EdgeInsets.all(AppSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    );
  }
}

class _RowLabel extends StatelessWidget {
  const _RowLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Text(
      text,
      style: AppTypography.sans(color: scheme.onSurface, size: 13),
    );
  }
}

class _ChoiceRow<T> extends StatelessWidget {
  const _ChoiceRow({
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Wrap(
      spacing: AppSpace.sm,
      runSpacing: AppSpace.sm,
      children: <Widget>[
        for (final value in values)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(value),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: value == selected
                    ? scheme.primary
                    : scheme.onSurface.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                labelOf(value),
                style: AppTypography.sans(
                  color: value == selected
                      ? scheme.onPrimary
                      : scheme.onSurface,
                  size: 12,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _AccentRow extends StatelessWidget {
  const _AccentRow({required this.selected, required this.onChanged});

  final AccentPreset selected;
  final ValueChanged<AccentPreset> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Wrap(
      spacing: AppSpace.md,
      runSpacing: AppSpace.sm,
      children: <Widget>[
        for (final preset in AccentPreset.values)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(preset),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: preset.of(scheme.brightness),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: preset == selected
                          ? scheme.onSurface
                          : const Color(0x00000000),
                      width: 2,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  preset.label,
                  style: AppTypography.sans(
                    color: preset == selected
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                    size: 12,
                    weight: preset == selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: AppTypography.sans(color: scheme.onSurface, size: 13),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 40,
            height: 24,
            padding: const EdgeInsets.all(3),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(
              color: value
                  ? scheme.primary
                  : scheme.onSurface.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Container(
              width: 18,
              height: 18,
              decoration: const BoxDecoration(
                color: Color(0xFFFFFFFF),
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: AppTypography.sans(
                color: scheme.onSurfaceVariant,
                size: 12,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: AppTypography.sans(color: scheme.onSurface, size: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.hint,
    required this.label,
    this.obscure = false,
  });

  final TextEditingController controller;
  final String hint;
  final String label;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: AppTypography.sans(
            color: scheme.onSurfaceVariant,
            size: 11,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: scheme.onSurface.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(10),
          ),
          child: TextField(
            controller: controller,
            obscureText: obscure,
            style: AppTypography.sans(color: scheme.onSurface, size: 13),
            decoration: InputDecoration.collapsed(
              hintText: hint,
              hintStyle: AppTypography.sans(
                color: scheme.onSurfaceVariant,
                size: 13,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final enabled = onTap != null;
    final background = destructive
        ? scheme.error.withValues(alpha: 0.12)
        : scheme.onSurface.withValues(alpha: 0.07);
    final foreground = destructive ? scheme.error : scheme.onSurface;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(17),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.sans(color: foreground, size: 12),
          ),
        ),
      ),
    );
  }
}

class _RecoveryKeyCard extends StatelessWidget {
  const _RecoveryKeyCard({required this.text, required this.onCopy});

  final String text;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            text,
            style: AppTypography.tabular(color: scheme.onSurface, size: 13),
          ),
          const SizedBox(height: AppSpace.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: _PillButton(label: '复制', onTap: onCopy),
          ),
        ],
      ),
    );
  }
}

class _PathCard extends StatelessWidget {
  const _PathCard({required this.path, required this.onCopy});

  final String path;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpace.sm),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              path,
              style: AppTypography.tabular(
                color: scheme.onSurfaceVariant,
                size: 11,
              ),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          _PillButton(label: '复制', onTap: onCopy),
        ],
      ),
    );
  }
}
