import 'dart:async';

import '../book/book_opener.dart' as opener;
import '../book/book_source.dart';
import '../image/image_header.dart';
import '../layout/page_frames.dart';
import '../layout/view_mode.dart';
import '../playback/auto_play.dart';
import '../playback/playback_settings.dart';
import '../preload/page_loader.dart';
import '../progress/progress_store.dart';

/// App-wide view settings. [direction] applies to every book (Q6: one
/// app-wide reading direction); [mode] and [singleFirstPage] only to books
/// without saved settings (Q10).
class ReaderDefaults {
  const ReaderDefaults({
    this.mode = ViewMode.single,
    this.direction = ReadingDirection.leftToRight,
    this.singleFirstPage = false,
  });

  final ViewMode mode;
  final ReadingDirection direction;
  final bool singleFirstPage;
}

/// Short notices for the UI to show (e.g. a toast).
enum ReaderNotice {
  firstPage,
  lastPage,
  looped,
  noNextBook,
  autoPlayStopped,
  openedNextBook,
}

typedef OpenAdjacentBook = Future<BookSource?> Function(
  String bookPath,
  int direction,
);

/// Everything about reading one book at a time, without any UI: position,
/// frames, view settings, auto-play, progress. The Flutter layer renders
/// [frame] (or the webtoon strip) and reports back which pages are ready.
class ReaderSession {
  ReaderSession({
    this.progress,
    this.defaults = const ReaderDefaults(),
    String Function(String bookPath)? progressKey,
    OpenAdjacentBook? openAdjacent,
    Duration Function()? clock,
    TimerFactory? createTimer,
  }) : _openAdjacent = openAdjacent ?? opener.openAdjacentBook,
       progressKey = progressKey ?? _identity {
    autoPlay = AutoPlayScheduler(
      onTurn: _onAutoTurn,
      clock: clock,
      createTimer: createTimer,
    )..onChanged = _notify;
  }

  final ProgressStore? progress;

  /// Maps a book path to its key in [progress] (iOS: relative to the app's
  /// library folder, see libraryProgressKey).
  final String Function(String bookPath) progressKey;

  /// Settings for books opened from now on that have none saved.
  ReaderDefaults defaults;
  final OpenAdjacentBook _openAdjacent;

  /// Page-turning auto-play (single / double mode).
  late final AutoPlayScheduler autoPlay;

  /// Continuous scrolling (webtoon mode). The UI drives it every frame.
  final AutoScroller autoScroll = AutoScroller();

  /// What happens after the last page during auto-play (Q4).
  EndAction endAction = EndAction.stop;

  /// Whether a page's decoded image is ready to show. Set by the UI.
  bool Function(int index) isPageReady = _never;

  void Function(ReaderNotice notice)? onNotice;

  BookSource? _book;
  ViewMode _mode = ViewMode.single;
  ReadingDirection _direction = ReadingDirection.leftToRight;
  bool _singleFirstPage = false;
  PageFrame? _frame;
  int _travel = 1;
  bool _openingNext = false;
  final _sizes = <int, ImageSize>{};
  final _listeners = <void Function()>[];
  late FrameBuilder _frames;

  BookSource? get book => _book;
  ViewMode get mode => _mode;
  ReadingDirection get direction => _direction;
  bool get singleFirstPage => _singleFirstPage;

  /// What is on screen (in webtoon mode: the first visible page).
  PageFrame? get frame => _frame;

  /// Pages on screen: the frame's pages, or in webtoon mode every page the
  /// strip currently shows.
  List<int> get visiblePages {
    final f = _frame;
    if (f == null) return const [];
    if (_mode == ViewMode.webtoon &&
        _webtoonVisible.isNotEmpty &&
        _webtoonVisible.first == f.first) {
      return _webtoonVisible;
    }
    return f.indices;
  }

  List<int> _webtoonVisible = const [];

  /// +1 if the reader last moved towards the end of the book, else -1.
  int get travel => _travel;

  /// Changes whenever the position was set by the program (keys, jumps, loop,
  /// new book) rather than by scrolling the webtoon strip, so the strip knows
  /// to scroll to [frame].
  int get jumpToken => _jumpToken;
  int _jumpToken = 0;

  int get pageCount => _book?.pages.length ?? 0;

  bool get isPlaying =>
      _mode == ViewMode.webtoon ? autoScroll.isPlaying : autoPlay.isPlaying;

  ImageSize? sizeOf(int index) => _sizes[index];

  // ---------------------------------------------------------------- listeners

  void addListener(void Function() listener) => _listeners.add(listener);

  void removeListener(void Function() listener) => _listeners.remove(listener);

  void _notify() {
    for (final l in List.of(_listeners)) {
      l();
    }
  }

  // --------------------------------------------------------------- open/close

  /// Shows [book], restoring its saved page and settings. The previous book
  /// is closed. Auto-play keeps its state (used for "next book").
  Future<void> open(BookSource book) async {
    final old = _book;
    _saveProgress();
    _book = book;
    _sizes.clear();

    final saved = progress?[progressKey(book.path)];
    _mode = saved?.mode ?? defaults.mode;
    _direction = defaults.direction;
    _singleFirstPage = saved?.singleFirstPage ?? defaults.singleFirstPage;
    _rebuildBuilder();
    _travel = 1;
    _frame = null; // a new book always counts as a page change
    _webtoonVisible = const [];
    _setFrame(_frames.frameAt(startPageIndex(saved, book.pages)));
    if (old != null && !identical(old, book)) await old.close();
  }

  /// Closes the book (saving progress) and stops playback.
  Future<void> close() async {
    _saveProgress();
    autoPlay.pause();
    autoScroll.pause();
    final b = _book;
    _book = null;
    _frame = null;
    _sizes.clear();
    _notify();
    await b?.close();
    await progress?.flush();
  }

  void dispose() {
    autoPlay.dispose();
    _listeners.clear();
  }

  // --------------------------------------------------------------- navigation

  /// Next frame. Returns false at the end of the book.
  bool next() => _go(_frame == null ? null : _frames.next(_frame!), 1);

  /// Previous frame. Returns false at the start.
  bool previous() => _go(_frame == null ? null : _frames.previous(_frame!), -1);

  /// Left / right arrow, tap zone or swipe: follows the screen (Q5).
  bool screenSide({required bool left}) =>
      stepForScreenSide(left: left, direction: _direction) > 0
      ? next()
      : previous();

  /// Moves by one page (Shift+arrow, Q10), following the screen like
  /// [screenSide].
  bool shiftOneScreenSide({required bool left}) {
    if (_frame == null) return false;
    final step = stepForScreenSide(left: left, direction: _direction);
    return _go(_frames.shiftOne(_frame!, step), step);
  }

  void firstPage() => _go(_frame == null ? null : _frames.firstFrame(), -1);

  void lastPage() => _go(_frame == null ? null : _frames.lastFrame(), 1);

  void goToPage(int index) {
    if (_book == null) return;
    final target = _frames.frameAt(index);
    _go(target, index >= (_frame?.first ?? 0) ? 1 : -1);
  }

  bool _go(PageFrame? target, int travel) {
    if (_book == null) return false;
    if (target == null) {
      onNotice?.call(
        travel > 0 ? ReaderNotice.lastPage : ReaderNotice.firstPage,
      );
      return false;
    }
    _travel = travel;
    _setFrame(target);
    return true;
  }

  void _setFrame(PageFrame f) {
    final changed = f != _frame;
    _frame = f;
    _jumpToken++;
    if (changed) {
      autoPlay.pageChanged(visible: _frameReady(f));
      _saveProgress();
    }
    _notify();
  }

  bool _frameReady(PageFrame f) => f.indices.every(isPageReady);

  // ----------------------------------------------------------- view settings

  void setMode(ViewMode mode) {
    if (mode == _mode) return;
    final wasPlaying = isPlaying;
    autoPlay.pause();
    autoScroll.pause();
    _mode = mode;
    _relayout();
    if (wasPlaying) togglePlay();
  }

  void setDirection(ReadingDirection direction) {
    if (direction == _direction) return;
    _direction = direction;
    _notify();
  }

  void setSingleFirstPage(bool value) {
    if (value == _singleFirstPage) return;
    _singleFirstPage = value;
    _relayout();
  }

  void _rebuildBuilder() {
    _frames = FrameBuilder(
      pageCount: pageCount == 0 ? 1 : pageCount,
      options: FrameOptions(
        mode: _mode.pageMode,
        singleFirstPage: _singleFirstPage,
      ),
      isWide: (i) => _sizes[i]?.isWide(),
    );
  }

  void _relayout() {
    if (_book == null) {
      _notify();
      return;
    }
    _rebuildBuilder();
    final f = _frame;
    _frame = null; // force "changed"
    _setFrame(f == null ? _frames.firstFrame() : _frames.frameAt(f.first));
  }

  // ------------------------------------------------------- reports from the UI

  /// The UI read page [index]'s header. In double mode this may regroup the
  /// current spread (e.g. it turned out to be a wide page).
  void reportSize(int index, ImageSize size) {
    if (_sizes[index] == size) return;
    _sizes[index] = size;
    final f = _frame;
    if (f == null || _mode != ViewMode.double) return;
    // Only frames touching this page or its neighbour can change.
    if (index < f.first - 1 || index > f.last + 1) return;
    final rebuilt = _frames.rebuild(f);
    if (rebuilt != f) _setFrame(rebuilt);
  }

  /// The UI finished decoding page [index].
  void pageReady(int index) {
    final f = _frame;
    if (f != null && f.contains(index) && _frameReady(f)) {
      autoPlay.pageShown();
    }
    _notify();
  }

  /// Webtoon mode: the pages now visible in the strip, top to bottom.
  void webtoonVisible(List<int> indices) {
    if (_book == null || indices.isEmpty) return;
    final changedSet = !_listEquals(indices, _webtoonVisible);
    _webtoonVisible = List.unmodifiable(indices);
    final top = indices.first;
    if (_frame?.first == top) {
      if (changedSet) _notify(); // preload window follows the visible pages
      return;
    }
    _travel = top >= (_frame?.first ?? 0) ? 1 : -1;
    _frame = _frames.frameAt(top);
    _saveProgress(lastVisible: indices.last);
    _notify();
  }

  /// Webtoon mode: the strip has scrolled to the very bottom.
  Future<void> webtoonReachedEnd() async {
    if (!autoScroll.isPlaying) return;
    await _handleEnd(
      stopPlayback: autoScroll.pause,
      loop: () {
        _travel = 1;
        _frame = null;
        _setFrame(_frames.firstFrame());
      },
    );
  }

  /// Pages to load, in priority order (spec §8.2). [ahead] / [behind] are
  /// configurable.
  List<int> preloadPlan({int ahead = 4, int behind = 2}) {
    final f = _frame;
    if (f == null || _book == null) return const [];
    return preloadOrder(
      visible: visiblePages,
      pageCount: pageCount,
      travel: _travel,
      ahead: ahead,
      behind: behind,
      wrap: isPlaying && endAction == EndAction.loop,
    );
  }

  // --------------------------------------------------------------- auto-play

  /// Space bar.
  void togglePlay() {
    if (_book == null) return;
    if (_mode == ViewMode.webtoon) {
      autoScroll.toggle();
      _notify();
    } else {
      autoPlay.toggle();
    }
  }

  /// Pauses all playback, e.g. when the window is minimized. Does not resume
  /// by itself (Q4).
  void pausePlayback() {
    final was = isPlaying;
    autoPlay.pause();
    autoScroll.pause();
    if (was) _notify();
  }

  /// `+`: raises the value the speed control shows (decision Q2): a longer
  /// interval per page (slower) in the paged modes, more pixels per second
  /// (faster) in webtoon mode.
  void stepUp() => _stepSpeedValue(1);

  /// `-`: lowers the shown value (see [stepUp]).
  void stepDown() => _stepSpeedValue(-1);

  void _stepSpeedValue(int steps) {
    if (_mode == ViewMode.webtoon) {
      autoScroll.speed = ScrollSpeed.stepBy(autoScroll.speed, steps);
      _notify();
    } else {
      autoPlay.interval = PageInterval.stepBy(autoPlay.interval, steps);
    }
  }

  void _onAutoTurn() {
    if (_book == null) {
      autoPlay.pause();
      return;
    }
    final nextFrame = _frames.next(_frame!);
    if (nextFrame != null) {
      _travel = 1;
      _setFrame(nextFrame);
      return;
    }
    unawaited(
      _handleEnd(
        stopPlayback: autoPlay.pause,
        loop: () {
          _travel = 1;
          _setFrame(_frames.firstFrame());
          onNotice?.call(ReaderNotice.looped);
        },
      ),
    );
  }

  Future<void> _handleEnd({
    required void Function() stopPlayback,
    required void Function() loop,
  }) async {
    switch (endAction) {
      case EndAction.stop:
        stopPlayback();
        onNotice?.call(ReaderNotice.autoPlayStopped);
        _notify();
      case EndAction.loop:
        loop();
      case EndAction.nextBook:
        if (_openingNext) return;
        _openingNext = true;
        try {
          final current = _book!;
          final nextBook = await _openAdjacent(current.path, 1);
          if (!identical(_book, current)) {
            await nextBook?.close(); // user opened something else meanwhile
            return;
          }
          if (nextBook == null) {
            stopPlayback();
            onNotice?.call(ReaderNotice.noNextBook);
            _notify();
            return;
          }
          // The finished book is saved as finished; the next one starts at
          // its first page (NeeView's "Continue" behaviour).
          await open(nextBook);
          if (_frame!.first != 0) _setFrame(_frames.firstFrame());
          onNotice?.call(ReaderNotice.openedNextBook);
        } finally {
          _openingNext = false;
        }
    }
  }

  // --------------------------------------------------------------- progress

  void _saveProgress({int? lastVisible}) {
    final b = _book;
    final f = _frame;
    final store = progress;
    if (b == null || f == null || store == null) return;
    store.update(
      progressKey(b.path),
      BookProgress(
        pagePath: b.pages[f.first].path,
        pageIndex: f.first,
        pageCount: b.pages.length,
        finished: (lastVisible ?? f.last) >= b.pages.length - 1,
        mode: _mode,
        singleFirstPage: _singleFirstPage,
      ),
    );
  }
}

bool _never(int _) => false;

String _identity(String path) => path;

bool _listEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
