import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/layout/page_frames.dart';
import '../../core/layout/view_mode.dart';
import '../../core/playback/playback_settings.dart';
import '../platform/window_control.dart';
import '../reader_controller.dart';

const endActionLabels = {
  EndAction.stop: '停止',
  EndAction.loop: '循环',
  EndAction.nextBook: '下一本',
};

const viewModeLabels = {
  ViewMode.single: '单页',
  ViewMode.double: '双页',
  ViewMode.webtoon: '条漫',
};

/// View modes offered in the UI.
const offeredModes = ViewMode.values;

/// Bottom bar: auto-play (play/pause, live speed, end action) and
/// navigation / view settings.
class ControlBar extends StatelessWidget {
  const ControlBar({
    super.key,
    required this.controller,
    required this.window,
    required this.onOpen,
    this.openIsShelf = false,
    required this.onSettings,
    required this.onToggleFill,
  });

  final ReaderController controller;
  final WindowControl window;
  final VoidCallback onOpen;

  /// iOS: the open button goes back to the bookshelf.
  final bool openIsShelf;
  final VoidCallback onSettings;

  /// Webtoon "fill width" (also enters full screen, Q13).
  final VoidCallback onToggleFill;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.78),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
          child: ListenableBuilder(
            listenable: Listenable.merge([controller, window]),
            builder: (context, _) => LayoutBuilder(
              builder: (context, box) {
                final narrow = box.maxWidth < 640;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _playbackRow(context, narrow),
                    _navigationRow(context, narrow),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------------------- playback

  Widget _playbackRow(BuildContext context, bool narrow) {
    final session = controller.session;
    final webtoon = session.mode == ViewMode.webtoon;
    final playing = session.isPlaying;
    return Row(
      children: [
        IconButton(
          tooltip: playing ? '暂停（空格）' : '自动播放（空格）',
          iconSize: 30,
          onPressed: session.book == null ? null : session.togglePlay,
          icon: Icon(
            playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
          ),
        ),
        // − / + change the number shown next to them (decision Q2).
        IconButton(
          tooltip: webtoon ? '减慢（-）' : '每页少停 0.5 秒（-）',
          onPressed: session.stepDown,
          icon: const Icon(Icons.remove),
        ),
        Expanded(child: webtoon ? _scrollSpeedSlider() : _intervalSlider()),
        IconButton(
          tooltip: webtoon ? '加快（+）' : '每页多停 0.5 秒（+）',
          onPressed: session.stepUp,
          icon: const Icon(Icons.add),
        ),
        SizedBox(
          width: 92,
          child: Text(
            webtoon
                ? '${session.autoScroll.speed.round()} px/秒'
                : '${(session.autoPlay.interval.inMilliseconds / 1000).toStringAsFixed(1)} 秒/页',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        _EndActionMenu(controller: controller, compact: narrow),
      ],
    );
  }

  Widget _intervalSlider() {
    final s = controller.session.autoPlay;
    const min = PageInterval.min, max = PageInterval.max;
    final divisions =
        (max.inMilliseconds - min.inMilliseconds) ~/
        PageInterval.step.inMilliseconds;
    return Slider(
      value: s.interval.inMilliseconds.toDouble(),
      min: min.inMilliseconds.toDouble(),
      max: max.inMilliseconds.toDouble(),
      divisions: divisions,
      label: '${(s.interval.inMilliseconds / 1000).toStringAsFixed(1)} 秒/页',
      onChanged: (v) =>
          controller.setInterval(Duration(milliseconds: v.round())),
    );
  }

  /// Log scale: 10 – 1000 px/s spread evenly.
  Widget _scrollSpeedSlider() {
    final speed = controller.session.autoScroll.speed;
    double toSlider(double v) => math.log(v) / math.ln10;
    return Slider(
      value: toSlider(speed),
      min: toSlider(ScrollSpeed.min),
      max: toSlider(ScrollSpeed.max),
      label: '${speed.round()} px/秒',
      onChanged: (v) =>
          controller.setScrollSpeed(math.pow(10, v).roundToDouble()),
    );
  }

  // ------------------------------------------------------------- navigation

  Widget _navigationRow(BuildContext context, bool narrow) {
    final session = controller.session;
    final frame = session.frame;
    final count = session.pageCount;
    final rtl = session.direction == ReadingDirection.rightToLeft;
    final pageLabel = frame == null
        ? '-'
        : frame.isSpread
        ? '${frame.first + 1}-${frame.last + 1} / $count'
        : '${frame.first + 1} / $count';

    final navigation = <Widget>[
      IconButton(
        tooltip: openIsShelf ? '返回书架' : '打开（⌘O）',
        onPressed: onOpen,
        icon: Icon(
          openIsShelf ? Icons.library_books_outlined : Icons.folder_open,
        ),
      ),
      IconButton(
        tooltip: '往左翻（←）',
        onPressed: frame == null ? null : () => session.screenSide(left: true),
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: count > 1 && frame != null
            ? Directionality(
                // The slider runs in reading direction, like NeeView's.
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                child: Slider(
                  value: frame.first.toDouble(),
                  min: 0,
                  max: (count - 1).toDouble(),
                  divisions: count - 1,
                  label: '${frame.first + 1}',
                  onChanged: (v) => session.goToPage(v.round()),
                ),
              )
            : const SizedBox.shrink(),
      ),
      IconButton(
        tooltip: '往右翻（→）',
        onPressed: frame == null ? null : () => session.screenSide(left: false),
        icon: const Icon(Icons.chevron_right),
      ),
      SizedBox(
        width: 96,
        child: Text(
          pageLabel,
          textAlign: TextAlign.center,
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
      ),
    ];
    final view = <Widget>[
      _ModeButtons(controller: controller, compact: narrow),
      IconButton(
        tooltip: rtl ? '阅读方向：右→左（点击切换）' : '阅读方向：左→右（点击切换）',
        onPressed: () => session.setDirection(session.direction.flipped),
        icon: Icon(
          rtl
              ? Icons.format_textdirection_r_to_l
              : Icons.format_textdirection_l_to_r,
        ),
      ),
      if (session.mode == ViewMode.webtoon)
        IconButton(
          tooltip: controller.webtoonFillWidth ? '恢复默认宽度（W）' : '铺满宽度并全屏（W）',
          isSelected: controller.webtoonFillWidth,
          onPressed: onToggleFill,
          icon: const Icon(Icons.width_normal),
          selectedIcon: const Icon(Icons.width_full),
        ),
      if (session.mode == ViewMode.double)
        IconButton(
          tooltip: session.singleFirstPage ? '首页单独显示：开' : '首页单独显示：关',
          isSelected: session.singleFirstPage,
          onPressed: () => session.setSingleFirstPage(!session.singleFirstPage),
          icon: const Icon(Icons.book_outlined),
          selectedIcon: const Icon(Icons.book),
        ),
      IconButton(
        tooltip: '设置',
        onPressed: onSettings,
        icon: const Icon(Icons.tune),
      ),
      IconButton(
        tooltip: window.isFullScreen ? '退出全屏（Esc）' : '全屏（F）',
        onPressed: window.toggle,
        icon: Icon(
          window.isFullScreen ? Icons.fullscreen_exit : Icons.fullscreen,
        ),
      ),
    ];
    // Phones: navigation on one line, view settings centered below it.
    if (narrow) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: navigation),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: view),
        ],
      );
    }
    return Row(children: [...navigation, ...view]);
  }
}

class _ModeButtons extends StatelessWidget {
  const _ModeButtons({required this.controller, required this.compact});

  final ReaderController controller;
  final bool compact;

  static const _labels = viewModeLabels;
  static const _icons = {
    ViewMode.single: Icons.crop_portrait,
    ViewMode.double: Icons.auto_stories_outlined,
    ViewMode.webtoon: Icons.view_day_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final session = controller.session;
    return SegmentedButton<ViewMode>(
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: [
        for (final m in offeredModes)
          ButtonSegment(
            value: m,
            tooltip: _labels[m],
            icon: compact ? Icon(_icons[m], size: 18) : null,
            label: compact ? null : Text(_labels[m]!),
          ),
      ],
      selected: {session.mode},
      onSelectionChanged: session.book == null
          ? null
          : (s) => session.setMode(s.single),
    );
  }
}

class _EndActionMenu extends StatelessWidget {
  const _EndActionMenu({required this.controller, required this.compact});

  final ReaderController controller;
  final bool compact;

  static const labels = endActionLabels;

  @override
  Widget build(BuildContext context) {
    final current = controller.settings.endAction;
    return PopupMenuButton<EndAction>(
      tooltip: '读到最后时',
      initialValue: current,
      onSelected: (a) =>
          controller.updateSettings(controller.settings.copyWith(endAction: a)),
      itemBuilder: (_) => [
        for (final a in EndAction.values)
          PopupMenuItem(value: a, child: Text('读到最后：${labels[a]}')),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(switch (current) {
              EndAction.stop => Icons.stop_circle_outlined,
              EndAction.loop => Icons.repeat,
              EndAction.nextBook => Icons.skip_next,
            }, size: 20),
            if (!compact) ...[
              const SizedBox(width: 4),
              Text('到最后：${labels[current]}'),
            ],
          ],
        ),
      ),
    );
  }
}
