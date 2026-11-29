import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../core/book/image_formats.dart';
import '../core/layout/view_mode.dart';
import '../core/reader/reader_session.dart';
import 'debug/debug_hooks.dart';
import 'platform/window_control.dart';
import 'reader_controller.dart';
import 'shelf/shelf_view.dart';
import 'views/paged_view.dart';
import 'views/webtoon_view.dart';
import 'webtoon_fill.dart';
import 'widgets/control_bar.dart';
import 'widgets/play_progress.dart';
import 'widgets/settings_sheet.dart';

bool get _isMac => !kIsWeb && Platform.isMacOS;

final _plusKeys = <LogicalKeyboardKey>{
  LogicalKeyboardKey.equal,
  LogicalKeyboardKey.add,
  LogicalKeyboardKey.numpadAdd,
  LogicalKeyboardKey.numpadEqual,
};
final _minusKeys = <LogicalKeyboardKey>{
  LogicalKeyboardKey.minus,
  LogicalKeyboardKey.numpadSubtract,
};

/// +1 for `+` (`=`, `+`, numpad `+` / `=`), -1 for `-` (`-`, numpad `-`),
/// 0 otherwise. Also matches by typed character, so layouts
/// where '+' is not on the '=' key behave the same.
@visibleForTesting
int speedStepForKey(LogicalKeyboardKey key, String? character) {
  if (_plusKeys.contains(key) || character == '+' || character == '=') {
    return 1;
  }
  if (_minusKeys.contains(key) || character == '-') return -1;
  return 0;
}

/// The whole app window: the page view, an overlay with the controls that
/// hides itself while reading, keyboard shortcuts, drag & drop.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.controller,
    required this.window,
  });

  final ReaderController controller;
  final WindowControl window;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final _focus = FocusNode(debugLabel: 'reader');
  final _boundary = GlobalKey(debugLabel: 'screen');
  late final AppLifecycleListener _lifecycle;
  bool _overlay = true;
  bool _overBar = false;
  bool _dragging = false;
  Timer? _hideTimer;
  int _shownNotice = 0;
  String? _noticeText;
  Timer? _noticeTimer;

  late final _fill = WebtoonFillToggle(_c, widget.window);

  ReaderController get _c => widget.controller;
  ReaderSession get _session => _c.session;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onControllerChanged);
    installDebugHooks(_boundary, _c, widget.window);
    if (!kReleaseMode) debugShowOverlay = _showOverlay;
    // Minimized, hidden or in the background: pause, no auto-resume (Q4).
    _lifecycle = AppLifecycleListener(
      onHide: _c.pauseForBackground,
      onPause: _c.pauseForBackground,
    );
    widget.window.onMinimized = _c.pauseForBackground;
  }

  @override
  void dispose() {
    _c.removeListener(_onControllerChanged);
    _lifecycle.dispose();
    widget.window.onMinimized = null;
    _fill.dispose();
    _hideTimer?.cancel();
    _noticeTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  String? _shownBook;

  void _onControllerChanged() {
    final book = _session.book?.path;
    if (book != _shownBook) {
      // A book just opened: start with the page alone on screen.
      _shownBook = book;
      if (book != null) _overlay = false;
    }
    if (mounted) setState(() {}); // title, cursor, overlay follow the book
    if (_c.noticeSerial != _shownNotice) {
      _shownNotice = _c.noticeSerial;
      _showNotice(_noticeLabel(_c.notice));
    }
    // Hide the controls once auto-play starts.
    if (_session.isPlaying && _overlay && !_overBar) _scheduleHide();
  }

  String? _noticeLabel(ReaderNotice? n) => switch (n) {
    ReaderNotice.firstPage => '已经是第一页',
    ReaderNotice.lastPage => '已经是最后一页',
    ReaderNotice.looped => '已回到第一页',
    ReaderNotice.noNextBook => '没有下一本了，自动播放已停止',
    ReaderNotice.autoPlayStopped => '已读到最后，自动播放已停止',
    ReaderNotice.openedNextBook =>
      '下一本：${p.basename(_session.book?.path ?? '')}',
    null => null,
  };

  void _showNotice(String? text) {
    if (text == null) return;
    _noticeTimer?.cancel();
    setState(() => _noticeText = text);
    _noticeTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _noticeText = null);
    });
  }

  // ---------------------------------------------------------------- overlay

  void _showOverlay() {
    if (!_overlay) setState(() => _overlay = true);
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_session.book == null) return;
    // Touch: the bar stays until the user taps again, unless auto-play runs
    // (with a mouse, moving it brings the bar back, so hiding is cheap).
    if (!_isMac && !_session.isPlaying) return;
    _hideTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted && !_overBar && _session.book != null) {
        setState(() => _overlay = false);
      }
    });
  }

  void _toggleOverlay() {
    setState(() => _overlay = !_overlay);
    if (_overlay) _scheduleHide();
  }

  // ---------------------------------------------------------------- opening

  Future<void> _openFolder() async {
    final dir = await getDirectoryPath(confirmButtonText: '打开');
    if (dir != null) await _c.openPath(dir);
    _focus.requestFocus();
  }

  Future<void> _openArchive() async {
    const group = XTypeGroup(
      label: '漫画压缩包',
      extensions: ['zip', 'cbz'],
      // iOS has no type for .cbz; filter after picking.
      uniformTypeIdentifiers: [
        'public.zip-archive',
        'com.pkware.zip-archive',
        'public.data',
      ],
    );
    final file = await openFile(
      acceptedTypeGroups: [group],
      confirmButtonText: '打开',
    );
    if (file != null) await _c.openPath(file.path);
    _focus.requestFocus();
  }

  /// iOS: pick zip / cbz files and copy them into the app's book folder.
  Future<void> _importArchives() async {
    debugLogEvent('import: picker opening');
    const group = XTypeGroup(
      label: '漫画压缩包',
      extensions: ['zip', 'cbz'],
      // iOS has no type for .cbz; filter after picking.
      uniformTypeIdentifiers: [
        'public.zip-archive',
        'com.pkware.zip-archive',
        'public.data',
      ],
    );
    final files = await openFiles(
      acceptedTypeGroups: [group],
      confirmButtonText: '导入',
    );
    debugLogEvent('import: picked ${files.length}');
    final archives = [
      for (final f in files)
        if (isArchiveName(f.path)) f.path,
    ];
    if (archives.isNotEmpty) await _c.importAndOpen(archives);
    _focus.requestFocus();
  }

  Future<void> _openMenu() async {
    // iOS: books live on the shelf; the open button goes back to it.
    if (_c.libraryDir != null) return _c.closeBook();
    final box = context.findRenderObject() as RenderBox?;
    final size = box?.size ?? Size.zero;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(8, size.height - 160, size.width - 8, 0),
      items: const [
        PopupMenuItem(value: 'folder', child: Text('打开文件夹…')),
        PopupMenuItem(value: 'archive', child: Text('打开 zip / cbz…')),
      ],
    );
    if (choice == 'folder') await _openFolder();
    if (choice == 'archive') await _openArchive();
  }

  Future<void> _openSettings() async {
    await showSettingsSheet(context, _c);
    _focus.requestFocus();
  }

  // --------------------------------------------------------------- keyboard

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    debugLogKey(e);
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final key = e.logicalKey;
    final keys = HardwareKeyboard.instance;
    final repeat = e is KeyRepeatEvent;

    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      final left = key == LogicalKeyboardKey.arrowLeft;
      keys.isShiftPressed
          ? _session.shiftOneScreenSide(left: left)
          : _session.screenSide(left: left);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space) {
      if (!repeat) _session.togglePlay();
      return KeyEventResult.handled;
    }
    if (!keys.isMetaPressed) {
      switch (speedStepForKey(key, e.character)) {
        case 1:
          _session.stepUp();
          return KeyEventResult.handled;
        case -1:
          _session.stepDown();
          return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.keyW &&
        !repeat &&
        !keys.isMetaPressed &&
        _session.mode == ViewMode.webtoon) {
      unawaited(_fill.toggle()); // Q13: fill width + full screen
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF && !repeat && !keys.isMetaPressed) {
      unawaited(widget.window.toggle());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      unawaited(widget.window.setFullScreen(false));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      _session.firstPage();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      _session.lastPage();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyO && keys.isMetaPressed && !repeat) {
      unawaited(_openMenu());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    Widget screen = Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: MouseRegion(
        cursor: _overlay || _session.book == null
            ? MouseCursor.defer
            : SystemMouseCursors.none,
        onHover: (_) => _showOverlay(),
        child: Material(
          // Material (not ColoredBox) gives text a proper default style.
          color: Colors.black,
          child: Stack(
            children: [
              Positioned.fill(child: _body()),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: PlayProgressLine(session: _session),
                ),
              ),
              _topBar(),
              _bottomBar(),
              if (_noticeText != null) _notice(_noticeText!),
              if (_dragging) _dropHint(),
            ],
          ),
        ),
      ),
    );

    screen = RepaintBoundary(key: _boundary, child: screen);
    if (_isMac) {
      screen = DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: (d) {
          setState(() => _dragging = false);
          if (d.files.isNotEmpty) unawaited(_c.openPath(d.files.first.path));
        },
        child: screen,
      );
    }
    return screen;
  }

  Widget _body() {
    return LayoutBuilder(
      builder: (context, box) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        // Report the size after layout; the controller decodes for it.
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _c.setViewport(box.biggest, dpr),
        );
        return ListenableBuilder(
          listenable: _c,
          builder: (context, _) {
            if (_session.book == null && _c.libraryDir != null) {
              return ShelfView(controller: _c, onImport: _importArchives);
            }
            if (_session.book == null) {
              return _EmptyState(
                controller: _c,
                onOpenFolder: _openFolder,
                onOpenArchive: _openArchive,
              );
            }
            if (_session.mode == ViewMode.webtoon) {
              return WebtoonView(controller: _c, onCenterTap: _toggleOverlay);
            }
            return PagedView(controller: _c, onCenterTap: _toggleOverlay);
          },
        );
      },
    );
  }

  Widget _topBar() {
    final book = _session.book;
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: IgnorePointer(
        ignoring: !_overlay,
        child: AnimatedOpacity(
          opacity: _overlay && book != null ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: Container(
            color: Colors.black.withValues(alpha: 0.6),
            padding: EdgeInsets.only(
              top: MediaQuery.paddingOf(context).top + 6,
              bottom: 6,
              left: 16,
              right: 16,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    book == null ? '' : p.basename(book.path),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
                if (_c.error != null)
                  Text(
                    _c.error!,
                    style: const TextStyle(color: Colors.orangeAccent),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bottomBar() {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: MouseRegion(
        // Not opaque: an opaque MouseRegion is a hit target itself and would
        // swallow taps meant for what lies under the hidden bar (the page,
        // the iOS shelf's import button).
        opaque: false,
        onEnter: (_) => _overBar = true,
        onExit: (_) {
          _overBar = false;
          _scheduleHide();
        },
        child: IgnorePointer(
          ignoring: !_overlay || _session.book == null,
          child: AnimatedOpacity(
            // No book yet: the empty screen has its own open buttons.
            opacity: _overlay && _session.book != null ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: ControlBar(
              controller: _c,
              window: widget.window,
              onOpen: _openMenu,
              openIsShelf: _c.libraryDir != null,
              onSettings: _openSettings,
              onToggleFill: () => unawaited(_fill.toggle()),
            ),
          ),
        ),
      ),
    );
  }

  Widget _notice(String text) {
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 56,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(text, style: const TextStyle(color: Colors.white)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dropHint() {
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.lightBlueAccent, width: 3),
            borderRadius: BorderRadius.circular(12),
            color: Colors.lightBlueAccent.withValues(alpha: 0.08),
          ),
          child: const Center(
            child: Text(
              '松开以打开',
              style: TextStyle(color: Colors.white, fontSize: 20),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.controller,
    required this.onOpenFolder,
    required this.onOpenArchive,
  });

  final ReaderController controller;
  final VoidCallback onOpenFolder;
  final VoidCallback onOpenArchive;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.auto_stories_outlined,
            size: 64,
            color: Colors.white38,
          ),
          const SizedBox(height: 16),
          Text(
            _isMac ? '把文件夹或 zip / cbz 拖到这里' : '打开一个 zip / cbz 漫画',
            style: style.titleMedium?.copyWith(color: Colors.white70),
          ),
          const SizedBox(height: 20),
          if (controller.isOpening)
            const CircularProgressIndicator()
          else
            Wrap(
              spacing: 12,
              children: [
                if (_isMac)
                  FilledButton.icon(
                    onPressed: onOpenFolder,
                    icon: const Icon(Icons.folder_open),
                    label: const Text('打开文件夹'),
                  ),
                FilledButton.tonalIcon(
                  onPressed: onOpenArchive,
                  icon: const Icon(Icons.archive_outlined),
                  label: const Text('打开 zip / cbz'),
                ),
              ],
            ),
          if (controller.error != null) ...[
            const SizedBox(height: 16),
            Text(
              controller.error!,
              style: const TextStyle(color: Colors.orangeAccent),
            ),
          ],
        ],
      ),
    );
  }
}
