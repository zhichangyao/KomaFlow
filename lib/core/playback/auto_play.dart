import 'dart:async';

import 'playback_settings.dart';

typedef TimerFactory = Timer Function(
  Duration duration,
  void Function() callback,
);

/// Decides *when* to turn the page during auto-play. It does not know about
/// books; the reader calls [pageChanged] / [pageShown] and reacts to
/// [onTurn].
///
/// Rules (spec §8.1–8.2, decisions Q1 and Q4):
/// * A page is shown for [interval], counted from the moment it is actually
///   on screen ([pageShown]), so a slow load never eats into its time.
/// * Any change of the visible page (auto turn, manual turn, jump, new book)
///   restarts the count. Other input does not.
/// * Changing [interval] while playing applies to the current page at once:
///   remaining = new interval − time already shown; if that is ≤ 0 the page
///   turns immediately.
/// * Time comes from a monotonic clock and each page is timed from its own
///   start, so there is no drift and no burst of turns after a change.
/// * [pause] then [play] gives the current page a full interval again.
class AutoPlayScheduler {
  AutoPlayScheduler({
    required this.onTurn,
    Duration interval = PageInterval.initial,
    Duration Function()? clock,
    TimerFactory? createTimer,
  }) : _interval = PageInterval.clamp(interval),
       _clock = clock ?? _monotonicClock(),
       _createTimer = createTimer ?? Timer.new;

  /// Called when it is time to turn the page. The reader must respond with
  /// [pageChanged] (it turned, looped or opened the next book) or [pause]
  /// (nothing left to show).
  final void Function() onTurn;

  /// Called whenever [isPlaying], [interval] or the timing changes.
  void Function()? onChanged;

  final Duration Function() _clock;
  final TimerFactory _createTimer;

  Duration _interval;
  bool _playing = false;
  bool _pageVisible = false;
  Duration? _shownAt;
  Timer? _timer;

  bool get isPlaying => _playing;

  Duration get interval => _interval;

  /// Changes the page interval; takes effect on the current page (Q1).
  set interval(Duration value) {
    final v = PageInterval.clamp(value);
    if (v == _interval) return;
    _interval = v;
    if (_playing && _shownAt != null) _arm();
    onChanged?.call();
  }

  /// Time the current page has been on screen while playing, or null.
  Duration? get elapsed => _shownAt == null ? null : _clock() - _shownAt!;

  /// 0.0 – 1.0 through the current page's interval (for a progress ring).
  double get progress {
    final e = elapsed;
    if (!_playing || e == null) return 0;
    return (e.inMicroseconds / _interval.inMicroseconds).clamp(0.0, 1.0);
  }

  void play() {
    if (_playing) return;
    _playing = true;
    if (_pageVisible) _startTiming();
    onChanged?.call();
  }

  void pause() {
    if (!_playing) return;
    _playing = false;
    _cancel();
    _shownAt = null;
    onChanged?.call();
  }

  void toggle() => _playing ? pause() : play();

  /// The visible page changed. Pass [visible] = true if it is already on
  /// screen (e.g. it was preloaded), otherwise call [pageShown] later.
  void pageChanged({required bool visible}) {
    _cancel();
    _shownAt = null;
    _pageVisible = false;
    if (visible) {
      pageShown();
    } else {
      onChanged?.call();
    }
  }

  /// The current page has finished loading and is on screen.
  void pageShown() {
    _pageVisible = true;
    if (_playing && _shownAt == null) _startTiming();
  }

  /// Stops timers. The scheduler cannot be used afterwards.
  void dispose() {
    _cancel();
    _playing = false;
    onChanged = null;
  }

  void _startTiming() {
    _shownAt = _clock();
    _arm();
    onChanged?.call();
  }

  void _arm() {
    _cancel();
    final remaining = _interval - (_clock() - _shownAt!);
    _timer = _createTimer(
      remaining.isNegative ? Duration.zero : remaining,
      _fire,
    );
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
  }

  void _fire() {
    _timer = null;
    if (!_playing) return;
    _shownAt = null;
    onTurn();
    // The reader may not have changed the page (a one-frame book looping, or
    // the next book still opening). The page is still on screen, so time it
    // again rather than waiting for a page change that never comes.
    if (_playing && _shownAt == null && _timer == null && _pageVisible) {
      _startTiming();
    }
  }
}

/// Continuous scrolling for webtoon mode (decisions Q3, Q8).
///
/// Call [advance] once per frame with the frame's timestamp; it returns how
/// many logical pixels to scroll. While the user scrolls by hand ([hold]),
/// nothing is added; after [release] it carries on at the same speed.
class AutoScroller {
  AutoScroller({double speed = ScrollSpeed.initial})
    : _speed = ScrollSpeed.clamp(speed);

  /// Frames further apart than this (app was paused, a long hitch) count as
  /// this long, so scrolling never jumps.
  static const maxFrameGap = Duration(milliseconds: 100);

  double _speed;
  bool _playing = false;
  bool _held = false;
  Duration? _last;

  double get speed => _speed;

  /// Takes effect on the next frame.
  set speed(double value) => _speed = ScrollSpeed.clamp(value);

  bool get isPlaying => _playing;

  bool get isHeld => _held;

  void play() {
    _playing = true;
    _last = null;
  }

  void pause() {
    _playing = false;
    _last = null;
  }

  void toggle() => _playing ? pause() : play();

  void hold() {
    _held = true;
    _last = null;
  }

  void release() {
    _held = false;
    _last = null;
  }

  double advance(Duration timestamp) {
    final last = _last;
    _last = timestamp;
    if (!_playing || _held || last == null) return 0;
    var dt = timestamp - last;
    if (dt.isNegative) return 0;
    if (dt > maxFrameGap) dt = maxFrameGap;
    return _speed * dt.inMicroseconds / Duration.microsecondsPerSecond;
  }
}

Duration Function() _monotonicClock() {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
}
