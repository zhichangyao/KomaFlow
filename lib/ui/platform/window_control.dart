import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Full screen on macOS (native window, see MainFlutterWindow.swift) and iOS
/// (hides the status bar / home indicator).
class WindowControl extends ChangeNotifier {
  WindowControl() {
    if (_isMac) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'fullScreenChanged' && call.arguments is bool) {
          _set(call.arguments as bool);
        }
      });
      _channel
          .invokeMethod<bool>('isFullScreen')
          .then((v) => _set(v ?? false), onError: (Object _) {});
    }
  }

  static const _channel = MethodChannel('image_viewer/window');
  static bool get _isMac => !kIsWeb && Platform.isMacOS;

  bool _fullScreen = false;
  bool get isFullScreen => _fullScreen;

  Future<void> toggle() => setFullScreen(!_fullScreen);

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
