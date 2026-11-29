import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/book/book_opener.dart';
import '../core/book/book_source.dart';
import '../core/layout/page_frames.dart';
import '../core/layout/view_mode.dart';
import '../core/library/shelf.dart';
import '../core/playback/playback_settings.dart';
import '../core/preload/page_loader.dart';
import '../core/reader/reader_session.dart';
import '../core/settings/app_settings.dart';
import 'debug/debug_hooks.dart' show debugMark;
import 'page_decoder.dart';
import 'page_image.dart';

/// Default maximum width of the webtoon strip, in logical pixels: a
/// full-width strip on a large Mac window is big. The user can switch to
/// the full window width instead ([ReaderController.webtoonFillWidth], Q13).
const webtoonMaxWidth = 1000.0;

/// Safety cap on decoded bitmaps kept at once (the window normally keeps it
/// far below this).
const _maxDecodedBytes = 512 * 1024 * 1024;

/// Connects the pure-Dart [ReaderSession] to Flutter: decodes pages for the
/// current window at display size, persists settings, exposes state.
class ReaderController extends ChangeNotifier {
  ReaderController({
    required this.session,
    required AppSettings settings,
    required this.settingsFile,
    PageDecoder? decoder,
    this.libraryDir,
  }) : _settings = settings,
       shelfFolder = libraryDir,
       decoder = decoder ?? PageDecoder.flutterOnly() {
    session
      ..endAction = settings.endAction
      ..isPageReady = ((i) => imageFor(i) != null)
      ..onNotice = _onNotice
      ..addListener(_onSessionChanged);
    session.autoPlay.interval = settings.interval;
    session.autoScroll.speed = settings.scrollSpeed;
  }

  final ReaderSession session;
  final File settingsFile;

  /// Flutter's decoder or ImageIO, per page (see [PageDecoder]).
  final PageDecoder decoder;

  /// iOS: the app's own book folder (Documents, shown in the Files app).
  /// Null on macOS, where books are opened from anywhere.
  final String? libraryDir;

  /// The shelf folder being browsed (stays put while a book is open).
  String? shelfFolder;

  /// Bumped when the library changed (import), so the shelf reloads.
  int shelfVersion = 0;

  AppSettings _settings;
  AppSettings get settings => _settings;

  /// Created on first use: setting the saved interval above already
  /// notifies listeners, before the constructor body has finished.
  late PageLoader<PageImage> _loader = _newLoader();

  /// After a resize: the previous loader keeps its images on screen until
  /// the new size is decoded.
  PageLoader<PageImage>? _staleLoader;

  DecodeTarget? _target;
  Size _viewport = Size.zero;
  double _pixelRatio = 1;
  Timer? _resizeDebounce;
  Timer? _settingsSave;

  bool _opening = false;
  bool get isOpening => _opening;

  String? _error;
  String? get error => _error;

  /// Last notice and a counter, so the UI can show each one once.
  ReaderNotice? notice;
  int noticeSerial = 0;

  bool _disposed = false;

  // ---------------------------------------------------------------- opening

  Future<void> openPath(String path) async {
    if (_opening) return;
    _opening = true;
    _error = null;
    notifyListeners();
    try {
      final book = await openBook(path);
      if (_disposed) {
        await book.close();
        return;
      }
      await session.open(book);
    } on NoPagesException {
      _error = '这里没有可以显示的图片：${p.basename(path)}';
    } on BookOpenException catch (e) {
      _error = '无法打开 ${p.basename(path)}：${e.message}';
    } catch (e) {
      _error = '无法打开 ${p.basename(path)}：$e';
    } finally {
      _opening = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// iOS import: copies the picked files (temporary copies made by the
  /// system picker) into [libraryDir], removes the temporary copies, and
  /// opens the first one.
  Future<void> importAndOpen(List<String> pickedPaths) async {
    final lib = libraryDir;
    if (lib == null || pickedPaths.isEmpty) return;
    final imported = <String>[];
    for (final source in pickedPaths) {
      try {
        imported.add(await importIntoLibrary(source, lib));
        if (p.isWithin(Directory.systemTemp.path, source)) {
          await File(source).delete();
        }
      } catch (e) {
        _error = '无法导入 ${p.basename(source)}：$e';
      }
    }
    shelfFolder = lib;
    shelfVersion++;
    notifyListeners();
    if (imported.isNotEmpty) await openPath(imported.first);
  }

  /// Closes the book and returns to the shelf (iOS).
  Future<void> closeBook() async {
    await session.close();
    shelfVersion++;
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  // ------------------------------------------------------------------ images

  /// The decoded image of page [index], if it is ready.
  PageImage? imageFor(int index) => _loader[index] ?? _staleLoader?[index];

  /// Best known aspect ratio of page [index] (for placeholders and layout).
  double? aspectRatioOf(int index) =>
      imageFor(index)?.aspectRatio ?? session.sizeOf(index)?.aspectRatio;

  Object? errorOf(int index) => _loader.errorOf(index);

  void retry(int index) => _loader.retry(index);

  PageLoader<PageImage> _newLoader() {
    final loader = PageLoader<PageImage>(
      load: _loadPage,
      release: (img) => img.dispose(),
      concurrency: 2,
      costOf: (img) => img.byteSize,
      maxCost: _maxDecodedBytes,
    );
    loader.onChanged = (index) {
      debugMark('page $index ${loader[index] != null ? 'ready' : 'released'}');
      if (identical(loader, _loader)) _maybeDropStale();
      session.pageReady(index);
    };
    return loader;
  }

  Future<PageImage> _loadPage(int index) async {
    final book = session.book;
    final target = _target;
    if (book == null || target == null) throw StateError('no book');
    return decoder.decode(
      name: book.pages[index].path,
      readBytes: () => book.readPage(index),
      filePath: book.filePathOf(index),
      target: target,
      // The size arrives before decoding when the header can be read, so a
      // wide page regroups the spread without waiting for the decoder.
      onSize: (size) {
        if (identical(book, session.book)) session.reportSize(index, size);
      },
    );
  }

  void _resetLoaders() {
    _staleLoader?.dispose();
    _staleLoader = null;
    _loader.dispose();
    _loader = _newLoader();
  }

  void _replan() {
    final frame = session.frame;
    if (frame == null || _target == null) {
      _loader.clear();
      return;
    }
    _loader.setPlan(
      session.preloadPlan(
        ahead: _settings.preloadAhead,
        behind: _settings.preloadBehind,
      ),
      keep: _visibleIndices().length,
    );
    // The stale loader only keeps what is on screen.
    _staleLoader?.setPlan(_visibleIndices());
    _maybeDropStale();
  }

  List<int> _visibleIndices() => session.frame?.indices ?? const [];

  void _maybeDropStale() {
    final stale = _staleLoader;
    if (stale == null) return;
    if (_visibleIndices().every((i) => _loader[i] != null)) {
      _staleLoader = null;
      stale.dispose();
    }
  }

  // --------------------------------------------------------------- viewport

  /// Called by the view with its size; picks the decode size.
  void setViewport(Size size, double pixelRatio) {
    if (size == _viewport && pixelRatio == _pixelRatio) return;
    _viewport = size;
    _pixelRatio = pixelRatio;
    final target = _targetFor(session.mode);
    if (_target == null) {
      _target = target;
      _replan();
      return;
    }
    if (target == null || target.closeTo(_target!)) return;
    // Re-decode once resizing has settled.
    _resizeDebounce?.cancel();
    _resizeDebounce = Timer(const Duration(milliseconds: 250), () {
      _applyTarget(_targetFor(session.mode));
    });
  }

  void _applyTarget(DecodeTarget? target) {
    if (_disposed || target == null) return;
    _target = target;
    _staleLoader?.dispose();
    _staleLoader = _loader;
    _loader = _newLoader();
    _replan();
    notifyListeners();
  }

  DecodeTarget? _targetFor(ViewMode mode) {
    if (_viewport.isEmpty) return null;
    final w = _viewport.width * _pixelRatio;
    final h = _viewport.height * _pixelRatio;
    return switch (mode) {
      ViewMode.single => DecodeTarget(w.ceil(), h.ceil()),
      ViewMode.double => DecodeTarget((w / 2).ceil(), h.ceil()),
      ViewMode.webtoon => DecodeTarget.width(
        (webtoonWidth(_viewport.width) * _pixelRatio).ceil(),
      ),
    };
  }

  // ------------------------------------------------------- session changes

  ViewMode? _lastMode;
  BookSource? _lastBook;

  void _onSessionChanged() {
    if (_disposed) return;
    if (!identical(_lastBook, session.book)) {
      // A different book (opened by the user, or the next book during
      // auto-play): page indexes now mean other images.
      _lastBook = session.book;
      _resetLoaders();
    }
    if (_lastMode != session.mode) {
      final first = _lastMode == null;
      _lastMode = session.mode;
      if (!first) {
        // Different layout, different decode size: start fresh (keeping the
        // old images on screen until the new ones arrive).
        _resizeDebounce?.cancel();
        final t = _targetFor(session.mode);
        if (t != null) {
          _applyTarget(t);
          return;
        }
      }
    }
    _replan();
    _rememberSpeed();
    _syncWakelock();
    notifyListeners();
  }

  bool _wakelockOn = false;

  /// The screen stays awake while auto-play or auto-scroll runs.
  void _syncWakelock() {
    final want = session.isPlaying;
    if (want == _wakelockOn) return;
    _wakelockOn = want;
    unawaited(WakelockPlus.toggle(enable: want).catchError((Object _) {}));
  }

  /// The size pages are decoded at right now (null before layout).
  DecodeTarget? get decodeTarget => _target;

  /// Pages currently decoded and kept (for tests and debug checks).
  int get loadedPageCount => _loader.loadedIndices.length;

  /// Memory held by decoded pages, including images kept during a resize.
  int get decodedBytes => _loader.totalCost + (_staleLoader?.totalCost ?? 0);

  /// Whether the screen is being kept awake (for tests and debug checks).
  bool get keepsScreenAwake => _wakelockOn;

  /// Window minimized or app in the background: pause, and do not resume by
  /// itself afterwards (decision Q4).
  void pauseForBackground() => session.pausePlayback();

  void _onNotice(ReaderNotice n) {
    notice = n;
    noticeSerial++;
    notifyListeners();
  }

  // --------------------------------------------------------------- settings

  /// Q13: the webtoon strip fills the window width instead of stopping at
  /// [webtoonMaxWidth]. Saved in the settings for all books.
  bool get webtoonFillWidth => _settings.webtoonFillWidth;

  void toggleWebtoonFillWidth() => updateSettings(
    _settings.copyWith(webtoonFillWidth: !_settings.webtoonFillWidth),
  );

  /// Width of the webtoon strip in a view [available] logical pixels wide.
  double webtoonWidth(double available) => _settings.webtoonFillWidth
      ? available
      : available.clamp(0, webtoonMaxWidth).toDouble();

  void updateSettings(AppSettings value) {
    final old = _settings;
    _settings = value;
    session.endAction = value.endAction;
    session.defaults = ReaderDefaults(
      mode: value.defaultMode,
      direction: value.direction,
    );
    session.setDirection(value.direction); // Q6: applies to the open book too
    session.autoPlay.interval = value.interval;
    session.autoScroll.speed = value.scrollSpeed;
    if (old.preloadAhead != value.preloadAhead ||
        old.preloadBehind != value.preloadBehind) {
      _replan();
    }
    if (old.webtoonFillWidth != value.webtoonFillWidth &&
        session.mode == ViewMode.webtoon) {
      // Wider strip, bigger decode size (pages on screen stay up, scaled,
      // until their sharper versions are ready).
      final target = _targetFor(ViewMode.webtoon);
      if (target != null && !(_target?.closeTo(target) ?? false)) {
        _applyTarget(target);
      }
    }
    _scheduleSettingsSave();
    notifyListeners();
  }

  /// `+` / `-` and the sliders change speed in the session; keep it.
  void _rememberSpeed() {
    final interval = session.autoPlay.interval;
    final speed = session.autoScroll.speed;
    if (interval != _settings.interval || speed != _settings.scrollSpeed) {
      _settings = _settings.copyWith(interval: interval, scrollSpeed: speed);
      _scheduleSettingsSave();
    }
  }

  void setInterval(Duration value) => session.autoPlay.interval = value;

  void setScrollSpeed(double value) {
    session.autoScroll.speed = ScrollSpeed.clamp(value);
    _onSessionChanged();
  }

  void _scheduleSettingsSave() {
    _settingsSave?.cancel();
    _settingsSave = Timer(const Duration(milliseconds: 500), () {
      unawaited(_settings.save(settingsFile));
    });
  }

  /// Saves everything now (app exit).
  Future<void> flush() async {
    _settingsSave?.cancel();
    await _settings.save(settingsFile);
    await session.progress?.flush();
  }

  // ------------------------------------------------------------ conveniences

  ReadingDirection get direction => session.direction;

  @override
  void dispose() {
    if (_wakelockOn) {
      unawaited(WakelockPlus.disable().catchError((Object _) {}));
    }
    _disposed = true;
    _resizeDebounce?.cancel();
    _settingsSave?.cancel();
    session.removeListener(_onSessionChanged);
    _loader.dispose();
    _staleLoader?.dispose();
    super.dispose();
  }
}
