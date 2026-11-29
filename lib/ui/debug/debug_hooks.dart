import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../core/layout/page_frames.dart';
import '../../core/layout/view_mode.dart';
import '../../core/playback/playback_settings.dart';
import '../platform/window_control.dart';
import '../reader_controller.dart';

/// Debug-build-only VM service extensions for automated checks
/// (see tool/debug_client.dart). Nothing is registered in release builds.
///
/// * `ext.iv.snapshot` `path=<file.png>`: saves a PNG of the window.
/// * `ext.iv.command` `cmd=<name>`: runs a reader command and returns state.
void installDebugHooks(
  GlobalKey boundaryKey,
  ReaderController controller,
  WindowControl window,
) {
  if (!kDebugMode || _installed) return;
  _installed = true;

  developer.registerExtension('ext.iv.snapshot', (method, params) async {
    final boundary = boundaryKey.currentContext?.findRenderObject();
    final path = params['path'];
    if (boundary is! RenderRepaintBoundary || path == null) {
      return developer.ServiceExtensionResponse.error(
        developer.ServiceExtensionResponse.invalidParams,
        'no boundary or path',
      );
    }
    final image = await boundary.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File(path).writeAsBytes(png!.buffer.asUint8List());
    return developer.ServiceExtensionResponse.result(
      jsonEncode({'path': path}),
    );
  });

  developer.registerExtension('ext.iv.command', (method, params) async {
    final s = controller.session;
    final cmd = params['cmd'] ?? 'state';
    switch (cmd) {
      case 'left' || 'right':
        s.screenSide(left: cmd == 'left');
      case 'shiftLeft' || 'shiftRight':
        s.shiftOneScreenSide(left: cmd == 'shiftLeft');
      case 'next':
        s.next();
      case 'previous':
        s.previous();
      case 'play':
        s.togglePlay();
      case 'faster':
        s.faster();
      case 'slower':
        s.slower();
      case 'pause':
        s.pausePlayback();
      case 'minimize' || 'restore':
        await window.debugMinimize(cmd == 'minimize');
        await Future<void>.delayed(const Duration(milliseconds: 800));
      case 'open':
        await controller.openPath(params['path']!);
      case 'state':
        break;
      default:
        if (cmd.startsWith('mode:')) {
          s.setMode(ViewMode.values.byName(cmd.substring(5)));
        } else if (cmd.startsWith('dir:')) {
          s.setDirection(ReadingDirection.values.byName(cmd.substring(4)));
        } else if (cmd.startsWith('end:')) {
          controller.updateSettings(
            controller.settings.copyWith(
              endAction: EndAction.values.byName(cmd.substring(4)),
            ),
          );
        } else if (cmd.startsWith('page:')) {
          s.goToPage(int.parse(cmd.substring(5)));
        } else if (cmd.startsWith('interval:')) {
          controller.setInterval(
            Duration(milliseconds: int.parse(cmd.substring(9))),
          );
        } else {
          return developer.ServiceExtensionResponse.error(
            developer.ServiceExtensionResponse.invalidParams,
            'unknown cmd $cmd',
          );
        }
    }
    final frame = s.frame;
    return developer.ServiceExtensionResponse.result(
      jsonEncode({
        'book': s.book?.path,
        'pages': s.pageCount,
        'frame': frame?.indices,
        'ready': [
          for (final i in frame?.indices ?? const <int>[])
            controller.imageFor(i) != null,
        ],
        'mode': s.mode.name,
        'direction': s.direction.name,
        'playing': s.isPlaying,
        'wakelock': controller.keepsScreenAwake,
        'intervalMs': s.autoPlay.interval.inMilliseconds,
        'scrollSpeed': s.autoScroll.speed,
        'endAction': controller.settings.endAction.name,
        'error': controller.error,
      }),
    );
  });
}

bool _installed = false;
