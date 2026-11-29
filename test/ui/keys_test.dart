import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_viewer/ui/reader_screen.dart';

void main() {
  test('speed keys: main row, numpad and by character', () {
    expect(speedStepForKey(LogicalKeyboardKey.equal, '='), 1);
    expect(speedStepForKey(LogicalKeyboardKey.add, '+'), 1);
    expect(speedStepForKey(LogicalKeyboardKey.numpadAdd, '+'), 1);
    // What macOS reported for "=" in testing: the numpad '=' key.
    expect(speedStepForKey(LogicalKeyboardKey.numpadEqual, '='), 1);
    // A layout where '+' sits on another key.
    expect(speedStepForKey(LogicalKeyboardKey.bracketRight, '+'), 1);
    expect(speedStepForKey(LogicalKeyboardKey.minus, '-'), -1);
    expect(speedStepForKey(LogicalKeyboardKey.numpadSubtract, '-'), -1);
    expect(speedStepForKey(LogicalKeyboardKey.keyA, 'a'), 0);
    expect(speedStepForKey(LogicalKeyboardKey.space, ' '), 0);
  });
}
