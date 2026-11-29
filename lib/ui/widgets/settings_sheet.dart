import 'package:flutter/material.dart';

import '../../core/layout/page_frames.dart';
import '../../core/layout/view_mode.dart';
import '../../core/playback/playback_settings.dart';
import '../../core/settings/app_settings.dart';
import '../app.dart' show appTitle, appVersion;
import '../reader_controller.dart';
import 'control_bar.dart';

Future<void> showSettingsSheet(
  BuildContext context,
  ReaderController controller,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => _SettingsDialog(controller: controller),
  );
}

class _SettingsDialog extends StatelessWidget {
  const _SettingsDialog({required this.controller});

  final ReaderController controller;

  void _update(AppSettings Function(AppSettings s) change) =>
      controller.updateSettings(change(controller.settings));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.settings;
        return AlertDialog(
          title: const Text('设置'),
          content: SizedBox(
            width: 460,
            child: ListView(
              shrinkWrap: true,
              children: [
                const _Section('自动播放'),
                ListTile(
                  title: const Text('读到最后时'),
                  trailing: SegmentedButton<EndAction>(
                    showSelectedIcon: false,
                    segments: [
                      for (final a in EndAction.values)
                        ButtonSegment(
                          value: a,
                          label: Text(endActionLabels[a]!),
                        ),
                    ],
                    selected: {s.endAction},
                    onSelectionChanged: (v) =>
                        _update((s) => s.copyWith(endAction: v.single)),
                  ),
                ),
                SwitchListTile(
                  title: const Text('翻页时淡入淡出'),
                  value: s.fadeTransition,
                  onChanged: (v) =>
                      _update((s) => s.copyWith(fadeTransition: v)),
                ),
                const _Section('预加载'),
                _Stepper(
                  label: '往后预加载的页数',
                  value: s.preloadAhead,
                  min: 1,
                  max: AppSettings.maxPreload,
                  onChanged: (v) => _update((s) => s.copyWith(preloadAhead: v)),
                ),
                _Stepper(
                  label: '往前保留的页数',
                  value: s.preloadBehind,
                  min: 0,
                  max: AppSettings.maxPreload,
                  onChanged: (v) =>
                      _update((s) => s.copyWith(preloadBehind: v)),
                ),
                const _Section('阅读'),
                ListTile(
                  title: const Text('阅读方向'),
                  subtitle: const Text('所有书都用这个方向，改了立即生效'),
                  trailing: SegmentedButton<ReadingDirection>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: ReadingDirection.leftToRight,
                        label: Text('左→右'),
                      ),
                      ButtonSegment(
                        value: ReadingDirection.rightToLeft,
                        label: Text('右→左'),
                      ),
                    ],
                    selected: {s.direction},
                    onSelectionChanged: (v) =>
                        _update((s) => s.copyWith(direction: v.single)),
                  ),
                ),
                const _Section('新打开的书默认'),
                ListTile(
                  title: const Text('显示模式'),
                  trailing: SegmentedButton<ViewMode>(
                    showSelectedIcon: false,
                    segments: [
                      for (final m in offeredModes)
                        ButtonSegment(
                          value: m,
                          label: Text(viewModeLabels[m]!),
                        ),
                    ],
                    selected: {
                      offeredModes.contains(s.defaultMode)
                          ? s.defaultMode
                          : ViewMode.single,
                    },
                    onSelectionChanged: (v) =>
                        _update((s) => s.copyWith(defaultMode: v.single)),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    '每本书会记住自己的显示模式，这里只影响第一次打开的书。',
                    style: TextStyle(fontSize: 12, color: Colors.white54),
                  ),
                ),
                const _Section('快捷键'),
                const _Shortcuts(),
                const _Section('关于'),
                ListTile(
                  title: const Text('开源许可'),
                  subtitle: const Text(
                    '$appTitle $appVersion · 非商业许可 · 用到的开源库和它们的许可',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showAppLicenses(context),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('完成'),
            ),
          ],
        );
      },
    );
  }
}

/// Flutter's license page: the app's own license and the licenses of every
/// package and engine component it is built from (collected at build time).
void showAppLicenses(BuildContext context) => showLicensePage(
  context: context,
  applicationName: appTitle,
  applicationVersion: appVersion,
  applicationIcon: const Padding(
    padding: EdgeInsets.all(12),
    child: Icon(Icons.auto_stories, size: 48),
  ),
  applicationLegalese:
      '© 2026 zhichangyao\n'
      'PolyForm Noncommercial License 1.0.0: free for noncommercial use; '
      'commercial use is not permitted.\n'
      'Behavior modeled on NeeView by neelabo (MIT); no NeeView code is used.',
);

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      title,
      style: TextStyle(
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(label),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: value > min ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(width: 28, child: Text('$value', textAlign: TextAlign.center)),
        IconButton(
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    ),
  );
}

class _Shortcuts extends StatelessWidget {
  const _Shortcuts();

  static const _rows = [
    ('← / →', '往左 / 往右翻页（跟随阅读方向）'),
    ('Shift + ← / →', '只移动一页'),
    ('空格', '开始 / 暂停自动播放'),
    ('+ / -', '调大 / 调小速度数值（翻页：秒/页；条漫：px/秒）'),
    ('W', '条漫：铺满宽度并全屏 / 恢复'),
    ('F / Esc', '全屏 / 退出全屏'),
    ('Home / End', '第一页 / 最后一页'),
    ('⌘O', '打开'),
  ];

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Table(
      columnWidths: const {0: IntrinsicColumnWidth()},
      children: [
        for (final (key, action) in _rows)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 16, bottom: 6),
                child: Text(
                  key,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(action),
              ),
            ],
          ),
      ],
    ),
  );
}
