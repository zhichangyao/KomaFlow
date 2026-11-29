import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/library/shelf.dart';
import '../core/progress/progress_store.dart';
import '../core/reader/reader_session.dart';
import '../core/settings/app_settings.dart';
import 'page_decoder.dart';
import 'platform/window_control.dart';
import 'reader_controller.dart';
import 'reader_screen.dart';

const appTitle = 'KomaFlow';

/// Same as `version` in pubspec.yaml (checked by test/ui/settings_test.dart).
const appVersion = '0.1.0';

class KomaFlowApp extends StatefulWidget {
  const KomaFlowApp({super.key, this.initialPath});

  /// A folder or archive to open at start-up (command-line argument).
  final String? initialPath;

  @override
  State<KomaFlowApp> createState() => _KomaFlowAppState();
}

class _KomaFlowAppState extends State<KomaFlowApp> {
  late final Future<ReaderController> _controller = _create().then((c) {
    if (widget.initialPath case final path?) c.openPath(path);
    return c;
  });
  final _window = WindowControl();
  late final AppLifecycleListener _lifecycle;
  ReaderController? _ready;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        await _ready?.flush();
        return AppExitResponse.exit;
      },
    );
  }

  static Future<ReaderController> _create() async {
    final dir = await getApplicationSupportDirectory();
    final settingsFile = File(p.join(dir.path, 'settings.json'));
    final settings = await AppSettings.load(settingsFile);
    final progress = await ProgressStore.load(
      File(p.join(dir.path, 'progress.json')),
    );
    // iOS: books live in the app's Documents folder (visible in the Files
    // app); progress is keyed relative to it, since its path can change.
    final libraryDir = Platform.isIOS
        ? (await getApplicationDocumentsDirectory()).path
        : null;
    final session = ReaderSession(
      progress: progress,
      progressKey: libraryDir == null ? null : libraryProgressKey(libraryDir),
      defaults: ReaderDefaults(
        mode: settings.defaultMode,
        direction: settings.direction,
      ),
    );
    return ReaderController(
      session: session,
      settings: settings,
      settingsFile: settingsFile,
      decoder: await PageDecoder.create(),
      libraryDir: libraryDir,
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _window.dispose();
    _ready?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appTitle,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.blueGrey,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: FutureBuilder<ReaderController>(
        future: _controller,
        builder: (context, snap) {
          if (snap.hasError) {
            return Scaffold(body: Center(child: Text('启动失败：${snap.error}')));
          }
          final c = snap.data;
          if (c == null) return const ColoredBox(color: Colors.black);
          _ready = c;
          return ReaderScreen(controller: c, window: _window);
        },
      ),
    );
  }
}
