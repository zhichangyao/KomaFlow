import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komaflow/core/image/image_header.dart';
import 'package:komaflow/core/layout/page_frames.dart';
import 'package:komaflow/core/reader/reader_session.dart';
import 'package:komaflow/core/settings/app_settings.dart';
import 'package:komaflow/ui/page_image.dart';
import 'package:komaflow/ui/reader_controller.dart';

/// A real PNG of [w] x [h], encoded by the engine.
Future<Uint8List> pngBytes(int w, int h) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = const Color(0xFF3366CC),
  );
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('decodePage', () {
    testWidgets('decodes at display size, keeps the source size', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final bytes = await pngBytes(1400, 2000);
        final page = await decodePage(bytes, const DecodeTarget(800, 600));
        expect(page.sourceSize, const ImageSize(1400, 2000));
        // Fit 1400x2000 into 800x600: height-limited, 420x600.
        expect((page.image.width, page.image.height), (420, 600));
        expect(page.byteSize, 420 * 600 * 4);
        page.dispose();
      });
    });

    testWidgets('never upscales a small image', (tester) async {
      await tester.runAsync(() async {
        final page = await decodePage(
          await pngBytes(300, 200),
          const DecodeTarget(3000, 3000),
        );
        expect((page.image.width, page.image.height), (300, 200));
        page.dispose();
      });
    });

    testWidgets('webtoon target fits the width only', (tester) async {
      await tester.runAsync(() async {
        final page = await decodePage(
          await pngBytes(800, 4000),
          const DecodeTarget.width(400),
        );
        expect((page.image.width, page.image.height), (400, 2000));
        page.dispose();
      });
    });

    testWidgets('corrupt data throws instead of hanging', (tester) async {
      await tester.runAsync(() async {
        await expectLater(
          decodePage(
            Uint8List.fromList(List.filled(64, 7)),
            const DecodeTarget(100, 100),
          ),
          throwsA(anything),
        );
      });
    });
  });

  group('ReaderController', () {
    test('starts with non-default saved settings (startup regression)', () {
      // A saved interval different from the default notifies listeners while
      // the controller is still being constructed.
      final controller = ReaderController(
        session: ReaderSession(),
        settings: const AppSettings().copyWith(
          interval: const Duration(milliseconds: 6500),
          scrollSpeed: 240,
        ),
        settingsFile: File(
          '${Directory.systemTemp.path}/iv_unused_settings.json',
        ),
      );
      expect(
        controller.session.autoPlay.interval,
        const Duration(milliseconds: 6500),
      );
      expect(controller.session.autoScroll.speed, 240);
      expect(controller.loadedPageCount, 0);
      controller.dispose();
    });

    test('the direction setting applies to the open book at once (Q6)', () {
      final controller = ReaderController(
        session: ReaderSession(),
        settings: const AppSettings(),
        settingsFile: File(
          '${Directory.systemTemp.path}/iv_unused_settings.json',
        ),
      );
      controller.updateSettings(
        controller.settings.copyWith(direction: ReadingDirection.rightToLeft),
      );
      expect(controller.session.direction, ReadingDirection.rightToLeft);
      expect(
        controller.session.defaults.direction,
        ReadingDirection.rightToLeft,
      );
      controller.dispose();
    });

    test('webtoon fill width toggles the strip width cap (Q13)', () {
      final controller = ReaderController(
        session: ReaderSession(),
        settings: const AppSettings(),
        settingsFile: File(
          '${Directory.systemTemp.path}/iv_unused_settings.json',
        ),
      );
      expect(controller.webtoonFillWidth, isFalse);
      expect(controller.webtoonWidth(1512), webtoonMaxWidth);
      expect(controller.webtoonWidth(600), 600);

      controller.toggleWebtoonFillWidth();
      expect(controller.webtoonFillWidth, isTrue);
      expect(controller.settings.webtoonFillWidth, isTrue); // saved for all
      expect(controller.webtoonWidth(1512), 1512);
      expect(controller.webtoonWidth(600), 600);

      controller.toggleWebtoonFillWidth();
      expect(controller.webtoonWidth(1512), webtoonMaxWidth);
      controller.dispose();
    });
  });
}
