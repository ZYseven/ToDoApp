import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'controller.dart';
import 'domain.dart';
import 'glass.dart';
import 'vault.dart';

Future<T?> panel<T>(
  BuildContext c,
  Widget content, {
  Alignment origin = Alignment.bottomRight,
}) => showGeneralDialog<T>(
  context: c,
  barrierDismissible: true,
  barrierLabel: '关闭',
  barrierColor: const Color(0x44162729),
  transitionDuration: const Duration(milliseconds: 480),
  pageBuilder: (c, anim, _) => content,
  transitionBuilder: (c, a, _, child) {
    final width = math.min(464.0, MediaQuery.sizeOf(c).width - 28);
    final bottom = MediaQuery.viewInsetsOf(c).bottom;
    final t = SpringSimulation(spring, 0, 1, 0).x(a.value * .48);
    final f = t.clamp(0.0, 1.0);
    return SafeArea(
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.fromLTRB(14, 12, 14, bottom + 14),
        child: Align(
          alignment: MediaQuery.sizeOf(c).width > 760
              ? const Alignment(.78, 0)
              : Alignment(0, origin.y),
          child: Transform.scale(
            alignment: origin,
            scaleX: 64 / width + (1 - 64 / width) * t,
            scaleY: .15 + .85 * t,
            child: Material(
              type: MaterialType.transparency,
              child: Glass(
                raised: true,
                radius: 34,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width),
                  child: ColoredBox(
                    color: Theme.of(c).colorScheme.surface
                        .withValues(alpha: night(c) ? 0.72 : .48),
                    child: Opacity(
                      opacity: ((f - .4) / .6).clamp(0, 1),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(21, 14, 21, 22),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  },
);
Widget heading(BuildContext c, String title, [Widget? action]) => Row(
  children: [
    Expanded(
      child: Text(
        title,
        style: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w600,
          color: ink(c),
        ),
      ),
    ),
    ?action,
    IconButton(
      tooltip: '关闭',
      onPressed: () => Navigator.pop(c),
      icon: const Icon(Icons.close_rounded, size: 21),
    ),
  ],
);

class Month extends StatefulWidget {
  final Set<String> dates;
  final ValueChanged<String> select;
  final List<Task> tasks;
  const Month(this.dates, this.select, {super.key, this.tasks = const []});
  @override
  State<Month> createState() => _MonthState();
}

class _MonthState extends State<Month> {
  late DateTime m = widget.dates.isEmpty
      ? DateTime.now()
      : DateTime.parse(widget.dates.first);
  void turn(int i) => setState(() => m = DateTime(m.year, m.month + i));
  @override
  Widget build(BuildContext c) {
    final first = DateTime(m.year, m.month),
        n = DateTime(m.year, m.month + 1, 0).day;
    final dots = {
      for (final t in widget.tasks)
        for (final at in t.occurrences(first, DateTime(m.year, m.month + 1)))
          stamp(at),
    };
    return Column(
      children: [
        Row(
          children: [
            TextButton(
              onPressed: () => setState(() => m = DateTime.now()),
              child: Text('${m.year} 年 ${m.month} 月'),
            ),
            const Spacer(),
            IconButton(
              tooltip: '上个月',
              onPressed: () => turn(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: '下个月',
              onPressed: () => turn(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          children: [
            for (final s in '一二三四五六日'.split(''))
              Expanded(
                child: Center(
                  child: Text(
                    s,
                    style: TextStyle(
                      fontSize: 12,
                      color: ink(c).withValues(alpha: .52),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 5),
        GestureDetector(
          onHorizontalDragEnd: (e) {
            if (e.primaryVelocity!.abs() > 90)
              turn(e.primaryVelocity! < 0 ? 1 : -1);
          },
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 190),
            child: Column(
              key: ValueKey(first),
              children: [
                for (int w = 0; w < (first.weekday - 1 + n) / 7; w++)
                  Row(
                    children: [
                      for (int j = 0; j < 7; j++)
                        Expanded(
                          child: Builder(
                            builder: (c) {
                              final i = w * 7 + j + 2 - first.weekday;
                              if (i < 1 || i > n)
                                return const SizedBox(height: 37);
                              final key = stamp(DateTime(m.year, m.month, i)),
                                  sel = widget.dates.contains(key);
                              return InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: () => widget.select(key),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  height: 37,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: sel ? accent(c) : null,
                                    border: key == stamp(DateTime.now())
                                        ? Border.all(color: accent(c))
                                        : null,
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        '$i',
                                        style: TextStyle(
                                          color: sel
                                              ? Theme.of(c).colorScheme.surface
                                              : ink(c),
                                        ),
                                      ),
                                      if (dots.contains(key))
                                        Container(
                                          height: 4,
                                          width: 4,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: sel
                                                ? Theme.of(c)
                                                      .colorScheme
                                                      .surface
                                                : accent(c),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class Editor extends StatefulWidget {
  final Task? task;
  final String? date;
  const Editor({super.key, this.task, this.date});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final task = widget.task ?? Task.fresh();
  late final title = TextEditingController(text: task.title),
      note = TextEditingController(text: task.note);
  late final dates = <String>{...task.dates, ?widget.date};
  late int repeat = task.repeat;
  late String time = widget.task == null
      ? clock(DateTime.now().add(const Duration(hours: 1)))
      : task.time;
  late bool calendar = dates.length > 1;
  bool invalid = false;
  late bool detail = task.note.isNotEmpty;
  @override
  void dispose() {
    title.dispose();
    note.dispose();
    super.dispose();
  }

  void submit() {
    if (title.text.trim().isEmpty) {
      setState(() => invalid = true);
      return;
    }
    Navigator.pop(
      context,
      task.patch({
        'title': title.text.trim(),
        'note': note.text.trim(),
        'dates': dates.toList()..sort(),
        'time': time,
        'repeat': dates.isEmpty ? 0 : repeat,
        'snooze': 0,
      }),
    );
  }

  Future<void> pick() async {
    FocusScope.of(context).unfocus();
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.parse(time.substring(0, 2)),
        minute: int.parse(time.substring(3)),
      ),
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: w!,
      ),
    );
    if (t != null)
      setState(() {
        time =
            '${t.hour.toString().padLeft(2, "0")}:${t.minute.toString().padLeft(2, "0")}';
        if (dates.isEmpty) {
          final d = DateTime.now();
          dates.add(
            stamp(
              time.compareTo(clock(d)) <= 0
                  ? d.add(const Duration(days: 1))
                  : d,
            ),
          );
        }
      });
  }

  @override
  Widget build(BuildContext c) {
    final d = DateTime.now();
    Widget chip(String s, bool selected, VoidCallback tap) => ChoiceChip(
      label: Text(s),
      selected: selected,
      onSelected: (_) => tap(),
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
    );
    final past =
        dates.isNotEmpty &&
        repeat == 0 &&
        dates.every((s) => !DateTime.parse('${s}T$time').isAfter(d));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        heading(
          c,
          widget.task == null ? '新建待办' : '编辑待办',
          widget.task == null
              ? null
              : IconButton(
                  tooltip: '删除',
                  onPressed: () =>
                      Navigator.pop(c, task.patch({'deleted': true})),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
        ),
        TextField(
          controller: title,
          autofocus: widget.task == null,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => submit(),
          maxLength: 240,
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            counterText: '',
            hintText: '想做点什么？',
            errorText: invalid ? '先写下待办标题' : null,
            border: InputBorder.none,
          ),
        ),
        if (detail)
          TextField(
            controller: note,
            autofocus: widget.task == null && detail,
            minLines: 1,
            maxLines: 5,
            maxLength: 8000,
            decoration: const InputDecoration(
              hintText: '补充细节…',
              counterText: '',
              border: InputBorder.none,
            ),
          )
        else
          TextButton.icon(
            onPressed: () => setState(() => detail = true),
            icon: const Icon(Icons.notes_rounded, size: 18),
            label: const Text('添加备注'),
          ),
        const Divider(height: 22),
        Wrap(
          spacing: 6,
          runSpacing: 3,
          children: [
            for (int i = 0; i < 2; i++)
              Builder(
                builder: (c) {
                  final date = stamp(DateTime(d.year, d.month, d.day + i));
                  return chip(
                    i == 0 ? '今天' : '明天',
                    dates.contains(date),
                    () => setState(() {
                      if (dates.contains(date)) {
                        dates.remove(date);
                      } else {
                        if (!calendar) dates.clear();
                        dates.add(date);
                      }
                    }),
                  );
                },
              ),
            chip('多日', calendar, () {
              FocusScope.of(c).unfocus();
              setState(() {
                calendar = !calendar;
                repeat = 0;
              });
            }),
            chip(dates.isEmpty ? '时间' : time, dates.isNotEmpty, pick),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 330),
          curve: Curves.easeOutCubic,
          child: calendar
              ? Month(
                  dates,
                  (s) => setState(() {
                    if (!dates.add(s)) dates.remove(s);
                  }),
                )
              : const SizedBox.shrink(),
        ),
        if (dates.isNotEmpty)
          Row(
            children: [
              Expanded(
                child: Text(
                  past
                      ? '该时间已过，点击时间调整'
                      : dates.length > 1
                      ? '已选 ${dates.length} 天，每天 $time'
                      : '${pretty(DateTime.parse(dates.first))} $time',
                  style: TextStyle(
                    fontSize: 13,
                    color: past ? Theme.of(c).colorScheme.error : accent(c),
                  ),
                ),
              ),
              if (dates.length == 1)
                DropdownButton<int>(
                  value: repeat,
                  underline: const SizedBox(),
                  items: [
                    for (int i = 0; i < repeats.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          repeats[i],
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                  ],
                  onChanged: (i) => setState(() => repeat = i!),
                ),
              IconButton(
                tooltip: '取消提醒',
                onPressed: () => setState(() {
                  dates.clear();
                  repeat = 0;
                }),
                icon: const Icon(Icons.alarm_off_outlined, size: 20),
              ),
            ],
          ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            onPressed: past && widget.task == null ? pick : submit,
            child: Text(past && widget.task == null ? '重新选择时间' : '保存'),
          ),
        ),
      ],
    );
  }
}

class LinkForm extends ConsumerStatefulWidget {
  const LinkForm({super.key});
  @override
  ConsumerState<LinkForm> createState() => _LinkFormState();
}

class _LinkFormState extends ConsumerState<LinkForm> {
  late final url = TextEditingController(
        text: ref.read(store).v.get('url', endpoint),
      ),
      token = TextEditingController(),
      phrase = TextEditingController();
  @override
  void dispose() {
    url.dispose();
    token.dispose();
    phrase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final a = ref.watch(store);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        heading(c, '加密同步'),
        const Text(
          '两端使用各自的设备令牌和同一句同步口令。首次连接将建立密钥，请妥善保存口令。',
          style: TextStyle(fontSize: 13, height: 1.6),
        ),
        TextField(
          controller: url,
          decoration: const InputDecoration(labelText: '服务器地址'),
        ),
        TextField(
          controller: token,
          obscureText: true,
          decoration: const InputDecoration(labelText: '设备令牌'),
        ),
        TextField(
          controller: phrase,
          obscureText: true,
          decoration: const InputDecoration(labelText: '同步口令 · 至少 12 位'),
        ),
        const SizedBox(height: 16),
        if (a.failure.isNotEmpty)
          Text(
            a.failure,
            style: TextStyle(color: Theme.of(c).colorScheme.error),
          ),
        FilledButton(
          onPressed: a.syncing
              ? null
              : () async {
                  await a.sync(
                    url: url.text.trim().replaceFirst(RegExp(r'/+$'), ''),
                    token: token.text.trim(),
                    phrase: phrase.text,
                  );
                  if (c.mounted && a.failure.isEmpty) Navigator.pop(c);
                },
          child: Text(a.syncing ? '正在验证与同步…' : '连接并同步'),
        ),
      ],
    );
  }
}

class Settings extends ConsumerWidget {
  final Future<void> Function() wipe;
  const Settings(this.wipe, {super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final a = ref.watch(store);
    Widget options(List<String> names, int value, String k) => Row(
      children: [
        for (final (i, s) in names.indexed)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: ChoiceChip(
                showCheckmark: false,
                label: Text(s, style: const TextStyle(fontSize: 13)),
                selected: value == i,
                onSelected: (_) => a.pref(k, i),
              ),
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        heading(c, '设置'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.lock_outline),
          title: const Text('服务器与加密密钥'),
          subtitle: Text(a.label),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => panel(c, const LinkForm()),
        ),
        if (a.linked)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('启动后同步'),
            value: a.auto,
            onChanged: (b) => a.pref('auto', b),
          ),
        const Divider(),
        const Text('外观与玻璃'),
        const SizedBox(height: 6),
        options(['系统', '浅色', '深色'], a.theme, 'theme'),
        options(['通透', '柔雾', '省电'], a.level, 'glass'),
        const Divider(),
        if (desktop)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('提醒音'),
            subtitle: const Text('留在托盘时继续提醒，完全退出后停止。'),
            value: a.sound,
            onChanged: (b) => a.pref('sound', b),
          )
        else
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('提醒权限'),
            subtitle: Text(
              a.warning.isEmpty ? '设置提醒时按需申请，系统负责到时通知。' : a.warning,
            ),
            onTap: () => os.invokeMethod('settings'),
          ),
        if (!desktop)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('后台唤醒与自启动'),
            subtitle: const Text('若关闭应用后提醒未送达，请允许 Astra 自启动。'),
            onTap: () => os.invokeMethod('startup'),
          ),
        const Divider(),
        const Text('本地加密数据'),
        SelectableText(a.v.dir, style: const TextStyle(fontSize: 12)),
        TextButton.icon(
          icon: const Icon(Icons.delete_outline),
          onPressed: a.syncing
              ? null
              : () async {
                  final ok = await showDialog<bool>(
                    context: c,
                    builder: (d) => AlertDialog(
                      title: const Text('彻底清除本机数据？'),
                      content: Text(
                        '将移除本机所有待办、密钥与提醒，随后退出。还有 ${a.dirty} 项本地修改。云端密文保留。',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(d),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(d, true),
                          child: const Text('清除本机'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) await wipe();
                },
          label: const Text('清除本机数据'),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(c).colorScheme.error,
          ),
        ),
      ],
    );
  }
}
