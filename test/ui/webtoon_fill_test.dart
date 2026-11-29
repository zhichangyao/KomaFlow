import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komaflow/core/reader/reader_session.dart';
import 'package:komaflow/core/settings/app_settings.dart';
import 'package:komaflow/ui/reader_controller.dart';
import 'package:komaflow/ui/webtoon_fill.dart';

/// Window whose full-screen state changes only when the platform reports
/// back, like the macOS window (after its animation).
class _FakeWindow extends ChangeNotifier implements FullScreenControl {
  bool _full = false;
  final requests = <bool>[];

  @override
  bool get isFullScreen => _full;

  @override
  Future<void> setFullScreen(bool value) async => requests.add(value);

  /// The platform finished the transition (or the user used F / Esc).
  void report(bool value) {
    _full = value;
    notifyListeners();
  }
}

void main() {
  late ReaderController controller;
  late _FakeWindow window;
  late WebtoonFillToggle fill;

  setUp(() {
    controller = ReaderController(
      session: ReaderSession(),
      settings: const AppSettings(),
      settingsFile: File(
        '${Directory.systemTemp.path}/iv_unused_settings.json',
      ),
    );
    window = _FakeWindow();
    fill = WebtoonFillToggle(controller, window);
  });

  tearDown(() {
    fill.dispose();
    controller.dispose();
  });

  test('on: fills the width and enters full screen; off: leaves it', () async {
    await fill.toggle();
    expect(controller.webtoonFillWidth, isTrue);
    expect(window.requests, [true]);
    window.report(true);

    await fill.toggle();
    expect(controller.webtoonFillWidth, isFalse);
    expect(window.requests, [true, false]);
  });

  test('full screen entered with F stays when fill turns off', () async {
    window.report(true); // F
    await fill.toggle();
    expect(window.requests, isEmpty); // already full screen
    await fill.toggle();
    expect(controller.webtoonFillWidth, isFalse);
    expect(window.requests, isEmpty);
  });

  test('after leaving full screen by hand, turning fill off leaves the '
      'window alone', () async {
    await fill.toggle();
    window.report(true);
    window.report(false); // Esc
    await fill.toggle();
    expect(controller.webtoonFillWidth, isFalse);
    expect(window.requests, [true]);
  });

  test('turning off during the enter animation still leaves full '
      'screen', () async {
    await fill.toggle(); // the window has not reported back yet
    await fill.toggle();
    expect(window.requests, [true, false]);
  });
}
