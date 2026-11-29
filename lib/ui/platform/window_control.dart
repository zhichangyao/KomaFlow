import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../webtoon_fill.dart' show FullScreenControl;

/// Full screen on macOS (native window, see MainFlutterWindow.swift) and iOS
/// (hides the status bar / home indicator).
class WindowControl extends ChangeNotifier implements FullScreenControl {
  WindowControl() {
    if (_isMac) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'fullScreenChanged' && call.arguments is bool) {
          _set(call.arguments as bool);
        } else if (call.method == 'windowMinimized') {
          onMinimized?.call();
        }
      });
      _channel
          .invokeMethod<bool>('isFullScreen')
          .then((v) => _set(v ?? false), onError: (Object _) {});
    }
  }

  static const _channel = MethodChannel('komaflow/window');
  static bool get _isMac => !kIsWeb && Platform.isMacOS;

  /// Called when the macOS window is minimized.
  VoidCallback? onMinimized;

  bool _fullScreen = false;
  @override
  bool get isFullScreen => _fullScreen;

  Future<void> toggle() => setFullScreen(!_fullScreen);

  @override
  Future<void> setFullScreen(bool value) async {
    if (_isMac) {
      // The state is updated by the fullScreenChanged callback once the
      // animation finishes.
      await _channel.invokeMethod<void>('setFullScreen', value);
    } else {
      await SystemChrome.setEnabledSystemUIMode(
        value ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
      _set(value);
    }
  }

  /// Debug builds only: minimize / restore the window (for automated checks).
  Future<void> debugMinimize(bool minimize) async {
    if (_isMac && !kReleaseMode) {
      await _channel.invokeMethod<void>(
        minimize ? 'debugMiniaturize' : 'debugDeminiaturize',
      );
    }
  }

  void _set(bool value) {
    if (value == _fullScreen) return;
    _fullScreen = value;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_isMac) _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
