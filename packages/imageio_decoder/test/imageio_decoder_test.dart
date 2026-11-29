import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageio_decoder/imageio_decoder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('imageio_decoder');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('decode turns the RGBA reply into a ui.Image', (tester) async {
    late MethodCall seen;
    messenger.setMockMethodCallHandler(channel, (call) async {
      seen = call;
      // 2x1 pixels: opaque red, opaque blue (RGBA, premultiplied).
      return {
        'width': 2,
        'height': 1,
        'sourceWidth': 20,
        'sourceHeight': 10,
        'pixels': Uint8List.fromList([255, 0, 0, 255, 0, 0, 255, 255]),
        'decodeMs': 1.5,
        'drawMs': 0.5,
      };
    });
    await tester.runAsync(() async {
      final result = await ImageioDecoder.decode(
        bytes: Uint8List.fromList([1, 2, 3]),
        maxWidth: 100,
      );
      expect(seen.method, 'decode');
      expect(seen.arguments, {
        'bytes': [1, 2, 3],
        'maxWidth': 100,
      });
      expect((result.image.width, result.image.height), (2, 1));
      expect((result.sourceWidth, result.sourceHeight), (20, 10));
      expect(result.nativeDecodeMs, 1.5);
      final data = await result.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      expect(data!.buffer.asUint8List(), [255, 0, 0, 255, 0, 0, 255, 255]);
      result.image.dispose();
    });
  });

  test('native errors become ImageioDecodeException', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'decode_failed', message: 'not an image');
    });
    await expectLater(
      ImageioDecoder.decode(path: '/nope.heic', maxWidth: 10, maxHeight: 10),
      throwsA(
        isA<ImageioDecodeException>().having(
          (e) => e.message,
          'message',
          'not an image',
        ),
      ),
    );
  });
}
