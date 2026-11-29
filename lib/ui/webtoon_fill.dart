import 'package:flutter/foundation.dart';

import 'reader_controller.dart';

/// What [WebtoonFillToggle] needs from the window (WindowControl in the app,
/// a fake in tests).
abstract interface class FullScreenControl implements Listenable {
  bool get isFullScreen;
  Future<void> setFullScreen(bool value);
}

/// The webtoon "fill width" button and the W key (decision Q13):
///
/// * turning it on makes the strip as wide as the window and also takes the
///   window to full screen;
/// * turning it off restores the default width, and leaves full screen only
///   if this toggle entered it (full screen entered with F stays);
/// * the width choice is remembered, but the app never enters full screen by
///   itself on the next launch.
class WebtoonFillToggle {
  WebtoonFillToggle(this.controller, this.window) {
    window.addListener(_onWindowChanged);
  }

  final ReaderController controller;
  final FullScreenControl window;

  /// Full screen was entered by this toggle (and not left since).
  bool _enteredFullScreen = false;

  Future<void> toggle() async {
    final turningOn = !controller.webtoonFillWidth;
    controller.toggleWebtoonFillWidth();
    if (turningOn) {
      if (!window.isFullScreen) {
        _enteredFullScreen = true;
        await window.setFullScreen(true);
      }
    } else if (_enteredFullScreen) {
      _enteredFullScreen = false;
      // Even if the enter animation has not reported back yet.
      await window.setFullScreen(false);
    }
  }

  void _onWindowChanged() {
    // Left full screen some other way (F, Esc, the green button): turning
    // fill off later must not touch the window.
    if (!window.isFullScreen) _enteredFullScreen = false;
  }

  void dispose() => window.removeListener(_onWindowChanged);
}
