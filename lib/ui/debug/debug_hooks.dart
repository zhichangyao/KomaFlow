import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:imageio_decoder/imageio_decoder.dart';

import '../../core/layout/page_frames.dart';
import '../../core/layout/view_mode.dart';
import '../../core/playback/playback_settings.dart';
import '../page_decoder.dart';
import '../page_image.dart';
import '../platform/window_control.dart';
import '../reader_controller.dart';

/// VM service extensions for automated checks (see tool/debug_client.dart).
/// Registered in debug and profile builds only, never in release builds.
///
/// * `ext.iv.snapshot` `path=<file.png>`: saves a PNG of the window.
/// * `ext.iv.command` `cmd=<name>`: runs a reader command and returns state.
void installDebugHooks(
  GlobalKey boundaryKey,
  ReaderController controller,
  WindowControl window,
) {
  if (kReleaseMode || _installed) return;
  _installed = true;
  // Keep uncaught errors visible to automated checks.
  final previousOnError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    debugLogEvent('error: $error');
    return previousOnError?.call(error, stack) ?? false;
  };
  final previousFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    debugLogEvent('flutter error: ${details.exceptionAsString()}');
    previousFlutterError?.call(details);
  };
  SchedulerBinding.instance.addTimingsCallback(_timings.addAll);

  developer.registerExtension('ext.iv.snapshot', (method, params) async {
    final boundary = boundaryKey.currentContext?.findRenderObject();
    final path = params['path'];
    if (boundary is! RenderRepaintBoundary || path == null) {
      return developer.ServiceExtensionResponse.error(
        developer.ServiceExtensionResponse.invalidParams,
        'no boundary or path',
      );
    }
    final ratio = double.tryParse(params['ratio'] ?? '') ?? 1;
    final image = await boundary.toImage(pixelRatio: ratio);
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
      case 'plus':
        s.stepUp();
      case 'minus':
        s.stepDown();
      case 'pause':
        s.pausePlayback();
      case 'minimize' || 'restore':
        await window.debugMinimize(cmd == 'minimize');
        await Future<void>.delayed(const Duration(milliseconds: 800));
      case 'open':
        await controller.openPath(params['path']!);
      case 'overlay':
        debugShowOverlay?.call();
      case 'fill':
        controller.toggleWebtoonFillWidth();
      case 'state':
        break;
      case 'timings:reset':
        _timings.clear();
      case final c when c.startsWith('bench:'):
        // bench:<count>:<file>: decode <file> <count> times per backend.
        final rest = c.substring(6);
        final colon = rest.indexOf(':');
        return developer.ServiceExtensionResponse.result(
          jsonEncode(
            await _bench(
              controller,
              rest.substring(colon + 1),
              int.parse(rest.substring(0, colon)),
            ),
          ),
        );
      case final c when c.startsWith('burst:'):
        // burst:<count>:<ms> turns <count> pages, one every <ms> ms.
        final [_, n, ms] = c.split(':');
        var left = int.parse(n);
        Timer.periodic(Duration(milliseconds: int.parse(ms)), (t) {
          if (left-- <= 0 || !s.next()) t.cancel();
        });
      default:
        if (cmd.startsWith('mode:')) {
          s.setMode(ViewMode.values.byName(cmd.substring(5)));
        } else if (cmd.startsWith('dir:')) {
          controller.updateSettings(
            controller.settings.copyWith(
              direction: ReadingDirection.values.byName(cmd.substring(4)),
            ),
          );
        } else if (cmd.startsWith('end:')) {
          controller.updateSettings(
            controller.settings.copyWith(
              endAction: EndAction.values.byName(cmd.substring(4)),
            ),
          );
        } else if (cmd.startsWith('page:')) {
          s.goToPage(int.parse(cmd.substring(5)));
        } else if (cmd.startsWith('speed:')) {
          controller.setScrollSpeed(double.parse(cmd.substring(6)));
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
        'keys': debugKeyLog,
        'events': debugEvents,
        'loadedPages': controller.loadedPageCount,
        'decodes': {
          'imageio': controller.decoder.imageioDecodes,
          'flutter': controller.decoder.flutterDecodes,
        },
        'decodedMB': (controller.decodedBytes / (1 << 20)).toStringAsFixed(1),
        'frames': _frameStats(),
      }),
    );
  });
}

bool _installed = false;

/// Last key events seen by the reader (debug / profile builds).
final debugKeyLog = <String>[];

/// Notable events (errors, actions) for automated checks.
final debugEvents = <String>[];

void debugLogEvent(String event) {
  if (kReleaseMode) return;
  debugEvents.add(event);
  if (debugEvents.length > 20) debugEvents.removeAt(0);
}

/// Set by the reader screen: shows the control bars (for screenshots).
VoidCallback? debugShowOverlay;

/// Timestamped marks (same clock as frame timings) to line hitches up with
/// what the app was doing.
final _marks = <(int, String)>[];

void debugMark(String label) {
  if (kReleaseMode) return;
  _marks.add((developer.Timeline.now, label));
  if (_marks.length > 200) _marks.removeAt(0);
}

void debugLogKey(Object event) {
  if (kReleaseMode) return;
  debugKeyLog.add(event.toString());
  if (debugKeyLog.length > 12) debugKeyLog.removeAt(0);
}

/// Times decoding [path] [n] times (after one warm-up) with Flutter's
/// decoder, ImageIO from bytes and ImageIO from the file path, at the
/// controller's current decode size.
Future<Map<String, Object>> _bench(
  ReaderController c,
  String path,
  int n,
) async {
  final target = c.decodeTarget ?? const DecodeTarget(1600, 1200);
  final bytes = await File(path).readAsBytes();
  final out = <String, Object>{
    'target': target.toString(),
    'bytes': bytes.length,
  };
  Future<void> run(
    String label,
    DecoderBackend backend, {
    bool byPath = false,
  }) async {
    final times = <double>[];
    String? size;
    try {
      for (var i = 0; i <= n; i++) {
        final watch = Stopwatch()..start();
        final page = await c.decoder.decode(
          name: path,
          readBytes: () async => bytes,
          filePath: byPath ? path : null,
          target: target,
          force: backend,
        );
        watch.stop();
        size =
            '${page.image.width}x${page.image.height} (source ${page.sourceSize})';
        page.dispose();
        if (i > 0) times.add(watch.elapsedMicroseconds / 1000); // skip warm-up
      }
      times.sort();
      out[label] = {
        'medianMs': times[times.length ~/ 2].toStringAsFixed(1),
        'minMs': times.first.toStringAsFixed(1),
        'decoded': ?size,
      };
    } catch (e) {
      out[label] = 'failed: $e';
    }
  }

  // Where ImageIO's time goes: native decode, RGBA conversion, the rest
  // (channel transfer + building the ui.Image).
  try {
    final total = <double>[], dec = <double>[], draw = <double>[];
    for (var i = 0; i <= n; i++) {
      final watch = Stopwatch()..start();
      final r = await ImageioDecoder.decode(
        bytes: bytes,
        maxWidth: target.maxWidth,
        maxHeight: target.maxHeight,
      );
      watch.stop();
      r.image.dispose();
      if (i == 0) continue;
      total.add(watch.elapsedMicroseconds / 1000);
      dec.add(r.nativeDecodeMs);
      draw.add(r.nativeDrawMs);
    }
    String med(List<double> v) => (v..sort())[v.length ~/ 2].toStringAsFixed(1);
    out['imageioSplit'] =
        'total ${med(total)} = decode ${med(dec)} + rgba ${med(draw)} + transfer/upload rest';
  } catch (e) {
    out['imageioSplit'] = 'failed: $e';
  }

  await run('flutter', DecoderBackend.flutter);
  await run('imageioBytes', DecoderBackend.imageio);
  await run('imageioPath', DecoderBackend.imageio, byPath: true);
  return out;
}

final _timings = <ui.FrameTiming>[];

Map<String, Object> _frameStats() {
  if (_timings.isEmpty) return {'count': 0};
  double ms(Duration d) => d.inMicroseconds / 1000;
  List<double> sorted(Iterable<double> v) => v.toList()..sort();
  double pct(List<double> v, double p) => v[((v.length - 1) * p).round()];
  final build = sorted(_timings.map((t) => ms(t.buildDuration)));
  final raster = sorted(_timings.map((t) => ms(t.rasterDuration)));
  final over = _timings
      .where(
        (t) =>
            t.buildDuration + t.rasterDuration >
            const Duration(microseconds: 16667),
      )
      .length;
  String f(double v) => v.toStringAsFixed(1);

  // Frame pacing against the display's real refresh rate (120 Hz on
  // ProMotion Macs): while something animates every frame, a gap of n
  // refresh periods between two frames means n - 1 frames were dropped.
  final hz =
      WidgetsBinding
          .instance
          .platformDispatcher
          .displays
          .firstOrNull
          ?.refreshRate ??
      60;
  final period = Duration.microsecondsPerSecond / hz;
  final overBudget = _timings
      .where(
        (t) =>
            t.buildDuration.inMicroseconds > period ||
            t.rasterDuration.inMicroseconds > period,
      )
      .length;
  final starts =
      _timings
          .map((t) => t.timestampInMicroseconds(ui.FramePhase.vsyncStart))
          .toList()
        ..sort();
  var dropped = 0;
  final gaps = <int, int>{};
  final hitches = <String>[];
  for (var i = 1; i < starts.length; i++) {
    final n = ((starts[i] - starts[i - 1]) / period).round();
    if (n > 10) continue; // idle, nothing was animating
    gaps[n] = (gaps[n] ?? 0) + 1;
    if (n >= 2) {
      dropped += n - 1;
      if (hitches.length < 20) {
        final at = (starts[i - 1] - starts.first) / 1e6;
        // Marks from 100 ms before the gap to its end.
        final near = [
          for (final (t, label) in _marks)
            if (t >= starts[i - 1] - 100000 && t <= starts[i]) label,
        ];
        hitches.add('${at.toStringAsFixed(2)}s: ${n - 1} dropped $near');
      }
    }
  }
  final slowest = [..._timings]
    ..sort(
      (a, b) => (b.buildDuration + b.rasterDuration).compareTo(
        a.buildDuration + a.rasterDuration,
      ),
    );
  return {
    'count': _timings.length,
    'hz': hz.round(),
    'buildP50': f(pct(build, .5)),
    'buildP99': f(pct(build, .99)),
    'buildMax': f(build.last),
    'rasterP50': f(pct(raster, .5)),
    'rasterP99': f(pct(raster, .99)),
    'rasterMax': f(raster.last),
    'over16ms': over,
    'overBudget': overBudget,
    'droppedFrames': dropped,
    'gapHistogram': {for (final e in gaps.entries) '${e.key}': e.value},
    'hitches': hitches,
    'marks': [
      for (final (t, label) in _marks)
        if (t >= starts.first)
          '${((t - starts.first) / 1e6).toStringAsFixed(2)}s $label',
    ],
    'clockSkewMs': ((developer.Timeline.now - starts.last) / 1000).round(),
    'slowest': [
      for (final t in slowest.take(5))
        'build ${f(ms(t.buildDuration))} raster ${f(ms(t.rasterDuration))}',
    ],
  };
}
