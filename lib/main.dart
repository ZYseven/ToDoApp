import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'controller.dart';
import 'domain.dart';
import 'glass.dart';
import 'panels.dart';
import 'vault.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (desktop) await windowManager.ensureInitialized();
  try {
    final v = await Vault.load();
    if (desktop) {
      final width = double.parse(v.get('width', '420')),
          height = double.parse(v.get('height', '680'));
      await windowManager.waitUntilReadyToShow(
        WindowOptions(
          size: Size(width, height),
          minimumSize: const Size(355, 500),
          titleBarStyle: TitleBarStyle.hidden,
          windowButtonVisibility: false,
          center: true,
        ),
      );
      await windowManager.setPreventClose(true);
    }
    final a = Agenda(v);
    runApp(
      ProviderScope(
        overrides: [store.overrideWith((_) => a)],
        child: const Astra(),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      a.start();
    });
  } catch (e) {
    runApp(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('加密数据库打开失败。请保留原数据并检查系统密钥。'))),
      ),
    );
  }
}

class Astra extends ConsumerWidget {
  const Astra({super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final theme = ref.watch(store.select((v) => v.theme)),
        level = ref.watch(store.select((v) => v.level));
    ThemeData colors(Brightness b) {
      final dark = b == Brightness.dark;
      final scheme =
          ColorScheme.fromSeed(
            seedColor: const Color(0xff186d5e),
            brightness: b,
          ).copyWith(
            primary: dark ? const Color(0xff96e2cc) : const Color(0xff13685c),
            surface: dark ? const Color(0xff182a2c) : const Color(0xfff8faf6),
          );
      return ThemeData(
        colorScheme: scheme,
        fontFamily: desktop ? 'Microsoft YaHei UI' : null,
        useMaterial3: true,
        dividerColor: scheme.onSurface.withValues(alpha: .09),
        splashFactory: InkSparkle.splashFactory,
      );
    }

    return MaterialLevel(
      level: level,
      child: MaterialApp(
        title: 'Astra',
        debugShowCheckedModeBanner: false,
        theme: colors(Brightness.light),
        darkTheme: colors(Brightness.dark),
        themeMode: ThemeMode.values[theme],
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const Home(),
      ),
    );
  }
}

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<Home>
    with WindowListener, TrayListener, WidgetsBindingObserver {
  late final a = ref.read(store);
  int index = 0, quote = 0;
  String date = stamp(DateTime.now());
  String? selected;
  bool expanded = false, tray = false, closing = false;
  final scroll = ScrollController();
  final fade = ValueNotifier<double>(1);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (desktop) {
      windowManager.addListener(this);
      trayManager.addListener(this);
    }
    scroll.addListener(
      () => fade.value = (1 - scroll.offset / 105).clamp(0, 1),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (desktop) {
      windowManager.removeListener(this);
      trayManager.removeListener(this);
    }
    scroll.dispose();
    fade.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!desktop && state == AppLifecycleState.resumed && !a.asking)
      a.schedule();
  }

  @override
  void onWindowResized() async {
    final size = await windowManager.getSize();
    if (!a.v.closed) {
      a.v.set('width', '${size.width}');
      a.v.set('height', '${size.height}');
    }
  }

  @override
  void onTrayIconMouseDown() => a.reveal();
  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();
  @override
  void onTrayMenuItemClick(MenuItem item) {
    if (item.key == 'exit') {
      quit();
    } else {
      a.reveal();
    }
  }

  Future<void> quit({bool wipe = false}) async {
    a.stop();
    if (desktop) {
      await windowManager.hide();
      if (tray) await trayManager.destroy();
    }
    if (wipe) {
      await a.v.wipe();
    } else {
      a.v.close();
    }
    if (desktop) {
      exit(0);
    } else {
      await SystemNavigator.pop();
      exit(0);
    }
  }

  @override
  void onWindowClose() async {
    if (closing) return;
    closing = true;
    final choice = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('关闭 Astra'),
        content: const Text('留在托盘，仍会按时提醒。\n完全退出后，提醒暂停至下次打开。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 2),
            child: const Text('完全退出'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, 1),
            child: const Text('留在托盘'),
          ),
        ],
      ),
    );
    closing = false;
    if (choice == 2) {
      await quit();
      return;
    }
    if (choice == 1) {
      if (!tray) {
        await trayManager.setIcon('assets/astra.ico');
        await trayManager.setToolTip('Astra · 提醒运行中');
        await trayManager.setContextMenu(
          Menu(
            items: [
              MenuItem(key: 'open', label: '打开 Astra'),
              MenuItem(key: 'exit', label: '完全退出'),
            ],
          ),
        );
        tray = true;
      }
      await windowManager.setSkipTaskbar(true);
      await windowManager.hide();
    }
  }

  void message(String text, {VoidCallback? undo}) {
    final bar = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    bar.showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(18, 0, 18, 100),
        action: undo == null
            ? null
            : SnackBarAction(label: '撤销', onPressed: undo),
      ),
    );
  }

  Future<void> edit([Task? t]) async {
    HapticFeedback.lightImpact();
    final value = await panel<Task>(
      context,
      Editor(task: t, date: t == null && index == 1 ? date : null),
      origin: t == null ? Alignment.bottomRight : Alignment.center,
    );
    if (value == null || !mounted) return;
    final current = a.tasks.where((x) => x.id == value.id).firstOrNull;
    var result = value;
    if (t != null && current != null && current.updated != t.updated) {
      result = merge(
        value.patch({'updated': now(), 'device': a.v.get('device')}),
        current,
      );
    }
    await a.save(result, ask: !result.deleted && result.dates.isNotEmpty);
    if (!mounted) return;
    if (result.deleted && t != null) {
      message('待办已删除', undo: () => a.save(t));
    } else if (index == 1 && result.dates.isEmpty) {
      message('已保存到未解决事项');
    }
  }

  Future<void> sync() async {
    if (!a.linked) {
      await panel(context, const LinkForm(), origin: Alignment.topRight);
      return;
    }
    if (!a.syncing) await a.sync();
  }

  Widget top(BuildContext c) {
    return Row(
      children: [
        IconButton(
          tooltip: '设置',
          onPressed: () => panel(
            c,
            Settings(() => quit(wipe: true)),
            origin: Alignment.topLeft,
          ),
          icon: const Icon(Icons.tune_rounded, size: 21),
        ),
        const Spacer(),
        Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: sync,
            child: Glass(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 340),
                curve: Curves.easeOutBack,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: a.syncing ? 21 : 13,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (a.syncing)
                        const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 1.6),
                        )
                      else
                        Icon(
                          a.linked
                              ? Icons.cloud_done_outlined
                              : Icons.cloud_outlined,
                          size: 17,
                          color: accent(c),
                        ),
                      const SizedBox(width: 6),
                      Text(
                        a.label,
                        style: TextStyle(fontSize: 12, color: ink(c)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
      ],
    );
  }

  Widget verse(BuildContext c, {bool large = false}) {
    final pair =
        quotes[(hashId(stamp(DateTime.now())) + quote) % quotes.length];
    return GestureDetector(
      onTap: () => setState(() => quote++),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 420),
        child: Container(
          key: ValueKey(pair),
          alignment: Alignment.centerLeft,
          padding: EdgeInsets.fromLTRB(
            7,
            large ? 60 : 13,
            large ? 32 : 54,
            large ? 60 : 28,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                pair.$1,
                style: TextStyle(
                  fontSize: large ? 30 : 21,
                  height: 1.55,
                  letterSpacing: .6,
                  fontFamily: desktop ? 'SimSun' : 'serif',
                  fontWeight: FontWeight.w500,
                  color: ink(c),
                ),
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      '——  ${pair.$2}',
                      style: TextStyle(
                        fontSize: 12,
                        color: ink(c).withValues(alpha: .69),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(
                    Icons.refresh_rounded,
                    color: ink(c).withValues(alpha: .5),
                    size: 15,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget row(BuildContext c, Task t, bool wide) {
    final checked = t.done || a.pending.containsKey(t.id);
    return AnimatedOpacity(
      key: ValueKey(t.id),
      opacity: a.pending.containsKey(t.id) ? 0.38 : 1,
      duration: const Duration(milliseconds: 320),
      child: Material(
        color: wide && selected == t.id
            ? accent(c).withValues(alpha: .09)
            : Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            if (wide) {
              setState(() => selected = t.id);
            } else {
              edit(t);
            }
          },
          onLongPress: () => edit(t),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                IconButton(
                  tooltip: checked ? '撤销完成' : '标记完成',
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    a.toggle(t);
                  },
                  icon: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutBack,
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: checked ? accent(c) : Colors.transparent,
                      border: Border.all(
                        width: 1.5,
                        color: accent(c).withValues(alpha: .62),
                      ),
                    ),
                    child: checked
                        ? Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: Theme.of(c).colorScheme.surface,
                          )
                        : null,
                  ),
                ),
                Expanded(
                  child: Text(
                    t.title,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.5,
                      color: ink(c).withValues(alpha: t.done ? 0.56 : 1),
                      decoration: checked ? TextDecoration.lineThrough : null,
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!t.done && t.summary.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 7, right: 14),
                    child: Text(
                      t.summary,
                      style: TextStyle(
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: accent(c),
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

  Widget group(
    BuildContext c,
    String name,
    List<Task> tasks,
    bool wide, {
    String? empty,
  }) {
    final dark = night(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(7, 15, 8, 10),
          child: Row(
            children: [
              Text(
                name,
                style: TextStyle(
                  color: ink(c),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${tasks.length}',
                style: TextStyle(
                  fontSize: 13,
                  color: ink(c).withValues(alpha: .52),
                ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: dark ? const Color(0x90223539) : const Color(0xaaffffff),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: dark ? Colors.white10 : Colors.white70),
            ),
            child: Column(
              children: [
                if (tasks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 22),
                    child: Text(
                      empty ?? '暂无待办',
                      style: TextStyle(
                        fontSize: 14,
                        color: ink(c).withValues(alpha: .56),
                      ),
                    ),
                  ),
                for (final (i, t) in tasks.indexed) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 48,
                      endIndent: 16,
                      color: ink(c).withValues(alpha: .075),
                    ),
                  row(c, t, wide),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget list(BuildContext c, bool wide) {
    final now = DateTime.now(),
        todo = a.tasks.where((x) => !x.done).toList(),
        done = a.tasks.where((x) => x.done).toList();
    final triggers = {for (final t in todo) t: t.next(now)};
    final upcoming = todo.where((t) => triggers[t] != null).toList()
      ..sort((x, y) => triggers[x]!.compareTo(triggers[y]!));
    final rest = todo.where((t) => triggers[t] == null).toList();
    final d = DateTime.parse(date);
    final dayList = todo
        .where(
          (t) =>
              t.occurrences(d, DateTime(d.year, d.month, d.day + 1)).isNotEmpty,
        )
        .toList();
    return Stack(
      children: [
        Positioned.fill(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(18, 52, 18, 130),
            children: [
              if (!wide && index == 0)
                ValueListenableBuilder<double>(
                  valueListenable: fade,
                  builder: (_, v, w) => Opacity(opacity: v, child: w),
                  child: verse(c),
                ),
              if (a.warning.isNotEmpty)
                TextButton(
                  onPressed: () {
                    if (a.warning.contains('后台运行')) {
                      os.invokeMethod('power').then((_) => a.schedule());
                    } else if (a.warning.contains('开启通知')) {
                      os.invokeMethod('settings');
                    } else {
                      a.schedule(request: true);
                    }
                  },
                  child: Text(a.warning),
                ),
              if (a.failure.isNotEmpty)
                TextButton(onPressed: sync, child: Text(a.failure)),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: index == 0
                    ? Column(
                        key: const ValueKey(0),
                        children: [
                          group(c, '即将提醒', upcoming, wide, empty: '暂时没有提醒'),
                          group(c, '未解决事项', rest, wide, empty: '轻点下方 ＋，记下第一件事'),
                          if (done.isNotEmpty) ...[
                            ListTile(
                              onTap: () => setState(() => expanded = !expanded),
                              title: Text(
                                '已完成  ${done.length}',
                                style: const TextStyle(fontSize: 14),
                              ),
                              trailing: AnimatedRotation(
                                turns: expanded ? 0.5 : 0,
                                duration: const Duration(milliseconds: 280),
                                child: const Icon(Icons.keyboard_arrow_down),
                              ),
                            ),
                            AnimatedSize(
                              duration: const Duration(milliseconds: 320),
                              child: expanded
                                  ? Column(
                                      children: [
                                        for (final t in done) row(c, t, wide),
                                      ],
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      )
                    : Column(
                        key: const ValueKey(1),
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(26),
                              color: Theme.of(c).colorScheme.surface
                                  .withValues(alpha: .7),
                            ),
                            padding: const EdgeInsets.all(12),
                            child: Month(
                              {date},
                              (s) => setState(() => date = s),
                              tasks: todo,
                            ),
                          ),
                          group(c, pretty(d), dayList, wide, empty: '当天没有安排'),
                        ],
                      ),
              ),
            ],
          ),
        ),
        Positioned(left: 12, right: 12, top: 0, child: top(c)),
        Positioned(
          left: 24,
          right: 24,
          bottom: 18,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Island(
                index: index,
                select: (i) {
                  if (scroll.hasClients) scroll.jumpTo(0);
                  setState(() => index = i);
                },
              ),
              Glass(
                raised: true,
                radius: 40,
                tint: night(c)
                    ? const Color(0xff477f72)
                    : const Color(0xffb6e5d5),
                child: SizedBox.square(
                  dimension: 64,
                  child: IconButton(
                    tooltip: '新建待办',
                    onPressed: () => edit(),
                    icon: Icon(Icons.add_rounded, size: 33, color: accent(c)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext c) {
    ref.watch(store);
    final detail = a.tasks.where((x) => x.id == selected).firstOrNull;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            edit(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: CustomPaint(
            painter: Landscape(night(c)),
            child: SafeArea(
              child: Column(
                children: [
                  if (desktop)
                    SizedBox(
                      height: 35,
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanStart: (_) => windowManager.startDragging(),
                              onDoubleTap: () async =>
                                  await windowManager.isMaximized()
                                  ? windowManager.unmaximize()
                                  : windowManager.maximize(),
                              child: Padding(
                                padding: const EdgeInsets.only(left: 20),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'A S T R A',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: accent(c),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '最小化',
                            onPressed: windowManager.minimize,
                            icon: const Icon(Icons.remove, size: 17),
                          ),
                          IconButton(
                            tooltip: '关闭',
                            onPressed: onWindowClose,
                            icon: const Icon(Icons.close, size: 17),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (c, b) {
                        final wide = b.maxWidth > 760;
                        return Stack(
                          children: [
                            Row(
                              children: [
                                Expanded(child: list(c, wide)),
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 320),
                                  curve: Curves.easeOutCubic,
                                  width: wide ? b.maxWidth * .49 : 0,
                                  clipBehavior: Clip.hardEdge,
                                  decoration: const BoxDecoration(),
                                  child: wide
                                      ? SingleChildScrollView(
                                          padding: const EdgeInsets.all(30),
                                          child: detail == null
                                              ? verse(c, large: true)
                                              : Glass(
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.all(
                                                          26,
                                                        ),
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          detail.title,
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 24,
                                                              ),
                                                        ),
                                                        const SizedBox(
                                                          height: 16,
                                                        ),
                                                        Text(detail.summary),
                                                        const SizedBox(
                                                          height: 18,
                                                        ),
                                                        SelectableText(
                                                          detail.note,
                                                        ),
                                                        const SizedBox(
                                                          height: 20,
                                                        ),
                                                        FilledButton.tonal(
                                                          onPressed: () =>
                                                              edit(detail),
                                                          child: const Text(
                                                            '编辑',
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                        )
                                      : null,
                                ),
                              ],
                            ),
                            if (a.ringing.isNotEmpty)
                              Positioned(
                                top: 8,
                                left: 12,
                                right: 12,
                                child: Builder(
                                  builder: (c) {
                                    final t = a.ringing.first;
                                    return Glass(
                                      raised: true,
                                      child: Padding(
                                        padding: const EdgeInsets.all(18),
                                        child: Column(
                                          children: [
                                            Row(
                                              children: [
                                                const Icon(
                                                  Icons
                                                      .notifications_active_outlined,
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Text(
                                                    t.title,
                                                    maxLines: 3,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                IconButton(
                                                  onPressed: () => setState(
                                                    () => a.ringing.removeAt(0),
                                                  ),
                                                  icon: const Icon(Icons.close),
                                                ),
                                              ],
                                            ),
                                            Wrap(
                                              spacing: 12,
                                              children: [
                                                TextButton(
                                                  onPressed: () =>
                                                      a.respond(t, false),
                                                  child: const Text('推迟 30 分钟'),
                                                ),
                                                FilledButton(
                                                  onPressed: () =>
                                                      a.respond(t, true),
                                                  child: const Text('完成'),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
