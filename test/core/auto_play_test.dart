import 'dart:async';

import 'package:image_viewer/core/playback/auto_play.dart';
import 'package:image_viewer/core/playback/playback_settings.dart';
import 'package:test/test.dart';

/// Manual clock + timers, so tests control time exactly.
class FakeTime {
  Duration now = Duration.zero;
  final _timers = <_FakeTimer>[];

  Timer create(Duration d, void Function() callback) {
    final t = _FakeTimer(now + d, callback);
    _timers.add(t);
    return t;
  }

  void elapse(Duration d) {
    final end = now + d;
    while (true) {
      final due = _timers.where((t) => t.isActive && t.at <= end).toList()
        ..sort((a, b) => a.at.compareTo(b.at));
      if (due.isEmpty) break;
      final t = due.first;
      now = t.at;
      t.cancel();
      t.callback();
    }
    _timers.removeWhere((t) => !t.isActive);
    now = end;
  }

  void elapseSeconds(num s) =>
      elapse(Duration(microseconds: (s * 1e6).round()));
}

class _FakeTimer implements Timer {
  _FakeTimer(this.at, this.callback);
  final Duration at;
  final void Function() callback;
  bool _active = true;

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

/// A minimal "reader": counts turns and reports the new page as visible
/// right away unless [loadsSlowly] is set.
class FakeReader {
  FakeReader(this.time) {
    scheduler = AutoPlayScheduler(
      onTurn: _onTurn,
      clock: () => time.now,
      createTimer: time.create,
    );
    scheduler.pageChanged(visible: true);
  }

  final FakeTime time;
  late final AutoPlayScheduler scheduler;
  final turnTimes = <Duration>[];
  bool loadsSlowly = false;
  int? lastPage;
  int page = 0;

  void _onTurn() {
    turnTimes.add(time.now);
    if (lastPage != null && page >= lastPage!) {
      scheduler.pause(); // end of book with EndAction.stop
      return;
    }
    page++;
    scheduler.pageChanged(visible: !loadsSlowly);
  }

  int get turns => turnTimes.length;
}

Duration s(num seconds) => Duration(microseconds: (seconds * 1e6).round());

void main() {
  late FakeTime time;
  late FakeReader reader;
  AutoPlayScheduler sched() => reader.scheduler;

  setUp(() {
    time = FakeTime();
    reader = FakeReader(time);
  });

  test('turns every interval while playing', () {
    sched().play();
    time.elapseSeconds(4.9);
    expect(reader.turns, 0);
    time.elapseSeconds(0.1);
    expect(reader.turns, 1);
    time.elapseSeconds(10);
    expect(reader.turnTimes, [s(5), s(10), s(15)]);
  });

  test('does nothing until played', () {
    time.elapseSeconds(60);
    expect(reader.turns, 0);
    expect(sched().progress, 0);
  });

  test('timing starts when the page is actually shown', () {
    reader.loadsSlowly = true;
    sched().play();
    time.elapseSeconds(5); // first turn; the new page is still loading
    time.elapseSeconds(20);
    expect(reader.turns, 1);
    sched().pageShown(); // finished loading at t = 25 s
    time.elapseSeconds(5);
    expect(reader.turnTimes, [s(5), s(30)]);
  });

  test('a manual page change restarts the count', () {
    sched().play();
    time.elapseSeconds(3);
    sched().pageChanged(visible: true); // user pressed →
    time.elapseSeconds(4.9);
    expect(reader.turns, 0);
    time.elapseSeconds(0.1);
    expect(reader.turnTimes, [s(8)]);
  });

  group('changing the interval while playing (Q1)', () {
    test('shorter: remaining = new − shown', () {
      sched().play();
      time.elapseSeconds(3);
      sched().interval = s(4);
      time.elapseSeconds(0.9);
      expect(reader.turns, 0);
      time.elapseSeconds(0.1);
      expect(reader.turnTimes, [s(4)]);
    });

    test('already past the new interval: turns immediately', () {
      sched().play();
      time.elapseSeconds(3);
      sched().interval = s(2);
      time.elapse(Duration.zero);
      expect(reader.turnTimes, [s(3)]);
    });

    test('longer: the current page gets the extra time', () {
      sched().play();
      time.elapseSeconds(3);
      sched().interval = s(10);
      time.elapseSeconds(6.9);
      expect(reader.turns, 0);
      time.elapseSeconds(0.1);
      expect(reader.turnTimes, [s(10)]);
    });

    test('no burst of turns after lowering', () {
      sched().play();
      time.elapseSeconds(4);
      sched().interval = s(1); // turns now, then once per second
      time.elapseSeconds(3);
      expect(reader.turnTimes, [s(4), s(5), s(6), s(7)]);
    });

    test('repeated "-" presses each apply immediately', () {
      sched().play();
      time.elapseSeconds(2);
      for (var k = 0; k < 4; k++) {
        sched().interval = PageInterval.stepBy(sched().interval, -1);
      }
      expect(sched().interval, s(3));
      time.elapseSeconds(1);
      expect(reader.turnTimes, [s(3)]);
    });
  });

  test('pause stops turning; play gives the page a full interval', () {
    sched().play();
    time.elapseSeconds(4);
    sched().pause();
    time.elapseSeconds(30);
    expect(reader.turns, 0);
    sched().play();
    time.elapseSeconds(4.9);
    expect(reader.turns, 0);
    time.elapseSeconds(0.1);
    expect(reader.turnTimes, [s(39)]);
  });

  test('changing the interval while paused does not turn', () {
    sched().interval = s(1);
    time.elapseSeconds(10);
    expect(reader.turns, 0);
  });

  test('the reader can stop at the end of the book', () {
    reader.lastPage = 2;
    sched().play();
    time.elapseSeconds(60);
    expect(reader.page, 2);
    expect(reader.turns, 3); // two turns + the one that hit the end
    expect(sched().isPlaying, isFalse);
  });

  test('progress follows the current page', () {
    sched().play();
    time.elapseSeconds(2.5);
    expect(sched().progress, closeTo(0.5, 1e-9));
    time.elapseSeconds(2.5); // turned, new page just started
    expect(sched().progress, 0);
  });

  test('interval is clamped to 0.5 – 30 s', () {
    sched().interval = s(0.1);
    expect(sched().interval, PageInterval.min);
    sched().interval = s(99);
    expect(sched().interval, PageInterval.max);
  });

  test('onChanged reports state changes', () {
    var calls = 0;
    sched().onChanged = () => calls++;
    sched().play();
    sched().interval = s(6);
    sched().pause();
    expect(calls, greaterThanOrEqualTo(3));
  });

  group('PageInterval.stepBy (Q2)', () {
    test('0.5 s steps, clamped', () {
      expect(PageInterval.stepBy(s(5), 1), s(5.5));
      expect(PageInterval.stepBy(s(5), -1), s(4.5));
      expect(PageInterval.stepBy(s(0.5), -1), s(0.5));
      expect(PageInterval.stepBy(s(30), 1), s(30));
      expect(PageInterval.stepBy(s(5.2), 1), s(5.5)); // snaps to the grid
    });
  });

  group('ScrollSpeed.stepBy (Q3)', () {
    test('±10 %, clamped, whole numbers', () {
      expect(ScrollSpeed.stepBy(100, 1), 110);
      expect(ScrollSpeed.stepBy(110, -1), 100);
      expect(ScrollSpeed.stepBy(100, 3), 133);
      expect(ScrollSpeed.stepBy(1000, 1), 1000);
      expect(ScrollSpeed.stepBy(10, -1), 10);
    });
  });

  group('AutoScroller (webtoon, Q3/Q8)', () {
    Duration ms(int v) => Duration(milliseconds: v);

    test('scrolls speed × frame time', () {
      final a = AutoScroller()..play();
      expect(a.advance(ms(0)), 0); // first frame only sets the baseline
      expect(a.advance(ms(16)), closeTo(1.6, 1e-9));
      expect(a.advance(ms(32)), closeTo(1.6, 1e-9));
    });

    test('speed changes apply on the next frame', () {
      final a = AutoScroller()..play();
      a.advance(ms(0));
      a.speed = 500;
      expect(a.advance(ms(10)), closeTo(5, 1e-9));
    });

    test('nothing while paused or held; resumes at the same speed', () {
      final a = AutoScroller(speed: 200);
      expect(a.advance(ms(0)), 0);
      expect(a.advance(ms(100)), 0); // not playing
      a.play();
      a.advance(ms(200));
      a.hold();
      expect(a.advance(ms(300)), 0);
      a.release();
      expect(a.advance(ms(400)), 0); // baseline after release
      expect(a.advance(ms(450)), closeTo(10, 1e-9));
    });

    test('a long gap does not jump', () {
      final a = AutoScroller(speed: 100)..play();
      a.advance(ms(0));
      expect(a.advance(const Duration(seconds: 5)), closeTo(10, 1e-9));
    });

    test('speed is clamped', () {
      expect(AutoScroller(speed: 1).speed, ScrollSpeed.min);
      expect((AutoScroller()..speed = 5000).speed, ScrollSpeed.max);
    });
  });
}
