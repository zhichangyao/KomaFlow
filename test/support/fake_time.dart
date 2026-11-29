import 'dart:async';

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
