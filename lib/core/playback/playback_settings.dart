/// Limits, defaults and step rules for auto-play (decisions Q2, Q3, Q4).
library;

/// What auto-play does after the last page (Q4: default [stop]).
enum EndAction { stop, loop, nextBook }

abstract final class PageInterval {
  static const min = Duration(milliseconds: 500);
  static const max = Duration(seconds: 30);
  static const initial = Duration(seconds: 5);
  static const step = Duration(milliseconds: 500);

  static Duration clamp(Duration d) => d < min ? min : (d > max ? max : d);

  /// [current] moved by [steps] × 0.5 s, snapped to the 0.5 s grid.
  /// A positive step means a *longer* interval (slower).
  static Duration stepBy(Duration current, int steps) {
    final grid = step.inMicroseconds;
    final snapped = (current.inMicroseconds / grid).round();
    return clamp(Duration(microseconds: (snapped + steps) * grid));
  }
}

abstract final class ScrollSpeed {
  /// Logical pixels per second.
  static const min = 10.0;
  static const max = 1000.0;
  static const initial = 100.0;

  /// `+` / `-` change the speed by 10 % per press.
  static const factor = 1.1;

  static double clamp(double v) => v < min ? min : (v > max ? max : v);

  /// A positive step means faster.
  static double stepBy(double current, int steps) {
    var v = current;
    for (var k = 0; k < steps.abs(); k++) {
      v = steps > 0 ? v * factor : v / factor;
    }
    return clamp(v.roundToDouble());
  }
}
